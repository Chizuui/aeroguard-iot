import 'dart:async';
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mqtt_client/mqtt_client.dart';
import 'package:web/web.dart' as web;
import 'package:mqtt_client/mqtt_browser_client.dart';

/// AeroGuard — Dashboard Monitoring Web.
///
/// Entry point terpisah dari aplikasi mobile (`lib/main.dart`). Tidak memakai
/// Firebase, tidak ada login: dashboard ini hanya membaca data.
///
///   flutter run -d chrome -t lib/dashboard_web/main.dart
///   flutter build web --release -t lib/dashboard_web/main.dart
///
/// Data live diambil langsung dari broker MQTT (WebSocket :8083), riwayat dan
/// ringkasan diambil dari REST API Node A (:3000).
void main() => runApp(const AeroGuardWebApp());

const String kBackendUrl = String.fromEnvironment(
  'BACKEND_URL',
  defaultValue: 'http://192.168.54.80:3000',
);
const String kMqttHost = String.fromEnvironment(
  'MQTT_HOST',
  defaultValue: '192.168.54.80',
);
const int kMqttWsPort = int.fromEnvironment('MQTT_WS_PORT', defaultValue: 8083);

const String kTopicSmoke = 'aeroguard/room/smoke';
const String kTopicClimate = 'aeroguard/room/climate';

const Color kSafe = Color(0xFF15803D);
const Color kSafeBg = Color(0xFFE4F3E4);
const Color kWarn = Color(0xFFB45309);
const Color kWarnBg = Color(0xFFFDECC8);
const Color kDanger = Color(0xFFB3261E);
const Color kDangerBg = Color(0xFFF9DEDC);
const Color kSeed = Color(0xFF1B6EF3);

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

enum Hazard { safe, warn, danger }

Hazard hazardFromStatus(String raw) {
  switch (raw.toUpperCase()) {
    case 'BAHAYA':
    case 'DANGER':
    case 'CRITICAL':
      return Hazard.danger;
    case 'WASPADA':
    case 'WARNING':
      return Hazard.warn;
    default:
      return Hazard.safe;
  }
}

extension HazardX on Hazard {
  String get label => switch (this) {
        Hazard.safe => 'AMAN',
        Hazard.warn => 'WASPADA',
        Hazard.danger => 'BAHAYA',
      };
  Color get color => switch (this) {
        Hazard.safe => kSafe,
        Hazard.warn => kWarn,
        Hazard.danger => kDanger,
      };
  Color get bg => switch (this) {
        Hazard.safe => kSafeBg,
        Hazard.warn => kWarnBg,
        Hazard.danger => kDangerBg,
      };
}

class LiveReading {
  int? smoke;
  int? co;
  double? temperature;
  double? humidity;
  String? status;
  String? fan;
  String? siren;

  Hazard get hazard => hazardFromStatus(status ?? '');
}

/// Satu baris telemetri hasil olahan server.
class HistoryRow {
  HistoryRow({
    required this.time,
    required this.smoke,
    required this.co,
    required this.temperature,
    required this.humidity,
    required this.status,
  });

  final DateTime time;
  final double smoke;
  final double co;
  final double temperature;
  final double humidity;
  final String status;

  factory HistoryRow.fromJson(Map<String, dynamic> j) => HistoryRow(
        time: DateTime.tryParse('${j['recorded_at'] ?? ''}')?.toLocal() ??
            DateTime.now(),
        smoke: _num(j['avg_smoke'] ?? j['smoke_adc']),
        co: _num(j['avg_co'] ?? j['co_adc']),
        temperature: _num(j['avg_temperature'] ?? j['temperature']),
        humidity: _num(j['avg_humidity'] ?? j['humidity']),
        status: '${j['status'] ?? ''}',
      );

  static double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
}

class Incident {
  Incident(this.time, this.severity, this.title, this.detail);

  final DateTime time;
  final Hazard severity;
  final String title;
  final String detail;

  factory Incident.fromJson(Map<String, dynamic> j) => Incident(
        DateTime.tryParse('${j['created_at'] ?? ''}')?.toLocal() ?? DateTime.now(),
        hazardFromStatus('${j['severity'] ?? ''}'),
        '${j['event_type'] ?? 'Peristiwa'}',
        '${j['description'] ?? ''}',
      );
}

