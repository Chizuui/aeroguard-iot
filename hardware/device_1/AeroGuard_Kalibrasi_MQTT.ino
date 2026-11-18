/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Otomatis + MQTT
 * =============================================================
 * Turunan dari `AeroGuard_Kalibrasi.ino` yang sudah diuji di perangkat.
 * Logika kalibrasi TIDAK diubah: warm-up 15 detik lalu auto-baseline dari
 * rata-rata 10 sampel udara bersih.
 *
 * Hardware (sama dengan sketsa kalibrasi):
 *   MQ-2    -> GPIO 34   (ADC1)
 *   MQ-135  -> GPIO 35   (ADC1)
 *   DHT22   -> GPIO 4
 *   LED merah  -> GPIO 5
 *   LED kuning -> GPIO 26
 *   LED putih  -> GPIO 25
 *
 * Library Arduino IDE:
 *   - PubSubClient      (Nick O'Leary)
 *   - ArduinoJson 6.x   (Benoit Blanchon)
 *   - DHT sensor library + Adafruit Unified Sensor
 *
 * PERINGATAN DAYA: heater MQ-2/MQ-135 butuh 5 V 2 A eksternal dengan GND
 * bersama. Jangan ambil dari pin 5 V board.
 */

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include "DHT.h"

// ===========================================================================
// 1. KONFIGURASI — WAJIB DIISI
// ===========================================================================
const char* WIFI_SSID     = "chizui";
const char* WIFI_PASSWORD = "GANTI_PASSWORD_WIFI";

// IP publik VPS. Cloudflare Tunnel hanya melayani HTTP/WebSocket, jadi port
// TCP 1883 harus ditembak langsung ke IP (bukan mqtt.chizuui.com).
const char* MQTT_HOST = "20.92.116.74";
const uint16_t MQTT_PORT = 1883;

const char* NODE_ID = "ESP32-SENS-01";

// Set `false` bila Node 2 (aktuator) juga online: Node 2 yang berhak
// mempublikasikan `climate` karena membawa fan_state/siren_state.
const bool PUBLISH_CLIMATE = true;

// ===========================================================================
// 2. PIN (sama dengan sketsa kalibrasi)
// ===========================================================================
#define MQ2_PIN     34
#define MQ135_PIN   35
#define DHTPIN      4
#define DHTTYPE     DHT22

#define LED_MERAH   5
#define LED_KUNING  26
#define LED_PUTIH   25

// ===========================================================================
// 3. KALIBRASI (offset dari sketsa yang sudah diuji)
// ===========================================================================
const int OFFSET_WASPADA_MQ2   = 350;
const int OFFSET_BAHAYA_MQ2    = 1000;
const int OFFSET_WASPADA_MQ135 = 300;
const int OFFSET_BAHAYA_MQ135  = 750;

const unsigned long WARMUP_MS     = 15000;
const unsigned long PUBLISH_MS    = 2000;
const unsigned long CLIMATE_MS    = 3000;
const unsigned long WIFI_TIMEOUT  = 20000;   // berhenti mencoba setelah 20 s
const unsigned long WIFI_RETRY_MS = 10000;   // jeda antar percobaan baru
const int FILTER_SAMPLES = 5;

// ===========================================================================
// 4. STATE
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

int baselineMQ2   = 0;
int baselineMQ135 = 0;
bool preheated    = false;

struct MovingAverage {
  int buf[FILTER_SAMPLES] = {0};
  int index = 0;
  int filled = 0;

  int push(int value) {
    buf[index] = value;
    if (filled < FILTER_SAMPLES) filled++;
    index = (index + 1) % FILTER_SAMPLES;
    long sum = 0;
    for (int i = 0; i < filled; i++) sum += buf[i];
    return (int)(sum / filled);
  }
};

MovingAverage smokeFilter;
MovingAverage coFilter;

unsigned long lastSmoke   = 0;
unsigned long lastClimate = 0;

// WiFi state machine (non-blocking)
bool wifiAttempting = false;
bool wifiScanned    = false;
unsigned long wifiAttemptStart = 0;
unsigned long lastWifiTry = 0;

// ===========================================================================
// 5. LED
// ===========================================================================
void setLed(bool merah, bool kuning, bool putih) {
  digitalWrite(LED_MERAH, merah ? HIGH : LOW);
  digitalWrite(LED_KUNING, kuning ? HIGH : LOW);
  digitalWrite(LED_PUTIH, putih ? HIGH : LOW);
}

void ledTest() {
  digitalWrite(LED_PUTIH, HIGH);  delay(400); digitalWrite(LED_PUTIH, LOW);
  digitalWrite(LED_KUNING, HIGH); delay(400); digitalWrite(LED_KUNING, LOW);
  digitalWrite(LED_MERAH, HIGH);  delay(400); digitalWrite(LED_MERAH, LOW);
}

// ===========================================================================
// 6. WiFi — non-blocking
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

/** Cetak semua SSID 2.4 GHz yang terlihat. Membantu memastikan nama WiFi. */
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

/** Panggil sering di loop. Tidak pernah memblokir lama. */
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
    // Beri waktu; jangan panggil begin() lagi selama masih mencoba.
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

  // Jeda antar percobaan
  if (lastWifiTry != 0 && millis() - lastWifiTry < WIFI_RETRY_MS) return;

  lastWifiTry = millis();
  wifiAttempting = true;
  wifiAttemptStart = millis();
  wifiScanned = false;

  Serial.printf("Menghubungkan WiFi \"%s\"...\n", WIFI_SSID);
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);        // penting: hindari MQTT timeout saat idle
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

