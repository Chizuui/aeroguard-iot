import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:web/web.dart' as web;

import 'web_auth.dart';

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

void _downloadCsv(List<int> bytes, String filename) {
  try {
    final encoded = Uri.encodeComponent(utf8.decode(bytes, allowMalformed: true));
    final a = web.document.createElement('a') as web.HTMLAnchorElement;
    a.href = 'data:text/csv;charset=utf-8,$encoded';
    a.download = filename;
    web.document.body?.appendChild(a);
    a.click();
    web.document.body?.removeChild(a);
  } catch (e) {
    debugPrint('Gagal mengunduh CSV: $e');
  }
}

void main() => runApp(const AeroGuardWebApp());

const String kBackendUrl = String.fromEnvironment(
  'BACKEND_URL',
  defaultValue: 'https://api.chizuui.com',
);
const String kMqttHost = String.fromEnvironment(
  'MQTT_HOST',
  defaultValue: 'mqtt.chizuui.com',
);
const int kMqttWsPort = int.fromEnvironment('MQTT_WS_PORT', defaultValue: 443);

const String kTopicSmoke = 'aeroguard/room/smoke';
const String kTopicClimate = 'aeroguard/room/climate';
const String kTopicControlFan = 'aeroguard/room/control/fan';
const String kTopicControlSiren = 'aeroguard/room/control/siren';

const Color kSeed = Color(0xFF1B6EF3);

/// Palet dashboard. Terang mengikuti tema aplikasi mobile; gelap dipakai pada
/// `ThemeMode.dark` (default dashboard).
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.surface,
    required this.panel,
    required this.panelAlt,
    required this.line,
    required this.ink,
    required this.muted,
    required this.safe,
    required this.safeBg,
    required this.warn,
    required this.warnBg,
    required this.danger,
    required this.dangerBg,
    required this.chartSmoke,
    required this.chartTemp,
  });

  final Color surface;
  final Color panel;
  final Color panelAlt;
  final Color line;
  final Color ink;
  final Color muted;
  final Color safe;
  final Color safeBg;
  final Color warn;
  final Color warnBg;
  final Color danger;
  final Color dangerBg;
  final Color chartSmoke;
  final Color chartTemp;

  /// Samakan dengan `AeroGuardTheme.light` di aplikasi mobile:
  /// surface `#F8F9FA`, kartu putih, garis `#E3E5E8`, seed `#1B6EF3`,
  /// warna keselamatan dari `SafetyColors.light`.
  static const light = Palette(
    surface: Color(0xFFF8F9FA),
    panel: Color(0xFFFFFFFF),
    panelAlt: Color(0xFFF1F3F4),
    line: Color(0xFFE3E5E8),
    ink: Color(0xFF1A1C1E),
    muted: Color(0xFF5F6368),
    safe: Color(0xFF15803D),
    safeBg: Color(0xFFE4F3E4),
    warn: Color(0xFFB45309),
    warnBg: Color(0xFFFDECC8),
    danger: Color(0xFFB3261E),
    dangerBg: Color(0xFFF9DEDC),
    chartSmoke: Color(0xFF1B6EF3),
    chartTemp: Color(0xFF15803D),
  );

  static const dark = Palette(
    surface: Color(0xFF0D1117),
    panel: Color(0xFF161B22),
    panelAlt: Color(0xFF1C2128),
    line: Color(0xFF30363D),
    ink: Color(0xFFE6EDF3),
    muted: Color(0xFF8B949E),
    safe: Color(0xFF3FB950),
    safeBg: Color(0xFF12261A),
    warn: Color(0xFFD29922),
    warnBg: Color(0xFF2A2113),
    danger: Color(0xFFF85149),
    dangerBg: Color(0xFF2D1315),
    chartSmoke: Color(0xFF4C8DFF),
    chartTemp: Color(0xFFF0883E),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) => other ?? this;
}

extension PaletteX on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>() ?? Palette.light;
}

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
  IconData get icon => switch (this) {
        Hazard.safe => Icons.verified_user_outlined,
        Hazard.warn => Icons.warning_amber_rounded,
        Hazard.danger => Icons.local_fire_department_outlined,
      };
  Color color(Palette p) => switch (this) {
        Hazard.safe => p.safe,
        Hazard.warn => p.warn,
        Hazard.danger => p.danger,
      };
  Color bg(Palette p) => switch (this) {
        Hazard.safe => p.safeBg,
        Hazard.warn => p.warnBg,
        Hazard.danger => p.dangerBg,
      };
}

class LiveReading {
  int? smoke;
  int? co;
  double? temperature;
  double? humidity;
  String? status;
  String? fan;
  String? pump;
  String? siren;

  Hazard get hazard => hazardFromStatus(status ?? '');
  bool get fanOn => _on(fan);
  bool get pumpOn => _on(pump);
  bool get sirenOn => _on(siren);

