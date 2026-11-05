# AeroGuard Dual-Node Breadboard Simulation (Wokwi)

Folder ini berisi simulasi lengkap **2 Breadboard berdampingan** di dalam satu kanvas Wokwi:

- **Breadboard Kiri (Node 1 - Hazard Sensor):**
  - ESP32 WROOM-32D 38-pin (DevKit V1)
  - Potensiometer 1 (Simulasi MQ-2 Gas/Asap di GPIO 34)
  - Potensiometer 2 (Simulasi MQ-135 Karbon Monoksida/AQI di GPIO 35)
  - Lampu LED RGB (Common Cathode + Resistor 220 Ohm di GPIO 25, 26, 27)

- **Breadboard Kanan (Node 2 - Aktuator & Lingkungan):**
  - ESP32 WROOM-32D 38-pin (DevKit V1)
  - Sensor Suhu & Kelembapan DHT22 (GPIO 4)
  - Modul Relay 1-Channel (Kipas Exhaust Fan di GPIO 5)
  - Active Buzzer (Sirine Darurat di GPIO 16)

---

## Cara Menjalankannya di Wokwi (Langkah Demi Langkah)

1. Buka [https://wokwi.com/projects/new/esp32](https://wokwi.com/projects/new/esp32)
2. Klik tab **`diagram.json`** di Wokwi:
   - Hapus semua kodenya.
   - Buka file `hardware/wokwi_full_system/diagram.json` di proyek ini, lalu salin dan tempelkan semuanya ke Wokwi.
   - *Hasilnya:* Kamu akan langsung melihat dua papan breadboard berdampingan dengan semua sensor, aktuator, dan kabel tertata rapi.
3. Di bilah menu kiri Wokwi, klik ikon **`Library Manager`** (ikon tumpukan buku):
   - Klik tombol **+**, ketik `PubSubClient`, tekan Enter.
   - Klik tombol **+**, ketik `ArduinoJson`, tekan Enter.
   - Klik tombol **+**, ketik `DHT sensor library`, tekan Enter.
4. Klik tab **`sketch.ino`**:
   - Salin seluruh isi file `hardware/wokwi_full_system/sketch.ino` dan tempelkan ke tab tersebut.
5. Klik tombol **Play (Simulasi Hijau)** di atas.

---

## Yang Bisa Kamu Uji & Tunjukkan Saat Demo:
1. **Status Normal (Aman):**
   - Lampu LED RGB menyala **Hijau**. Relay kipas dan sirine mati.
2. **Kondisi Kebakaran (Putar Potensiometer ke Kanan):**
   - Nilai MQ-2 melebihi 300 PPM $\rightarrow$ LED RGB otomatis berubah **Merah**, Sirine berbunyi, dan Relay Fan langsung **KLIK ON** otomatis untuk menyedot asap!
3. **Kondisi Suhu Panas Ekstrem:**
   - Klik sensor DHT22 $\rightarrow$ geser suhu ke atas 50 °C $\rightarrow$ Fitur *fail-safe* otomatis menyalakan relay exhaust fan secara mandiri.
4. **Terhubung ke Aplikasi:**
   - Semua data ini otomatis terpublikasi ke topik MQTT `aeroguard/room/smoke` dan `aeroguard/room/climate`.
