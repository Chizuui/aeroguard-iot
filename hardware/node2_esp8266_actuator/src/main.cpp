/*
 * AeroGuard Node 2 — Wemos D1 Mini (ESP8266)
 * Sensor  : DHT11 on D2 (GPIO4)
 * Actuator: 1-channel relay on D1 (GPIO5) -> exhaust fan
 *           active buzzer on D0 (GPIO16) -> siren
 * MQTT    : publishes aeroguard/room/climate every 3 s
 *           subscribes aeroguard/room/smoke, .../control/fan, .../control/siren
 *
 * Fail-safe: if MQTT is lost for > 15 s AND temperature > 50 °C, the relay is
 * latched ON locally (independent protection) until the link recovers.
 */
#include <ESP8266WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <DHT.h>

#define PIN_BUZZER D0  // GPIO16
#define PIN_RELAY D1   // GPIO5
#define PIN_DHT D2     // GPIO4
#define DHTTYPE DHT11

// ---- User configuration ----------------------------------------------------
const char* WIFI_SSID = "YOUR_WIFI_SSID";
const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";
const char* MQTT_HOST = "mqtt.chizuui.com";
const uint16_t MQTT_PORT = 1883;
const char* NODE_ID = "ESP8266-ACT-01";
const char* API_BASE_URL = "https://api.chizuui.com";

// ---- Tuning ----------------------------------------------------------------
const unsigned long CLIMATE_MS = 3000;
const unsigned long MQTT_LOST_FAILSAFE_MS = 15000;
const float FAILSAFE_TEMPERATURE_C = 50.0;
const unsigned long SIREN_TEST_MS = 3000;

WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);
DHT dht(PIN_DHT, DHTTYPE);

unsigned long lastClimate = 0;
unsigned long lastMqttAlive = 0;
unsigned long sirenUntil = 0;

bool fanState = false;
bool manualFanOverride = false;
bool sirenState = false;
bool failsafeLatched = false;

void setRelay(bool on) {
  fanState = on;
  // Most 1-channel modules are active-LOW; swap HIGH/LOW if yours is active-HIGH.
  digitalWrite(PIN_RELAY, on ? LOW : HIGH);
}

void setSiren(bool on) {
  sirenState = on;
  digitalWrite(PIN_BUZZER, on ? HIGH : LOW);
}

void publishFanEcho() {
  if (!mqtt.connected()) return;
  StaticJsonDocument<128> doc;
  doc["fan_state"] = fanState;
  doc["siren_state"] = sirenState;
  char payload[128];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  mqtt.publish("aeroguard/room/climate", payload, len);
}

void handleSmoke(const JsonDocument& doc) {
  const char* status = doc["status"] | "";
  if (strcmp(status, "BAHAYA") == 0) {
    manualFanOverride = false;
    setRelay(true);
    setSiren(true);
    publishFanEcho();
  } else if (strcmp(status, "AMAN") == 0 && !manualFanOverride && !failsafeLatched) {
    setRelay(false);
    setSiren(false);
  }
}

void handleFan(const JsonDocument& doc) {
  const char* action = doc["action"] | "";
  if (strcmp(action, "ON") == 0) {
    manualFanOverride = true;
    setRelay(true);
  } else if (strcmp(action, "OFF") == 0) {
    manualFanOverride = true;
    setRelay(false);
  } else if (strcmp(action, "AUTO") == 0) {
    manualFanOverride = false;
  }
  publishFanEcho();
}

void handleSiren(const JsonDocument& doc) {
  const char* action = doc["action"] | "";
  if (strcmp(action, "ON") == 0) {
    setSiren(true);
  } else if (strcmp(action, "OFF") == 0) {
    setSiren(false);
  } else if (strcmp(action, "TEST") == 0) {
    unsigned long duration = doc["duration_sec"] | 3UL;
    duration = constrain(duration, 1UL, 30UL) * 1000UL;
    sirenUntil = millis() + duration;
    setSiren(true);
  }
  publishFanEcho();
}

void onMessage(char* topic, byte* payload, unsigned int length) {
  StaticJsonDocument<256> doc;
  DeserializationError err = deserializeJson(doc, payload, length);
  if (err) {
    Serial.printf("JSON tidak valid di %s: %s\n", topic, err.c_str());
    return;
  }

  if (strcmp(topic, "aeroguard/room/smoke") == 0) {
    handleSmoke(doc);
  } else if (strcmp(topic, "aeroguard/room/control/fan") == 0) {
    handleFan(doc);
  } else if (strcmp(topic, "aeroguard/room/control/siren") == 0) {
    handleSiren(doc);
  }
}

void connectWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 15000) {
    delay(250);
  }
}

void connectMqtt() {
  if (mqtt.connected()) return;
  String clientId = String("aeroguard-") + NODE_ID + "-" + String(ESP.getChipId(), HEX);
  // Last-will makes the broker flag this node offline for the UI.
  if (mqtt.connect(
          clientId.c_str(),
          nullptr,
          nullptr,
          "aeroguard/room/status",
          0,
          false,
          "{\"node_id\":\"" + String(NODE_ID) + "\",\"online\":false}")) {
    mqtt.subscribe("aeroguard/room/smoke");
    mqtt.subscribe("aeroguard/room/control/fan");
    mqtt.subscribe("aeroguard/room/control/siren");
    lastMqttAlive = millis();
    mqtt.publish(
        "aeroguard/room/status",
        ("{\"node_id\":\"" + String(NODE_ID) + "\",\"online\":true}").c_str());
  } else {
    delay(2000);
  }
}

void publishClimate(float t, float h) {
  StaticJsonDocument<224> doc;
  doc["node_id"] = NODE_ID;
  doc["temperature"] = serialized(String(t, 1));
  doc["humidity"] = serialized(String(h, 1));
  doc["fan_state"] = fanState;
  doc["siren_state"] = sirenState;
  doc["timestamp"] = (unsigned long)(time(nullptr));

  char payload[224];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  mqtt.publish("aeroguard/room/climate", payload, len);
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  digitalWrite(PIN_RELAY, HIGH);  // relay off (active-low module)
  digitalWrite(PIN_BUZZER, LOW);

  dht.begin();
  connectWifi();
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMessage);
  mqtt.setBufferSize(384);

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");
  lastMqttAlive = millis();
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) connectWifi();

  if (!mqtt.connected()) {
    connectMqtt();
  } else {
    mqtt.loop();
    lastMqttAlive = millis();
  }

  if (sirenUntil && millis() > sirenUntil) {
    sirenUntil = 0;
    setSiren(false);
  }

  if (millis() - lastClimate >= CLIMATE_MS) {
    lastClimate = millis();
    float t = dht.readTemperature();
    float h = dht.readHumidity();

    if (isnan(t) || isnan(h)) {
      Serial.println("DHT11 gagal dibaca, cek kabel pull-up 10k.");
    } else {
      if (mqtt.connected()) publishClimate(t, h);

      // Local fail-safe when the broker link is gone.
      bool linkLost = !mqtt.connected() && millis() - lastMqttAlive > MQTT_LOST_FAILSAFE_MS;
      if (linkLost && t > FAILSAFE_TEMPERATURE_C) {
        failsafeLatched = true;
        setRelay(true);
        setSiren(true);
        Serial.println("FAIL-SAFE LOKAL: suhu > 50 C tanpa koneksi MQTT.");
      } else if (mqtt.connected() && failsafeLatched) {
        failsafeLatched = false;
        Serial.println("Koneksi pulih, fail-safe dilepas.");
      }
    }
  }

  delay(10);
}
