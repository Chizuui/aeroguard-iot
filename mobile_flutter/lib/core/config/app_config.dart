/// Centralised defaults. Everything here can be overridden at runtime from the
/// "Perangkat" tab (persisted with shared_preferences).
class AppConfig {
  static const String appName = 'AeroGuard';
  static const String appVersion = 'v2.5.2';
  static const String tagline = 'Sistem Pemantauan & Proteksi Kebakaran IoT';
  static const String roomLabel = 'Ruang Utama • Lantai 1';

  /// Default broker host & REST URL: server VPS AeroGuard.
  /// Bisa diubah kapan saja di tab "Perangkat" (tersimpan di shared_preferences).
  static const String defaultMqttHost = String.fromEnvironment(
    'MQTT_HOST',
    defaultValue: 'mqtt.chizuui.com',
  );
  static const int defaultMqttPort = 443; // WSS lewat Cloudflare (port 1883 mentah tidak di-proxy)
  static const int defaultTcpPort = 1883;
  static const int defaultWsPort = 8083;   // WebSocket (build web)
  static const String defaultClientId = 'aeroguard-mobile-app'; // Client ID default aplikasi

  static const String defaultRestUrl = String.fromEnvironment(
    'REST_URL',
    defaultValue: 'https://api.chizuui.com',
  );

  static const String topicSmoke = 'aeroguard/room/smoke';
  static const String topicClimate = 'aeroguard/room/climate';
  static const String topicFan = 'aeroguard/room/control/fan';
  static const String topicSiren = 'aeroguard/room/control/siren';
  static const String topicStatus = 'aeroguard/room/status';

  /// App-level thresholds in the units shown in the UI (PPM / AQI).
  static const double smokeWarning = 200;
  static const double smokeDanger = 300;
  static const double smokeGaugeMax = 1000;

  static const double airWarning = 100;
  static const double airDanger = 200;
  static const double airGaugeMax = 500;

  static const double tempWarning = 35;
  static const double tempDanger = 50;
  static const double humidityLow = 30;
  static const double humidityHigh = 70;
}
