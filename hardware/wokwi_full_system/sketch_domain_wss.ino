/*
 * AeroGuard Dual-Node Simulation for Wokwi (broker VM via WebSocket 8083)
 * Board: 2x ESP32 WROOM-32D 38-pin (DevKit V1), board = esp32dev
 */
#include <Arduino.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <ArduinoWebsockets.h>
#include <ArduinoJson.h>
#include <DHT.h>

using namespace websockets;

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

// ---- Konfigurasi Jaringan & Domain Publik ----
const char* WIFI_SSID = "Wokwi-GUEST";
const char* WIFI_PASSWORD = "";

// Domain Publik Cloudflare Tunnel
const char* WS_URL = "ws://YOUR_VPS_IP:8083/mqtt";  // Wokwi/ESP32 -> broker VM (WebSocket)
const char* CLIENT_ID = "aeroguard-device-01";

// Topik Saluran
const char* TOPIC_SMOKE = "aeroguard/room/smoke";
const char* TOPIC_CLIMATE = "aeroguard/room/climate";

WebsocketsClient wsClient;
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

void onMessageCallback(WebsocketsMessage message) {
  Serial.print("[WSS In] ");
  Serial.println(message.data());
}

void connectWss() {
  while (!wsClient.available()) {
    Serial.print("Menghubungkan ke Broker VM via WebSocket (ws://YOUR_VPS_IP:8083)...");
    bool connected = wsClient.connect(WS_URL);
    if (connected) {
      Serial.println(" Terhubung via Domain Publik Cloudflare!");
      break;
    } else {
      Serial.println(" Gagal, coba lagi dalam 3 detik...");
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

  // Konfigurasi SSL/TLS client agar menerima sertifikat Cloudflare
  wsClient.onMessage(onMessageCallback);
  connectWss();
}

void loop() {
  if (!wsClient.available()) {
    connectWss();
  }
  wsClient.poll();

  unsigned long now = millis();

  // 1. Baca Potensiometer Node 1 (MQ-2 & MQ-135)
  if (now - lastSmokePublish >= 2000) {
    lastSmokePublish = now;
    int rawSmoke = analogRead(PIN_MQ2);
    int rawCo = analogRead(PIN_MQ135);

    int smokePpm = map(rawSmoke, 0, 4095, 20, 900);
    int coPpm = map(rawCo, 0, 4095, 10, 450);

    String status = "AMAN";
    if (smokePpm >= 300 || coPpm >= 200) {
      status = "BAHAYA";
      setRgb(255, 0, 0); // Merah
      setRelay(true);
      setBuzzer(true);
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
    
    // Kirim langsung via Secure WebSocket domain Cloudflare
    wsClient.send(smokePayload);
    Serial.printf("[Broker VM 8083] Smoke: %d PPM, CO: %d PPM -> Status: %s\n", smokePpm, coPpm, status.c_str());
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

    wsClient.send(climatePayload);
    Serial.printf("[Broker VM 8083] Suhu: %.1f C, Hum: %.1f %% | Fan: %s, Siren: %s\n",
                  temp, hum, fanState ? "ON" : "OFF", sirenState ? "ON" : "OFF");
  }
}
