/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Otomatis + Fault Detection + MQTT
 * =================================================================================
 * Board: ESP32 DevKitC V4 (WROOM-32D)
 * Hardware:
 *   MQ-2          -> GPIO 34   (ADC1, ADC_6db: 0 - 2200 mV, aman dipakai bersama WiFi)
 *   Flame Sensor  -> GPIO 35   (ADC1, ADC_11db: 0 - 3150 mV, IR active-LOW)
 *   DHT22         -> GPIO 4    (Sensor suhu & kelembapan digital)
 *   LED merah     -> GPIO 25   (Indikator BAHAYA / kedip bersama kuning saat SENSOR_ERROR)
 *   LED kuning    -> GPIO 26   (Indikator WASPADA / kedip bersama merah saat SENSOR_ERROR)
 *   LED hijau     -> GPIO 27   (Indikator AMAN solid / kedip pelan saat warm-up atau offline)
 *
 * Library Arduino IDE:
 *   - PubSubClient      (Nick O'Leary)
 *   - ArduinoJson       (Benoit Blanchon - v6 maupun v7)
 *   - DHT sensor library + Adafruit Unified Sensor
 */

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include "DHT.h"

// ===========================================================================
// 1. KONFIGURASI JARINGAN & MQTT
// ===========================================================================
const char* WIFI_SSID     = "realme 7 Pro";
const char* WIFI_PASSWORD = "ShiZu141";

// IP publik VPS (TCP 1883 langsung ke IP, bukan lewat Cloudflare Tunnel)
const char*    MQTT_HOST  = "20.92.116.74";
const uint16_t MQTT_PORT  = 1883;
#include "mqtt_secrets.h"   // Berisi kredensial MQTT_USER & MQTT_PASS

const char* NODE_ID = "ESP32-SENS-01";

// Set `false` bila Node 2 (aktuator) juga online dan mempublikasikan `climate`
const bool PUBLISH_CLIMATE = true;

// ===========================================================================
// 2. DEFINISI PIN HARDWARE SENSOR & INDIKATOR
// ===========================================================================
// Menggunakan pin ADC1 (GPIO 34 & 35) karena ADC2 pada ESP32 bentrok saat WiFi aktif
#define MQ2_PIN     34      // Pin analog (AO) sensor gas & asap MQ-2
#define FLAME_PIN   35      // Pin analog (AO) sensor api inframerah (Flame)
#define DHTPIN      4       // Pin data digital sensor DHT22
#define DHTTYPE     DHT22   // Tipe sensor DHT yang digunakan (DHT22 / AM2302)

#define LED_MERAH   25
#define LED_KUNING  26
#define LED_HIJAU   27

// ===========================================================================
// 3. KALIBRASI & THRESHOLD SENSOR (SATUAN MILIVOLT / mV)
// ===========================================================================
// --- Threshold Sensor MQ-2 (selisih milivolt di atas baseline udara bersih) ---
const int OFFSET_WASPADA_MQ2 = 70;    // Status WASPADA jika tegangan naik > 70 mV dari baseline
const int OFFSET_BAHAYA_MQ2  = 215;   // Status BAHAYA jika tegangan naik > 215 mV (semprotan gas korek)

// --- Threshold Sensor Flame (persentase penurunan tegangan akibat cahaya IR) ---
const int FLAME_WASPADA_PCT  = 30;    // Status WASPADA jika intensitas api >= 30%
const int FLAME_BAHAYA_PCT   = 60;    // Status BAHAYA jika intensitas api >= 60%
const int FLAME_NOISE_MARGIN = 260;   // Abaikan fluktuasi cahaya ruangan/bayangan <= 260 mV
const int FLAME_FULL_DROP    = 1700;  // Penurunan tegangan maksimum (mV) untuk skala 100%

// --- Kalibrasi Offset DHT22 (koreksi jika panas MQ-2 terperangkap di miniatur) ---
const float DHT_TEMP_OFFSET  = 0.0f;  // Ubah misal -1.5f jika pembacaan suhu 1.5°C lebih tinggi dari ruang luar
const float DHT_HUM_OFFSET   = 0.0f;  // Koreksi persen kelembapan jika diperlukan

// --- Parameter Konversi Tegangan MQ-2 ke PPM (Kurva Log-Log LPG / Butana) ---
const float MQ2_RL_KOHM         = 5.0f;   // Nilai resistor beban (RL) pada modul MQ-2 dalam kilo-ohm
const float MQ2_VC              = 5.0f;   // Tegangan suplai sirkuit pemanas/pembagi sensor (5V)
const float MQ2_M               = -0.47f; // Kemiringan (slope) kurva logaritmik gas LPG dari datasheet MQ-2
const float MQ2_B               = 1.37f;  // Titik potong (intercept) kurva logaritmik gas LPG
const float MQ2_CLEAN_AIR_RATIO = 9.83f;  // Rs/R0 di udara bersih menurut datasheet MQ-2

// --- Pewaktuan & Filter Pembacaan ---
const unsigned long WARMUP_MS     = 60000;  // Waktu pemanasan awal heater MQ-2 (60 detik)
const unsigned long PUBLISH_MS    = 2000;   // Interval pengiriman data smoke & pembacaan serial (2 detik)
const unsigned long CLIMATE_MS    = 3000;   // Interval pengiriman data suhu & kelembapan DHT22 (3 detik)
const unsigned long WIFI_TIMEOUT  = 20000;
const unsigned long WIFI_RETRY_MS = 10000;
const int FILTER_SAMPLES          = 6;      // Jumlah sampel Moving Average (kecil agar respons gas cepat)

// ===========================================================================
// 4. VARIABEL STATE, KESEHATAN SENSOR & FILTER MOVING AVERAGE
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

int baselineMQ2   = 0;        // Titik acuan (nol) MQ-2 saat udara bersih (mV)
int baselineFlame = 3100;     // Titik acuan (nol) Flame saat tidak ada api (mV)
bool preheated    = false;    // Penanda apakah proses warm-up sudah selesai

// Status kesehatan masing-masing sensor (true = normal, false = dicabut/rusak)
bool mq2Ok        = true;
bool flameOk      = true;
bool dhtOk        = true;

// Filter rata-rata bergerak untuk meredam lonjakan noise acak
struct MovingAverage {
  int buf[FILTER_SAMPLES] = {0};
  int index = 0;
  int filled = 0;

  void reset() {
    index = 0;
    filled = 0;
    for (int i = 0; i < FILTER_SAMPLES; i++) buf[i] = 0;
  }

  int push(int value) {
    buf[index] = value;
    if (filled < FILTER_SAMPLES) filled++;
    index = (index + 1) % FILTER_SAMPLES;
    long sum = 0;
    for (int i = 0; i < filled; i++) sum += buf[i];
    return (int)(sum / filled);
  }
};

MovingAverage smokeFilter;    // Filter penghalus pembacaan mV MQ-2
MovingAverage flameFilter;    // Filter penghalus pembacaan mV Flame

unsigned long lastSmoke   = 0;
unsigned long lastClimate = 0;

// WiFi state machine (non-blocking agar pembacaan sensor tidak terhambat saat WiFi putus)
bool wifiAttempting = false;
bool wifiScanned    = false;
unsigned long wifiAttemptStart = 0;
unsigned long lastWifiTry      = 0;

// ===========================================================================
// 5. KONTROL LED INDIKATOR LOKAL
// ===========================================================================
void setLed(bool merah, bool kuning, bool hijau) {
  digitalWrite(LED_MERAH, merah ? HIGH : LOW);
  digitalWrite(LED_KUNING, kuning ? HIGH : LOW);
  digitalWrite(LED_HIJAU, hijau ? HIGH : LOW);
}

void ledTest() {
  digitalWrite(LED_HIJAU, HIGH);  delay(400); digitalWrite(LED_HIJAU, LOW);
  digitalWrite(LED_KUNING, HIGH); delay(400); digitalWrite(LED_KUNING, LOW);
  digitalWrite(LED_MERAH, HIGH);  delay(400); digitalWrite(LED_MERAH, LOW);
}

// ===========================================================================
// 6. KONEKSI WIFI (NON-BLOCKING + DIAGNOSTIK WROOM-32D)
// ===========================================================================
const char* wifiStatusName(wl_status_t s) {
  switch (s) {
    case WL_IDLE_STATUS:     return "IDLE";
    case WL_NO_SSID_AVAIL:   return "SSID_TIDAK_DITEMUKAN";
    case WL_SCAN_COMPLETED:  return "SCAN_SELESAI";
    case WL_CONNECTED:       return "TERHUBUNG";
    case WL_CONNECT_FAILED:  return "GAGAL (sandi salah?)";
    case WL_CONNECTION_LOST: return "KONEKSI_HILANG";
    case WL_DISCONNECTED:    return "TERPUTUS";
    default:                 return "TIDAK_DIKENAL";
  }
}

void scanAndReport() {
  Serial.println("Memindai jaringan 2.4 GHz di sekitar...");
  Serial.printf("  SSID yang dicari: \"%s\"\n", WIFI_SSID);

  int n = WiFi.scanNetworks();
  if (n <= 0) {
    Serial.println("  Tidak ada jaringan terdeteksi sama sekali.");
  } else {
    bool found = false;
    for (int i = 0; i < n; i++) {
      String ssid = WiFi.SSID(i);
      bool match = (ssid == WIFI_SSID);
      if (match) found = true;
      Serial.printf("  %2d) %-28s ch=%2d rssi=%4d %s%s\n",
                    i + 1, ssid.c_str(), WiFi.channel(i), WiFi.RSSI(i),
                    WiFi.encryptionType(i) == WIFI_AUTH_OPEN ? "open" : "terkunci",
                    match ? "  <-- COCOK" : "");
    }
    if (!found) {
      Serial.println("  !! SSID tidak terlihat. Cek ejaan (huruf besar/kecil),");
      Serial.println("     pastikan hotspot 2.4 GHz, dan bukan jaringan tersembunyi.");
    }
  }
  WiFi.scanDelete();
}

void serviceWifi() {
  if (WiFi.status() == WL_CONNECTED) {
    if (wifiAttempting) {
      wifiAttempting = false;
      Serial.printf("WiFi TERHUBUNG. IP: %s  RSSI: %d dBm\n",
                    WiFi.localIP().toString().c_str(), WiFi.RSSI());
    }
    return;
  }

  if (wifiAttempting) {
    if (millis() - wifiAttemptStart < WIFI_TIMEOUT) return;

    wifiAttempting = false;
    Serial.printf("WiFi gagal setelah %lu s (status: %s)\n",
                  WIFI_TIMEOUT / 1000, wifiStatusName(WiFi.status()));
    WiFi.disconnect(true, false);
    delay(50);

    if (!wifiScanned) {
      wifiScanned = true;
      scanAndReport();
    }
    return;
  }

  if (lastWifiTry != 0 && millis() - lastWifiTry < WIFI_RETRY_MS) return;

  lastWifiTry = millis();
  wifiAttempting = true;
  wifiAttemptStart = millis();
  wifiScanned = false;

  Serial.printf("Menghubungkan WiFi \"%s\"...\n", WIFI_SSID);
  WiFi.disconnect(true);
  delay(100);
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setTxPower(WIFI_POWER_15dBm);       // Kurangi lonjakan arus TX RF pada DevKitC V4
  WiFi.setMinSecurity(WIFI_AUTH_WPA_PSK);  // Kompatibel WPA/WPA2 router & MiFi
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

// ===========================================================================
// 7. KOMUNIKASI MQTT & KALIBRASI JARAK JAUH
// ===========================================================================
// Mengambil ulang nilai rata-rata 10 sampel sebagai baseline baru (saat ruangan bersih)
void recalibrateBaseline() {
  long totalMQ2 = 0;
  long totalFlame = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2   += analogReadMilliVolts(MQ2_PIN);
    totalFlame += analogReadMilliVolts(FLAME_PIN);
    delay(50);
  }
  baselineMQ2   = totalMQ2 / 10;
  baselineFlame = totalFlame / 10;
  smokeFilter.reset();
  flameFilter.reset();
  Serial.printf("[CALIBRATE] Baseline baru -> MQ-2: %d mV | Flame: %d mV\n",
                baselineMQ2, baselineFlame);
}

// Menerima perintah kalibrasi ulang dari aplikasi mobile / broker MQTT
void onMqttMessage(char* topic, byte* payload, unsigned int length) {
  (void)payload;
  (void)length;
  if (strcmp(topic, "aeroguard/room/control/calibrate") == 0) {
    Serial.println("[MQTT] Perintah kalibrasi ulang diterima.");
    recalibrateBaseline();
  }
}

void connectMqtt() {
  if (mqtt.connected()) return;
  if (WiFi.status() != WL_CONNECTED) return;

  static unsigned long lastTry = 0;
  if (lastTry != 0 && millis() - lastTry < 5000) return;
  lastTry = millis();

  String clientId = String("aeroguard-sens-") + String((uint32_t)ESP.getEfuseMac(), HEX);
  Serial.printf("Menghubungkan MQTT %s:%u ...\n", MQTT_HOST, MQTT_PORT);

  if (mqtt.connect(clientId.c_str(), MQTT_USER, MQTT_PASS)) {
    Serial.println("MQTT terhubung.");
    mqtt.subscribe("aeroguard/room/control/calibrate");
  } else {
    Serial.printf("MQTT gagal (state=%d)\n", mqtt.state());
  }
}

// ===========================================================================
// 8. DETEKSI KERUSAKAN SENSOR (SKENARIO KABEL LEPAS / FLOATING / PUTUS DAYA)
// ===========================================================================

// Memeriksa kesehatan sensor MQ-2 (GPIO 34, rentang 0 - 2200 mV pada ADC_6db)
// Mendeteksi: pin mengambang/floating (lonjakan liar >650 mV/10ms), mentok atas (>=2150 mV),
// atau sensor mati total ke 0 mV saat baseline valid (>15 mV)
void checkMq2Health(int mv) {
  static int prevMv     = -1;
  static int faultCount = 0;
  static int okCount    = 0;

  bool abnormal = false;
  if (mv >= 2150) abnormal = true;                              // Floating tinggi / mentok batas ADC_6db
  if (baselineMQ2 > 15 && mv <= 2) abnormal = true;             // Tiba-tiba mati ke 0 mV
  if (prevMv != -1 && abs(mv - prevMv) > 650) abnormal = true;  // Noise liar pin floating
  prevMv = mv;

  if (abnormal) {
    okCount = 0;
    if (faultCount < 30) faultCount++;
    if (faultCount >= 15 && mq2Ok) { // ~150 ms gangguan konsisten -> tandai rusak
      mq2Ok = false;
      Serial.println("[FAULT] Sensor MQ-2 terdeteksi lepas/rusak!");
    }
  } else {
    faultCount = 0;
    if (okCount < 150) okCount++;
    if (okCount >= 100 && !mq2Ok) { // ~1 detik pembacaan stabil -> pulih otomatis
      mq2Ok = true;
      smokeFilter.reset();
      Serial.println("[RECOVER] Sensor MQ-2 kembali normal.");
    }
  }
}

// Memeriksa kesehatan sensor Flame (GPIO 35, rentang 0 - 3150 mV pada ADC_11db)
// Mendeteksi: kabel VCC putus / short ke GND (mv <= 5 terus-menerus selama ~350 ms)
// atau kabel AO dicabut sehingga pin mengambang liar (lonjakan > 2200 mV/10ms)
void checkFlameHealth(int mv) {
  static int prevMv     = -1;
  static int faultCount = 0;
  static int okCount    = 0;

  bool abnormal = false;
  if (mv <= 5) abnormal = true;                                 // Kabel VCC putus / short GND (0 - 5 mV)
  if (prevMv != -1 && abs(mv - prevMv) > 2200) abnormal = true; // Noise ekstrem pin floating
  prevMv = mv;

  if (abnormal) {
    okCount = 0;
    if (faultCount < 50) faultCount++;
    if (faultCount >= 35 && flameOk) { // ~350 ms gangguan konsisten -> tandai rusak
      flameOk = false;
      Serial.println("[FAULT] Sensor Flame terdeteksi lepas/putus daya!");
    }
  } else {
    faultCount = 0;
    if (okCount < 150) okCount++;
    if (okCount >= 80 && !flameOk) { // ~0.8 detik pembacaan stabil -> pulih otomatis
      flameOk = true;
      flameFilter.reset();
      Serial.println("[RECOVER] Sensor Flame kembali normal.");
    }
  }
}

// Menyusun teks diagnostik untuk dikirim ke JSON MQTT
String buildErrorReason() {
  String reason = "";
  if (!mq2Ok)   reason += "MQ2_FAULT";
  if (!flameOk) {
    if (reason.length() > 0) reason += "|";
    reason += "FLAME_FAULT";
  }
  if (!dhtOk) {
    if (reason.length() > 0) reason += "|";
    reason += "DHT22_FAULT";
  }
  return (reason.length() > 0) ? reason : "NONE";
}

// ===========================================================================
// 9. PENGOLAHAN DATA SENSOR, KALIBRASI ADAPTIF & KLASIFIKASI STATUS
// ===========================================================================

// Mengubah penurunan tegangan (mV) sensor Flame menjadi persentase (0% - 100%)
int flameToPercent(int mv) {
  if (!flameOk) return 0;                         // Blokir pembacaan jika sensor Flame bermasalah

  int drop = baselineFlame - mv;                  // Hitung selisih penurunan tegangan dari cahaya normal
  if (drop <= FLAME_NOISE_MARGIN) return 0;       // Abaikan jika hanya bayangan/noise cahaya

  int fullDrop = min(FLAME_FULL_DROP, max(100, baselineFlame - 120));
  float ratio = constrain((float)drop / (float)fullDrop, 0.0f, 1.0f);
  return (int)roundf(ratio * 100.0f);             // Skala linear agar tidak gampang loncat
}

// Menyesuaikan baseline Flame secara otomatis saat status AMAN
void updateBaselineFlame(int flameMv) {
  if (!flameOk) return;
  if (flameMv > baselineFlame) {
    baselineFlame = (baselineFlame * 4 + flameMv) / 5;
  } else if (baselineFlame - flameMv <= 65) {
    baselineFlame = (baselineFlame * 19 + flameMv) / 20;
  }
}

// Menghitung resistansi internal sensor MQ-2 (Rs) langsung dari milivolt terkalibrasi
float mq2Resistance(int mv) {
  float v = mv / 1000.0f;                         // Konversi milivolt (mV) ke tegangan (Volt)
  if (v < 0.01f) v = 0.01f;                       // Cegah pembagian dengan nol
  return MQ2_RL_KOHM * (MQ2_VC - v) / v;          // Rumus pembagi tegangan sensor gas
}

// Mengonversi tegangan MQ-2 (mV) menjadi estimasi PPM LPG.
// Kurva datasheet: log10(Rs/R0) = M * log10(ppm) + B, jadi ppm = 10^((log10(Rs/R0) - B) / M).
// R0 = Rs di udara bersih / 9.83 (rasio udara bersih MQ-2 pada datasheet); baseline dianggap udara bersih.
int mq2MvToPpm(int mv, int baseline) {
  if (!mq2Ok) return 0;                           // Sensor MQ-2 rusak -> tidak ada angka
  int safeBase = (baseline < 5) ? 5 : baseline;
  if (mv < 5) mv = 5;

  float r0 = mq2Resistance(safeBase) / MQ2_CLEAN_AIR_RATIO;
  float ratio = mq2Resistance(mv) / r0;                       // Rasio Rs / R0
  float ppm = powf(10.0f, (log10f(ratio) - MQ2_B) / MQ2_M);   // Kurva log-log datasheet MQ-2
  return (int)roundf(constrain(ppm, 0.0f, 10000.0f));
}

// Menentukan status ruangan secara langsung (tanpa jeda/hysteresis)
// Sensor yang bermasalah diabaikan dari pemicu alarm agar tidak terjadi false alarm
const char* classify(int smokeMv, int flamePct) {
  bool mq2Danger   = mq2Ok && (smokeMv > baselineMQ2 + OFFSET_BAHAYA_MQ2);
  bool flameDanger = flameOk && (flamePct >= FLAME_BAHAYA_PCT);
  if (mq2Danger || flameDanger) {
    return "BAHAYA";
  }

  bool mq2Warn   = mq2Ok && (smokeMv > baselineMQ2 + OFFSET_WASPADA_MQ2);
  bool flameWarn = flameOk && (flamePct >= FLAME_WASPADA_PCT);
  if (mq2Warn || flameWarn) {
    return "WASPADA";
  }

  // Jika tidak ada bahaya dari sensor yang sehat, laporkan bila MQ-2 atau Flame lepas/rusak
  if (!mq2Ok || !flameOk) {
    return "SENSOR_ERROR";
  }

  return "AMAN";
}

// Menurunkan baseline MQ-2 perlahan jika udara di ruangan menjadi lebih bersih
void updateBaseline(int smokeMv) {
  if (!mq2Ok) return;
  if (smokeMv < baselineMQ2) {
    int next = (baselineMQ2 * 9 + smokeMv) / 10;
    baselineMQ2 = (next < baselineMQ2) ? next : (baselineMQ2 - 1);
  }
}

// Memetakan nilai selisih mV MQ-2 ke skala grafik dashboard UI (0 - 1000)
int scaleToUi(int mv, int baseline, int offsetWarn, int offsetDanger,
              int uiBase, int uiWarn, int uiDanger, int uiMax) {
  if (!mq2Ok) return 0;
  int delta = mv - baseline;
  if (delta <= 0) {
    int val = uiBase + (delta * uiBase) / offsetWarn;
    return (val < 0) ? 0 : val;
  }
  if (delta <= offsetWarn) {
    return uiBase + (delta * (uiWarn - uiBase)) / offsetWarn;
  }
  if (delta <= offsetDanger) {
    return uiWarn + ((delta - offsetWarn) * (uiDanger - uiWarn)) /
                        (offsetDanger - offsetWarn);
  }
  int extra = ((delta - offsetDanger) * (uiDanger - uiWarn)) /
              (offsetDanger - offsetWarn);
  int val = uiDanger + extra;
  return (val > uiMax) ? uiMax : val;
}

// ===========================================================================
// 10. PENGIRIMAN DATA KE BROKER MQTT (JSON PAYLOAD)
// ===========================================================================
void publishSmoke(int smokeMv, int smokePpm, int flameMv, int flamePct, const char* status) {
  int smokeScaled = scaleToUi(smokeMv, baselineMQ2, OFFSET_WASPADA_MQ2,
                              OFFSET_BAHAYA_MQ2, 0, 200, 300, 1000);

#if ARDUINOJSON_VERSION_MAJOR >= 7
  JsonDocument doc;
#else
  StaticJsonDocument<640> doc;
#endif
  doc["node_id"]        = NODE_ID;
  doc["smoke_adc"]      = smokeScaled;
  doc["co_adc"]         = flamePct;
  doc["flame_pct"]      = flamePct;
  doc["flame_detected"] = (flameOk && flamePct >= FLAME_BAHAYA_PCT);
  doc["flame_raw_adc"]  = flameMv;
  doc["smoke_raw_adc"]  = smokeMv;
  doc["smoke_ppm"]      = smokePpm;
  doc["status"]         = status;
  doc["mq2_ok"]         = mq2Ok;
  doc["flame_ok"]       = flameOk;
  doc["dht_ok"]         = dhtOk;
  doc["error_reason"]   = buildErrorReason();
  doc["preheated"]      = preheated;
  doc["uptime_sec"]     = millis() / 1000;
  doc["timestamp"]      = (unsigned long)time(nullptr);
  doc["baseline_mq2"]   = baselineMQ2;

  char payload[640];
  serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/smoke", payload)) {
    Serial.printf("TX smoke  : %s\n", payload);
  } else {
    Serial.println("TX smoke gagal (MQTT terputus?)");
  }
}