  static bool _on(String? v) {
    if (v == null) return false;
    final t = v.toLowerCase();
    return t == 'true' || t == 'on' || t == '1';
  }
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
  bool isChartExpanded = false;
  bool isExportingCsv = false;

  void toggleChartExpand() {
    isChartExpanded = !isChartExpanded;
    notifyListeners();
  }

  Future<void> exportCsv() async {
    isExportingCsv = true;
    notifyListeners();
    try {
      final res = await http.get(
        Uri.parse('$kBackendUrl/api/v1/telemetry/export-csv?range=$range'),
        headers: _headers,
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final filename = 'aeroguard_telemetry_${range}_${DateTime.now().millisecondsSinceEpoch}.csv';
        _downloadCsv(res.bodyBytes, filename);
      }
    } catch (e) {
      debugPrint('Export error: $e');
    } finally {
      isExportingCsv = false;
      notifyListeners();
    }
  }

  /// Endpoint riwayat/summary di backend dilindungi Bearer (Firebase ID token).
  /// Dashboard hanya monitoring, jadi token dimasukkan manual: buka
  /// `#token=...` sekali, token disimpan di localStorage browser.
  String? _token;
  bool get hasToken => _token != null;

  /// Profil pemilik token (dari GET /api/v1/auth/me). Null bila belum login.
  String? userEmail;
  String? userRole;
  bool get isAdmin => userRole == 'admin';

