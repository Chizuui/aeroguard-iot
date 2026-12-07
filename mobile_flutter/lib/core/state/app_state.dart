import 'package:flutter/material.dart' show ThemeMode;
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../auth/auth_service.dart';
import '../config/app_config.dart';
import '../models/telemetry.dart';
import '../network/api_client.dart';
import '../network/mqtt_service.dart';
import '../services/alert_notifier.dart';
import '../services/local_storage.dart';
import '../services/push_service.dart';

/// Single source of truth for the whole app.
///
/// Plain [ChangeNotifier] + [InheritedNotifier] instead of a state-management
/// package: the app has one shared store, and this keeps the dependency list
/// short. Swap for Riverpod/Bloc later if the feature count grows.
class AppState extends ChangeNotifier {
  AppState({
    ApiClient? api,
    MqttService? mqtt,
    LocalStorage? storage,
    AuthService? auth,
    AlertNotifier? notifier,
  })  : api = api ?? ApiClient(),
        mqtt = mqtt ?? MqttService(),
        storage = storage ?? LocalStorage(),
        auth = auth ?? AuthService(),
        notifier = notifier ?? AlertNotifier() {
    this.api.onUnauthorized = _expireSession;
  }


  final ApiClient api;
  final MqttService mqtt;
  final LocalStorage storage;
  final AuthService auth;
  final AlertNotifier notifier;
  LocalStorage get _storage => storage;

  // ---- Session -------------------------------------------------------------
  bool _authenticated = false;
  String _userName = '';
  String _userEmail = '';
  String _userRole = 'viewer';
  String _userProvider = '';
  String? _storedToken;
  String? _storedEmail;
  String? _storedName;
  String? _storedRole;
  String? _userPhotoUrl;
  bool _darkMode = false;
  bool get darkMode => _darkMode;
  ThemeMode get themeMode => _darkMode ? ThemeMode.dark : ThemeMode.light;

  Future<void> setDarkMode(bool enabled) async {
    _darkMode = enabled;
    await _storage.setDarkMode(enabled);
    notifyListeners();
  }

  String get userName => _userName;
  String get userEmail => _userEmail;

  /// `admin` (boleh kendali perangkat) atau `viewer` (hanya baca).
  String get userRole => _userRole;

  /// Di Mode Demo tidak ada perangkat nyata, jadi batasan role tidak berlaku.
  // Peran dari server saja: mode demo tidak boleh membuka kendali untuk viewer.
  bool get isAdmin => _userRole == 'admin';
  String get userProvider => _userProvider;
  String? get userPhotoUrl => _userPhotoUrl;
  bool get isAuthenticated => _authenticated;

  // ---- Settings ------------------------------------------------------------
  ConnectionSettings _settings = const ConnectionSettings(
    mqttHost: AppConfig.defaultMqttHost,
    mqttPort: AppConfig.defaultMqttPort,
    clientId: '',
    restUrl: AppConfig.defaultRestUrl,
    demoMode: true,
  );
  ConnectionSettings get settings => _settings;

  // ---- Live data -----------------------------------------------------------
  TelemetrySnapshot _live = TelemetrySnapshot.empty;
  TelemetrySnapshot get live => _live;

  final List<TelemetryPoint> _sessionHistory = [];
  List<TelemetryPoint> get sessionHistory => List.unmodifiable(_sessionHistory);

  StreamSubscription<TelemetrySnapshot>? _snapshotSub;
  StreamSubscription<BrokerState>? _stateSub;
  Timer? _demoTimer;
  Timer? _staleTimer;

  BrokerState _mqttState = BrokerState.disabled;
  BrokerState get mqttState => _mqttState;

  bool get _demoMode => _settings.demoMode;

  /// True only when the data on screen comes from a real broker connection.
  bool get isLive => _mqttState == BrokerState.connected && !_demoMode;

  String get connectionLabel {
    if (_demoMode) return 'Mode Demo';
    if (_mqttState == BrokerState.connected) return 'MQTT Live';
    if (_mqttState == BrokerState.connecting) return 'Menghubungkan…';
    if (_mqttState == BrokerState.failed) return 'Gagal Terhubung';
    return 'Terputus';
  }

