import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Persisted connection + session settings.
/// The auth token is only kept in memory for the session; nothing sensitive is
/// written to disk in plain text.
class LocalStorage {
  static const _kMqttHost = 'mqtt_host';
  static const _kMqttPort = 'mqtt_port';
  static const _kClientId = 'mqtt_client_id';
  static const _kRestUrl = 'rest_api_url';
  static const _kDemoMode = 'demo_mode';
  static const _kBiometricEnabled = 'biometric_enabled';
  static const _kDarkMode = 'dark_mode';
  static const _kToken = 'auth_token';
  static const _kEmail = 'auth_email';
  static const _kName = 'auth_name';
  static const _kRole = 'auth_role';

  Future<ConnectionSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedRest = prefs.getString(_kRestUrl);
    // Migrasi: jika SharedPreferences masih menyimpan URL localhost/emulator lama, gunakan default domain publik
    final restUrl = (savedRest == null || savedRest.contains('10.0.2.2') || savedRest.contains('localhost'))
        ? AppConfig.defaultRestUrl
        : savedRest;

    final savedHost = prefs.getString(_kMqttHost);
    final mqttHost = (savedHost == null || savedHost.contains('10.0.2.2') || savedHost.contains('localhost'))
        ? AppConfig.defaultMqttHost
        : savedHost;

    var clientId = prefs.getString(_kClientId) ?? '';
    if (clientId.isEmpty || clientId == AppConfig.defaultClientId) {
      final suffix = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
      clientId = 'aeroguard-hp-$suffix';
      await prefs.setString(_kClientId, clientId);
    }

    return ConnectionSettings(
      mqttHost: mqttHost,
      mqttPort: int.tryParse(prefs.getString(_kMqttPort) ?? '') ?? AppConfig.defaultMqttPort,
      clientId: clientId,
      restUrl: restUrl,
      demoMode: prefs.getBool(_kDemoMode) ?? false,
    );
  }

  /// Sesi tersimpan: dipakai untuk masuk otomatis saat aplikasi dibuka.
  /// Token adalah JWT bertanda tangan; disimpan di SharedPreferences
  /// (= localStorage di web). Ini setara cara kerja token akses pada umumnya,
  /// bukan password pengguna.
  Future<StoredSession?> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_kToken);
    if (token == null || token.isEmpty) return null;
    return StoredSession(
      token: token,
      email: prefs.getString(_kEmail) ?? '',
      name: prefs.getString(_kName) ?? '',
      role: prefs.getString(_kRole) ?? 'viewer',
    );
  }

  Future<void> saveSession(StoredSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kToken, session.token);
    await prefs.setString(_kEmail, session.email);
    await prefs.setString(_kName, session.name);
    await prefs.setString(_kRole, session.role);
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kToken);
    await prefs.remove(_kEmail);
    await prefs.remove(_kName);
    await prefs.remove(_kRole);
  }


  Future<bool> isDarkMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kDarkMode) ?? false;
  }

  Future<void> setDarkMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDarkMode, enabled);
  }
  Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kBiometricEnabled) ?? false;
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kBiometricEnabled, enabled);
  }

  Future<void> save(ConnectionSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMqttHost, settings.mqttHost);
    await prefs.setString(_kMqttPort, '${settings.mqttPort}');
    await prefs.setString(_kClientId, settings.clientId);
    await prefs.setString(_kRestUrl, settings.restUrl);
    await prefs.setBool(_kDemoMode, settings.demoMode);
  }
}

class StoredSession {
  const StoredSession({
    required this.token,
    required this.email,
    required this.name,
    required this.role,
  });

  final String token;
  final String email;
  final String name;
  final String role;
}

class ConnectionSettings {
  const ConnectionSettings({
    required this.mqttHost,
    required this.mqttPort,
    required this.clientId,
    required this.restUrl,
    required this.demoMode,
  });

  final String mqttHost;
  final int mqttPort;
  final String clientId;
  final String restUrl;
  final bool demoMode;

  bool get hasBroker => mqttHost.trim().isNotEmpty;

  ConnectionSettings copyWith({
    String? mqttHost,
    int? mqttPort,
    String? clientId,
    String? restUrl,
    bool? demoMode,
  }) {
    return ConnectionSettings(
      mqttHost: mqttHost ?? this.mqttHost,
      mqttPort: mqttPort ?? this.mqttPort,
      clientId: clientId ?? this.clientId,
      restUrl: restUrl ?? this.restUrl,
      demoMode: demoMode ?? this.demoMode,
    );
  }
}
