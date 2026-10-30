# Node 2 — Wemos D1 Mini (Environment & Actuation)

## Pin
| Perangkat | Pin perangkat | ESP8266 |
| :--- | :--- | :--- |
| DHT11 | DATA | D2 / GPIO 4 (pull-up 10kΩ ke 3V3) |
| Relay 1-ch | IN | D1 / GPIO 5 |
| Active buzzer | + | D0 / GPIO 16 |
| Relay & fan | VCC | 5 V 2 A eksternal, GND bersama |

> Modul relay umumnya **active-LOW**. Bila modul Anda active-HIGH, tukar `HIGH`/`LOW` pada `setRelay()`.

## Perilaku
- Publish `aeroguard/room/climate` tiap 3 detik.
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