void publishClimate(float suhu, float kelembaban) {
#if ARDUINOJSON_VERSION_MAJOR >= 7
  JsonDocument doc;
#else
  StaticJsonDocument<192> doc;
#endif
  doc["node_id"]     = NODE_ID;
  doc["temperature"] = suhu;
  doc["humidity"]    = kelembaban;
  doc["timestamp"]   = (unsigned long)time(nullptr);

  char payload[192];
  serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/climate", payload)) {
    Serial.printf("TX climate: %s\n", payload);
  }
}

// ===========================================================================
// 11. INISIALISASI HARDWARE & PEMANASAN SENSOR (SETUP)
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard Device 1 — MQ-2 + Flame + DHT22 (Auto-Calibrated) ===");

  pinMode(MQ2_PIN, INPUT);
  pinMode(FLAME_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_HIJAU, OUTPUT);

  // Set attenuasi 6dB pada pin MQ-2 (rentang baca terkalibrasi 0 - 2200 mV)
  analogSetPinAttenuation(MQ2_PIN, ADC_6db);

  // Mulai komunikasi sensor DHT22 & tes nyala LED
  dht.begin();
  ledTest();

  WiFi.onEvent([](WiFiEvent_t event, WiFiEventInfo_t info) {
    if (wifiAttempting) {
      Serial.printf("  [WiFi Detail] Putus, reason=%d\n", info.wifi_sta_disconnected.reason);
    }
  }, ARDUINO_EVENT_WIFI_STA_DISCONNECTED);

  serviceWifi();
  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  // --- Tahap 1: Pemanasan elemen heater MQ-2 selama 60 detik ---
  // LED hijau berkedip pelan menandakan sensor sedang dipanaskan
  Serial.println("Memanaskan sensor MQ-2 (warm-up 60 detik)...");
  unsigned long start = millis();
  unsigned long lastBlink = 0;
  bool blink = false;
  while (millis() - start < WARMUP_MS) {
    serviceWifi();
    if (millis() - lastBlink >= 500) {
      lastBlink = millis();
      blink = !blink;
      digitalWrite(LED_HIJAU, blink ? HIGH : LOW);
    }
    delay(10);
  }
  digitalWrite(LED_HIJAU, LOW);

  // --- Tahap 2: Kalibrasi otomatis titik nol (baseline) udara bersih & cahaya normal ---
  long totalMQ2 = 0;
  long totalFlame = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2   += analogReadMilliVolts(MQ2_PIN);
    totalFlame += analogReadMilliVolts(FLAME_PIN);
    delay(100);
  }
  baselineMQ2   = totalMQ2 / 10;
  baselineFlame = totalFlame / 10;

  Serial.println("Kalibrasi selesai.");
  Serial.printf("  Baseline MQ-2   : %d mV  (waspada > %d mV, bahaya > %d mV)\n",
                baselineMQ2,
                baselineMQ2 + OFFSET_WASPADA_MQ2,
                baselineMQ2 + OFFSET_BAHAYA_MQ2);
  Serial.printf("  Baseline Flame  : %d mV  (GPIO %d, waspada >= %d%%, bahaya >= %d%%)\n",
                baselineFlame, FLAME_PIN, FLAME_WASPADA_PCT, FLAME_BAHAYA_PCT);
  Serial.printf("  WiFi saat ini   : %s\n", wifiStatusName(WiFi.status()));

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMqttMessage);
  mqtt.setBufferSize(640);
  mqtt.setKeepAlive(30);

  preheated = true;
  lastSmoke = lastClimate = 0;
}

