/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Stabil + MQTT
 * =============================================================
 * Turunan dari `AeroGuard_Sensor.ino` (kalibrasi lokal yang sudah diuji).
 * Logika kalibrasi, histeresis, dan LED TIDAK diubah. Yang ditambahkan:
 *
 *   - WiFi station: beberapa SSID, pilih sinyal terkuat yang terlihat
 *     (blok ini sama dengan Device 2, termasuk diagnostik scan)
 *   - MQTT ke broker EMQX
 *   - Publish `aeroguard/room/smoke`   tiap 2 detik (kontrak AeroGuard)
 *   - Publish `aeroguard/room/climate` tiap 3 detik (suhu & kelembaban)
 *
 * Board: ESP32 DevKitC V4 (WROOM-32D)
 * Hardware:
 *   MQ-2       -> GPIO 34   (ADC1)
 *   MQ-135     -> GPIO 35   (ADC1)
 *   DHT22      -> GPIO 4
 *   LED merah  -> GPIO 5
 *   LED kuning -> GPIO 26
 *   LED putih  -> GPIO 25
 *
 * Library Arduino IDE:
 *   - PubSubClient      (Nick O'Leary)
 *   - ArduinoJson 6.x   (Benoit Blanchon)
 *   - DHT sensor library + Adafruit Unified Sensor
 */

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include "DHT.h"

// ===========================================================================
// 1. KONFIGURASI WIFI & MQTT
// ===========================================================================
struct WifiCred {
  const char* ssid;
  const char* pass;
};

// Isi beberapa jaringan; ESP32 memilih yang terlihat dengan sinyal terkuat.
WifiCred WIFI_LIST[] = {
  {"chizui",         "GANTI_PASSWORD_WIFI"},
  {"ShiZu Thinkpad", "GANTI_PASSWORD_WIFI"},
};
const int WIFI_COUNT = sizeof(WIFI_LIST) / sizeof(WIFI_LIST[0]);

// IP publik VPS (bukan mqtt.chizuui.com — tunnel hanya melayani HTTP/WS).
const char* MQTT_HOST = "20.92.116.74";
const uint16_t MQTT_PORT = 1883;

const char* NODE_ID = "ESP32-SENS-01";

const unsigned long CLIMATE_MS   = 3000;
const unsigned long WIFI_TIMEOUT = 20000;
const unsigned long WIFI_RETRY_MS = 15000;

// ===========================================================================
// 2. DEFINISI PIN HARDWARE
// ===========================================================================
#define MQ2_PIN     34
#define MQ135_PIN   35
#define DHTPIN      4
#define DHTTYPE     DHT22

#define LED_MERAH   5
#define LED_KUNING  26
#define LED_PUTIH   25

// ===========================================================================
// 3. KALIBRASI & THRESHOLD (tidak diubah)
// ===========================================================================
const int OFFSET_WASPADA_MQ2   = 350;
const int OFFSET_BAHAYA_MQ2    = 1000;
const int OFFSET_WASPADA_MQ135 = 300;
const int OFFSET_BAHAYA_MQ135  = 750;
const int HYSTERESIS           = 40;    // mencegah LED kedip di batas ambang

const unsigned long WARMUP_MS  = 60000; // 60 detik warm-up awal
const unsigned long PRINT_MS   = 2000;  // interval Serial Monitor + publish
const int FILTER_SAMPLES       = 20;    // rata-rata 20 sampel (anti-noise)

// ===========================================================================
// 4. STATE & FILTER
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

int baselineMQ2   = 0;
int baselineMQ135 = 0;
int currentState  = 0; // 0 = AMAN, 1 = WASPADA, 2 = BAHAYA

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

unsigned long lastPrint   = 0;
unsigned long lastClimate = 0;

bool wifiAttempting = false;
unsigned long wifiAttemptStart = 0;
unsigned long lastWifiTry = 0;
int activeNetwork = -1;

// ===========================================================================
// 5. FUNGSI LED (tidak diubah)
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
// 6. WIFI — pilih jaringan terkuat yang terlihat (sama dengan Device 2)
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

/** Cetak SSID yang benar-benar ikut terkompilasi. */
void printConfiguredNetworks() {
  Serial.printf("WIFI_LIST terkompilasi (%d entri):\n", WIFI_COUNT);
  for (int k = 0; k < WIFI_COUNT; k++) {
    Serial.printf("  %d) \"%s\"  (sandi %d karakter)\n",
                  k + 1,
                  WIFI_LIST[k].ssid,
                  (int)strlen(WIFI_LIST[k].pass));
  }
}

int pickBestNetwork() {
  Serial.println("Memindai jaringan 2.4 GHz...");
  int n = WiFi.scanNetworks();
  if (n <= 0) {
    Serial.println("  Tidak ada jaringan terdeteksi.");
    WiFi.scanDelete();
    return -1;
  }

  int bestCred = -1;
  int bestRssi = -1000;

  Serial.println("  Jaringan yang terlihat:");
  for (int i = 0; i < n; i++) {
    String ssid = WiFi.SSID(i);
    int rssi = WiFi.RSSI(i);

    int credIndex = -1;
    for (int k = 0; k < WIFI_COUNT; k++) {
      if (ssid == WIFI_LIST[k].ssid) { credIndex = k; break; }
    }

    if (credIndex >= 0) {
      Serial.printf("  %2d) %-28s ch=%2d rssi=%4d  <-- DIKENAL\n",
                    i + 1, ssid.c_str(), WiFi.channel(i), rssi);
      if (rssi > bestRssi) { bestRssi = rssi; bestCred = credIndex; }
    } else if (rssi > -80) {
      Serial.printf("  %2d) %-28s ch=%2d rssi=%4d\n",
                    i + 1, ssid.c_str(), WiFi.channel(i), rssi);
    }
  }

  WiFi.scanDelete();
  if (bestCred < 0) {
    Serial.println("  !! Tidak ada jaringan dari WIFI_LIST yang terlihat.");
    Serial.println("     Bandingkan ejaan di atas dengan daftar berikut:");
  }
  return bestCred;
}

void serviceWifi() {
  if (WiFi.status() == WL_CONNECTED) {
    if (wifiAttempting) {
      wifiAttempting = false;
      Serial.printf("WiFi TERHUBUNG ke \"%s\". IP: %s  RSSI: %d dBm\n",
                    WIFI_LIST[activeNetwork].ssid,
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
    return;
  }

  if (lastWifiTry != 0 && millis() - lastWifiTry < WIFI_RETRY_MS) return;
  lastWifiTry = millis();

  int cred = pickBestNetwork();
  if (cred < 0) return;

  activeNetwork = cred;
  wifiAttempting = true;
  wifiAttemptStart = millis();

  Serial.printf("Menghubungkan WiFi \"%s\"...\n", WIFI_LIST[cred].ssid);
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_LIST[cred].ssid, WIFI_LIST[cred].pass);
}

// ===========================================================================
// 7. MQTT
// ===========================================================================
void recalibrateBaseline() {
  long totalMQ2 = 0;
  long totalMQ135 = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2 += analogRead(MQ2_PIN);
    totalMQ135 += analogRead(MQ135_PIN);
    delay(50);
  }
  baselineMQ2 = totalMQ2 / 10;
  baselineMQ135 = totalMQ135 / 10;
  Serial.printf("[CALIBRATE] Baseline baru -> MQ-2: %d, MQ-135: %d\n",
                baselineMQ2, baselineMQ135);
}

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

  if (mqtt.connect(clientId.c_str())) {
    Serial.println("MQTT terhubung.");
    mqtt.subscribe("aeroguard/room/control/calibrate");
  } else {
    Serial.printf("MQTT gagal (state=%d)\n", mqtt.state());
  }
}

