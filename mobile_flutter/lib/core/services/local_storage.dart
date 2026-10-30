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

    return ConnectionSettings(
      mqttHost: mqttHost,
      mqttPort: int.tryParse(prefs.getString(_kMqttPort) ?? '') ?? AppConfig.defaultMqttPort,
      clientId: prefs.getString(_kClientId)?.isNotEmpty == true ? prefs.getString(_kClientId)! : AppConfig.defaultClientId,
      restUrl: restUrl,
      demoMode: prefs.getBool(_kDemoMode) ?? true,
    );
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
