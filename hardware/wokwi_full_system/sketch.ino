/*
 * AeroGuard Dual-Node Simulation for Wokwi
 * Menggabungkan Node 1 (Sensor Hazard) & Node 2 (Aktuator & Iklim) dalam 1 runtime Wokwi
 * Board: 2x ESP32 WROOM-32D 38-pin (DevKit V1), board = esp32dev
 */
#include <Arduino.h>
#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <DHT.h>

// ---- Pin Node 1 (Sensor & Hazard) ----
#define PIN_MQ2 34
#define PIN_MQ135 35
#define LED_RED 25
#define LED_GREEN 26
#define LED_BLUE 27

// ---- Pin Node 2 (Aktuator & Lingkungan) ----
#define PIN_DHT 4
#define PIN_RELAY 5
#define PIN_BUZZER 16
#define DHTTYPE DHT22

// ---- Konfigurasi Jaringan, Broker MQTT & REST API ----
const char* WIFI_SSID = "Wokwi-GUEST";
const char* WIFI_PASSWORD = "";

// REST API Backend AeroGuard (Domain Publik Cloudflare VM)
const char* API_BASE_URL = "http://YOUR_VPS_IP:3000";

// MQTT Broker Domain Publik AeroGuard (Cloudflare VM)
const char* MQTT_HOST = "YOUR_VPS_IP";   // IP publik server, lihat .env
const uint16_t MQTT_PORT = 1883; // Port 1883 TCP (atau via WSS jika menggunakan TLS client)
const char* CLIENT_ID = "aeroguard-device-01"; // Client ID perangkat IoT

// Topik MQTT (Saluran / Channel ID Komunikasi)
const char* TOPIC_SMOKE = "aeroguard/room/smoke";
const char* TOPIC_CLIMATE = "aeroguard/room/climate";
const char* TOPIC_CONTROL_FAN = "aeroguard/room/control/fan";
const char* TOPIC_CONTROL_SIREN = "aeroguard/room/control/siren";

WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);
DHT dht(PIN_DHT, DHTTYPE);

unsigned long lastSmokePublish = 0;
unsigned long lastClimatePublish = 0;
bool fanState = false;
bool sirenState = false;

void setRgb(uint8_t r, uint8_t g, uint8_t b) {
  analogWrite(LED_RED, r);
  analogWrite(LED_GREEN, g);
  analogWrite(LED_BLUE, b);
}

void setRelay(bool on) {
  fanState = on;
  digitalWrite(PIN_RELAY, on ? LOW : HIGH); // active LOW
}

void setBuzzer(bool on) {
  sirenState = on;
  digitalWrite(PIN_BUZZER, on ? HIGH : LOW);
}

void mqttCallback(char* topic, byte* payload, unsigned int length) {
  char msg[128];
  if (length >= sizeof(msg)) length = sizeof(msg) - 1;
  memcpy(msg, payload, length);
  msg[length] = '\0';

  StaticJsonDocument<256> doc;
  if (deserializeJson(doc, msg)) return;

  if (strcmp(topic, TOPIC_CONTROL_FAN) == 0) {
    const char* action = doc["action"] | "";
    if (strcmp(action, "ON") == 0) setRelay(true);
    else if (strcmp(action, "OFF") == 0) setRelay(false);
  } else if (strcmp(topic, TOPIC_CONTROL_SIREN) == 0) {
    const char* action = doc["action"] | "";
    if (strcmp(action, "ON") == 0 || strcmp(action, "TEST") == 0) {
      setBuzzer(true);
      delay(doc["duration_sec"] | 3 * 1000);
      setBuzzer(false);
    } else if (strcmp(action, "OFF") == 0) {
      setBuzzer(false);
    }
  }
}

