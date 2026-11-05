# Node 2 — ESP32 DevKit V1 (Environment & Actuation)

ESP32 kedua (sama persis dengan Node 1). Tidak ada Wemos D1 Mini / ESP8266 di sistem ini.

## Pin
| Perangkat | Pin perangkat | ESP32 |
| :--- | :--- | :--- |
| DHT22 | DATA | GPIO 4 (D2) — pull-up 10 kΩ ke 3V3 |
| Relay 1-ch | IN | GPIO 5 (D1) — modul active-LOW |
| Active buzzer | + | GPIO 16 (D0) |
| Relay & fan & buzzer | VCC | 5 V 2 A eksternal, GND bersama |

> Modul relay umumnya **active-LOW**. Bila modul Anda active-HIGH, tukar `HIGH`/`LOW` pada `setRelay()`.

## Perilaku
- Publish `aeroguard/room/climate` tiap 3 detik (`node_id: ESP32-ACT-01`).
- Subscribe `.../smoke`: `BAHAYA` → relay ON + sirine ON.
- Subscribe `.../control/fan`: `ON` / `OFF` (override manual) / `AUTO` (kembali otomatis).
- Subscribe `.../control/siren`: `ON` / `OFF` / `TEST` (`duration_sec`, maks 30 s).
- **Fail-safe lokal**: MQTT putus > 15 s **dan** suhu > 50 °C → relay ON + sirine ON, dilepas saat koneksi pulih.
- LWT ke `aeroguard/room/status` (`online: false`) saat node hilang.

## Upload
```bash
pio run -t upload
pio device monitor -b 115200
```

## Catatan migrasi
Sebelumnya firmware ini berjalan di **ESP8266 / Wemos D1 Mini dengan DHT11 (`node_id: ESP8266-ACT-01`)**.
Sekarang dipindah ke **ESP32 DevKit V1 + DHT22 (`node_id: ESP32-ACT-01`)**. Nama GPIO lama
(`D0/D1/D2`) tetap dipakai di README sebagai penanda posisi header, tetapi nomor GPIO yang
sebenarnya adalah 16 / 5 / 4.