  HazardLevel _level = HazardLevel.safe;
  HazardLevel get level => _level;

  /// Snooze silences the *presentation* only; the hazard level stays truthful.
  DateTime? _snoozeUntil;
  bool get isSnoozed => _snoozeUntil != null && DateTime.now().isBefore(_snoozeUntil!);

  Future<void> snooze({Duration duration = const Duration(minutes: 5)}) async {
    _snoozeUntil = DateTime.now().add(duration);
    notifyListeners();
  }

  bool get fanOn => _live.fanOn;
  bool get pumpOn => _live.pumpOn;
  bool get sirenOn => _live.sirenOn;
  bool _sirenTesting = false;
  bool get sirenTesting => _sirenTesting;

  // ---- Device props --------------------------------------------------------
  List<DeviceNode> get nodes => [
        DeviceNode(
          id: 'node-1',
          name: 'Node 1 — ESP32-SENS-01',
          role: 'Sensor Gas, Asap & Suhu',
          pins: 'MQ-2 (GPIO 34), Flame Sensor (GPIO 35), DHT22 (GPIO 4), LED RGB',
          online: _demoMode ? true : mqtt.node1Online,
          rssi: 0,
        ),
        DeviceNode(
          id: 'node-2',
          name: 'Node 2 — ESP32-ACT-01',
          role: 'Aktuator Kipas & Sirine',
          pins: 'Relay Kipas (GPIO 14), Buzzer Sirine (GPIO 27)',
          online: _demoMode ? true : mqtt.node2Online,
          rssi: 0,
        ),
      ];