void reconnect() {
  while (!mqtt.connected()) {
    Serial.print("Menghubungkan ke MQTT Broker dengan Client ID: ");
    Serial.println(CLIENT_ID);
    if (mqtt.connect(CLIENT_ID)) {
      Serial.println(" Terhubung!");
      mqtt.subscribe(TOPIC_CONTROL_FAN);
      mqtt.subscribe(TOPIC_CONTROL_SIREN);
    } else {
      Serial.print(" Gagal, rc=");
      Serial.print(mqtt.state());
      Serial.println(" Coba lagi dalam 3 detik...");
      delay(3000);
    }
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_RED, OUTPUT);
  pinMode(LED_GREEN, OUTPUT);
  pinMode(LED_BLUE, OUTPUT);
  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  digitalWrite(PIN_RELAY, HIGH); // relay OFF
  digitalWrite(PIN_BUZZER, LOW);  // buzzer OFF
  setRgb(0, 0, 0);

  dht.begin();
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Menghubungkan ke WiFi");
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }
  Serial.println(" WiFi Terhubung!");

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(mqttCallback);
}

void loop() {
  if (!mqtt.connected()) reconnect();
  mqtt.loop();

  unsigned long now = millis();

  // 1. Baca Potensiometer Node 1 (MQ-2 & MQ-135)
  if (now - lastSmokePublish >= 2000) {
    lastSmokePublish = now;
    int rawSmoke = analogRead(PIN_MQ2);
    int rawCo = analogRead(PIN_MQ135);

    // Scaling ADC 12-bit (0-4095) ke perkiraan PPM (0-1000)
    int smokePpm = map(rawSmoke, 0, 4095, 20, 900);
    int coPpm = map(rawCo, 0, 4095, 10, 450);

    String status = "AMAN";
    if (smokePpm >= 300 || coPpm >= 200) {
      status = "BAHAYA";
      setRgb(255, 0, 0); // Merah
      setRelay(true);     // Exhaust otomatis menyala saat bahaya
      setBuzzer(true);    // Sirine darurat aktif
    } else if (smokePpm >= 200 || coPpm >= 100) {
      status = "WASPADA";
      setRgb(255, 165, 0); // Kuning
      setBuzzer(false);
    } else {
      status = "AMAN";
      setRgb(0, 255, 0); // Hijau
      setBuzzer(false);
    }

    StaticJsonDocument<256> smokeDoc;
    smokeDoc["node_id"] = "ESP32-SENS-01";
    smokeDoc["smoke_adc"] = smokePpm;
    smokeDoc["co_adc"] = coPpm;
    smokeDoc["status"] = status;

    char smokePayload[256];
    serializeJson(smokeDoc, smokePayload);
    mqtt.publish("aeroguard/room/smoke", smokePayload);

    Serial.printf("[Node 1] Smoke: %d PPM, CO: %d PPM -> Status: %s\n", smokePpm, coPpm, status.c_str());
  }

  // 2. Baca Sensor Lingkungan Node 2 (DHT22)
  if (now - lastClimatePublish >= 3000) {
    lastClimatePublish = now;
    float temp = dht.readTemperature();
    float hum = dht.readHumidity();

    if (isnan(temp) || isnan(hum)) {
      temp = 28.5;
      hum = 55.0;
    }

    // Fail-safe lokal otomatis jika suhu > 50 °C
    if (temp >= 50.0) {
      setRelay(true);
    }

    StaticJsonDocument<256> climateDoc;
    climateDoc["node_id"] = "ESP32-ACT-01";
    climateDoc["temperature"] = temp;
    climateDoc["humidity"] = hum;
    climateDoc["fan_state"] = fanState ? "ON" : "OFF";
    climateDoc["siren_state"] = sirenState ? "ON" : "OFF";

    char climatePayload[256];
    serializeJson(climateDoc, climatePayload);
    mqtt.publish("aeroguard/room/climate", climatePayload);

    Serial.printf("[Node 2] Suhu: %.1f C, Hum: %.1f %% | Fan: %s, Siren: %s\n",
                  temp, hum, fanState ? "ON" : "OFF", sirenState ? "ON" : "OFF");
  }
}
