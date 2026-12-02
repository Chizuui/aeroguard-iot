/*
 * AeroGuard — Device 1 (Sensor Node) + Kalibrasi Otomatis + MQTT
 * =============================================================
 * Board: ESP32 DevKitC V4 (WROOM-32D)
 * Hardware:
 *   MQ-2          -> GPIO 34   (ADC1)
 *   Flame Sensor  -> GPIO 35   (ADC1, IR active-LOW AO/DO)
 *   DHT22         -> GPIO 4
 *   LED merah     -> GPIO 25
 *   LED kuning    -> GPIO 26
 *   LED putih     -> GPIO 27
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
// 1. KONFIGURASI — PASTIKAN SSID & PASSWORD SESUAI
// ===========================================================================
const char* WIFI_SSID     = "Garimon 4G";
const char* WIFI_PASSWORD = "chizui03";

// IP publik VPS (TCP 1883 langsung ke IP, bukan lewat Cloudflare Tunnel)
const char*    MQTT_HOST  = "20.92.116.74";
const uint16_t MQTT_PORT  = 1883;
#include "mqtt_secrets.h"   // MQTT_USER / MQTT_PASS (salin dari mqtt_secrets.example.h, jangan di-commit)

const char* NODE_ID = "ESP32-SENS-01";

// Set `false` bila Node 2 (aktuator) juga online dan mempublikasikan `climate`
const bool PUBLISH_CLIMATE = true;

// ===========================================================================
// 2. PIN HARDWARE
// ===========================================================================
#define MQ2_PIN     34
#define FLAME_PIN   35
#define DHTPIN      4
#define DHTTYPE     DHT22

#define LED_MERAH   25
#define LED_KUNING  26
#define LED_PUTIH   27

// ===========================================================================
// 3. KALIBRASI & THRESHOLD
// ===========================================================================
// Offset di atas baseline udara bersih (satuan ADC 12-bit). Lebih kecil = lebih sensitif,
// deteksi dari jarak lebih jauh. Skenario uji: gas korek (tanpa api). Turunkan lagi bila
// kurang jauh, naikkan bila sering alarm palsu. Sebelumnya 350 / 1000.
const int OFFSET_WASPADA_MQ2 = 150;
const int OFFSET_BAHAYA_MQ2  = 600;
const int FLAME_WASPADA_PCT  = 30;
const int FLAME_BAHAYA_PCT   = 60;
const int FLAME_NOISE_MARGIN = 25;     // Abaikan fluktuasi noise <= 8 poin ADC
const int FLAME_FULL_DROP    = 3500;  // Penurunan ADC untuk mencapai 100%
const int FLAME_HYSTERESIS   = 12;    // TAMBAH BARU: jeda turun status

// MQ-2 ADC -> ppm. Kurva LPG datasheet digambar log10(Rs/R0) terhadap log10(ppm):
//   log10(Rs/R0) = M * log10(ppm) + B     (titik acuan 200 ppm -> Rs/R0 = 1,62)
// sehingga dibalik:  log10(ppm) = (log10(Rs/R0) - B) / M
// R0 = Rs udara bersih / 9,8 (di udara bersih Rs/R0 MQ-2 ~ 9,8 menurut datasheet).
const float MQ2_RL_KOHM = 5.0f;   // resistor beban di modul MQ-2 (cek silk modul)
const float MQ2_VC      = 5.0f;   // tegangan rangkaian sensor
const float ADC_VREF    = 3.3f;   // ADC ESP32 maks ~3.3 V
const float MQ2_M       = -0.47f;
const float MQ2_B       = 1.291f;  // = 0,21 - M * log10(200)
const float MQ2_CLEAN_RATIO = 9.8f; // Rs/R0 di udara bersih (datasheet)

const unsigned long WARMUP_MS     = 60000;
const unsigned long PUBLISH_MS    = 2000;
const unsigned long CLIMATE_MS    = 3000;
const unsigned long WIFI_TIMEOUT  = 20000;
const unsigned long WIFI_RETRY_MS = 10000;
const int FILTER_SAMPLES          = 15;

// ===========================================================================
// 4. STATE & FILTER
// ===========================================================================
DHT dht(DHTPIN, DHTTYPE);
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

int baselineMQ2   = 0;
int baselineFlame = 4095;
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

// Harus di sini (sebelum fungsi pertama): Arduino IDE membuat prototipe otomatis di atas file.
struct Held { int level = 0; unsigned long lowSince = 0; };

MovingAverage smokeFilter;
MovingAverage flameFilter;

unsigned long lastSmoke   = 0;
unsigned long lastClimate = 0;

// WiFi state machine (non-blocking)
bool wifiAttempting = false;
bool wifiScanned    = false;
unsigned long wifiAttemptStart = 0;
unsigned long lastWifiTry      = 0;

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
// 6. WIFI (NON-BLOCKING + DIAGNOSTIK WROOM-32D)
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
// 7. MQTT
// ===========================================================================
void recalibrateBaseline() {
  long totalMQ2 = 0;
  long totalFlame = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2   += analogRead(MQ2_PIN);
    totalFlame += analogRead(FLAME_PIN);
    delay(50);
  }
  baselineMQ2   = totalMQ2 / 10;
  baselineFlame = totalFlame / 10;
  Serial.printf("[CALIBRATE] Baseline baru -> MQ-2: %d | Flame: %d\n",
                baselineMQ2, baselineFlame);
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

  if (mqtt.connect(clientId.c_str(), MQTT_USER, MQTT_PASS)) {
    Serial.println("MQTT terhubung.");
    mqtt.subscribe("aeroguard/room/control/calibrate");
  } else {
    Serial.printf("MQTT gagal (state=%d)\n", mqtt.state());
  }
}

// ===========================================================================
// 8. KLASIFIKASI & SKALA
// ===========================================================================
int flameToPercent(int raw) {
  int drop = baselineFlame - raw;
  if (drop <= FLAME_NOISE_MARGIN) return 0;

  int fullDrop = min(FLAME_FULL_DROP, max(100, baselineFlame - 150));
  float ratio = constrain((float)drop / (float)fullDrop, 0.0f, 1.0f);
  return (int)roundf(sqrtf(ratio) * 100.0f);
}

// R0 = Rs saat udara bersih (baseline). Di atas baseline -> ppm dari kurva.
// ponytail: R0 mengikuti baseline otomatis; ceiling: drift sensor, tambah kalibrasi manual bila perlu.
float mq2Resistance(int raw) {
  float v = raw * ADC_VREF / 4095.0f;
  if (v < 0.01f) v = 0.01f;
  return MQ2_RL_KOHM * (MQ2_VC - v) / v;
}

int mq2AdcToPpm(int raw, int baseline) {
  if (raw <= baseline || baseline <= 0) return 0;  // di bawah/sama baseline dianggap 0 ppm
  float r0 = mq2Resistance(baseline) / MQ2_CLEAN_RATIO;
  float ratio = mq2Resistance(raw) / r0;
  float ppm = powf(10.0f, (log10f(ratio) - MQ2_B) / MQ2_M);
  return (int)constrain(ppm, 0.0f, 10000.0f);
}

// --- Fusi 3 sensor -------------------------------------------------------
// Tiap sensor (MQ-2, Flame, DHT22) menilai levelnya sendiri: 0 aman, 1 curiga, 2 kuat.
// Level naik langsung, turun satu tingkat hanya bila nilai lebih rendah bertahan HOLD_MS.
// Gabungan: ada level 2, ATAU >= 2 sensor level 1 (saling menguatkan) -> BAHAYA;
// satu sensor level 1 -> WASPADA; selain itu AMAN. Status tertinggi menang.
const unsigned long HOLD_MS   = 5000;
const unsigned long TEMP_MS   = 2000;    // DHT22 minimal 2 detik antar bacaan
const int   TEMP_WINDOW       = 30;      // 30 sampel x 2 detik = 60 detik
const float TEMP_RISE_WASPADA = 5.0f;    // naik >= 5 C dibanding titik terendah 60 detik terakhir
const float TEMP_ABS_BAHAYA   = 55.0f;
const float TEMP_GLITCH_JUMP  = 10.0f;   // lompatan tak wajar antar sampel -> diabaikan
const int   TEMP_CONFIRM      = 3;       // bacaan berturut-turut sebelum level suhu naik
const int   SMOKE_HYST        = 50;      // ADC; ambang turun lebih rendah dari ambang naik

Held heldSmoke, heldFlame, heldTemp;

float tempHist[TEMP_WINDOW];
int tempCount = 0, tempIdx = 0, tempHits = 0, tempGlitch = 0, tempRaw = 0;
float lastSuhu = NAN, lastHum = NAN;
unsigned long lastTempRead = 0;
char triggerStr[24] = "";

int applyHold(Held& h, int raw) {
  if (raw >= h.level) { h.level = raw; h.lowSince = 0; return h.level; }
  if (h.lowSince == 0) h.lowSince = millis();
  if (millis() - h.lowSince >= HOLD_MS) { h.level--; h.lowSince = 0; }
  return h.level;
}

int levelOf(int v, int warn, int danger, int held, int hyst) {
  if (v >= (held >= 2 ? danger - hyst : danger)) return 2;
  if (v >= (held >= 1 ? warn - hyst : warn))     return 1;
  return 0;
}

// Dipanggil tiap TEMP_MS. Bacaan NaN / lompatan tak wajar tidak mengubah level.
void updateTemp(float suhu) {
  if (isnan(suhu)) return;
  if (tempCount > 0) {
    float prev = tempHist[(tempIdx + TEMP_WINDOW - 1) % TEMP_WINDOW];
    if (fabsf(suhu - prev) > TEMP_GLITCH_JUMP && ++tempGlitch < 3) return;
  }
  tempGlitch = 0;
  tempHist[tempIdx] = suhu;
  tempIdx = (tempIdx + 1) % TEMP_WINDOW;
  if (tempCount < TEMP_WINDOW) tempCount++;

  float low = suhu;
  for (int i = 0; i < tempCount; i++) low = min(low, tempHist[i]);

  int lvl = 0;
  if (suhu >= TEMP_ABS_BAHAYA)                lvl = 2;
  else if (suhu - low >= TEMP_RISE_WASPADA)   lvl = 1;
  tempHits = (lvl > 0) ? tempHits + 1 : 0;
  tempRaw  = (tempHits >= TEMP_CONFIRM) ? lvl : 0;
}

const char* classify(int smoke, int flamePct) {
  int ls = applyHold(heldSmoke, levelOf(smoke - baselineMQ2, OFFSET_WASPADA_MQ2,
                                        OFFSET_BAHAYA_MQ2, heldSmoke.level, SMOKE_HYST));
  int lf = applyHold(heldFlame, levelOf(flamePct, FLAME_WASPADA_PCT,
                                        FLAME_BAHAYA_PCT, heldFlame.level, FLAME_HYSTERESIS));
  int lt = applyHold(heldTemp, tempRaw);

  triggerStr[0] = '\0';
  if (ls > 0) strlcat(triggerStr, "MQ2", sizeof(triggerStr));
  if (lf > 0) strlcat(triggerStr, triggerStr[0] ? "+FLAME" : "FLAME", sizeof(triggerStr));
  if (lt > 0) strlcat(triggerStr, triggerStr[0] ? "+SUHU" : "SUHU", sizeof(triggerStr));

  int active = (ls > 0) + (lf > 0) + (lt > 0);
  if (ls == 2 || lf == 2 || lt == 2 || active >= 2) return "BAHAYA";
  if (active == 1) return "WASPADA";
  return "AMAN";
}

void updateBaseline(int smoke) {
  if (smoke < baselineMQ2) {
    int next = (baselineMQ2 * 9 + smoke) / 10;
    baselineMQ2 = (next < baselineMQ2) ? next : (baselineMQ2 - 1);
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

// ===========================================================================
// 9. PUBLISH
// ===========================================================================
void publishSmoke(int smoke, int flameRaw, int flamePct, const char* status) {
  int smokeScaled = scaleToUi(smoke, baselineMQ2, OFFSET_WASPADA_MQ2,
                              OFFSET_BAHAYA_MQ2, 15, 200, 300, 1000);

#if ARDUINOJSON_VERSION_MAJOR >= 7
  JsonDocument doc;
#else
  StaticJsonDocument<512> doc;
#endif
  doc["node_id"]        = NODE_ID;
  doc["smoke_adc"]      = smokeScaled;
  doc["co_adc"]         = flamePct; // dipertahankan untuk kompatibilitas DB/backend
  doc["flame_pct"]      = flamePct;
  doc["flame_detected"] = (flamePct >= FLAME_BAHAYA_PCT);
  doc["flame_raw_adc"]  = flameRaw;
  doc["smoke_raw_adc"]  = smoke;
  doc["smoke_ppm"]      = mq2AdcToPpm(smoke, baselineMQ2);
  doc["status"]         = status;
  doc["trigger"]        = triggerStr;   // sensor penyebab, mis. "MQ2+SUHU"
  doc["preheated"]      = preheated;
  doc["uptime_sec"]     = millis() / 1000;
  doc["timestamp"]      = (unsigned long)time(nullptr);
  doc["baseline_mq2"]   = baselineMQ2;

  char payload[512];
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
// 10. SETUP
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard Device 1 — MQ-2 + Flame Sensor + MQTT ===");

  pinMode(MQ2_PIN, INPUT);
  pinMode(FLAME_PIN, INPUT);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_PUTIH, OUTPUT);
  analogReadResolution(12);

  dht.begin();
  ledTest();

  // Log kode alasan spesifik jika WiFi gagal/putus saat mencoba konek
  WiFi.onEvent([](WiFiEvent_t event, WiFiEventInfo_t info) {
    if (wifiAttempting) {
      Serial.printf("  [WiFi Detail] Putus, reason=%d\n", info.wifi_sta_disconnected.reason);
    }
  }, ARDUINO_EVENT_WIFI_STA_DISCONNECTED);

  // Mulai koneksi WiFi & sinkronisasi NTP
  serviceWifi();
  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  // --- Pemanasan MQ-2: LED putih berkedip pelan ---
  Serial.println("Memanaskan sensor MQ-2 (warm-up 60 detik)...");
  unsigned long start = millis();
  unsigned long lastBlink = 0;
  bool blink = false;
  while (millis() - start < WARMUP_MS) {
    serviceWifi();
    if (millis() - lastBlink >= 500) {
      lastBlink = millis();
      blink = !blink;
      digitalWrite(LED_PUTIH, blink ? HIGH : LOW);
    }
    delay(10);
  }
  digitalWrite(LED_PUTIH, LOW);

  // --- Auto-baseline MQ-2 & Flame: rata-rata 10 sampel udara bersih ---
  long totalMQ2 = 0;
  long totalFlame = 0;
  for (int i = 0; i < 10; i++) {
    totalMQ2   += analogRead(MQ2_PIN);
    totalFlame += analogRead(FLAME_PIN);
    delay(100);
  }
  baselineMQ2   = totalMQ2 / 10;
  baselineFlame = totalFlame / 10;

  Serial.println("Kalibrasi selesai.");
  Serial.printf("  Baseline MQ-2   : %d  (waspada > %d, bahaya > %d)\n",
                baselineMQ2,
                baselineMQ2 + OFFSET_WASPADA_MQ2,
                baselineMQ2 + OFFSET_BAHAYA_MQ2);
  Serial.printf("  Baseline Flame  : %d  (GPIO %d, waspada >= %d%%, bahaya >= %d%%)\n",
                baselineFlame, FLAME_PIN, FLAME_WASPADA_PCT, FLAME_BAHAYA_PCT);
  Serial.printf("  WiFi saat ini   : %s\n", wifiStatusName(WiFi.status()));

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMqttMessage);
  mqtt.setBufferSize(512);
  mqtt.setKeepAlive(30);

  preheated = true;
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
  int flameRaw = flameFilter.push(analogRead(FLAME_PIN));
  int smoke    = smokeFilter.push(mq2Raw);
  int flamePct = flameToPercent(flameRaw);

  // --- DHT22 (sensor panas): dibaca tiap TEMP_MS, ikut menentukan status ---
  if (millis() - lastTempRead >= TEMP_MS) {
    lastTempRead = millis();
    lastSuhu = dht.readTemperature();
    lastHum  = dht.readHumidity();
    updateTemp(lastSuhu);
  }
  const char* status = classify(smoke, flamePct);

  // --- LED mengikuti status ---
  if (strcmp(status, "BAHAYA") == 0) {
    setLed(true, false, false);
  } else if (strcmp(status, "WASPADA") == 0) {
    setLed(false, true, false);
  } else {
    setLed(false, false, true);
  }

  // --- Publish smoke tiap 2 detik, atau segera saat status berubah ---
  static const char* lastStatus = "";
  if (millis() - lastSmoke >= PUBLISH_MS || strcmp(status, lastStatus) != 0) {
    lastStatus = status;
    lastSmoke = millis();

    if (strcmp(status, "AMAN") == 0) {
      updateBaseline(smoke);
    }

    int smokeScaled = scaleToUi(smoke, baselineMQ2, OFFSET_WASPADA_MQ2,
                                OFFSET_BAHAYA_MQ2, 15, 200, 300, 1000);

    float suhu = lastSuhu;
    float kelembaban = lastHum;

    Serial.printf("[%lus] MQ-2 %d PPM (raw %d, base %d)  Flame %d%% (raw %d, base %d)  -> %s",
                  millis() / 1000, smokeScaled, smoke, baselineMQ2,
                  flamePct, flameRaw, baselineFlame, status);
    if (!isnan(suhu) && !isnan(kelembaban)) {
      Serial.printf("  | %.1f C %.1f %%", suhu, kelembaban);
    } else {
      Serial.print("  | DHT22 gagal dibaca");
    }
    Serial.println();

    if (mqtt.connected()) {
      publishSmoke(smoke, flameRaw, flamePct, status);

      if (PUBLISH_CLIMATE && !isnan(suhu) && !isnan(kelembaban) &&
          millis() - lastClimate >= CLIMATE_MS) {
        lastClimate = millis();
        publishClimate(suhu, kelembaban);
      }
    }
  }

  delay(10);
}