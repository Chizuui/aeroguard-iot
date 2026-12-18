// Salin file ini menjadi "mqtt_secrets.h" (satu folder dengan file .ino), lalu isi WiFi dan password MQTT.
// "mqtt_secrets.h" ada di .gitignore. Password sama dengan MQTT_*_PASS di cloud/.env di VM.
#pragma once
#define MQTT_USER "esp32-actuator"
#define MQTT_PASS "ISI_PASSWORD_DI_SINI"
// Satu baris per jaringan (hotspot 2.4 GHz). ESP32 memilih yang sinyalnya paling kuat.
#define WIFI_LIST_ENTRIES \
  {"ISI_SSID_DI_SINI", "ISI_PASSWORD_WIFI_DI_SINI"}, \
  {"SSID_CADANGAN", "PASSWORD_CADANGAN"},
