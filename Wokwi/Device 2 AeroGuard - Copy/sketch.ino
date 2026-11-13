#include <WiFi.h>
#include <PubSubClient.h>

// Pin Aktuator Device 2
#define BUZZER_PIN 4
#define FAN_PIN    18    // Relay Kipas
#define PUMP_PIN   19    // Relay Pompa

// Konfigurasi Wi-Fi & Broker MQTT AeroGuard
const char* ssid = "Wokwi-GUEST";
const char* password = "";
const char* mqtt_server = "your-server-host";  // Broker MQTT di VPS
const int mqtt_port = 1883;
WiFiClient espClient;
PubSubClient client(espClient);

void setupPins() {
  pinMode(BUZZER_PIN, OUTPUT);
  pinMode(FAN_PIN, OUTPUT);
  pinMode(PUMP_PIN, OUTPUT);

  noTone(BUZZER_PIN);
  digitalWrite(BUZZER_PIN, LOW);
  digitalWrite(FAN_PIN, LOW);
  digitalWrite(PUMP_PIN, LOW);
}

void mqttCallback(char* topic, byte* payload, unsigned int length) {
  String message = "";
  for (int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  Serial.print("\n[MQTT Rx] Perintah Diterima: ");
  Serial.println(message);
  bool buzzerState = (message.indexOf("\"buzzer\":true") != -1) || (message.indexOf("\"level\":\"BAHAYA\"") != -1) || (message.indexOf("\"action\":\"ON\"") != -1 && String(topic).indexOf("siren") != -1);
  bool fanState    = (message.indexOf("\"fan\":true") != -1) || (message.indexOf("\"level\":\"WASPADA\"") != -1) || (message.indexOf("\"level\":\"BAHAYA\"") != -1) || (message.indexOf("\"action\":\"ON\"") != -1 && String(topic).indexOf("fan") != -1);
  bool pumpState   = (message.indexOf("\"pump\":true") != -1) || (message.indexOf("\"level\":\"BAHAYA\"") != -1);
  // Status Relay Kipas & Pompa
  digitalWrite(FAN_PIN, fanState ? HIGH : LOW);
  digitalWrite(PUMP_PIN, pumpState ? HIGH : LOW);

  // Status Buzzer Suara (Tone 1000Hz)
  if (buzzerState) {
    tone(BUZZER_PIN, 1000); 
  } else {
    noTone(BUZZER_PIN);
    digitalWrite(BUZZER_PIN, LOW);
  }

  Serial.println("=========================================");
  Serial.print(" Status Buzzer (GPIO 4)  : "); Serial.println(buzzerState ? "ON (BUNYI)" : "OFF");
  Serial.print(" Status Kipas  (GPIO 18) : "); Serial.println(fanState ? "ON (NYALA)" : "OFF");
  Serial.print(" Status Pompa  (GPIO 19) : "); Serial.println(pumpState ? "ON (NYALA)" : "OFF");
  Serial.println("=========================================");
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
    Serial.print("IP Address: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("\nWiFi Connection Failed!");
  }
}

void reconnectMQTT() {
  while (!client.connected()) {
    Serial.print("Connecting to MQTT Broker...");
    String clientId = "AeroGuard-Node2-" + String(random(0xffff), HEX);
    if (client.connect(clientId.c_str())) {
      Serial.println(" Connected!");
      client.subscribe("aeroguard/actuator/control");
      client.subscribe("aeroguard/room/control/fan");
      client.subscribe("aeroguard/room/control/siren");
      Serial.println(" Subscribed to actuator & control topics!");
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

  Serial.println("\n--- Starting Device 2 (Actuator Node) ---");
  setupPins();
  setupWiFi();

  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(mqttCallback);
}

void loop() {
  if (!client.connected()) {
    reconnectMQTT();
  }
  client.loop();
  delay(10);
}