  /// Ambil profil + role token yang tersimpan. Menentukan panel admin muncul.
  Future<void> loadProfile() async {
    if (_token == null) {
      userEmail = null;
      userRole = null;
      notifyListeners();
      return;
    }
    try {
      final res = await http
          .get(Uri.parse('$kBackendUrl/api/v1/auth/me'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        userEmail = '${j['email'] ?? ''}';
        userRole = '${j['role'] ?? ''}';
      } else if (res.statusCode == 401) {
        // Token kedaluwarsa: buang supaya UI kembali ke tombol "Masuk".
        setToken('');
        return;
      } else {
        userEmail = null;
        userRole = null;
      }
    } catch (_) {
      userEmail = null;
      userRole = null;
    }
    notifyListeners();
  }

  /// Daftar akun Firebase + role efektif (butuh role admin).
  List<Map<String, dynamic>> adminUsers = const [];
  List<String> adminAllowlist = const [];
  String? adminError;
  bool loadingUsers = false;

  Future<void> loadUsers() async {
    loadingUsers = true;
    adminError = null;
    notifyListeners();
    try {
      final res = await http
          .get(Uri.parse('$kBackendUrl/api/v1/admin/users'), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        adminUsers = ((j['users'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        adminAllowlist = ((j['admin_emails'] as List?) ?? const [])
            .map((e) => '$e')
            .toList();
      } else if (res.statusCode == 401) {
        adminError = 'Sesi kedaluwarsa. Masuk ulang lalu coba lagi.';
      } else if (res.statusCode == 403) {
        adminError = 'Akun ini bukan admin.';
      } else if (res.statusCode == 503) {
        adminError = 'Service account Firebase belum terpasang di server.';
      } else {
        adminError = 'Server membalas HTTP ${res.statusCode}.';
      }
    } catch (_) {
      adminError = 'Tidak dapat menghubungi server.';
    }
    loadingUsers = false;
    notifyListeners();
  }

  Future<String?> setRole({
    required String uid,
    required String email,
    required String role,
  }) async {
    try {
      final res = await http
          .patch(
            Uri.parse('$kBackendUrl/api/v1/admin/users/$uid/role'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'role': role}),
          )
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        await loadUsers();
        return null;
      }
      return '${j['message'] ?? 'HTTP ${res.statusCode}'}';
    } catch (_) {
      return 'Gagal mengubah role.';
    }
  }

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
    loadProfile();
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
    await loadProfile();
    await _connectMqtt();
    await refresh();
    _restTimer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  Future<void> _connectMqtt() async {
    // MqttBrowserClient selalu memakai WebSocket; port diambil dari parameter ke-3.
    final client = MqttBrowserClient.withPort(
      'wss://$kMqttHost',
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
      if (j.containsKey('pump_state')) live.pump = '${j['pump_state']}';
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

  /// Kirim perintah aktuator lewat MQTT (jalur cepat, tanpa backend).
  /// Backend tetap menyediakan REST sebagai cadangan bila MQTT terputus.
  bool publishCommand(String topic, Map<String, dynamic> payload) {
    final client = _client;
    if (client == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      return false;
    }
    final builder = MqttClientPayloadBuilder()
      ..addString(jsonEncode(payload));
    client.publishMessage(topic, MqttQos.atMostOnce, builder.payload!);
    return true;
  }

  bool commandBusy = false;

  /// Kontrol kipas. MQTT dulu; kalau gagal, pakai REST.
  Future<String> setFan(bool on) async {
    if (!isAdmin) return 'Akses ditolak: butuh role admin.';
    commandBusy = true;
    notifyListeners();
    try {
      final sent = publishCommand(kTopicControlFan, {
        'target': 'exhaust_fan',
        'action': on ? 'ON' : 'OFF',
        'source': 'web_dashboard',
      });
      if (sent) return 'Perintah kipas ${on ? 'ON' : 'OFF'} terkirim via MQTT.';
      return await _restCommand('/api/v1/devices/fan', {'action': on ? 'ON' : 'OFF'});
    } finally {
      commandBusy = false;
      notifyListeners();
    }
  }

  /// Uji sirine selama [seconds] detik.
  Future<String> testSiren({int seconds = 3}) async {
    if (!isAdmin) return 'Akses ditolak: butuh role admin.';
    commandBusy = true;
    notifyListeners();
    try {
      final sent = publishCommand(kTopicControlSiren, {
        'action': 'TEST',
        'duration_sec': seconds,
      });
      if (sent) return 'Sirine berbunyi $seconds detik (via MQTT).';
      return await _restCommand(
        '/api/v1/devices/siren',
        {'action': 'TEST', 'duration_sec': seconds},
      );
    } finally {
      commandBusy = false;
      notifyListeners();
    }
  }

  Future<String> _restCommand(String path, Map<String, dynamic> body) async {
    try {
      final res = await http
          .post(
            Uri.parse('$kBackendUrl$path'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) return 'Perintah terkirim via REST API.';
      return '${j['message'] ?? 'HTTP ${res.statusCode}'}';
    } catch (_) {
      return 'Gagal mengirim perintah.';
    }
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

/// Lebar maksimum kanvas: di monitor ultrawide konten tetap rapi di tengah.
const double kMaxContent = 1560;

class AeroGuardWebApp extends StatefulWidget {
  const AeroGuardWebApp({super.key});

  @override
  State<AeroGuardWebApp> createState() => _AeroGuardWebAppState();
}

class _AeroGuardWebAppState extends State<AeroGuardWebApp> {
  final source = DashboardSource();
  ThemeMode _mode = ThemeMode.light;

  @override
  void initState() {
    super.initState();
    // Pilihan tema diingat per browser; default terang agar seragam dengan
    // aplikasi mobile (AeroGuardTheme.light).
    final saved = web.window.localStorage.getItem('aeroguard_theme');
    _mode = saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
    source.start();
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  void _toggleTheme() {
    setState(() {
      _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
      web.window.localStorage
          .setItem('aeroguard_theme', _mode == ThemeMode.dark ? 'dark' : 'light');
    });
  }

  /// Cermin dari `AeroGuardTheme.light` (mobile): seed `#1B6EF3`,
  /// kartu radius 28, tombol stadium, input radius 14, teks rapat.
  ThemeData _theme(Palette p, Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: kSeed, brightness: b)
        .copyWith(surface: p.surface, onSurface: p.ink, outlineVariant: p.line);
    final base = ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.surface,
    );
    final typography = base.textTheme.copyWith(
      headlineMedium:
          base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6),
      titleLarge:
          base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
      labelLarge: base.textTheme.labelLarge?.copyWith(letterSpacing: 0.1),
    );
    return base.copyWith(
      textTheme: typography,
      extensions: [p],
      dividerColor: p.line,
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.panel,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          textStyle: typography.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: typography.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AeroGuard · Monitoring',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: _theme(Palette.light, Brightness.light),
      darkTheme: _theme(Palette.dark, Brightness.dark),
      home: ListenableBuilder(
        listenable: source,
        builder: (context, _) => DashboardPage(
          source: source,
          dark: _mode == ThemeMode.dark,
          onToggleTheme: _toggleTheme,
        ),
      ),
    );
  }
}

/// Membungkus konten agar melebar sampai [kMaxContent] lalu di tengah.
class _Shell extends StatelessWidget {
  const _Shell({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kMaxContent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.source,
    required this.dark,
    required this.onToggleTheme,
  });

  final DashboardSource source;
  final bool dark;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final w = MediaQuery.sizeOf(context).width;
    final threeCol = w >= 1180;

    return Scaffold(
      backgroundColor: p.surface,
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(
              source: source,
              dark: dark,
              onToggleTheme: onToggleTheme,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
                child: _Shell(
                  children: [
                    _AlertBanner(source: source),
                    const SizedBox(height: 20),
                    _SensorRow(source: source),
                    const SizedBox(height: 20),
                    if (threeCol && !source.isChartExpanded)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: _ChartCard(source: source)),
                          const SizedBox(width: 20),
                          Expanded(flex: 3, child: _SummaryCard(source: source)),
                        ],
                      )
                    else ...[
                      _ChartCard(source: source),
                      const SizedBox(height: 20),
                      _SummaryCard(source: source),
                    ],
                    const SizedBox(height: 20),
                    _ControlCard(source: source),
                    const SizedBox(height: 20),
                    _HistoryTable(source: source),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.source,
    required this.dark,
    required this.onToggleTheme,
  });

  final DashboardSource source;
  final bool dark;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: _Shell(
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: kSeed,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.shield_outlined,
                      color: Colors.white, size: 19),
                ),
                const SizedBox(width: 12),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AeroGuard',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                            letterSpacing: -0.2)),
                    Text('Monitoring ruang utama · lantai 1',
                        style: TextStyle(fontSize: 11, color: p.muted)),
                  ],
                ),
                const SizedBox(width: 28),
                _StatusDot(
                    label: 'MQTT',
                    ok: source.mqttState == 'terhubung',
                    text: source.mqttState),
                const SizedBox(width: 18),
                _StatusDot(
                    label: 'API',
                    ok: source.restState == 'terhubung',
                    text: source.restState),
                const Spacer(),
                Text('Data live ${source.lastLiveAt}',
                    style: TextStyle(fontSize: 11, color: p.muted)),
                const SizedBox(width: 16),
                _BarButton(
                  icon: source.hasToken
                      ? Icons.account_circle_outlined
                      : Icons.login_rounded,
                  label: source.hasToken
                      ? (source.userRole == 'admin'
                          ? '${source.userEmail ?? 'Masuk'} · admin'
                          : '${source.userEmail ?? 'Masuk'} · viewer')
                      : 'Masuk',
                  onTap: () => source.hasToken
                      ? _showAccountMenu(context, source)
                      : _promptLogin(context, source),
                ),
                if (source.isAdmin) ...[
                  const SizedBox(width: 8),
                  _BarButton(
                    icon: Icons.manage_accounts_outlined,
                    label: 'Kelola user',
                    onTap: () => _showUserManager(context, source),
                  ),
                ],
                const SizedBox(width: 8),
                _IconBarButton(
                  icon: Icons.refresh,
                  tooltip: 'Segarkan',
                  onTap: source.refresh,
                ),
                const SizedBox(width: 8),
                _IconBarButton(
                  icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  tooltip: dark ? 'Mode terang' : 'Mode gelap',
                  onTap: onToggleTheme,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border.all(color: p.line),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(icon, size: 15, color: p.muted),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
        ]),
      ),
    );
  }
}

