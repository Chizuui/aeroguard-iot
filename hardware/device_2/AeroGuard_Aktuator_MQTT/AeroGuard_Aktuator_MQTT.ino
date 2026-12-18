/*
 * AeroGuard — Device 2 (Aktuator Node) + MQTT
 * ============================================
 * Turunan dari sketsa uji relay + buzzer, ditambah konektivitas penuh:
 *
 *   - WiFi station (beberapa SSID, pilih sinyal terkuat yang terlihat)
 *   - MQTT ke broker EMQX dengan Last-Will `aeroguard/room/status`
 *   - Subscribe `aeroguard/room/smoke`          -> AUTO: kipas/sirine ikut status
 *   - Subscribe `aeroguard/room/control/fan`    -> ON / OFF / AUTO
 *   - Subscribe `aeroguard/room/control/siren`  -> ON / OFF / TEST (duration_sec)
 *   - Publish `aeroguard/room/climate`          -> fan_state & siren_state
 *
 * Hardware (sesuai sketsa uji):
 *   Relay kipas  -> GPIO 14  (modul active-LOW)
 *   Buzzer sirine-> GPIO 27
 *
 * DHT22 OPSIONAL: ubah `#define HAS_DHT22 0` menjadi 1 bila sensor suhu dipasang.
 * Tanpa DHT22, node ini tetap mengirim fan_state/siren_state; suhu & kelembaban
 * tetap dipasok Device 1 (pastikan PUBLISH_CLIMATE = true di sana).
 *
 * Library Arduino IDE:
 *   - PubSubClient      (Nick O'Leary)
 *   - ArduinoJson 6.x   (Benoit Blanchon)
 *   - DHT sensor library + Adafruit Unified Sensor  (hanya bila HAS_DHT22)
 *
 * PERINGATAN: koil relay butuh 5 V terpisah dengan GND bersama. Jangan ambil
 * dari pin 5 V board, dan jangan lupa dioda flyback bila modul belum punya.
 */

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>

// ===========================================================================
// 1. KONFIGURASI
// ===========================================================================
struct WifiCred {
  const char* ssid;
  const char* pass;
};

#include "mqtt_secrets.h"   // WIFI_LIST_ENTRIES, MQTT_USER, MQTT_PASS (salin dari mqtt_secrets.example.h, jangan di-commit)

// Daftar jaringan ada di mqtt_secrets.h; ESP32 memilih yang terlihat dengan sinyal terkuat.
WifiCred WIFI_LIST[] = { WIFI_LIST_ENTRIES };
const int WIFI_COUNT = sizeof(WIFI_LIST) / sizeof(WIFI_LIST[0]);

// IP publik VPS (bukan mqtt.chizuui.com — tunnel hanya melayani HTTP/WS).
const char* MQTT_HOST = "20.92.116.74";
const uint16_t MQTT_PORT = 1883;

const char* NODE_ID = "ESP32-ACT-01";

// ===========================================================================
// 2. PIN & PERILAKU RELAY
// ===========================================================================
const int PIN_RELAY  = 14;
const int PIN_BUZZER = 27;
const bool RELAY_ACTIVE_LOW = false;   // modul relay kuning biru: LOW = ON

// Beberapa pemasangan menghasilkan kipas yang bergerak TERBALIK dari status
// logis. Contoh: kabel kipas dipasang di kontak NC (normally closed) sehingga
// kipas menyala justru saat relay mati.
//   false -> kipas di kontak NO  (menyala saat relay aktif)   <- normal
//   true  -> kipas di kontak NC  (menyala saat relay mati)
// Nilai ini HANYA membalik keluaran relay; `fan_state` yang dikirim ke aplikasi
// tetap mengikuti status logis, jadi sakelar di app tidak lagi terbalik.
const bool FAN_OUTPUT_INVERTED = true;

// DHT22 opsional. WAJIB berupa makro (#define), bukan const bool, karena
// dipakai oleh #if untuk memilih apakah library DHT ikut dikompilasi.
#define HAS_DHT22 0     // ubah ke 1 bila sensor suhu dipasang di GPIO 4
const int PIN_DHT = 4;
#define DHTTYPE DHT22

// ===========================================================================
// 3. TUNING
// ===========================================================================
const unsigned long CLIMATE_MS          = 3000;   // heartbeat state ke broker
const unsigned long MQTT_LOST_FAILSAFE_MS = 15000;
const unsigned long WIFI_TIMEOUT        = 20000;
const unsigned long WIFI_RETRY_MS       = 15000;