// ===========================================================================
// 12. PROGRAM UTAMA PEMBACAAN SENSOR REAL-TIME (LOOP)
// ===========================================================================
void loop() {
  serviceWifi();
  connectMqtt();
  mqtt.loop();

  // --- 1. Baca tegangan terkalibrasi (mV) & cek kesehatan kabel/sinyal ---
  int mq2Mv      = analogReadMilliVolts(MQ2_PIN);
  int flameRawMv = analogReadMilliVolts(FLAME_PIN);
  checkMq2Health(mq2Mv);
  checkFlameHealth(flameRawMv);

  // Masukkan ke filter hanya jika sensor sehat agar angka rusak tidak meracuni rata-rata
  int smokeMv = mq2Ok   ? smokeFilter.push(mq2Mv)      : baselineMQ2;
  int flameMv = flameOk ? flameFilter.push(flameRawMv) : baselineFlame;

  // --- 2. Hitung persentase api & tentukan status ruangan ---
  int flamePct = flameToPercent(flameMv);
  const char* status = classify(smokeMv, flamePct);

  // --- 3. Kontrol LED indikator lokal sesuai kondisi sensor & jaringan ---
  unsigned long now = millis();
  if (strcmp(status, "BAHAYA") == 0) {
    setLed(true, false, false);                       // Merah solid: BAHAYA
  } else if (strcmp(status, "WASPADA") == 0) {
    setLed(false, true, false);                       // Kuning solid: WASPADA
  } else if (strcmp(status, "SENSOR_ERROR") == 0) {
    bool blinkErr = ((now / 400) % 2) == 0;
    setLed(blinkErr, blinkErr, false);                // Merah + Kuning berkedip: kabel sensor lepas/rusak
  } else {
    bool online = (WiFi.status() == WL_CONNECTED && mqtt.connected());
    if (online) {
      setLed(false, false, true);                     // Hijau solid: AMAN & terhubung ke server
    } else {
      bool blinkOffline = ((now / 600) % 2) == 0;
      setLed(false, false, blinkOffline);             // Hijau berkedip: AMAN, mode offline lokal
    }
  }

  // --- 4. Pembaruan baseline, pembacaan DHT22 & kirim data tiap 2 detik ---
  if (now - lastSmoke >= PUBLISH_MS) {
    lastSmoke = now;

    // Perbarui baseline hanya ketika ruangan dalam kondisi AMAN
    if (strcmp(status, "AMAN") == 0) {
      updateBaseline(smokeMv);
      updateBaselineFlame(flameMv);
    }

    int smokePpm = mq2MvToPpm(smokeMv, baselineMQ2);

    // Baca suhu & kelembapan dari DHT22 serta cek validitasnya
    float suhu = dht.readTemperature();
    float kelembaban = dht.readHumidity();
    if (isnan(suhu) || isnan(kelembaban) ||
        suhu < -40.0f || suhu > 80.0f || kelembaban < 0.0f || kelembaban > 100.0f) {
      dhtOk = false;
    } else {
      dhtOk = true;
      suhu += DHT_TEMP_OFFSET;
      kelembaban += DHT_HUM_OFFSET;
    }

    // Tampilkan hasil pembacaan seluruh sensor ke Serial Monitor
    Serial.printf("[%lus] MQ-2 %d PPM (%d mV, base %d mV, %s)  Flame %d%% (%d mV, base %d mV, %s)  -> %s",
                  now / 1000,
                  smokePpm, mq2Mv, baselineMQ2, mq2Ok ? "OK" : "ERR",
                  flamePct, flameRawMv, baselineFlame, flameOk ? "OK" : "ERR",
                  status);
    if (dhtOk) {
      Serial.printf("  | %.1f C %.1f %%", suhu, kelembaban);
    } else {
      Serial.print("  | DHT22 ERR");
    }
    Serial.println();

    // Publikasikan data sensor ke broker MQTT jika online
    if (mqtt.connected()) {
      publishSmoke(smokeMv, smokePpm, flameMv, flamePct, status);

      if (PUBLISH_CLIMATE && dhtOk && (now - lastClimate >= CLIMATE_MS)) {
        lastClimate = now;
        publishClimate(suhu, kelembaban);
      }
    }
  }

  delay(10);
}