// ===========================================================================
// 7. MQTT
// ===========================================================================
void connectMqtt() {
  if (mqtt.connected()) return;
  if (WiFi.status() != WL_CONNECTED) return;   // tidak ada jaringan, jangan spam

  static unsigned long lastTry = 0;
  if (lastTry != 0 && millis() - lastTry < 5000) return;
  lastTry = millis();

  String clientId = String("aeroguard-sens-") + String((uint32_t)ESP.getEfuseMac(), HEX);
  Serial.printf("Menghubungkan MQTT %s:%u ...\n", MQTT_HOST, MQTT_PORT);

  if (mqtt.connect(clientId.c_str())) {
    Serial.println("MQTT terhubung.");
  } else {
    Serial.printf("MQTT gagal (state=%d)\n", mqtt.state());
  }
}

// ===========================================================================
// 8. KLASIFIKASI
// ===========================================================================
const char* classify(int smoke, int co) {
  if (smoke > baselineMQ2 + OFFSET_BAHAYA_MQ2 ||
      co    > baselineMQ135 + OFFSET_BAHAYA_MQ135) {
    return "BAHAYA";
  }
  if (smoke > baselineMQ2 + OFFSET_WASPADA_MQ2 ||
      co    > baselineMQ135 + OFFSET_WASPADA_MQ135) {
    return "WASPADA";
  }
  return "AMAN";
}

// ===========================================================================
// 9. PUBLISH
// ===========================================================================
void publishSmoke(int smoke, int co, const char* status) {
  StaticJsonDocument<384> doc;
  doc["node_id"]     = NODE_ID;
  doc["smoke_adc"]   = smoke;
  doc["co_adc"]      = co;
  doc["status"]      = status;
  doc["preheated"]   = preheated;
  doc["uptime_sec"]  = millis() / 1000;
  doc["timestamp"]   = (unsigned long)time(nullptr);
  doc["baseline_mq2"]   = baselineMQ2;
  doc["baseline_mq135"] = baselineMQ135;

  char payload[384];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/smoke", payload, len)) {
    Serial.printf("TX smoke  : %s\n", payload);
  } else {
    Serial.println("TX smoke gagal (MQTT terputus?)");
  }
}

void publishClimate(float suhu, float kelembaban) {
  StaticJsonDocument<192> doc;
  doc["node_id"]     = NODE_ID;
  doc["temperature"] = suhu;
  doc["humidity"]    = kelembaban;
  doc["timestamp"]   = (unsigned long)time(nullptr);

  char payload[192];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/climate", payload, len)) {
    Serial.printf("TX climate: %s\n", payload);
  }
}