// ===========================================================================
// 8. PUBLISH
// ===========================================================================
const char* statusLabel() {
  if (currentState == 2) return "BAHAYA";
  if (currentState == 1) return "WASPADA";
  return "AMAN";
}

void updateBaseline(int smoke, int co) {
  if (smoke < baselineMQ2) {
    int next = (baselineMQ2 * 9 + smoke) / 10;
    baselineMQ2 = (next < baselineMQ2) ? next : (baselineMQ2 - 1);
  }
  if (co < baselineMQ135) {
    int next = (baselineMQ135 * 9 + co) / 10;
    baselineMQ135 = (next < baselineMQ135) ? next : (baselineMQ135 - 1);
  }
}

int scaleToUi(int raw, int baseline, int offsetWarn, int offsetDanger,
              int uiBase, int uiWarn, int uiDanger, int uiMax) {
  int delta = raw - baseline;
  if (delta <= 0) {
    int val = uiBase + (delta * uiBase) / offsetWarn;
    return (val < 5) ? 5 : val;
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

void publishSmoke(int smoke, int co) {
  int smokeScaled = scaleToUi(smoke, baselineMQ2, OFFSET_WASPADA_MQ2,
                              OFFSET_BAHAYA_MQ2, 15, 200, 300, 1000);
  int coScaled = scaleToUi(co, baselineMQ135, OFFSET_WASPADA_MQ135,
                           OFFSET_BAHAYA_MQ135, 15, 100, 200, 500);

  StaticJsonDocument<512> doc;
  doc["node_id"]       = NODE_ID;
  doc["smoke_adc"]     = smokeScaled;
  doc["co_adc"]        = coScaled;
  doc["smoke_raw_adc"] = smoke;
  doc["co_raw_adc"]    = co;
  doc["status"]        = statusLabel();
  doc["preheated"]     = true;          // paket hanya dikirim setelah kalibrasi
  doc["uptime_sec"]    = millis() / 1000;
  doc["timestamp"]     = (unsigned long)time(nullptr);
  doc["baseline_mq2"]   = baselineMQ2;
  doc["baseline_mq135"] = baselineMQ135;

  char payload[512];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/smoke", payload, len)) {
    Serial.printf("   -> TX smoke: %s\n", payload);
  } else {
    Serial.println("   -> TX smoke gagal (MQTT terputus?)");
  }
}

void publishClimate(float suhu, float kelembaban) {
  StaticJsonDocument<192> doc;
  doc["node_id"]     = NODE_ID;
  doc["temperature"] = serialized(String(suhu, 1));
  doc["humidity"]    = serialized(String(kelembaban, 1));
  doc["timestamp"]   = (unsigned long)time(nullptr);

  char payload[192];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  if (mqtt.publish("aeroguard/room/climate", payload, len)) {
    Serial.printf("   -> TX climate: %s\n", payload);
  }
}

// ===========================================================================
// 9. SETUP
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard — Device 1 Sensor + Kalibrasi + MQTT ===");

  pinMode(MQ2_PIN, INPUT);
  pinMode(MQ135_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_PUTIH, OUTPUT);
  analogReadResolution(12);

  dht.begin();
  ledTest();

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMqttMessage);
  mqtt.setBufferSize(512);
  mqtt.setKeepAlive(30);
  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  printConfiguredNetworks();
  serviceWifi();   // mulai menyambung di latar, warm-up 60 s memberi waktu

  // --- Fase Warm-up 60 detik (LED putih berkedip pelan) ---
  Serial.println("Memanaskan sensor (warm-up 60 detik)...");
  unsigned long start = millis();
  unsigned long lastBlink = 0;
  bool blink = false;
  while (millis() - start < WARMUP_MS) {
    if (millis() - lastBlink >= 500) {
      lastBlink = millis();
      blink = !blink;
      digitalWrite(LED_PUTIH, blink ? HIGH : LOW);
    }
    serviceWifi();     // jaga koneksi tetap diproses selama warm-up
    delay(10);
  }
  digitalWrite(LED_PUTIH, LOW);

  // --- Auto-baseline: rata-rata 20 sampel udara bersih ---
  long totalMQ2 = 0;
  long totalMQ135 = 0;
  for (int i = 0; i < 20; i++) {
    int r2 = analogRead(MQ2_PIN);
    int r135 = analogRead(MQ135_PIN);
    totalMQ2 += r2;
    totalMQ135 += r135;
    smokeFilter.push(r2);
    coFilter.push(r135);
    delay(50);
  }
  baselineMQ2   = totalMQ2 / 20;
  baselineMQ135 = totalMQ135 / 20;

  Serial.println("Kalibrasi selesai!");
  Serial.printf("   Baseline MQ-2   : %d  (Waspada > %d | Bahaya > %d)\n",
                baselineMQ2,
                baselineMQ2 + OFFSET_WASPADA_MQ2,
                baselineMQ2 + OFFSET_BAHAYA_MQ2);
  Serial.printf("   Baseline MQ-135 : %d  (Waspada > %d | Bahaya > %d)\n",
                baselineMQ135,
                baselineMQ135 + OFFSET_WASPADA_MQ135,
                baselineMQ135 + OFFSET_BAHAYA_MQ135);
  Serial.printf("   WiFi saat ini   : %s\n", wifiStatusName(WiFi.status()));
  Serial.println("===========================================================");

  lastPrint = lastClimate = 0;
}