// ===========================================================================
// 4. STATE
// ===========================================================================
WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

#if HAS_DHT22
#include <DHT.h>
DHT dht(PIN_DHT, DHTTYPE);
#endif

bool fanState = false;

// Pola sirine: mati, nyala terus, atau putus-putus untuk peringatan WASPADA.
enum SirenMode { SIREN_OFF, SIREN_CONT, SIREN_PULSE };
SirenMode sirenMode = SIREN_OFF;
bool sirenState = false;   // true bila sirine sedang aktif (dikirim ke aplikasi)
bool buzzerOn = false;
unsigned long lastPulse = 0;

// Cadence bunyi putus-putus saat WASPADA.
const unsigned long PULSE_ON_MS  = 300;
const unsigned long PULSE_OFF_MS = 1200;
bool manualFanOverride = false;   // true setelah perintah ON/OFF manual
bool failsafeLatched = false;
char lastHazard[8] = "AMAN";

unsigned long sirenUntil = 0;
unsigned long lastClimate = 0;
unsigned long lastMqttAlive = 0;

bool wifiAttempting = false;
unsigned long wifiAttemptStart = 0;
unsigned long lastWifiTry = 0;
int activeNetwork = -1;

// ===========================================================================
// 5. RELAY & SIRINE
// ===========================================================================
void relay(bool on) {
  digitalWrite(PIN_RELAY, (on == RELAY_ACTIVE_LOW) ? LOW : HIGH);
}

void setFan(bool on) {
  fanState = on;                       // status logis (dikirim ke aplikasi)
  relay(FAN_OUTPUT_INVERTED ? !on : on); // keluaran listrik menyesuaikan wiring
  Serial.printf("  Kipas -> %s (relay %s)\n",
                on ? "ON" : "OFF",
                (FAN_OUTPUT_INVERTED ? !on : on) ? "aktif" : "mati");
}

void setSirenMode(SirenMode mode) {
  if (sirenMode == mode) return;
  sirenMode = mode;
  sirenState = (mode != SIREN_OFF);

  if (mode == SIREN_OFF) {
    buzzerOn = false;
    digitalWrite(PIN_BUZZER, LOW);
    Serial.println("  Sirine -> OFF");
  } else if (mode == SIREN_CONT) {
    buzzerOn = true;
    digitalWrite(PIN_BUZZER, HIGH);
    Serial.println("  Sirine -> ON (terus)");
  } else {
    buzzerOn = true;
    lastPulse = millis();
    digitalWrite(PIN_BUZZER, HIGH);
    Serial.println("  Sirine -> ON (putus-putus)");
  }
}

/** Dipanggil terus di loop; hanya bekerja saat mode putus-putus. */
void serviceSirenPulse() {
  if (sirenMode != SIREN_PULSE) return;
  unsigned long interval = buzzerOn ? PULSE_ON_MS : PULSE_OFF_MS;
  if (millis() - lastPulse >= interval) {
    lastPulse = millis();
    buzzerOn = !buzzerOn;
    digitalWrite(PIN_BUZZER, buzzerOn ? HIGH : LOW);
  }
}

/** Uji saat boot: kipas menyala sebentar (mengikuti status logis), lalu bip. */
void selfTest() {
  Serial.println("Self-test: kipas + buzzer");
  setFan(true);  delay(700);
  setFan(false);
  digitalWrite(PIN_BUZZER, HIGH); delay(150);
  digitalWrite(PIN_BUZZER, LOW);
}

// ===========================================================================
// 6. WiFi — pilih jaringan terkuat yang terlihat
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
      // Cetak juga yang tidak dikenal agar ejaan SSID bisa dibandingkan.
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