class Summary {
  Summary({
    required this.peakSmoke,
    required this.avgSmoke,
    required this.avgTemperature,
    required this.samples,
    required this.incidents,
  });

  final double peakSmoke;
  final double avgSmoke;
  final double avgTemperature;
  final int samples;
  final List<Incident> incidents;

  factory Summary.fromJson(Map<String, dynamic> j) => Summary(
        peakSmoke: _num(j['peak_smoke']),
        avgSmoke: _num(j['avg_smoke']),
        avgTemperature: _num(j['avg_temperature']),
        samples: _num(j['sample_count']).toInt(),
        incidents: ((j['incidents'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(Incident.fromJson)
            .toList(),
      );

  static double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
}

// ---------------------------------------------------------------------------
// Sumber data
// ---------------------------------------------------------------------------

class DashboardSource extends ChangeNotifier {
  MqttBrowserClient? _client;
  StreamSubscription? _sub;
  Timer? _restTimer;
  Timer? _clock;

  final LiveReading live = LiveReading();
  String mqttState = 'menyambung';
  String restState = 'memuat';
  String lastLiveAt = '-';

  List<HistoryRow> history = const [];
  Summary? summary;
  String range = '24h';
  bool loadingHistory = false;

  /// Endpoint riwayat/summary di backend dilindungi Bearer (Firebase ID token).
  /// Dashboard hanya monitoring, jadi token dimasukkan manual: buka
  /// `#token=...` sekali, token disimpan di localStorage browser.
  String? _token;
  bool get hasToken => _token != null;

  Map<String, String> get _headers =>
      {if (_token != null) 'Authorization': 'Bearer $_token'};

  void setToken(String token) {
    final t = token.trim();
    _token = t.isEmpty ? null : t;
    if (t.isEmpty) {
      web.window.localStorage.removeItem('aeroguard_token');
    } else {
      web.window.localStorage.setItem('aeroguard_token', t);
    }
    refresh();
  }

  /// Buka dashboard dengan `.../#token=<ID_TOKEN>` sekali untuk menyimpan token.
  void _consumeUrlToken() {
    final hash = Uri.base.fragment;
    if (!hash.startsWith('token=')) return;
    setToken(Uri.decodeComponent(hash.substring('token='.length)));
    web.window.history.replaceState(null, '', Uri.base.path);
  }

  void loadSavedToken() {
    final saved = web.window.localStorage.getItem('aeroguard_token');
    if (saved != null && saved.isNotEmpty) _token = saved;
  }

  Future<void> start() async {
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    loadSavedToken();
    _consumeUrlToken();
    await _connectMqtt();
    await refresh();
    _restTimer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  Future<void> _connectMqtt() async {
    // MqttBrowserClient selalu memakai WebSocket; port diambil dari parameter ke-3.
    final client = MqttBrowserClient.withPort(
      'ws://$kMqttHost',
      'aeroguard-web-monitor-${DateTime.now().millisecondsSinceEpoch}',
      kMqttWsPort,
    )
      ..logging(on: false)
      ..keepAlivePeriod = 30
      ..connectTimeoutPeriod = 6000
      ..autoReconnect = true
      ..onDisconnected = () {
        mqttState = 'terputus';
        notifyListeners();
      }
      ..onConnected = () {
        mqttState = 'terhubung';
        notifyListeners();
      };

    try {
      await client.connect();
    } catch (_) {
      mqttState = 'gagal tersambung';
      notifyListeners();
      return;
    }

    client.subscribe(kTopicSmoke, MqttQos.atMostOnce);
    client.subscribe(kTopicClimate, MqttQos.atMostOnce);

    _client = client;
    _sub = client.updates!.listen((events) {
      for (final event in events) {
        _handleEvent(event);
      }
    });
  }

  void _handleEvent(MqttReceivedMessage<MqttMessage> event) {
    {
      final message = event.payload;
      if (message is! MqttPublishMessage) return;
      final payload =
          MqttPublishPayload.bytesToStringAsString(message.payload.message);
      _applyPayload(payload);
    }
  }

  void _applyPayload(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j.containsKey('smoke_adc')) {
        live.smoke = _i(j['smoke_adc']);
        live.co = _i(j['co_adc']);
        live.status = '${j['status'] ?? live.status ?? ''}';
      }
      if (j.containsKey('temperature')) live.temperature = _d(j['temperature']);
      if (j.containsKey('humidity')) live.humidity = _d(j['humidity']);
      if (j.containsKey('fan_state')) live.fan = '${j['fan_state']}';
      if (j.containsKey('siren_state')) live.siren = '${j['siren_state']}';
      final now = DateTime.now();
      lastLiveAt = _hhmmss(now);
      notifyListeners();
    } catch (_) {
      // payload rusak diabaikan
    }
  }

  Future<void> refresh() async {
    await _loadSummary();
    await _loadHistory();
  }

  Future<void> setRange(String value) async {
    range = value;
    await refresh();
  }

  Future<void> _loadSummary() async {
    try {
      final res = await http
          .get(Uri.parse('$kBackendUrl/api/v1/telemetry/summary?range=$range'),
              headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 401) {
        restState = 'perlu token';
      } else if (res.statusCode == 200) {
        summary = Summary.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
        restState = 'terhubung';
      } else {
        restState = 'HTTP ${res.statusCode}';
      }
    } catch (_) {
      restState = 'terputus';
    }
    notifyListeners();
  }

  Future<void> _loadHistory() async {
    loadingHistory = true;
    notifyListeners();
    try {
      final res = await http
          .get(Uri.parse('$kBackendUrl/api/v1/telemetry/history?range=$range&limit=300'),
              headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = (jsonDecode(res.body) as Map<String, dynamic>)['data'] as List?;
        history = (data ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(HistoryRow.fromJson)
            .toList();
        restState = 'terhubung';
      } else {
        restState = 'HTTP ${res.statusCode}';
      }
    } catch (_) {
      restState = 'terputus';
    }
    loadingHistory = false;
    notifyListeners();
  }

  Future<void> reconnectMqtt() async {
    await _sub?.cancel();
    _client?.disconnect();
    mqttState = 'menyambung';
    notifyListeners();
    await _connectMqtt();
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    _clock?.cancel();
    _sub?.cancel();
    _client?.disconnect();
    super.dispose();
  }

  static int? _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
  static double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');
}

// ---------------------------------------------------------------------------
// UI
// ---------------------------------------------------------------------------

class AeroGuardWebApp extends StatefulWidget {
  const AeroGuardWebApp({super.key});

  @override
  State<AeroGuardWebApp> createState() => _AeroGuardWebAppState();
}

class _AeroGuardWebAppState extends State<AeroGuardWebApp> {
  final source = DashboardSource();

  @override
  void initState() {
    super.initState();
    source.start();
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AeroGuard · Monitoring',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kSeed),
        scaffoldBackgroundColor: const Color(0xFFF3F5F7),
        cardTheme: const CardThemeData(
          elevation: 0,
          color: Colors.white,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
        ),
      ),
      home: ListenableBuilder(
        listenable: source,
        builder: (context, _) => DashboardPage(source: source),
      ),
    );
  }
}

Future<void> _askToken(BuildContext context, DashboardSource source) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Token akses riwayat'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Data live (kartu sensor) sudah tampil tanpa token. '
              'Riwayat, ringkasan, dan grafik butuh Firebase ID token dari login aplikasi.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'eyJhbGciOiJSUzI1NiIs...(ID token)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => source.setToken(''), child: const Text('Hapus token')),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ),
  );
  if (ok == true) source.setToken(ctrl.text);
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AeroGuard · Monitoring',
            style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        actions: [
          _StatusChip(label: 'MQTT', value: source.mqttState),
          const SizedBox(width: 8),
          _StatusChip(label: 'API', value: source.restState),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => _askToken(context, source),
            icon: Icon(source.hasToken ? Icons.lock : Icons.lock_open,
                size: 18,
                color: source.hasToken ? kSafe : Colors.black45),
            label: Text(source.hasToken ? 'Token tersimpan' : 'Masukkan token',
                style: TextStyle(
                    fontSize: 12,
                    color: source.hasToken ? kSafe : Colors.black54)),
          ),
          IconButton(
            tooltip: 'Segarkan',
            onPressed: source.refresh,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeroCard(source: source),
            const SizedBox(height: 16),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: _SensorGrid(source: source)),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: _RangeAndStats(source: source)),
                ],
              )
            else ...[
              _SensorGrid(source: source),
              const SizedBox(height: 16),
              _RangeAndStats(source: source),
            ],
            const SizedBox(height: 16),
            _ChartCard(source: source),
            const SizedBox(height: 16),
            _HistoryTable(source: source),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ok = value == 'terhubung' || value == 'menyambung';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: ok ? kSafeBg : kDangerBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: ok ? kSafe : kDanger),
          const SizedBox(width: 6),
          Text('$label: $value',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: ok ? kSafe : kDanger,
              )),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final h = source.live.hazard;
    final connected = source.mqttState == 'terhubung';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: h.bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: h.color.withValues(alpha: 0.25)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 24,
        runSpacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ruang Utama · Lantai 1',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: h.color.withValues(alpha: 0.8))),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(h == Hazard.safe
                      ? Icons.verified_user
                      : h == Hazard.warn
                          ? Icons.warning_amber_rounded
                          : Icons.local_fire_department,
                      color: h.color, size: 34),
                  const SizedBox(width: 10),
                  Text(h.label,
                      style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                          color: h.color)),
                  if (!connected) ...[
                    const SizedBox(width: 14),
                    Text('(data terakhir)',
                        style: TextStyle(fontSize: 13, color: h.color.withValues(alpha: 0.7))),
                  ],
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Mini(label: 'Kipas', value: source.live.fan ?? '-'),
              const SizedBox(width: 10),
              _Mini(label: 'Sirine', value: source.live.siren ?? '-'),
              const SizedBox(width: 10),
              _Mini(label: 'Update', value: source.lastLiveAt),
            ],
          ),
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _SensorGrid extends StatelessWidget {
  const _SensorGrid({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final l = source.live;
    final smokeH = (l.smoke ?? 0) >= 300
        ? Hazard.danger
        : (l.smoke ?? 0) >= 200
            ? Hazard.warn
            : Hazard.safe;
    final tempH = (l.temperature ?? 0) >= 50
        ? Hazard.danger
        : (l.temperature ?? 0) >= 35
            ? Hazard.warn
            : Hazard.safe;

    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth > 420;
      final cards = [
        _SensorCard(
          title: 'Asap (MQ-2)',
          value: l.smoke?.toString() ?? '-',
          unit: 'ADC',
          icon: Icons.smoke_free,
          hazard: smokeH,
        ),
        _SensorCard(
          title: 'Gas CO (MQ-135)',
          value: l.co?.toString() ?? '-',
          unit: 'ADC',
          icon: Icons.air,
          hazard: Hazard.safe,
        ),
        _SensorCard(
          title: 'Suhu (DHT22)',
          value: l.temperature?.toStringAsFixed(1) ?? '-',
          unit: '°C',
          icon: Icons.thermostat,
          hazard: tempH,
        ),
        _SensorCard(
          title: 'Kelembapan',
          value: l.humidity?.toStringAsFixed(0) ?? '-',
          unit: '%',
          icon: Icons.water_drop,
          hazard: Hazard.safe,
        ),
      ];
      if (!two) {
        return Column(
          children: [
            for (final c in cards) ...[c, const SizedBox(height: 12)]
          ],
        );
      }
      return Column(
        children: [
          Row(children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1]),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: cards[2]),
            const SizedBox(width: 12),
            Expanded(child: cards[3]),
          ]),
        ],
      );
    });
  }
}

