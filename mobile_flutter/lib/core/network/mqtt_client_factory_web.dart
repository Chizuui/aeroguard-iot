import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

/// Web: browsers can only speak MQTT over WebSocket.
/// Pakai `MqttBrowserClient.withPort` agar `uri.replace(port: port)` menggunakan
/// port yang benar (443 untuk WSS Cloudflare / 8083 untuk WS langsung), bukan 1883.
MqttClient buildMqttClient({
  required String host,
  required int port,
  required String clientId,
}) {
  final cleanHost = host.replaceFirst(RegExp(r'^wss?://'), '').split('/').first;
  final secure = port == 443 || port == 8084 || host.startsWith('wss://');
  final scheme = secure ? 'wss' : 'ws';
  final url = '$scheme://$cleanHost/mqtt';
  final client = MqttBrowserClient.withPort(
    url,
    clientId,
    port,
    maxConnectionAttempts: 1,
  );
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  return client;
}
