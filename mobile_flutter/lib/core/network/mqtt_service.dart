import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mqtt_client/mqtt_client.dart';

import '../config/app_config.dart';
import '../models/telemetry.dart';
import 'mqtt_client_factory.dart';

enum BrokerState { disabled, connecting, connected, disconnected, failed }

/// Wraps mqtt_client so the rest of the app only ever sees parsed snapshots.
///
/// Web builds must use the WebSocket listener (8083); Android/iOS can use
/// either and we prefer WebSocket too so one port config covers both.
class MqttService {
  MqttClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _sub;

  final _snapshots = StreamController<TelemetrySnapshot>.broadcast();
  final _states = StreamController<BrokerState>.broadcast();

  Stream<TelemetrySnapshot> get snapshots => _snapshots.stream;
  Stream<BrokerState> get states => _states.stream;

  BrokerState _state = BrokerState.disabled;
  BrokerState get state => _state;

  bool get isConnected => _state == BrokerState.connected;

  TelemetrySnapshot _last = TelemetrySnapshot.empty;
  TelemetrySnapshot get last => _last;

  DateTime? _node1LastSeen;
  DateTime? _node2LastSeen;
  bool? _node2LwtOnline;

  bool get node1Online =>
      _node1LastSeen != null &&
      DateTime.now().difference(_node1LastSeen!) <= const Duration(seconds: 20);

  // Online hanya bila ada paket baru <20 dtk; Last-Will "offline" memutus seketika.
  bool get node2Online =>
      _node2LwtOnline != false &&
      _node2LastSeen != null &&
      DateTime.now().difference(_node2LastSeen!) <= const Duration(seconds: 20);

  DateTime? get node1LastSeen => _node1LastSeen;
  DateTime? get node2LastSeen => _node2LastSeen;

