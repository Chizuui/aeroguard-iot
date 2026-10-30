# Node 1 — ESP32 DevKit V1 (Sensor & Hazard)

## Pin
| Perangkat | Pin perangkat | ESP32 |
| :--- | :--- | :--- |
| MQ-2 | AOUT | GPIO 34 |
| MQ-135 | AOUT | GPIO 35 |
| RGB LED | R / G / B / COM | GPIO 25 / 26 / 27 / GND |
| Catu sensor | VCC | 5 V eksternal (bukan pin 5V MCU) |

## Sebelum upload
Edit `src/main.cpp`:
```cpp
const char* WIFI_SSID = "...";
const char* WIFI_PASSWORD = "...";
const char* MQTT_HOST = "192.168.1.50";  // IP VM Node C
```

## Perilaku
- Pre-heating 20 detik (non-blocking) → paket membawa `"preheated": false` selama periode ini.
- Moving average 10 sampel pada nilai ADC mentah.
- Publish `aeroguard/room/smoke` tiap 2 detik.
- LED: biru = konek, hijau = aman, kuning = waspada, merah = bahaya.

## Upload
```bash
pio run -t upload
pio device monitor -b 115200
```

## Kalibrasi
Nilai ambang awal (`SMOKE_*`, `CO_*`) adalah hasil pengujian di ruang bersih. Setelah board terpasang, baca nilai ADC saat udara bersih dan saat ada asap, lalu sesuaikan konstanta di `src/main.cpp`. ADC ESP32 12-bit (0–4095) dan tidak linear di ujung atas.