class _SensorCard extends StatelessWidget {
  const _SensorCard({
    required this.title,
    required this.value,
    required this.unit,
    required this.icon,
    required this.hazard,
  });

  final String title;
  final String value;
  final String unit;
  final IconData icon;
  final Hazard hazard;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 18, color: Colors.black45),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black54)),
              ),
            ]),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(value,
                    style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: hazard.color)),
                const SizedBox(width: 6),
                Text(unit, style: const TextStyle(fontSize: 13, color: Colors.black45)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Ranges {
  static const options = {
    '1h': '1 jam',
    '6h': '6 jam',
    '24h': '24 jam',
    '7d': '7 hari',
    '30d': '30 hari',
  };
}

class _RangeAndStats extends StatelessWidget {
  const _RangeAndStats({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final s = source.summary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ringkasan',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final e in _Ranges.options.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: source.range == e.key,
                    onSelected: (_) => source.setRange(e.key),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _StatLine(label: 'Puncak asap', value: s == null ? '-' : '${s.peakSmoke.toStringAsFixed(0)} ADC'),
            _StatLine(label: 'Rata-rata asap', value: s == null ? '-' : '${s.avgSmoke.toStringAsFixed(0)} ADC'),
            _StatLine(
                label: 'Rata-rata suhu',
                value: s == null ? '-' : '${s.avgTemperature.toStringAsFixed(1)} °C'),
            _StatLine(label: 'Jumlah sampel', value: s == null ? '-' : '${s.samples}'),
            const Divider(height: 28),
            const Text('Kejadian terakhir',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (s == null || s.incidents.isEmpty)
              const Text('Belum ada kejadian tercatat.',
                  style: TextStyle(fontSize: 12, color: Colors.black45))
            else
              for (final inc in s.incidents.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: inc.severity.color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(inc.title,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            Text(
                              '${_hhmm(inc.time)} · ${inc.detail}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.black54)),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final rows = source.history;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Expanded(
                child: Text('Riwayat asap & suhu',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              if (source.loadingHistory)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ]),
            const SizedBox(height: 16),
            SizedBox(
              height: 260,
              child: rows.isEmpty
                  ? const Center(
                      child: Text('Belum ada data riwayat pada rentang ini.',
                          style: TextStyle(color: Colors.black45)))
                  : LineChart(
                      LineChartData(
                        gridData: const FlGridData(show: true, drawVerticalLine: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles:
                              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: true, reservedSize: 44)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              interval: (rows.length / 4).clamp(1, 999).toDouble(),
                              getTitlesWidget: (v, meta) {
                                final i = v.round();
                                if (i < 0 || i >= rows.length) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(_hhmm(rows[i].time),
                                      style: const TextStyle(fontSize: 10, color: Colors.black45)),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < rows.length; i++)
                                FlSpot(i.toDouble(), rows[i].smoke),
                            ],
                            isCurved: true,
                            barWidth: 2,
                            color: kSeed,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                                show: true, color: kSeed.withValues(alpha: 0.08)),
                          ),
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < rows.length; i++)
                                FlSpot(i.toDouble(), rows[i].temperature),
                            ],
                            isCurved: true,
                            barWidth: 2,
                            color: kWarn,
                            dotData: const FlDotData(show: false),
                          ),
                        ],
                      ),
                    ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 8),
              child: Row(children: [
                _Legend(color: kSeed, text: 'Asap (ADC)'),
                SizedBox(width: 16),
                _Legend(color: kWarn, text: 'Suhu (°C)'),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(text, style: const TextStyle(fontSize: 11, color: Colors.black54)),
    ]);
  }
}