class _IconBarButton extends StatelessWidget {
  const _IconBarButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            border: Border.all(color: p.line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: p.muted),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({
    required this.label,
    required this.ok,
    required this.text,
  });

  final String label;
  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = ok ? p.safe : p.danger;
    return Tooltip(
      message: '$label: $text',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 11.5, color: p.muted, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// Pita status besar di atas: satu baris penuh, warna status.
class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final h = source.live.hazard;
    final color = h.color(p);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      decoration: BoxDecoration(
        color: h.bg(p),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(h.icon, color: color, size: 30),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                h == Hazard.safe
                    ? 'Kondisi ruangan aman'
                    : h == Hazard.warn
                        ? 'Perlu perhatian'
                        : 'Bahaya — tindakan diperlukan',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: color),
              ),
              const SizedBox(height: 2),
              Text(
                'Status perangkat: ${source.live.status ?? '-'}'
                '  ·  Asap ${source.live.smoke ?? '-'} ADC'
                '  ·  Suhu ${source.live.temperature?.toStringAsFixed(1) ?? '-'} °C',
                style: TextStyle(fontSize: 12, color: color.withValues(alpha: 0.85)),
              ),
            ],
          ),
          const Spacer(),
          Text(h.label,
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: 1.2)),
        ],
      ),
    );
  }
}

/// Empat kartu sensor dalam satu baris penuh.
class _SensorRow extends StatelessWidget {
  const _SensorRow({required this.source});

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

