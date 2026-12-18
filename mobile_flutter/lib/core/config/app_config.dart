/// Centralised defaults. Everything here can be overridden at runtime from the
/// "Perangkat" tab (persisted with shared_preferences).
class AppConfig {
  static const String appName = 'AeroGuard';
  static const String appVersion = 'v2.7.3';
  static const String tagline = 'Sistem Pemantauan & Proteksi Kebakaran IoT';
  static const String roomLabel = 'Ruang Utama';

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

  /// Ambang asap dalam ppm (`smoke_ppm` dari Device 1). Status resmi tetap dari
  /// firmware (berbasis mV); angka ini hanya untuk gauge, garis grafik, dan label.
  /// Harus sama dengan hasil `mq2MvToPpm()` di firmware: WASPADA > 212 mV = 16 ppm,
  /// BAHAYA > 357 mV = 50 ppm. Ubah bersama bila baseline/offset firmware diubah.
  static const double smokeWarning = 16;
  static const double smokeDanger = 50;
  static const double smokeGaugeMax = 100;

  static const double airWarning = 30;
  static const double airDanger = 60;
  static const double airGaugeMax = 100;

  static const double tempWarning = 35;
  static const double tempDanger = 50;
  static const double humidityLow = 30;
  static const double humidityHigh = 70;
}