// ===========================================================================
// 10. SETUP
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard Device 1 — Sensor + Kalibrasi + MQTT ===");

  pinMode(MQ2_PIN, INPUT);
  pinMode(MQ135_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_PUTIH, OUTPUT);
  analogReadResolution(12);

  dht.begin();
  ledTest();

  // WiFi mulai menyambung di latar; warm-up 15 s memberi waktu cukup.
  serviceWifi();

  // --- Pemanasan: LED putih berkedip pelan ---
  Serial.println("Memanaskan sensor (warm-up 15 detik)...");
  unsigned long start = millis();
  bool blink = false;
  while (millis() - start < WARMUP_MS) {
    blink = !blink;
    digitalWrite(LED_PUTIH, blink ? HIGH : LOW);
    delay(500);
  }
  digitalWrite(LED_PUTIH, LOW);

  // --- Auto-baseline: rata-rata 10 sampel udara bersih ---
  long totalMQ2 = 0;
  long totalMQ135 = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2   += analogRead(MQ2_PIN);
    totalMQ135 += analogRead(MQ135_PIN);
    delay(100);
  }
  baselineMQ2   = totalMQ2 / 10;
  baselineMQ135 = totalMQ135 / 10;

  Serial.println("Kalibrasi selesai.");
  Serial.printf("  Baseline MQ-2   : %d  (waspada > %d, bahaya > %d)\n",
                baselineMQ2,
                baselineMQ2 + OFFSET_WASPADA_MQ2,
                baselineMQ2 + OFFSET_BAHAYA_MQ2);
  Serial.printf("  Baseline MQ-135 : %d  (waspada > %d, bahaya > %d)\n",
                baselineMQ135,
                baselineMQ135 + OFFSET_WASPADA_MQ135,
                baselineMQ135 + OFFSET_BAHAYA_MQ135);
  Serial.printf("  WiFi saat ini   : %s\n", wifiStatusName(WiFi.status()));

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setBufferSize(512);
  mqtt.setKeepAlive(30);

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  preheated = true;   // backend mengabaikan paket saat preheated=false
  lastSmoke = lastClimate = 0;
}

// ===========================================================================
// 11. LOOP
// ===========================================================================
void loop() {
  serviceWifi();
  connectMqtt();
  mqtt.loop();

  // --- Baca sensor ---
  int mq2Raw   = analogRead(MQ2_PIN);
  int mq135Raw = analogRead(MQ135_PIN);
  int smoke = smokeFilter.push(mq2Raw);
  int co    = coFilter.push(mq135Raw);
  const char* status = classify(smoke, co);

  // --- LED mengikuti status ---
  if (strcmp(status, "BAHAYA") == 0) {
    setLed(true, false, false);
  } else if (strcmp(status, "WASPADA") == 0) {
    setLed(false, true, false);
  } else {
    setLed(false, false, true);
  }

  // --- Publish smoke tiap 2 detik ---
  if (millis() - lastSmoke >= PUBLISH_MS) {
    lastSmoke = millis();

    float suhu = dht.readTemperature();
    float kelembaban = dht.readHumidity();

    Serial.printf("[%lus] MQ-2 %d  MQ-135 %d  -> %s", millis() / 1000, smoke, co, status);
    if (!isnan(suhu) && !isnan(kelembaban)) {
      Serial.printf("  | %.1f C %.1f %%", suhu, kelembaban);
    } else {
      Serial.print("  | DHT22 gagal dibaca");
    }
    Serial.println();

    if (mqtt.connected()) {
      publishSmoke(smoke, co, status);

      if (PUBLISH_CLIMATE && !isnan(suhu) && !isnan(kelembaban) &&
          millis() - lastClimate >= CLIMATE_MS) {
        lastClimate = millis();
        publishClimate(suhu, kelembaban);
      }
    }
  }

  delay(10);
}
