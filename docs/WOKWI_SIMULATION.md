# AeroGuard — Panduan Simulasi Wokwi

File simulasi Wokwi sudah dibuatkan untuk kedua node:
1. **Node 1 (ESP32 Sensor):** `hardware/node1_esp32_sensor/diagram.json`
2. **Node 2 (ESP Actuator & Iklim):** `hardware/node2_esp32_actuator/diagram.json`

---

## Cara Menjalankan Node 1 (ESP32 Sensor Asap & Gas) di Wokwi

1. Buka browser: [https://wokwi.com/projects/new/esp32](https://wokwi.com/projects/new/esp32)
2. **Tab `diagram.json`**:
   - Hapus semua isinya, lalu salin seluruh isi dari file `hardware/node1_esp32_sensor/diagram.json` ke tab tersebut.
   - Kamu akan langsung melihat board ESP32 tersambung ke 2 Potensiometer (MQ-2 & MQ-135) dan 1 LED RGB lengkap dengan resistornya.
3. **Tab `Library Manager`** (ikon perpustakaan di bilah kiri Wokwi):
   - Klik tombol **+** dan ketik: `PubSubClient`
   - Klik tombol **+** lagi dan ketik: `ArduinoJson`
4. **Tab `sketch.ino`**:
   - Salin seluruh isi dari `hardware/node1_esp32_sensor/src/main.cpp`.
   - Ubah baris konfigurasi WiFi & Broker (sekitar baris 25) menjadi:
     ```cpp
     const char* WIFI_SSID = "Wokwi-GUEST";
     const char* WIFI_PASSWORD = "";
     const char* MQTT_HOST = "broker.hivemq.com"; // atau IP broker publik Anda
     const uint16_t MQTT_PORT = 1883;
     ```
5. Klik tombol **Play (Simulasi)**.

### Interaksi Simulasi:
- **Putar Potensiometer MQ-2 / MQ-135:**
  - Putar ke kiri: nilai ADC rendah $\rightarrow$ Status **AMAN** $\rightarrow$ LED menyala **Hijau**.
  - Putar ke tengah: $\rightarrow$ Status **WASPADA** $\rightarrow$ LED menyala **Kuning**.
  - Putar ke kanan: $\rightarrow$ Status **BAHAYA** $\rightarrow$ LED berkedip **Merah**.
- Di Serial Monitor Wokwi, kamu akan melihat data JSON MQTT terkirim secara berkala.

---

## Cara Menjalankan Node 2 (Aktuator Fan, Sirine & DHT) di Wokwi

1. Buka browser: [https://wokwi.com/projects/new/esp32](https://wokwi.com/projects/new/esp32)
2. Salin isi `hardware/node2_esp32_actuator/diagram.json` ke tab `diagram.json`.
   *(Akan muncul ESP32, sensor DHT22, Relay Module, dan Buzzer Sirine).*
3. Tambahkan library di Wokwi: `PubSubClient`, `ArduinoJson`, `DHT sensor library`.
4. Salin isi `hardware/node2_esp32_actuator/src/main.cpp` ke `sketch.ino`.
5. Sesuaikan WiFi SSID ke `"Wokwi-GUEST"` dan Broker MQTT yang sama.
6. Klik **Play**.

### Interaksi:
- Klik sensor **DHT** $\rightarrow$ geser slider suhu di atas 50 °C $\rightarrow$ Relay otomatis **KLIK ON** (Exhaust Fan berputar) dan Buzzer berbunyi kencang sebagai fitur keselamatan darurat otomatis!