  void _emit(BrokerState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  /// Connects, subscribes to both sensor topics, and starts pushing parsed
  /// snapshots on [snapshots]. Returns true when the broker accepted us.
  Future<bool> connect({
    required String host,
    required int port,
    required String clientId,
    String? username,
    String? password,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await disconnect();
    if (host.trim().isEmpty) {
      _emit(BrokerState.disabled);
      return false;
    }
    _emit(BrokerState.connecting);

    final id = clientId.trim().isEmpty
        ? 'aeroguard-flutter-${DateTime.now().millisecondsSinceEpoch}'
        : clientId.trim();

    try {
      final client = buildMqttClient(host: host, port: port, clientId: id);

      client.logging(on: false);
      client.keepAlivePeriod = 30;
      client.autoReconnect = false; // Matikan autoReconnect agresif yang tabrakan dengan Android background pause
      client.onDisconnected = () {
        debugPrint('MQTT client disconnected');
        _emit(BrokerState.disconnected);
      };
      client.onConnected = () {
        debugPrint('MQTT client connected to $host:$port');
        _emit(BrokerState.connected);
      };

      _client = client;
      // Broker memakai token login (JWT) sebagai password; username = email.
      final hasLogin = (username ?? '').isNotEmpty && (password ?? '').isNotEmpty;
      await (hasLogin ? client.connect(username, password) : client.connect()).timeout(timeout);

      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        _emit(BrokerState.failed);
        return false;
      }

      client.subscribe(AppConfig.topicSmoke, MqttQos.atMostOnce);
      client.subscribe(AppConfig.topicClimate, MqttQos.atMostOnce);
      client.subscribe(AppConfig.topicStatus, MqttQos.atMostOnce);
      client.subscribe('aeroguard/node1/sensors', MqttQos.atMostOnce);
      client.subscribe('aeroguard/actuator/control', MqttQos.atMostOnce);

      _sub = client.updates?.listen(_onMessages);
      _emit(BrokerState.connected);
      return true;
    } catch (err) {
      debugPrint('MQTT connect gagal: $err');
      _emit(BrokerState.failed);
      return false;
    }
  }

  Future<void> disconnect() async {
    await _sub?.cancel();
    _sub = null;
    _node1LastSeen = null;
    _node2LastSeen = null;
    _node2LwtOnline = null;
    final client = _client;
    _client = null;
    if (client != null) {
      try {
        client.disconnect();
      } catch (_) {
        // Already gone; nothing to clean up.
      }
    }
    if (_state == BrokerState.connected || _state == BrokerState.connecting) {
      _emit(BrokerState.disconnected);
    }
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage>> events) {
    for (final event in events) {
      final message = event.payload;
      if (message is! MqttPublishMessage) continue;
      final text = MqttPublishPayload.bytesToStringAsString(message.payload.message);
      _handlePayload(event.topic, text, retained: message.header?.retain ?? false);
    }
  }

  /// [retained]: pesan simpanan broker dari masa lalu. Isinya boleh dipakai
  /// sebagai nilai terakhir, tapi bukan bukti node sedang hidup.
  void _handlePayload(String topic, String payload, {bool retained = false}) {
    Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return;
      json = decoded;
    } catch (_) {
      return;
    }

    if (topic == AppConfig.topicSmoke || topic == 'aeroguard/node1/sensors') {
      if (!retained) _node1LastSeen = DateTime.now();
      final smoke = _num(json['smoke_adc'] ?? json['mq2']);
      var air = _num(json['flame_pct'] ?? json['co_adc'] ?? json['mq135']);
      if (json['flame_detected'] == true && air < AppConfig.airDanger) {
        air = AppConfig.airDanger;
      }
      final preheated = json['preheated'];
      if (preheated == false) {
        return;
      }
      final serverStatus = (json['status'] ?? json['level'])?.toString();
      final level = serverStatus != null
          ? HazardLevel.fromStatus(serverStatus)
          : _last.level;

      final temp = json['temperature'] != null || json['temp'] != null
          ? _num(json['temperature'] ?? json['temp'])
          : _last.temperature;
      final hum = json['humidity'] != null || json['hum'] != null
          ? _num(json['humidity'] ?? json['hum'])
          : _last.humidity;

      final fanVal = json['fan_state'] ?? json['fan'];
      final sirenVal = json['siren_state'] ?? json['buzzer'];
      final pumpVal = json['pump_state'] ?? json['pump'];

      _last = _last.copyWith(
        smokePpm: smoke.round(),
        airAqi: air.round(),
        temperature: temp,
        humidity: hum,
        fanOn: fanVal != null ? (fanVal == true || fanVal == 'ON' || fanVal == 'true') : _last.fanOn,
        sirenOn: sirenVal != null ? (sirenVal == true || sirenVal == 'ON' || sirenVal == 'true') : _last.sirenOn,
        pumpOn: pumpVal != null ? (pumpVal == true || pumpVal == 'ON' || pumpVal == 'true') : _last.pumpOn,
        level: level,
        receivedAt: DateTime.now(),
      );
      _snapshots.add(_last);
    } else if (topic == AppConfig.topicClimate) {
      final nid = '${json['node_id'] ?? ''}';
      if (!retained &&
          (nid == 'ESP32-ACT-01' || json['fan_state'] != null || json['siren_state'] != null)) {
        _node2LastSeen = DateTime.now();
      }
      if (!retained && nid == 'ESP32-SENS-01') {
        _node1LastSeen = DateTime.now();
      }
      // Device 1 dan Device 2 sama-sama publish climate dengan field berbeda.
      // Jangan menimpa nilai lama dengan 0/false hanya karena field tidak ada.
      final temp = json['temperature'] != null || json['temp'] != null
          ? _num(json['temperature'] ?? json['temp'])
          : _last.temperature;
      final humidity = json['humidity'] != null || json['hum'] != null
          ? _num(json['humidity'] ?? json['hum'])
          : _last.humidity;
      final fanVal = json['fan_state'] ?? json['fan'];
      final sirenVal = json['siren_state'] ?? json['buzzer'];
      final pumpVal = json['pump_state'] ?? json['pump'];
      final fanOn = fanVal != null
          ? (fanVal == true || fanVal == 'ON' || fanVal == 1 || fanVal == 'true')
          : _last.fanOn;
      final sirenOn = sirenVal != null
          ? (sirenVal == true || sirenVal == 'ON' || sirenVal == 1 || sirenVal == 'true')
          : _last.sirenOn;
      final pumpOn = pumpVal != null
          ? (pumpVal == true || pumpVal == 'ON' || pumpVal == 1 || pumpVal == 'true')
          : _last.pumpOn;

      final serverStatus = (json['status'] ?? json['level'])?.toString();
      final level = serverStatus != null
          ? HazardLevel.fromStatus(serverStatus)
          : _last.level;

      _last = _last.copyWith(
        temperature: temp,
        humidity: humidity,
        fanOn: fanOn,
        pumpOn: pumpOn,
        sirenOn: sirenOn,
        level: level,
        receivedAt: DateTime.now(),
      );
      _snapshots.add(_last);
    } else if (topic == AppConfig.topicStatus) {
      if (retained) return; // "online: true" basi tersimpan di broker
      final onlineVal = json['online'];
      final online = onlineVal == true || onlineVal == 'true' || onlineVal == 1;
      final nid = '${json['node_id'] ?? ''}'.toUpperCase();
      if (nid.contains('SENS')) {
        if (online) {
          _node1LastSeen = DateTime.now();
        } else {
          _node1LastSeen = null;
        }
      } else {
        _node2LwtOnline = online;
        if (online) {
          _node2LastSeen = DateTime.now();
        } else {
          _node2LastSeen = null;
        }
      }
      _snapshots.add(_last);
    } else if (topic == 'aeroguard/actuator/control') {
      final fanVal = json['fan'];
      final sirenVal = json['buzzer'];
      final pumpVal = json['pump'];
      final serverStatus = (json['status'] ?? json['level'])?.toString();

      _last = _last.copyWith(
        fanOn: fanVal != null ? (fanVal == true || fanVal == 'ON' || fanVal == 'true') : _last.fanOn,
        sirenOn: sirenVal != null ? (sirenVal == true || sirenVal == 'ON' || sirenVal == 'true') : _last.sirenOn,
        pumpOn: pumpVal != null ? (pumpVal == true || pumpVal == 'ON' || pumpVal == 'true') : _last.pumpOn,
        level: serverStatus != null ? HazardLevel.fromStatus(serverStatus) : _last.level,
        receivedAt: DateTime.now(),
      );
      _snapshots.add(_last);
    }
  }

  bool publishCommand(String topic, Map<String, dynamic> payload) {
    final client = _client;
    if (client == null || client.connectionStatus?.state != MqttConnectionState.connected) {
      return false;
    }
    try {
      final builder = MqttClientPayloadBuilder()..addString(jsonEncode(payload));
      client.publishMessage(topic, MqttQos.atMostOnce, builder.payload!);
      return true;
    } catch (err) {
      debugPrint('MQTT publish gagal: $err');
      return false;
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _snapshots.close();
    await _states.close();
  }

  static double _num(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
}
