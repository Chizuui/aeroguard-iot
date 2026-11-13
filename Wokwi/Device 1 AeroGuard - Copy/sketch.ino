#include <WiFi.h>
#include <PubSubClient.h>
#include <DHT.h>

// Pin Sensor
#define DHTPIN 15
#define DHTTYPE DHT22
#define MQ2_PIN 1
#define MQ135_PIN 2

// Pin 3 LED Terpisah
#define RGB_RED 6     // LED Merah
#define RGB_GREEN 7   // LED Kuning
#define RGB_BLUE 5    // LED Biru

// Konfigurasi Wi-Fi & Broker MQTT AeroGuard
const char* ssid = "Wokwi-GUEST";
const char* password = "";
const char* mqtt_server = "your-server-host";  // Broker MQTT di VPS 
const int mqtt_port = 1883;
WiFiClient espClient;
PubSubClient client(espClient);
DHT dht(DHTPIN, DHTTYPE);

void setupRGB() {
  pinMode(RGB_RED, OUTPUT);
  pinMode(RGB_GREEN, OUTPUT);
  pinMode(RGB_BLUE, OUTPUT);
}

void setRGB(bool r, bool g, bool b) {
  digitalWrite(RGB_RED, r);
  digitalWrite(RGB_GREEN, g);
  digitalWrite(RGB_BLUE, b);
}

void setupWiFi() {
  Serial.print("Connecting to WiFi...");
  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);
  
  int timeout = 0;
  while (WiFi.status() != WL_CONNECTED && timeout < 20) {
    delay(500);
    Serial.print(".");
    timeout++;
  }
  
  if (WiFi.status() == WL_CONNECTED) {
    Serial.println("\nWiFi Connected!");
  } else {
    Serial.println("\nWiFi Connection Failed!");
  }
}

void reconnectMQTT() {
  while (!client.connected()) {
    Serial.print("Connecting to MQTT Broker...");
    String clientId = "AeroGuard-Node1-" + String(random(0xffff), HEX);
    if (client.connect(clientId.c_str())) {
      Serial.println(" Connected!");
    } else {
      Serial.print(" Failed, rc=");
      Serial.print(client.state());
      Serial.println(" Retrying in 2 seconds...");
      delay(2000);
    }
  }
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  setupRGB();
  dht.begin();
  setupWiFi();
  client.setServer(mqtt_server, mqtt_port);
}

void loop() {
  if (!client.connected()) {
    reconnectMQTT();
  }
  client.loop();

  float temp = dht.readTemperature();
  float hum = dht.readHumidity();

  float safe_temp = isnan(temp) ? 25.0 : temp;
  float safe_hum = isnan(hum) ? 50.0 : hum;

  int mq2_raw = analogRead(MQ2_PIN);
  int mq135_raw = analogRead(MQ135_PIN);

  int mq2_ppm = map(mq2_raw, 0, 4095, 0, 1000);
  int mq135_ppm = map(mq135_raw, 0, 4095, 0, 1000);

  String level = "NORMAL";
  bool buzzerCmd = false;
  bool fanCmd = false;
  bool pumpCmd = false;

  // Logika Status & Perintah Aktuator
  if (mq2_ppm > 800 || mq135_ppm > 800 || safe_temp > 33.0) {
    level = "BAHAYA";
    setRGB(HIGH, LOW, LOW);  // LED MERAH
    buzzerCmd = true;
    fanCmd = true;
    pumpCmd = true;
  } 
  else if (mq2_ppm >= 300 || mq135_ppm >= 300) {
    level = "WASPADA";
    setRGB(LOW, HIGH, LOW);  // LED KUNING
    buzzerCmd = false;
    fanCmd = true;
    pumpCmd = false;
  } 
  else {
    level = "NORMAL";
    setRGB(LOW, LOW, HIGH);  // LED BIRU
    buzzerCmd = false;
    fanCmd = false;
    pumpCmd = false;
  }

  // 1. Publish Telemetri Sensor (Kompatibel penuh dengan Server Node A & Flutter App)
  String sensorPayload = "{\"node_id\":\"ESP32-SENS-01\""
                         ",\"smoke_adc\":" + String(mq2_ppm) +
                         ",\"co_adc\":" + String(mq135_ppm) +
                         ",\"temperature\":" + (isnan(temp) ? "25.0" : String(temp, 1)) +
                         ",\"humidity\":" + (isnan(hum) ? "50.0" : String(hum, 1)) +
                         ",\"status\":\"" + (level == "NORMAL" ? "AMAN" : level) + "\""
                         ",\"fan_state\":" + String(fanCmd ? "true" : "false") +
                         ",\"pump_state\":" + String(pumpCmd ? "true" : "false") +
                         ",\"siren_state\":" + String(buzzerCmd ? "true" : "false") + "}";

  client.publish("aeroguard/room/smoke", sensorPayload.c_str());
  client.publish("aeroguard/room/climate", sensorPayload.c_str());
  client.publish("aeroguard/node1/sensors", sensorPayload.c_str());

  // 2. Publish Kontrol Aktuator ke Device 2
  String cmdPayload = "{\"buzzer\":" + String(buzzerCmd ? "true" : "false") +
                      ",\"fan\":" + String(fanCmd ? "true" : "false") +
                      ",\"pump\":" + String(pumpCmd ? "true" : "false") +
                      ",\"level\":\"" + level + "\"}";

  Serial.print("Publish Command to Device 2 -> ");
  Serial.println(cmdPayload);

  client.publish("aeroguard/actuator/control", cmdPayload.c_str());
  client.publish("aeroguard/room/control/fan", fanCmd ? "{\"action\":\"ON\"}" : "{\"action\":\"OFF\"}");
  client.publish("aeroguard/room/control/siren", buzzerCmd ? "{\"action\":\"ON\"}" : "{\"action\":\"OFF\"}");

  delay(2000);
}