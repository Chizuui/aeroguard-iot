/*
 * AeroGuard Node 1 — ESP32 WROOM-32D 38-pin DevKit V1
 * Sensors : MQ-2 (GPIO34/ADC1), MQ-135 (GPIO35/ADC1)
 * Actuator: RGB LED common cathode (R=25, G=26, B=27)
 * MQTT    : publishes aeroguard/room/smoke every 2 s
 *
 * Wiring notes:
 *  - MQ sensors 5 V heater supply MUST come from external 5 V 2 A supply with
 *    common ground. Do not power them from the ESP32 3V3 pin.
 *  - MQ analog outputs exceed 3.3 V on a fresh sensor: use a 2:1 divider
 *    (10k/10k) before GPIO34/35 to protect the ADC.
 */
#include <Arduino.h>
#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>

#define PIN_MQ2 34
#define PIN_MQ135 35
#define LED_RED 25
#define LED_GREEN 26
#define LED_BLUE 27

// ---- User configuration ----------------------------------------------------
const char* WIFI_SSID = "YOUR_WIFI_SSID";
const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";
const char* MQTT_HOST = "YOUR_VPS_IP";   // IP publik server, lihat .env
const uint16_t MQTT_PORT = 1883;
const char* NODE_ID = "ESP32-SENS-01";
const char* API_BASE_URL = "http://YOUR_VPS_IP:3000";

// ---- Tuning ----------------------------------------------------------------
const unsigned long PREHEAT_MS = 20000;      // MQ heater warm-up
const unsigned long PUBLISH_MS = 2000;       // telemetry period
const int FILTER_SAMPLES = 10;               // moving-average window
const int SMOKE_WARN = 800;
const int SMOKE_DANGER = 1600;
const int CO_WARN = 700;
const int CO_DANGER = 1300;

WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

unsigned long bootTime = 0;
unsigned long lastPublish = 0;
bool preheated = false;
int smokeBuf[FILTER_SAMPLES];
int coBuf[FILTER_SAMPLES];
int filterIndex = 0;
int filterFilled = 0;

void setLed(bool r, bool g, bool b) {
  digitalWrite(LED_RED, r ? HIGH : LOW);
  digitalWrite(LED_GREEN, g ? HIGH : LOW);
  digitalWrite(LED_BLUE, b ? HIGH : LOW);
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
  setLed(false, false, true);  // blue = connecting
  String clientId = String("aeroguard-") + NODE_ID + "-" + String((uint32_t)ESP.getEfuseMac(), HEX);
  if (mqtt.connect(clientId.c_str())) {
    setLed(false, true, false);  // green = online
  } else {
    delay(2000);  // non-blocking enough: retried from loop()
  }
}

int pushAndAverage(int* buf, int value) {
  buf[filterIndex] = value;
  if (filterFilled < FILTER_SAMPLES) filterFilled++;
  filterIndex = (filterIndex + 1) % FILTER_SAMPLES;
  long sum = 0;
  for (int i = 0; i < filterFilled; i++) sum += buf[i];
  return (int)(sum / filterFilled);
}

const char* classify(int smoke, int co) {
  if (smoke > SMOKE_DANGER || co > CO_DANGER) return "BAHAYA";
  if (smoke > SMOKE_WARN || co > CO_WARN) return "WASPADA";
  return "AMAN";
}

void publishTelemetry() {
  int smokeRaw = analogRead(PIN_MQ2);
  int coRaw = analogRead(PIN_MQ135);
  int smoke = pushAndAverage(smokeBuf, smokeRaw);
  int co = pushAndAverage(coBuf, coRaw);
  const char* status = classify(smoke, co);

  if (strcmp(status, "BAHAYA") == 0) setLed(true, false, false);
  else if (strcmp(status, "WASPADA") == 0) setLed(true, true, false);
  else setLed(false, true, false);

  StaticJsonDocument<256> doc;
  doc["node_id"] = NODE_ID;
  doc["smoke_adc"] = smoke;
  doc["co_adc"] = co;
  doc["status"] = status;
  doc["preheated"] = preheated;
  doc["uptime_sec"] = millis() / 1000;
  doc["timestamp"] = (unsigned long)(time(nullptr));

  char payload[256];
  size_t len = serializeJson(doc, payload, sizeof(payload));
  mqtt.publish("aeroguard/room/smoke", payload, len);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_RED, OUTPUT);
  pinMode(LED_GREEN, OUTPUT);
  pinMode(LED_BLUE, OUTPUT);
  setLed(true, true, false);  // yellow = booting
  analogReadResolution(12);

  connectWifi();
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setBufferSize(384);

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");
  bootTime = millis();
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) connectWifi();
  if (!mqtt.connected()) connectMqtt();
  mqtt.loop();

  if (!preheated && millis() - bootTime >= PREHEAT_MS) {
    preheated = true;
    Serial.println("Pre-heating selesai, sensor siap.");
  }

  if (preheated && millis() - lastPublish >= PUBLISH_MS) {
    lastPublish = millis();
    publishTelemetry();
  }

  delay(10);  // yield to WiFi stack
}
