/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Otomatis + MQTT
 * =============================================================
 * Turunan dari `AeroGuard_Kalibrasi.ino` yang sudah diuji di perangkat.
 * Logika kalibrasi TIDAK diubah: warm-up 15 detik lalu auto-baseline dari
 * rata-rata 10 sampel udara bersih. Yang ditambahkan hanya konektivitas:
 *
 *   1. WiFi station + reconnect otomatis
 *   2. MQTT ke broker EMQX (TCP 1883)
 *   3. Publish `aeroguard/room/smoke` tiap 2 detik  (kontrak MQTT AeroGuard)
 *   4. Publish `aeroguard/room/climate` tiap 3 detik (opsional, lihat flag)
 *
 * Hardware (sama dengan sketsa kalibrasi):
 *   MQ-2    -> GPIO 34   (ADC1)
 *   MQ-135  -> GPIO 35   (ADC1)
 *   DHT22   -> GPIO 4
 *   LED merah  -> GPIO 5
 *   LED kuning -> GPIO 26
 *   LED putih  -> GPIO 25
 *
 * Library Arduino IDE yang perlu dipasang:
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
const char* WIFI_SSID     = "GANTI_NAMA_WIFI";
const char* WIFI_PASSWORD = "GANTI_PASSWORD_WIFI";

// IP publik VPS (bukan domain: Cloudflare Tunnel hanya melayani HTTP/WebSocket,
// port TCP 1883 tidak ikut di-tunnel). Lihat IP di `cloud/.env` VM.
const char* MQTT_HOST = "20.92.116.74";
const uint16_t MQTT_PORT = 1883;

const char* NODE_ID = "ESP32-SENS-01";

// Set `false` bila Node 2 (aktuator) juga online: Node 2 yang berhak
// mempublikasikan `climate` karena membawa fan_state/siren_state.
// Biarkan `true` saat menguji device 1 sendirian agar suhu/kelembaban tercatat.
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
// 3. KALIBRASI (nilai offset dari sketsa yang sudah diuji)
// ===========================================================================
const int OFFSET_WASPADA_MQ2   = 350;   // baseline + 350  -> WASPADA
const int OFFSET_BAHAYA_MQ2    = 1000;  // baseline + 1000 -> BAHAYA
const int OFFSET_WASPADA_MQ135 = 300;
const int OFFSET_BAHAYA_MQ135  = 750;

const unsigned long WARMUP_MS   = 15000;  // durasi pemanasan sensor
const unsigned long PUBLISH_MS  = 2000;   // periode topik smoke
const unsigned long CLIMATE_MS  = 3000;   // periode topik climate
const int FILTER_SAMPLES = 5;             // moving average anti-noise

// ===========================================================================
// 4. STATE
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

int baselineMQ2   = 0;
int baselineMQ135 = 0;
bool preheated    = false;

// Satu filter per sensor. (Versi lama memakai satu indeks bersama untuk dua
// buffer, sehingga sampel MQ-2 dan MQ-135 saling menimpa.)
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

unsigned long lastSmoke     = 0;
unsigned long lastClimate   = 0;
unsigned long lastWifiTry   = 0;
unsigned long lastMqttTry   = 0;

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
// 6. WIFI & MQTT
// ===========================================================================
void connectWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  if (millis() - lastWifiTry < 5000) return;   // jangan spam
  lastWifiTry = millis();

  Serial.printf("Menghubungkan WiFi \"%s\"...\n", WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 15000) {
    delay(250);
    Serial.print('.');
  }
  Serial.println();
  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("WiFi terhubung, IP: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("WiFi gagal, akan dicoba lagi.");
  }
}

void connectMqtt() {
  if (mqtt.connected()) return;
  if (millis() - lastMqttTry < 5000) return;
  lastMqttTry = millis();

  Serial.printf("Menghubungkan MQTT %s:%u ...\n", MQTT_HOST, MQTT_PORT);
  // clientId unik supaya tidak saling tendang dengan node lain
  String clientId = String("aeroguard-sens-") + String((uint32_t)ESP.getEfuseMac(), HEX);

  if (mqtt.connect(clientId.c_str())) {
    Serial.println("MQTT terhubung.");
  } else {
    Serial.printf("MQTT gagal (state=%d), coba lagi.\n", mqtt.state());
  }
}

// ===========================================================================
// 7. FILTER & KLASIFIKASI
// ===========================================================================
// Status dihitung dari hasil kalibrasi (baseline dinamis), bukan angka tetap.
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
// 8. PUBLISH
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
  // Ikut dikirim agar hasil kalibrasi bisa diverifikasi dari sisi server.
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
// 9. SETUP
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
  analogReadResolution(12);   // 0..4095

  dht.begin();
  ledTest();

  // WiFi lebih dulu supaya MQTT bisa langsung menyambung setelah kalibrasi.
  connectWifi();

  // --- Fase pemanasan: LED putih berkedip pelan ---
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

  // --- MQTT ---
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setBufferSize(512);
  mqtt.setKeepAlive(30);

  // NTP untuk field timestamp (epoch detik)
  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  connectMqtt();
  preheated = true;      // backend mengabaikan paket saat preheated=false
  lastSmoke = lastClimate = 0;
}

// ===========================================================================
// 10. LOOP
// ===========================================================================
void loop() {
  if (WiFi.status() != WL_CONNECTED) connectWifi();
  if (!mqtt.connected()) connectMqtt();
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

    publishSmoke(smoke, co, status);

    // --- Publish climate tiap 3 detik (bila diaktifkan) ---
    if (PUBLISH_CLIMATE && !isnan(suhu) && !isnan(kelembaban) &&
        millis() - lastClimate >= CLIMATE_MS) {
      lastClimate = millis();
      publishClimate(suhu, kelembaban);
    }
  }

  delay(10);   // beri kesempatan WiFi/MQTT stack bekerja
}