    final cards = <Widget>[
      _MetricCard(
        label: 'Asap · MQ-2',
        value: l.smoke?.toString() ?? '—',
        unit: 'ADC',
        icon: Icons.smoke_free_outlined,
        accent: smokeH.color(context.pal),
      ),
      _MetricCard(
        label: 'Gas CO · MQ-135',
        value: l.co?.toString() ?? '—',
        unit: 'ADC',
        icon: Icons.air,
        accent: context.pal.ink,
      ),
      _MetricCard(
        label: 'Suhu · DHT22',
        value: l.temperature?.toStringAsFixed(1) ?? '—',
        unit: '°C',
        icon: Icons.thermostat_outlined,
        accent: tempH.color(context.pal),
      ),
      _MetricCard(
        label: 'Kelembapan',
        value: l.humidity?.toStringAsFixed(0) ?? '—',
        unit: '%',
        icon: Icons.water_drop_outlined,
        accent: context.pal.ink,
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 760) {
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final card in cards)
              SizedBox(width: (c.maxWidth - 16) / 2, child: card),
          ],
        );
      }
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            Expanded(child: cards[i]),
          ],
        ],
      );
    });
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 15, color: p.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.muted)),
            ),
          ]),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value,
                  style: TextStyle(
                      fontSize: 30,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      letterSpacing: -0.8)),
              const SizedBox(width: 5),
              Text(unit, style: TextStyle(fontSize: 12, color: p.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.child,
    this.trailing,
    this.subtitle,
    this.fixedHeight,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final double? fixedHeight;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;

    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: p.ink)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: TextStyle(fontSize: 11, color: p.muted)),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );

    // fixedHeight = tinggi total kartu. Isi memakai sisa ruang (Expanded),
    // sehingga daftar panjang memotong rapi alih-alih menembus batas kartu.
    return Container(
      height: fixedHeight,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: fixedHeight == null ? MainAxisSize.min : MainAxisSize.max,
        children: [
          header,
          const SizedBox(height: 16),
          child,
        ],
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

class _RangeTabs extends StatelessWidget {
  const _RangeTabs({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.panelAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in _Ranges.options.entries)
            InkWell(
              onTap: () => source.setRange(e.key),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: source.range == e.key ? p.panel : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: source.range == e.key ? p.line : Colors.transparent),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: source.range == e.key
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: source.range == e.key ? p.ink : p.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.source});

  final DashboardSource source;

  /// Batas atas sumbu kiri (ADC). Dipilih dari "angka bulat" agar jarak antar
  /// label selalu rapi dan tidak ada label bertumpuk.
  static double _niceMax(double raw) {
    if (raw <= 0) return 400;
    final magnitude = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    for (final step in [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0]) {
      final candidate = step * magnitude;
      if (candidate >= raw * 1.08) return candidate;
    }
    return raw * 1.25;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rows = source.history;

    var smokePeak = 0.0;
    var tempPeak = 0.0;
    for (final r in rows) {
      if (r.smoke > smokePeak) smokePeak = r.smoke;
      if (r.temperature > tempPeak) tempPeak = r.temperature;
    }
    final smokeMax = _niceMax([smokePeak, 300.0].reduce((a, b) => a > b ? a : b));
    final tempMax = _niceMax([tempPeak, 40.0].reduce((a, b) => a > b ? a : b));
    final smokeInterval = smokeMax / 5;
    final xInterval = rows.length <= 1
        ? 1.0
        : math.max(1.0, (rows.length - 1) / 5);

    final cardHeight = source.isChartExpanded ? 520.0 : 386.0;
    final chartHeight = source.isChartExpanded ? 415.0 : 275.0;

    return _Panel(
      fixedHeight: cardHeight,
      title: 'Tren asap & suhu',
      subtitle: rows.isEmpty
          ? 'Rata-rata per menit dari server'
          : '${rows.length} titik · '
              '${_hhmm(rows.first.time)} – ${_hhmm(rows.last.time)}',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (source.loadingHistory) ...[
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 1.8, color: p.muted),
          ),
          const SizedBox(width: 10),
        ],
        _RangeTabs(source: source),
        const SizedBox(width: 8),
        Tooltip(
          message: source.isChartExpanded ? 'Perkecil Grafik' : 'Perluas Grafik (Layar Penuh)',
          child: InkWell(
            onTap: source.toggleChartExpand,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: p.panelAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.line),
              ),
              child: Icon(
                source.isChartExpanded ? Icons.fullscreen_exit : Icons.fullscreen,
                size: 16,
                color: p.muted,
              ),
            ),
          ),
        ),
      ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            _Legend(color: p.chartSmoke, text: 'Asap (ADC)'),
            const SizedBox(width: 18),
            _Legend(color: p.chartTemp, text: 'Suhu (°C)'),
            const SizedBox(width: 18),
            _Legend(color: p.danger, text: 'Ambang Bahaya 300 ADC', dashed: true),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: chartHeight,
            child: rows.isEmpty
                ? _EmptyChart(message: _emptyMessage(source))
                : LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: math.max(1, rows.length - 1).toDouble(),
                      minY: 0,
                      maxY: smokeMax,
                      clipData: const FlClipData.none(),
                      gridData: FlGridData(
                        show: true,
                        horizontalInterval: smokeInterval,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) =>
                            FlLine(color: p.line, strokeWidth: 1),
                      ),
                      borderData: FlBorderData(
                        show: true,
                        border: Border(
                          left: BorderSide(color: p.line),
                          bottom: BorderSide(color: p.line),
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 42,
                            interval: smokeInterval,
                            getTitlesWidget: (v, meta) => SideTitleWidget(
                              meta: meta,
                              space: 8,
                              child: Text(
                                v.toStringAsFixed(0),
                                style: TextStyle(fontSize: 10, color: p.chartSmoke),
                              ),
                            ),
                          ),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 30,
                            interval: xInterval,
                            getTitlesWidget: (v, meta) {
                              final i = v.round();
                              if (i < 0 || i >= rows.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                space: 8,
                                child: Text(
                                  _hhmm(rows[i].time),
                                  style:
                                      TextStyle(fontSize: 10, color: p.muted),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      extraLinesData: ExtraLinesData(horizontalLines: [
                        HorizontalLine(
                          y: 300,
                          color: p.danger.withValues(alpha: 0.85),
                          strokeWidth: 1.4,
                          dashArray: [6, 4],
                          label: HorizontalLineLabel(
                            show: true,
                            alignment: Alignment.bottomRight,
                            padding: const EdgeInsets.only(right: 8, top: 4),
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: p.danger),
                            labelResolver: (_) => 'Ambang Bahaya Asap (300 ADC)',
                          ),
                        ),
                      ]),
                      lineTouchData: LineTouchData(
                        enabled: true,
                        handleBuiltInTouches: true,
                        touchTooltipData: LineTouchTooltipData(
                                                    tooltipBorder: BorderSide(color: p.line, width: 1),
                          tooltipPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          getTooltipColor: (_) => p.panel,
                          getTooltipItems: (touchedSpots) {
                            return touchedSpots.map((barSpot) {
                              final i = barSpot.x.round();
                              if (i < 0 || i >= rows.length) return null;
                              final r = rows[i];
                              // Tampilkan 1 kotak ringkas lengkap pada spot pertama
                              if (barSpot.barIndex == 0) {
                                return LineTooltipItem(
                                  'Waktu: ${_hhmm(r.time)}\n'
                                  'Asap: ${r.smoke.toStringAsFixed(0)} ADC\n'
                                  'Suhu: ${r.temperature.toStringAsFixed(1)} °C',
                                  TextStyle(
                                    fontSize: 11.5,
                                    height: 1.4,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink,
                                  ),
                                );
                              }
                              // Spot kedua dikosongkan agar tidak dobel
                              return null;
                            }).toList();
                          },
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < rows.length; i++)
                              FlSpot(i.toDouble(), rows[i].smoke),
                          ],
                          isCurved: rows.length > 2,
                          curveSmoothness: 0.15,
                          preventCurveOverShooting: true,
                          barWidth: 2,
                          color: p.chartSmoke,
                          isStrokeCapRound: true,
                          dotData: FlDotData(show: rows.length <= 12),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                p.chartSmoke.withValues(alpha: 0.22),
                                p.chartSmoke.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                        LineChartBarData(
                          // Suhu dipetakan ke skala sumbu kiri; label sumbu kanan
                          // membalikkannya lagi sehingga angkanya tetap °C.
                          spots: [
                            for (var i = 0; i < rows.length; i++)
                              FlSpot(i.toDouble(),
                                  rows[i].temperature / tempMax * smokeMax),
                          ],
                          isCurved: rows.length > 2,
                          curveSmoothness: 0.15,
                          preventCurveOverShooting: true,
                          barWidth: 2,
                          color: p.chartTemp,
                          isStrokeCapRound: true,
                          dotData: FlDotData(show: rows.length <= 12),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String _emptyMessage(DashboardSource source) {
    if (source.restState == 'perlu token') {
      return 'Grafik butuh token akses. Tekan "Masukkan token" di kanan atas.';
    }
    return 'Belum ada data pada rentang ini.';
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.text,
    this.dashed = false,
  });

  final Color color;
  final String text;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 14,
        height: dashed ? 0 : 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
          border: dashed ? Border(top: BorderSide(color: color, width: 1.4)) : null,
        ),
      ),
      const SizedBox(width: 6),
      Text(text, style: TextStyle(fontSize: 10.5, color: p.muted)),
    ]);
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.show_chart, size: 30, color: p.line),
          const SizedBox(height: 10),
          Text(message, style: TextStyle(fontSize: 12, color: p.muted)),
        ],
      ),
    );
  }
}