// ===========================================================================
// 10. LOOP
// ===========================================================================
void loop() {
  serviceWifi();
  connectMqtt();
  mqtt.loop();

  // 1. Baca & haluskan nilai ADC kedua sensor gas
  int smoke = smokeFilter.push(analogRead(MQ2_PIN));
  int co    = coFilter.push(analogRead(MQ135_PIN));

  // 2. Ambang batas dari baseline terkunci
  int batasWaspadaMQ2   = baselineMQ2 + OFFSET_WASPADA_MQ2;
  int batasBahayaMQ2    = baselineMQ2 + OFFSET_BAHAYA_MQ2;
  int batasWaspadaMQ135 = baselineMQ135 + OFFSET_WASPADA_MQ135;
  int batasBahayaMQ135  = baselineMQ135 + OFFSET_BAHAYA_MQ135;

  // 3. Evaluasi status dengan histeresis (tidak diubah)
  if (smoke > batasBahayaMQ2 || co > batasBahayaMQ135) {
    currentState = 2; // BAHAYA
  } else if (currentState == 2 &&
             (smoke > batasBahayaMQ2 - HYSTERESIS || co > batasBahayaMQ135 - HYSTERESIS)) {
    currentState = 2;
  } else if (smoke > batasWaspadaMQ2 || co > batasWaspadaMQ135) {
    currentState = 1; // WASPADA
  } else if (currentState == 1 &&
             (smoke > batasWaspadaMQ2 - HYSTERESIS || co > batasWaspadaMQ135 - HYSTERESIS)) {
    currentState = 1;
  } else {
    currentState = 0; // AMAN
  }

  // 4. Kontrol 3 LED
  if (currentState == 2) {
    setLed(true, false, false);
  } else if (currentState == 1) {
    setLed(false, true, false);
  } else {
    setLed(false, false, true);
  }

  // 5. Tampilkan ke Serial Monitor + publish MQTT setiap 2 detik
  if (millis() - lastPrint >= PRINT_MS) {
    lastPrint = millis();

    if (currentState == 0) {
      updateBaseline(smoke, co);
    }

    float suhu = dht.readTemperature();
    float kelembaban = dht.readHumidity();
    float voltMQ2 = (smoke / 4095.0) * 3.3;
    float voltMQ135 = (co / 4095.0) * 3.3;
    int smokeScaled = scaleToUi(smoke, baselineMQ2, OFFSET_WASPADA_MQ2,
                                OFFSET_BAHAYA_MQ2, 15, 200, 300, 1000);
    int coScaled = scaleToUi(co, baselineMQ135, OFFSET_WASPADA_MQ135,
                             OFFSET_BAHAYA_MQ135, 15, 100, 200, 500);

    if (isnan(suhu) || isnan(kelembaban)) {
      Serial.println("Gagal membaca data dari sensor DHT22!");
    } else {
      Serial.printf("Suhu: %.1f C | Kelembaban: %.1f %%\n", suhu, kelembaban);
    }
    Serial.printf("MQ-2   UI: %d PPM | Raw ADC: %d (%.2f V) [Base: %d] -> %s\n",
                  smokeScaled, smoke, voltMQ2, baselineMQ2,
                  (smoke > batasBahayaMQ2) ? "BAHAYA" :
                  (smoke > batasWaspadaMQ2) ? "WASPADA" : "Aman");
    Serial.printf("MQ-135 UI: %d AQI | Raw ADC: %d (%.2f V) [Base: %d] -> %s\n",
                  coScaled, co, voltMQ135, baselineMQ135,
                  (co > batasBahayaMQ135) ? "BAHAYA" :
                  (co > batasWaspadaMQ135) ? "WASPADA" : "Aman");

    // Status yang benar-benar menggerakkan LED dan dikirim ke MQTT. Berbeda
    // dari baris di atas karena memakai histeresis: keluar dari WASPADA baru
    // terjadi setelah nilai turun di bawah (ambang - HYSTERESIS).
    Serial.printf("Status sistem: %s | keluar WASPADA bila MQ-2 <= %d DAN MQ-135 <= %d\n",
                  statusLabel(),
                  batasWaspadaMQ2 - HYSTERESIS,
                  batasWaspadaMQ135 - HYSTERESIS);

    if (mqtt.connected()) {
      publishSmoke(smoke, co);

      if (!isnan(suhu) && !isnan(kelembaban) &&
          millis() - lastClimate >= CLIMATE_MS) {
        lastClimate = millis();
        publishClimate(suhu, kelembaban);
      }
    }

    Serial.println("-----------------------------------------------------------");
  }

  delay(10);
}