  // ---- Boot ----------------------------------------------------------------
  Future<void> boot() async {
    _settings = await _storage.load();
    _darkMode = await _storage.isDarkMode();
    api.configure(baseUrl: _settings.restUrl);
    auth.configure(baseUrl: _settings.restUrl);
    await notifier.init();

    // Pulihkan sesi JWT yang tersimpan (bila ada).
    try {
      final saved = await storage.loadSession();
      if (saved != null) {
        _storedToken = saved.token;
        _storedEmail = saved.email;
        _storedName = saved.name;
        _storedRole = saved.role;
        await restoreSession();
      }
    } catch (e) {
      debugPrint('Sesi tersimpan tidak dapat dipulihkan: $e');
    }

    _stateSub = mqtt.states.listen((state) {
      _mqttState = state;
      notifyListeners();
    });

    _snapshotSub = mqtt.snapshots.listen((snapshot) {
      _applySnapshot(snapshot);
    });

    _staleTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      // Re-evaluate staleness so the banner can flip without new packets.
      if (_live.receivedAt != null) notifyListeners();
    });

    if (_demoMode) {
      _startDemo();
    } else {
      // Connect MQTT di background agar UI tidak freeze / ANR
      unawaited(connectMqtt());
    }
    notifyListeners();
  }

  void _applySnapshot(TelemetrySnapshot snapshot) {
    _live = snapshot;
    _updateLevel(snapshot.level, snapshot);

    _sessionHistory.add(
      TelemetryPoint(
        time: snapshot.receivedAt ?? DateTime.now(),
        smoke: snapshot.smokePpm.toDouble(),
        temperature: snapshot.temperature,
      ),
    );
    if (_sessionHistory.length > 240) _sessionHistory.removeAt(0);

    notifyListeners();
  }

  void _updateLevel(HazardLevel next, TelemetrySnapshot snapshot) {
    final previous = _level;
    _level = next;

    if (next == HazardLevel.danger) {
      if (previous != HazardLevel.danger) {
        debugPrint('[alert] BAHAYA: asap ${snapshot.smokePpm} PPM, '
            'suhu ${snapshot.temperature.toStringAsFixed(1)} C');
        // Demo berganti level terus-menerus; jangan membunyikan alarm sungguhan.
        if (!_demoMode) {
          unawaited(notifier.showDanger(
            '${snapshot.dangerCause}. ${snapshot.readingsText}. '
            'Buka aplikasi dan hubungi damkar (113).',
          ));
        }
      }
      _snoozeUntil = null;
    } else {
      _snoozeUntil = null;
      // Demo berganti level terus-menerus; jangan menampilkan notifikasi sungguhan.
      if (next == HazardLevel.warning && previous != HazardLevel.warning && !_demoMode) {
        unawaited(notifier.showWarning('${snapshot.readingsText}. Pantau kondisi ruangan.'));
      } else if (next == HazardLevel.safe && previous != HazardLevel.safe) {
        unawaited(notifier.clear());
      }
    }
  }

  // ---- Demo generator ------------------------------------------------------
  // Marked clearly in the UI. Produces a realistic rise-and-fall curve so the
  // gauge, chart and alert screens have coherent values to show.
  void _startDemo() {
    _demoTimer?.cancel();
    final rng = Random(7);
    var tick = 0;
    _demoTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      tick++;
      final wave = sin(tick / 9) * 0.5 + 0.5; // 0..1
      final smoke = (6 + wave * 48 + rng.nextDouble() * 3).round(); // ppm, puncak > ambang bahaya 50
      final air = wave > 0.85 ? (65 + rng.nextInt(25)) : rng.nextInt(12);
      final temp = 27.5 + wave * 6 + rng.nextDouble();
      final humidity = 60 - wave * 8 + rng.nextDouble();

      final level = TelemetrySnapshot.classify(
        smoke: smoke.toDouble(),
        air: air.toDouble(),
        temp: temp,
      );
      final snapshot = TelemetrySnapshot(
        smokePpm: smoke,
        airAqi: air,
        temperature: double.parse(temp.toStringAsFixed(1)),
        humidity: double.parse(humidity.toStringAsFixed(1)),
        level: level,
        fanOn: level == HazardLevel.danger ? true : _live.fanOn,
        sirenOn: level == HazardLevel.danger,
        receivedAt: DateTime.now(),
      );
      _applySnapshot(snapshot);
      if (_demoHistory.length < 96) {
        _demoHistory.add(TelemetryPoint(time: DateTime.now(), smoke: smoke.toDouble(), temperature: temp));
      }
    });
  }

  final List<TelemetryPoint> _demoHistory = [];
  List<TelemetryPoint> get demoHistory => List.unmodifiable(_demoHistory);

  // ---- Connection control --------------------------------------------------
  Future<bool> connectMqtt() async {
    if (!_settings.hasBroker) {
      _mqttState = BrokerState.disabled;
      notifyListeners();
      return false;
    }
    _demoTimer?.cancel();
    await mqtt.disconnect();
    final ok = await mqtt.connect(
      host: _settings.mqttHost,
      port: _settings.mqttPort,
      clientId: _settings.clientId,
      username: _userEmail,
      password: api.token,
    );
    _mqttState = ok ? BrokerState.connected : BrokerState.failed;
    notifyListeners();
    return ok;
  }

  Future<void> testConnection({
    required String host,
    required int port,
    required String clientId,
  }) async {
    _mqttState = BrokerState.connecting;
    notifyListeners();
    final ok = await mqtt.connect(
      host: host,
      port: port,
      clientId: clientId,
      username: _userEmail,
      password: api.token,
    );
    _mqttState = ok ? BrokerState.connected : BrokerState.failed;
    notifyListeners();
  }

  Future<void> saveSettings(ConnectionSettings next) async {
    _settings = next;
    await _storage.save(next);
    api.configure(baseUrl: next.restUrl);
    auth.configure(baseUrl: next.restUrl);

    _demoTimer?.cancel();
    if (next.demoMode) {
      _startDemo();
    } else {
      await connectMqtt();
    }
    notifyListeners();
  }

  // ---- Commands ------------------------------------------------------------
  /// Returns a human-readable result so the UI can show real success/failure.
  Future<String> setFan(bool on) async {
    if (!isAdmin) {
      return 'Akses ditolak: kendali perangkat butuh peran admin.';
    }
    if (_demoMode) {
      _live = _live.copyWith(fanOn: on);
      notifyListeners();
      return 'Mode demo: exhaust fan ${on ? 'ON' : 'OFF'} (tidak ada perangkat nyata)';
    }
    if (mqtt.isConnected) {
      final ok = mqtt.publishCommand(AppConfig.topicFan, {
        'target': 'exhaust_fan',
        'action': on ? 'ON' : 'OFF',
        'source': 'flutter_app',
      });
      if (!ok) return 'Broker tidak merespons';
      // Optimistis: sakelar langsung mengikuti perintah. Nilai sebenarnya tetap
      // dikoreksi oleh `fan_state` dari perangkat pada pesan climate berikutnya.
      _live = _live.copyWith(fanOn: on);
      notifyListeners();
      return 'Perintah fan terkirim ke broker';
    }
    try {
      await api.setFan(on ? 'ON' : 'OFF');
      _live = _live.copyWith(fanOn: on);
      notifyListeners();
      return 'Perintah fan dikirim via REST API';
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String> triggerSirenTest() async {
    if (!isAdmin) {
      return 'Akses ditolak: uji sirine butuh peran admin.';
    }
    if (_sirenTesting) return 'Tes sirine sedang berjalan';
    _sirenTesting = true;
    notifyListeners();
    try {
      if (_demoMode) {
        await Future<void>.delayed(const Duration(seconds: 2));
        return 'Mode demo: sirine diuji (data simulasi)';
      }
      if (mqtt.isConnected) {
        final ok = mqtt.publishCommand(AppConfig.topicSiren, {
          'action': 'TEST',
          'duration_sec': 3,
        });
        return ok ? 'Tes sirine 3 detik terkirim' : 'Broker tidak merespons';
      }
      await api.testSiren(seconds: 3);
      return 'Tes sirine dikirim via REST API';
    } on ApiException catch (e) {
      return e.message;
    } finally {
      _sirenTesting = false;
      notifyListeners();
    }
  }

  Future<String> triggerCalibrate() async {
    if (!isAdmin) {
      return 'Akses ditolak: kalibrasi sensor butuh peran admin.';
    }
    if (_demoMode) {
      return 'Mode demo: perintah kalibrasi disimulasikan.';
    }
    if (mqtt.isConnected) {
      final ok = mqtt.publishCommand('aeroguard/room/control/calibrate', {
        'action': 'CALIBRATE',
        'source': 'flutter_app',
      });
      return ok
          ? 'Perintah kalibrasi ulang terkirim ke Node 1.'
          : 'Broker tidak merespons';
    }
    return 'Broker MQTT belum terhubung.';
  }

  // ---- Auth (backend sendiri: email + kata sandi, JWT) ---------------------
  Future<String> login({required String email, required String password}) async {
    final result = await auth.signIn(email: email, password: password);
    return _adoptSession(result.session, token: result.token);
  }

  Future<String> register({
    required String email,
    required String password,
    String? name,
  }) async {
    final result = await auth.register(email: email, password: password, name: name);
    return _adoptSession(result.session, token: result.token);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await api.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  // ---- Daftar pengguna (admin) ---------------------------------------------
  Future<List<Map<String, dynamic>>> adminUsers() => api.adminUsers();

  Future<void> setUserRole(String uid, String role) => api.setUserRole(uid, role);

  /// Pulihkan sesi dari token yang tersimpan di perangkat.
  ///
  /// Token diverifikasi ke backend (`GET /auth/me`) supaya role dan status akun
  /// yang terbaru selalu dipakai. Bila backend tidak terjangkau, sesi lokal
  /// tetap dipakai dalam mode luring.
  Future<bool> restoreSession({bool bypassBiometric = false}) async {
    final token = _storedToken;
    if (token == null || token.isEmpty) return false;

    final isBio = await storage.isBiometricEnabled();
    if (isBio && !bypassBiometric) return false;

    api.setToken(token);
    _authenticated = true;
    _userEmail = _storedEmail ?? '';
    _userName = _storedName ?? _userEmail.split('@').first;
    _userRole = _storedRole ?? 'viewer';

    try {
      final profile = await api.me();
      if (profile.name.isNotEmpty) _userName = profile.name;
      _userRole = profile.role;
    } catch (e) {
      debugPrint('Cek sesi ke server gagal (luring?): $e');
      // 401 -> interceptor sudah mengakhiri sesi; jangan pura-pura masuk.
      if (_storedToken == null) return false;
    }

    unawaited(notifier.requestPermissions());
    unawaited(PushService.subscribe());
    notifyListeners();
    return true;
  }

  /// Simpan nama tampilan / foto profil secara lokal.
  /// (Belum ada endpoint profil di backend; nilai disimpan di perangkat.)
  Future<void> updateProfile({String? displayName, String? photoUrl}) async {
    if (displayName != null && displayName.isNotEmpty) {
      _userName = displayName;
      _storedName = displayName;
    }
    if (photoUrl != null) {
      _userPhotoUrl = photoUrl;
    }
    await _persistSession();
    notifyListeners();
  }

  /// Simpan token + profil ke perangkat agar bisa masuk otomatis.
  Future<void> _persistSession() async {
    final token = _storedToken;
    if (token == null || token.isEmpty) return;
    await storage.saveSession(StoredSession(
      token: token,
      email: _storedEmail ?? _userEmail,
      name: _storedName ?? _userName,
      role: _storedRole ?? _userRole,
    ));
  }

  Future<String> _adoptSession(AuthSession session, {required String token}) async {
    api.setToken(token);
    _storedToken = token;
    _authenticated = true;
    _userName = session.displayName.isEmpty
        ? session.email.split('@').first
        : session.displayName;
    _userEmail = session.email;
    _userRole = session.role;
    _userPhotoUrl = session.photoUrl;
    _storedEmail = session.email;
    _storedName = _userName;
    _storedRole = session.role;
    await _persistSession();
    unawaited(notifier.requestPermissions());
    unawaited(PushService.subscribe());
    notifyListeners();
    return _userName;
  }

  /// Dipanggil layar mobile agar kembali ke login ketika sesi habis
  /// (di web cukup `home` yang berganti karena `isAuthenticated` false).
  VoidCallback? onSessionExpired;

  /// Pesan untuk layar login setelah sesi dihentikan server (token kedaluwarsa).
  String? sessionNotice;

  /// Server menjawab 401: token kedaluwarsa / akun dinonaktifkan.
  Future<void> _expireSession() async {
    if (!_authenticated) return;
    sessionNotice = 'Sesi berakhir. Silakan masuk kembali.';
    await logout(keepBiometric: true);
    onSessionExpired?.call();
  }

  Future<void> logout({bool keepBiometric = false}) async {
    // Keluar manual = sidik jari tidak boleh membuka sesi lagi (tokennya sudah dihapus).
    if (!keepBiometric) await storage.setBiometricEnabled(false);
    _storedToken = null;
    _storedEmail = null;
    _storedName = null;
    _storedRole = null;
    await storage.clearSession();
    _authenticated = false;
    _userName = '';
    _userEmail = '';
    _userRole = 'viewer';
    _userProvider = '';
    _userPhotoUrl = null;
    api.clearToken();
    unawaited(PushService.unsubscribe());
    await auth.signOut();
    notifyListeners();
  }

  Future<bool> checkServer() => api.ping();

  @override
  void dispose() {
    _demoTimer?.cancel();
    _staleTimer?.cancel();
    _snapshotSub?.cancel();
    _stateSub?.cancel();
    mqtt.dispose();
    super.dispose();
  }
}

class DeviceNode {
  const DeviceNode({
    required this.id,
    required this.name,
    required this.role,
    required this.pins,
    required this.online,
    required this.rssi,
  });

  final String id;
  final String name;
  final String role;
  final String pins;
  final bool online;
  final int rssi;

  String get signalLabel {
    if (!online) return 'Offline';
    return rssi == 0 ? 'Online' : 'Online ($rssi dBm)';
  }
}