/// Panel kontrol aktuator — padanan `_FanCard` + `_SirenCard` di aplikasi mobile.
/// Hanya tampil untuk akun admin; viewer melihat status saja tanpa tombol.
class _ControlCard extends StatelessWidget {
  const _ControlCard({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final admin = source.isAdmin;
    final fanOn = source.live.fanOn;

    return _Panel(
      title: 'Kontrol aktuator',
      subtitle: admin
          ? 'Perintah dikirim lewat MQTT, cadangan REST API'
          : 'Masuk sebagai admin untuk mengendalikan perangkat',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ControlRow(
            icon: Icons.mode_fan_off_outlined,
            title: 'Exhaust Fan (Relay)',
            note: fanOn ? 'Aktif — manual override' : 'Otomatis aktif saat Bahaya',
            active: fanOn,
            onToggle: admin && !source.commandBusy
                ? (v) async {
                    final msg = await source.setFan(v);
                    if (context.mounted) _toast(context, msg);
                  }
                : null,
          ),
          const SizedBox(height: 12),
          _ControlRow(
            icon: Icons.volume_up_outlined,
            title: 'Sirine (Buzzer)',
            note: 'Uji selama 3 detik',
            active: source.live.sirenOn,
            action: admin && !source.commandBusy
                ? () async {
                    final msg = await source.testSiren();
                    if (context.mounted) _toast(context, msg);
                  }
                : null,
          ),
          if (!admin) ...[
            const SizedBox(height: 12),
            Text(
              'Akun viewer hanya dapat memantau. Role diatur oleh admin.',
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
          ],
        ],
      ),
    );
  }

