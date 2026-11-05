import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../auth/auth_service.dart';
import '../config/app_config.dart';
import '../models/telemetry.dart';
import '../network/api_client.dart';
import '../network/mqtt_service.dart';
import '../services/local_storage.dart';
import '../services/notification_service.dart';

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
  })  : api = api ?? ApiClient(),
        mqtt = mqtt ?? MqttService(),
        storage = storage ?? LocalStorage(),
        auth = auth ?? AuthService();


  final ApiClient api;
  final MqttService mqtt;
  final LocalStorage storage;
  final AuthService auth;
  LocalStorage get _storage => storage;

  // ---- Session -------------------------------------------------------------
  bool _authenticated = false;
  String _userName = '';
  String _userEmail = '';
  String _userRole = 'viewer';
  String _userProvider = '';
  String? _userPhotoUrl;

  String get userName => _userName;
  String get userEmail => _userEmail;

  /// `admin` (boleh kendali perangkat) atau `viewer` (hanya baca).
  String get userRole => _userRole;

  /// Di Mode Demo tidak ada perangkat nyata, jadi batasan role tidak berlaku.
  bool get isAdmin => _demoMode || _userRole == 'admin';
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
    await NotificationService.cancelEmergencyAlert();
    notifyListeners();
  }

  bool get fanOn => _live.fanOn;
  bool get pumpOn => _live.pumpOn;
  bool get sirenOn => _live.sirenOn;
  bool _sirenTesting = false;
  bool get sirenTesting => _sirenTesting;

  // ---- Device props --------------------------------------------------------
  final List<DeviceNode> nodes = const [
    DeviceNode(
      id: 'node-1',
      name: 'Node 1 — ESP32 DevKit V1',
      role: 'Sensor & Hazard',
      pins: 'MQ-2 (GPIO 34), MQ-135 (GPIO 35), RGB LED',
      online: true,
      rssi: -58,
    ),
    DeviceNode(
      id: 'node-2',
      name: 'Node 2 — ESP32 DevKit V1',
      role: 'Environment & Actuation',
      pins: 'DHT22 (GPIO 4), Relay Fan (GPIO 5), Buzzer (GPIO 16)',
      online: true,
      rssi: -62,
    ),
  ];

  // ---- Boot ----------------------------------------------------------------
  Future<void> boot() async {
    _settings = await _storage.load();
    api.configure(baseUrl: _settings.restUrl);

    // Restore Firebase Auth session if user was already logged in
    try {
      if (auth.currentUser != null) {
        await restoreSession();
      }
    } catch (e) {
      debugPrint('Sesi Firebase tidak dapat di-restore otomatis: $e');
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
        NotificationService.triggerEmergencyAlert(
          title: 'PERINGATAN KEBAKARAN AeroGuard',
          body: 'Asap ${snapshot.smokePpm} PPM • Suhu ${snapshot.temperature.toStringAsFixed(1)}°C',
        );
      }
      _snoozeUntil = null;
    } else {
      NotificationService.cancelEmergencyAlert();
      _snoozeUntil = null;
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
      final smoke = (70 + wave * 260 + rng.nextDouble() * 12).round();
      final air = (30 + wave * 90 + rng.nextDouble() * 6).round();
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
    final ok = await mqtt.connect(host: host, port: port, clientId: clientId);
    _mqttState = ok ? BrokerState.connected : BrokerState.failed;
    notifyListeners();
  }

  Future<void> saveSettings(ConnectionSettings next) async {
    _settings = next;
    await _storage.save(next);
    api.configure(baseUrl: next.restUrl);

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
      return ok ? 'Perintah fan terkirim ke broker' : 'Broker tidak merespons';
    }
    try {
      await api.setFan(on ? 'ON' : 'OFF');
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

  // ---- Auth (Firebase) ------------------------------------------------------
  /// Login email/password lewat Firebase, lalu tukar ID token-nya ke Node A.
  Future<String> login({required String email, required String password}) async {
    final session = await auth.signInWithEmail(email: email, password: password);
    return _adoptSession(session);
  }

  /// Daftar akun baru lewat Firebase Auth.
  Future<String> register({required String email, required String password}) async {
    final session = await auth.registerWithEmail(email: email, password: password);
    return _adoptSession(session);
  }

  /// Login lewat Google (popup di web, Credential Manager di Android).
  Future<String> loginWithGoogle() async {
    final session = await auth.signInWithGoogle();
    return _adoptSession(session);
  }
  /// Tautkan (bind) akun saat ini ke akun Google
  Future<void> linkAccountWithGoogle() async {
    final session = await auth.linkWithGoogle();
    _userProvider = 'google.com';
    if (session.displayName.isNotEmpty && _userName.isEmpty) {
      _userName = session.displayName;
    }
    if (session.photoUrl != null && _userPhotoUrl == null) {
      _userPhotoUrl = session.photoUrl;
    }
    notifyListeners();
  }

  bool get isGoogleLinked => auth.isGoogleLinked;

  /// Verifikasi sesi tersimpan: tukar token Firebase terbaru ke Node A.
  Future<bool> restoreSession({bool bypassBiometric = false}) async {
    final user = auth.currentUser;
    if (user == null) return false;

    // Jika pengguna mengaktifkan login fingerprint, jangan langsung set _authenticated = true
    // Biarkan aplikasi menunggu pemindaian sidik jari fisik terlebih dahulu di layar login
    final isBio = await storage.isBiometricEnabled();
    if (isBio && !bypassBiometric) {
      return false;
    }

    // Set identitas dari Firebase user
    _authenticated = true;
    _userEmail = user.email ?? '';
    _userName = user.displayName?.isNotEmpty == true
        ? user.displayName!
        : (user.email?.split('@').first ?? 'Pengguna AeroGuard');
    _userPhotoUrl = user.photoURL;
    _userProvider = user.providerData.isNotEmpty
        ? user.providerData.first.providerId
        : 'firebase';

    try {
      final idToken = await auth.idToken();
      if (idToken != null) {
        final result = await api.exchangeFirebaseToken(idToken);
        if (result.name.isNotEmpty) _userName = result.name;
        _userRole = result.role;
      }
    } catch (e) {
      debugPrint('Restore backend session gagal (offline / server unreachable): $e');
      // Tetap authenticated secara lokal dengan info Firebase
    }

    notifyListeners();
    return true;
  }

  /// Update profil pengguna (nama tampilan dan/atau foto profil)
  Future<void> updateProfile({String? displayName, String? photoUrl}) async {
    final user = auth.currentUser;
    if (user != null) {
      if (displayName != null && displayName != user.displayName) {
        await user.updateDisplayName(displayName);
      }
      if (photoUrl != null && photoUrl != user.photoURL) {
        await user.updatePhotoURL(photoUrl);
      }
      await user.reload();
    }
    if (displayName != null && displayName.isNotEmpty) {
      _userName = displayName;
    }
    if (photoUrl != null) {
      _userPhotoUrl = photoUrl;
    }
    notifyListeners();
  }

  Future<String> _adoptSession(AuthSession session) async {
    final idToken = await auth.idToken();
    if (idToken == null) {
      throw const AuthException('Login berhasil tetapi token Firebase kosong.');
    }
    final result = await api.exchangeFirebaseToken(idToken);
    _authenticated = true;
    _userName = result.name.isEmpty ? session.displayName : result.name;
    _userEmail = session.email;
    _userRole = result.role;
    _userProvider = session.provider;
    _userPhotoUrl = session.photoUrl;
    notifyListeners();
    return _userName;
  }

  void signInLocally({String email = 'teknisi@aeroguard.id', String name = 'Teknisi AeroGuard'}) {
    _authenticated = true;
    _userEmail = email;
    _userName = name;
    _userRole = 'admin';
    notifyListeners();
  }

  Future<void> logout() async {
    _authenticated = false;
    _userName = '';
    _userEmail = '';
    _userRole = 'viewer';
    _userProvider = '';
    _userPhotoUrl = null;
    api.clearToken();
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

  String get signalLabel => online ? 'Online ($rssi dBm)' : 'Offline';
}