/** Cetak SSID yang benar-benar ikut terkompilasi (membuktikan file sudah di-upload). */
void printConfiguredNetworks() {
  Serial.printf("WIFI_LIST terkompilasi (%d entri):\n", WIFI_COUNT);
  for (int k = 0; k < WIFI_COUNT; k++) {
    Serial.printf("  %d) \"%s\"  (sandi %d karakter)\n",
                  k + 1,
                  WIFI_LIST[k].ssid,
                  (int)strlen(WIFI_LIST[k].pass));
  }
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
// 7. PUBLISH
// ===========================================================================
void publishClimate() {
  if (!mqtt.connected()) return;

  StaticJsonDocument<256> doc;
  doc["node_id"] = NODE_ID;
  doc["fan_state"] = fanState;
  doc["siren_state"] = sirenState;
  doc["mode"] = manualFanOverride ? "manual" : "auto";

#if HAS_DHT22
  float t = dht.readTemperature();
  float h = dht.readHumidity();
  if (!isnan(t) && !isnan(h)) {
    doc["temperature"] = serialized(String(t, 1));
    doc["humidity"] = serialized(String(h, 1));
  }
#endif

  doc["timestamp"] = (unsigned long)time(nullptr);

  char payload[256];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  mqtt.publish("aeroguard/room/climate", payload, len);
}

void publishStatus(bool online) {
  if (!mqtt.connected()) return;
  StaticJsonDocument<96> doc;
  doc["node_id"] = NODE_ID;
  doc["online"] = online;
  char payload[96];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  mqtt.publish("aeroguard/room/status", payload, len);
}

// ===========================================================================
// 8. HANDLER PERINTAH
// ===========================================================================
void applyHazard(const char* status) {
  // Sensor Device 1 bermasalah: alarm BAHAYA yang sedang berjalan tidak boleh diturunkan
  // (sensor bisa hilang justru saat kebakaran); selain itu diperlakukan seperti WASPADA.
  if (strcmp(status, "SENSOR_ERROR") == 0) {
    if (strcmp(lastHazard, "BAHAYA") == 0) return;
    status = "WASPADA";
  }

  bool entering = strcmp(lastHazard, status) != 0;

  strncpy(lastHazard, status, sizeof(lastHazard) - 1);
  lastHazard[sizeof(lastHazard) - 1] = '\0';

  if (strcmp(status, "BAHAYA") == 0) {
    // Bahaya mengalahkan override manual: kipas & sirine wajib nyala.
    manualFanOverride = false;
    if (!fanState) setFan(true);
    setSirenMode(SIREN_CONT);
    if (entering) publishClimate();
  } else if (strcmp(status, "WASPADA") == 0) {
    // Waspada = peringatan dini: hanya buzzer yang berbunyi, kipas tetap mati
    // (kecuali sedang di-override manual oleh admin).
    if (!manualFanOverride && fanState) setFan(false);
    setSirenMode(SIREN_PULSE);
    if (entering) publishClimate();
  } else if (strcmp(status, "AMAN") == 0 && !failsafeLatched) {
    // Override manual hanya berlaku untuk KIPAS; sirine tetap harus mati saat AMAN
    // (dulu ikut tertahan, sehingga WASPADA -> AMAN tidak mematikan buzzer).
    if (!manualFanOverride && fanState) setFan(false);
    setSirenMode(SIREN_OFF);
    if (entering) publishClimate();
  }
}

void handleFan(const JsonDocument& doc) {
  const char* action = doc["action"] | "";
  if (strcmp(action, "ON") == 0) {
    manualFanOverride = true;
    setFan(true);
  } else if (strcmp(action, "OFF") == 0) {
    manualFanOverride = true;
    setFan(false);
  } else if (strcmp(action, "AUTO") == 0) {
    manualFanOverride = false;
    setFan(strcmp(lastHazard, "BAHAYA") == 0);
    Serial.println("  Mode AUTO: kipas mengikuti status bahaya");
  } else {
    Serial.printf("  Perintah fan tidak dikenal: \"%s\"\n", action);
    return;
  }
  publishClimate();
}

void handleSiren(const JsonDocument& doc) {
  const char* action = doc["action"] | "";
  if (strcmp(action, "ON") == 0) {
    sirenUntil = 0;
    setSirenMode(SIREN_CONT);
  } else if (strcmp(action, "OFF") == 0) {
    sirenUntil = 0;
    setSirenMode(SIREN_OFF);
  } else if (strcmp(action, "TEST") == 0) {
    unsigned long duration = doc["duration_sec"] | 3UL;
    duration = constrain(duration, 1UL, 30UL);
    sirenUntil = millis() + duration * 1000UL;
    setSirenMode(SIREN_CONT);
    Serial.printf("  Uji sirine %lu detik\n", duration);
  } else {
    Serial.printf("  Perintah siren tidak dikenal: \"%s\"\n", action);
    return;
  }
  publishClimate();
}

void onMessage(char* topic, byte* payload, unsigned int length) {
  // Payload smoke dari Device 1 kini ~13 field (+ salinan string); 256 byte kurang
  // -> NoMemory -> status AMAN diabaikan dan buzzer tidak pernah dimatikan.
  StaticJsonDocument<768> doc;
  DeserializationError err = deserializeJson(doc, payload, length);
  if (err) {
    Serial.printf("JSON tidak valid di %s: %s\n", topic, err.c_str());
    return;
  }

  Serial.printf("<< %s\n", topic);

  if (strcmp(topic, "aeroguard/room/smoke") == 0) {
    const char* status = doc["status"] | "";
    if (status[0] != '\0') applyHazard(status);
  } else if (strcmp(topic, "aeroguard/room/control/fan") == 0) {
    handleFan(doc);
  } else if (strcmp(topic, "aeroguard/room/control/siren") == 0) {
    handleSiren(doc);
  }
}

// ===========================================================================
// 9. MQTT
// ===========================================================================
void connectMqtt() {
  if (mqtt.connected()) return;
  if (WiFi.status() != WL_CONNECTED) return;

  static unsigned long lastTry = 0;
  if (lastTry != 0 && millis() - lastTry < 5000) return;
  lastTry = millis();

  String clientId = String("aeroguard-act-") + String((uint32_t)ESP.getEfuseMac(), HEX);
  String will = String("{\"node_id\":\"") + NODE_ID + "\",\"online\":false}";

  Serial.printf("Menghubungkan MQTT %s:%u ...\n", MQTT_HOST, MQTT_PORT);

  // Last-Will: broker menandai node offline bila koneksi putus mendadak.
  if (mqtt.connect(clientId.c_str(), MQTT_USER, MQTT_PASS,
                   "aeroguard/room/status", 0, false, will.c_str())) {
    mqtt.subscribe("aeroguard/room/smoke");
    mqtt.subscribe("aeroguard/room/control/fan");
    mqtt.subscribe("aeroguard/room/control/siren");
    lastMqttAlive = millis();
    publishStatus(true);
    publishClimate();
    Serial.println("MQTT terhubung, subscribe smoke + control/fan + control/siren");
  } else {
    Serial.printf("MQTT gagal (state=%d)\n", mqtt.state());
  }
}

// ===========================================================================
// 10. SETUP
// ===========================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== AeroGuard Device 2 — Aktuator + MQTT ===");

  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);

  Serial.printf("Mode kipas: %s\n",
                FAN_OUTPUT_INVERTED ? "NC (menyala saat relay mati)"
                                    : "NO (menyala saat relay aktif)");

  setFan(false);                      // kipas mati sesuai status logis
  digitalWrite(PIN_BUZZER, LOW);
  selfTest();
  setFan(false);                      // kembalikan ke kondisi mati setelah uji relay