  static void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.icon,
    required this.title,
    required this.note,
    required this.active,
    this.onToggle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String note;
  final bool active;
  final ValueChanged<bool>? onToggle;
  final Future<void> Function()? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.panelAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Row(children: [
        Icon(icon, size: 22, color: p.muted),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600, color: p.ink)),
              const SizedBox(height: 2),
              Text(note, style: TextStyle(fontSize: 10.5, color: p.muted)),
            ],
          ),
        ),
        if (onToggle != null)
          Switch(value: active, onChanged: onToggle)
        else if (action != null)
          OutlinedButton.icon(
            onPressed: action,
            icon: const Icon(Icons.play_arrow_rounded, size: 16),
            label: const Text('Uji'),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: active ? p.safeBg : p.panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: active ? p.safe : p.line),
            ),
            child: Text(
              active ? 'ON' : 'OFF',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: active ? p.safe : p.muted),
            ),
          ),
      ]),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = source.summary;
    return _Panel(
      title: 'Ringkasan',
      subtitle: _Ranges.options[source.range],
      fixedHeight: 386,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatRow(
              label: 'Puncak asap',
              value: s == null ? '—' : s.peakSmoke.toStringAsFixed(0),
              unit: 'ADC'),
          _StatRow(
              label: 'Rata-rata asap',
              value: s == null ? '—' : s.avgSmoke.toStringAsFixed(0),
              unit: 'ADC'),
          _StatRow(
              label: 'Rata-rata suhu',
              value: s == null ? '—' : s.avgTemperature.toStringAsFixed(1),
              unit: '°C'),
          _StatRow(
              label: 'Jumlah sampel',
              value: s == null ? '—' : '${s.samples}',
              unit: ''),
          const SizedBox(height: 12),
          Divider(height: 1, color: p.line),
          const SizedBox(height: 12),
          Text('Kejadian terakhir',
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w700, color: p.muted)),
          const SizedBox(height: 8),
          SizedBox(
            height: 95,
            child: s == null || s.incidents.isEmpty
                ? Text(
                    source.restState == 'perlu token'
                        ? 'Butuh token akses.'
                        : 'Belum ada kejadian.',
                    style: TextStyle(fontSize: 11.5, color: p.muted),
                  )
                : ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: s.incidents.length,
                    itemBuilder: (context, i) {
                      final inc = s.incidents[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.only(top: 5),
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                  color: inc.severity.color(p),
                                  shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(inc.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.ink)),
                                  Text(
                                    '${_hhmm(inc.time)} · ${inc.detail}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.muted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            _ActuatorDot(label: 'Kipas', on: source.live.fanOn),
            const SizedBox(width: 18),
            _ActuatorDot(label: 'Pompa', on: source.live.pumpOn),
            const SizedBox(width: 18),
            _ActuatorDot(label: 'Sirine', on: source.live.sirenOn),
          ]),
        ],
      ),
    );
  }

}

class _ActuatorDot extends StatelessWidget {
  const _ActuatorDot({required this.label, required this.on});

  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
            color: on ? p.safe : p.muted.withValues(alpha: 0.4),
            shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text('$label ${on ? 'ON' : 'OFF'}',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: on ? p.safe : p.muted)),
    ]);
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(fontSize: 12, color: p.muted)),
          ),
          Text(value,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: p.ink)),
          if (unit.isNotEmpty) ...[
            const SizedBox(width: 4),
            Text(unit, style: TextStyle(fontSize: 10.5, color: p.muted)),
          ],
        ],
      ),
    );
  }
}

class _HistoryTable extends StatelessWidget {
  const _HistoryTable({required this.source});

  final DashboardSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rows = source.history.reversed.take(12).toList();

    Widget cell(String text, {double w = 110, Color? color, bool bold = false}) =>
        SizedBox(
          width: w,
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: color ?? p.ink,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );

    return _Panel(
      title: 'Telemetri terbaru',
      subtitle: '12 baris terakhir · ${_Ranges.options[source.range]}',
      trailing: ElevatedButton.icon(
        onPressed: source.isExportingCsv ? null : source.exportCsv,
        style: ElevatedButton.styleFrom(
          backgroundColor: p.panelAlt,
          foregroundColor: p.ink,
          elevation: 0,
          side: BorderSide(color: p.line),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: source.isExportingCsv
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.8, color: p.muted),
              )
            : const Icon(Icons.download_rounded, size: 16),
        label: Text(
          source.isExportingCsv ? 'Mengekspor...' : 'Ekspor CSV',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      child: rows.isEmpty
          ? Text('Tidak ada data.',
              style: TextStyle(fontSize: 12, color: p.muted))
          : Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.panelAlt,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    cell('Waktu', w: 130, color: p.muted, bold: true),
                    cell('Asap', w: 90, color: p.muted, bold: true),
                    cell('CO', w: 90, color: p.muted, bold: true),
                    cell('Suhu', w: 110, color: p.muted, bold: true),
                    cell('Kelembapan', w: 120, color: p.muted, bold: true),
                    Expanded(
                      child: Text('Status',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.muted)),
                    ),
                  ]),
                ),
                for (final r in rows)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    child: Row(
                      children: [
                        cell(_hhmmss(r.time), w: 130, color: p.muted),
                        cell(r.smoke.toStringAsFixed(0), w: 90),
                        cell(r.co.toStringAsFixed(0), w: 90),
                        cell('${r.temperature.toStringAsFixed(1)} °C', w: 110),
                        cell('${r.humidity.toStringAsFixed(0)} %', w: 120),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _Pill(hazard: hazardFromStatus(r.status)),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.hazard});

  final Hazard hazard;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: hazard.bg(p), borderRadius: BorderRadius.circular(20)),
      child: Text(
        hazard.label,
        style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: hazard.color(p)),
      ),
    );
  }
}


