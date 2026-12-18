// Salin file ini menjadi "mqtt_secrets.h" (satu folder dengan file .ino), lalu isi WiFi dan password MQTT.
// "mqtt_secrets.h" ada di .gitignore. Password sama dengan MQTT_*_PASS di cloud/.env di VM.
#pragma once
#define MQTT_USER "esp32-sensor"
#define MQTT_PASS "ISI_PASSWORD_DI_SINI"
#define WIFI_SSID     "ISI_SSID_DI_SINI"        // hotspot 2.4 GHz
#define WIFI_PASSWORD "ISI_PASSWORD_WIFI_DI_SINI"