class _HistoryTable extends StatelessWidget {
  const _HistoryTable({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final rows = source.history.reversed.take(50).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tabel telemetri (50 terbaru)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              const Text('Tidak ada data.', style: TextStyle(color: Colors.black45))
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 40,
                  dataRowMinHeight: 36,
                  dataRowMaxHeight: 36,
                  columns: const [
                    DataColumn(label: Text('Waktu')),
                    DataColumn(label: Text('Asap')),
                    DataColumn(label: Text('CO')),
                    DataColumn(label: Text('Suhu')),
                    DataColumn(label: Text('Lembap')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Text(_hhmmss(r.time),
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Text(r.smoke.toStringAsFixed(0),
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Text(r.co.toStringAsFixed(0),
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Text('${r.temperature.toStringAsFixed(1)} °C',
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Text('${r.humidity.toStringAsFixed(0)} %',
                            style: const TextStyle(fontSize: 12))),
                        DataCell(_Pill(hazard: hazardFromStatus(r.status))),
                      ]),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.hazard});

  final Hazard hazard;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration:
          BoxDecoration(color: hazard.bg, borderRadius: BorderRadius.circular(20)),
      child: Text(hazard.label,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w800, color: hazard.color)),
    );
  }
}

String _two(int v) => v.toString().padLeft(2, '0');
String _hhmm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
String _hhmmss(DateTime t) => '${_hhmm(t)}:${_two(t.second)}';