Future<void> _showUserManager(BuildContext context, DashboardSource source) async {
  await source.loadUsers();
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final p = ctx.pal;

        Widget body;
        if (source.loadingUsers) {
          body = const Center(child: CircularProgressIndicator());
        } else if (source.adminError != null) {
          body = Center(
            child: Text(source.adminError!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.danger)),
          );
        } else if (source.adminUsers.isEmpty) {
          body = Center(
            child: Text('Tidak ada akun Firebase yang terbaca.',
                style: TextStyle(fontSize: 12, color: p.muted)),
          );
        } else {
          body = ListView.separated(
            itemCount: source.adminUsers.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
            itemBuilder: (ctx, i) {
              final u = source.adminUsers[i];
              final email = '${u['email'] ?? '-'}';
              final role = '${u['role'] ?? 'viewer'}';
              final uid = '${u['uid'] ?? ''}';
              final allow = u['fromAllowlist'] == true;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: p.ink),
                        ),
                        if (allow)
                          Text('admin via ADMIN_EMAILS',
                              style: TextStyle(fontSize: 10.5, color: p.muted)),
                      ],
                    ),
                  ),
                  _Pill(
                      hazard: role == 'admin' ? Hazard.safe : Hazard.warn),
                  const SizedBox(width: 10),
                  SegmentedButton<String>(
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStatePropertyAll(
                          TextStyle(fontSize: 11, color: p.ink)),
                    ),
                    segments: const [
                      ButtonSegment(value: 'viewer', label: Text('viewer')),
                      ButtonSegment(value: 'admin', label: Text('admin')),
                    ],
                    selected: {role},
                    onSelectionChanged: (sel) async {
                      final err = await source.setRole(
                        uid: uid,
                        email: email,
                        role: sel.first,
                      );
                      setLocal(() {});
                      if (err != null && ctx.mounted) {
                        await showDialog<void>(
                          context: ctx,
                          builder: (c) => AlertDialog(
                            content: Text(err,
                                style: const TextStyle(fontSize: 13)),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Tutup'),
                              ),
                            ],
                          ),
                        );
                      }
                    },
                  ),
                ]),
              );
            },
          );
        }

        return AlertDialog(
          title: Row(children: [
            const Icon(Icons.manage_accounts_outlined, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('Kelola role pengguna',
                  style: TextStyle(fontSize: 16)),
            ),
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: () async {
                await source.loadUsers();
                setLocal(() {});
              },
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ]),
          content: SizedBox(
            width: 760,
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (source.adminAllowlist.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'ADMIN_EMAILS: ${source.adminAllowlist.join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: p.muted),
                    ),
                  ),
                Expanded(child: body),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    ),
  );
}



Future<void> _promptLogin(BuildContext context, DashboardSource source) async {
  final result = await showLoginDialog(context);
  if (result == null) return;
  source.setToken(result.token);
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Masuk sebagai ${result.email} (${result.role}).'),
      ));
  }
}

Future<void> _showAccountMenu(
  BuildContext context,
  DashboardSource source,
) async {
  final p = context.pal;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Akun', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(source.userEmail ?? '-',
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: p.ink)),
            const SizedBox(height: 4),
            Row(children: [
              _Pill(hazard: source.isAdmin ? Hazard.safe : Hazard.warn),
              const SizedBox(width: 8),
              Text(source.isAdmin ? 'admin' : 'viewer',
                  style: TextStyle(fontSize: 12, color: p.muted)),
            ]),
            const SizedBox(height: 16),
            Text(
              'Token berlaku sekitar 1 jam. Keluar lalu masuk lagi bila role '
              'diubah oleh admin lain.',
              style: TextStyle(fontSize: 11.5, color: p.muted, height: 1.45),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            source.setToken('');
            Navigator.pop(ctx);
          },
          child: const Text('Keluar'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            _promptLogin(context, source);
          },
          child: const Text('Ganti akun'),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
      ],
    ),
  );
}

String _two(int v) => v.toString().padLeft(2, '0');
String _hhmm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
String _hhmmss(DateTime t) => '${_hhmm(t)}:${_two(t.second)}';