#if HAS_DHT22
  dht.begin();
#endif

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMessage);
  mqtt.setBufferSize(768);
  mqtt.setKeepAlive(30);

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");

  printConfiguredNetworks();
  serviceWifi();
  lastMqttAlive = millis();
}

// ===========================================================================
// 11. LOOP
// ===========================================================================
void loop() {
  serviceWifi();
  connectMqtt();
  if (mqtt.connected()) {
    mqtt.loop();
    lastMqttAlive = millis();
  }

  // --- Sirine uji waktu habis: kembali sesuai status terakhir ---
  if (sirenUntil != 0 && millis() > sirenUntil) {
    sirenUntil = 0;
    if (strcmp(lastHazard, "BAHAYA") == 0) setSirenMode(SIREN_CONT);
    else if (strcmp(lastHazard, "WASPADA") == 0) setSirenMode(SIREN_PULSE);
    else setSirenMode(SIREN_OFF);
    publishClimate();
  }

  // --- Pola bunyi putus-putus saat WASPADA ---
  serviceSirenPulse();

  // --- Fail-safe lokal: broker hilang tapi status terakhir BAHAYA ---
  bool linkLost = !mqtt.connected() &&
                  (millis() - lastMqttAlive > MQTT_LOST_FAILSAFE_MS);
  if (linkLost && strcmp(lastHazard, "BAHAYA") == 0 && !failsafeLatched) {
    failsafeLatched = true;
    setFan(true);
    setSirenMode(SIREN_CONT);
    Serial.println("FAIL-SAFE: MQTT hilang saat BAHAYA, kipas & sirine dinyalakan.");
  } else if (mqtt.connected() && failsafeLatched) {
    failsafeLatched = false;
    Serial.println("Koneksi pulih, fail-safe dilepas.");
  }

  // --- Heartbeat state ke broker ---
  if (millis() - lastClimate >= CLIMATE_MS) {
    lastClimate = millis();
    publishClimate();
  }

  delay(10);
}
