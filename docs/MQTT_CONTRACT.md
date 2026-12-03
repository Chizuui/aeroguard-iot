# Kontrak MQTT & REST — AeroGuard

Dokumen ini adalah sumber kebenaran untuk topik, payload, ambang, dan endpoint.
Firmware, backend, dan aplikasi Flutter harus sama-sama mengikuti isi dokumen ini.

## 1. Topik

| Topik | QoS | Publisher | Subscriber | Retain |
| :--- | :--- | :--- | :--- | :--- |
| `aeroguard/room/smoke` | 0 | Node 1 | Node 2, backend, app | tidak |
| `aeroguard/room/climate` | 0 | Node 2 | backend, app | tidak |
| `aeroguard/room/control/fan` | 0 | app / backend | Node 2 | tidak |
| `aeroguard/room/control/siren` | 0 | app / backend | Node 2 | tidak |
| `aeroguard/room/status` | 0 | Node 2 (LWT) | backend, app | tidak |

## 2. Payload

### `aeroguard/room/smoke` — Node 1, tiap 2 detik
```json
{
  "node_id": "ESP32-SENS-01",
  "smoke_adc": 142,
  "co_adc": 12,
  "flame_pct": 12,
  "flame_detected": false,
  "smoke_ppm": 0,
  "status": "AMAN",
  "preheated": true,
  "uptime_sec": 1240,
  "timestamp": 1729420000
}
```
| Field | Tipe | Catatan |
| :--- | :--- | :--- |
| `smoke_adc` | int | hasil moving average, satuan PPM terkalibrasi (lihat catatan) |
| `co_adc` | int | nama lama, kini berisi nilai yang sama dengan `flame_pct` (dipertahankan agar kompatibel dengan APK lama; kolom DB sudah bernama `flame_pct`) |
| `flame_pct` | int | intensitas api dari Flame Sensor (GPIO35), 0–100 % |
| `flame_detected` | bool | `true` bila `flame_pct` ≥ 60 |
| `smoke_ppm` | int | estimasi ppm MQ-2 dari kurva logaritmik (perkiraan LPG; butuh verifikasi datasheet) |
| `status` | string | `AMAN` \| `WASPADA` \| `BAHAYA` \| `SENSOR_ERROR` (sensor lepas/rusak; aplikasi menampilkannya sebagai WASPADA, Device 2 tidak menurunkan alarm BAHAYA yang sedang berjalan) |
| `preheated` | bool | `false` selama 60 detik pertama (warm-up) → **backend & app mengabaikan paket ini** |
| `uptime_sec` | int | detik sejak boot |
| `timestamp` | int | epoch detik (NTP; `0` bila NTP belum sinkron) |

### `aeroguard/room/climate` — Node 2, tiap 3 detik
```json
{
  "node_id": "ESP32-ACT-01",
  "temperature": 28.4,
  "humidity": 62.0,
  "fan_state": false,
  "siren_state": false,
  "timestamp": 1729420000
}
```

### `aeroguard/room/control/fan`
```json
{"target": "exhaust_fan", "action": "ON", "source": "flutter_admin"}
```
`action`: `ON` | `OFF` | `AUTO`.
- `ON`/`OFF` mengaktifkan *manual override* di Node 2 (tidak lagi mengikuti status sensor).
- `AUTO` melepas override sehingga kontrol kembali otomatis dari status asap.

### `aeroguard/room/control/siren`
```json
{"action": "TEST", "duration_sec": 3}
```
`action`: `ON` | `OFF` | `TEST`. `duration_sec` dibatasi 1–30 detik oleh firmware.

### `aeroguard/room/status`
```json
{"node_id": "ESP32-ACT-01", "online": true}
```
Dikirim sebagai *Last Will and Testament* (`online: false`) sehingga dashboard bisa menandai node offline tanpa polling.

## 3. Ambang

| Besaran | Waspada | Bahaya | Mengubah di |
| :--- | ---: | ---: | :--- |
| MQ-2 (indeks `smoke_adc`) | ≥ 200 | ≥ 300 | `hardware/device_1/AeroGuard_Sensor_MQTT.ino` (`OFFSET_WASPADA_MQ2` = baseline+350, `OFFSET_BAHAYA_MQ2` = baseline+1000, dipetakan ke skala 200/300) + `mobile_flutter/lib/core/config/app_config.dart` |
| Flame Sensor (%) | ≥ 30 | ≥ 60 | `FLAME_WASPADA_PCT`, `FLAME_BAHAYA_PCT` di `hardware/device_1/AeroGuard_Sensor_MQTT.ino` + `AppConfig.airWarning/airDanger` |
| Suhu (°C) | ≥ 35 | ≥ 50 | `AppConfig.tempWarning/tempDanger`; fail-safe lokal firmware `FAILSAFE_TEMPERATURE_C` |
| Rate-of-rise | ≥ 2.0 °C/menit | — | `cloud/node-a-backend/src/services/analytics.service.ts` |

> **Catatan satuan.** Sensor MQ mengeluarkan tegangan analog, bukan PPM langsung. Nilai `smoke_adc` dipakai apa adanya sebagai indeks 0–4095 dan diberi label "PPM terkalibrasi" setelah kalibrasi lapangan. Untuk laporan akademik, sebutkan ini sebagai *relative index* bila kalibrasi gas standar belum dilakukan.

## 4. REST API (Node A)

Base URL: `http://<ip-vm>:3000`

| Method | Path | Auth | Keterangan |
| :--- | :--- | :--- | :--- |
| GET | `/api/v1/health` | — | status DB, MQTT, push |
| POST | `/api/v1/auth/login` | — | `{email,password}` → `{token,user}` |
| GET | `/api/v1/telemetry/latest` | Bearer | baris terbaru |
| GET | `/api/v1/telemetry/history?range=24h&limit=300` | Bearer | `range`: `24h`\|`7d`\|`30d` |
| GET | `/api/v1/telemetry/summary?range=24h` | Bearer | puncak, rata-rata, jumlah sampel, insiden |
| GET | `/api/v1/telemetry/export-csv?range=24h` | Bearer | `text/csv` dengan header |
| POST | `/api/v1/devices/fan` | Bearer | `{action: ON\|OFF\|AUTO}` |
| POST | `/api/v1/devices/siren` | Bearer | `{action: TEST, duration_sec: 3}` |

Respons error selalu `{ "message": "..." }` (auth) atau `{ "error": "..." }` (internal).

## 5. Skema Database (Node B)

```sql
telemetry_logs(id, node_id, smoke_adc, flame_pct, temperature, humidity, status, recorded_at)
incident_events(id, event_type, severity, description, fan_triggered, siren_triggered, created_at)
```

`event_type`: `SMOKE_DANGER` | `SMOKE_WARNING` | `RATE_OF_RISE`.
`severity`: `CRITICAL` | `WARNING`.
Insiden yang sama di-*debounce* 30 detik agar lonjakan tidak membanjiri tabel.

## 6. Autentikasi & otorisasi MQTT

Broker menolak koneksi anonim. Atur/aktifkan dengan `cloud/deploy/setup_mqtt_auth.py`
(idempoten; password dari `cloud/.env`).

| Siapa | Username | Password | Boleh publish | Boleh subscribe |
| :--- | :--- | :--- | :--- | :--- |
| ESP32 Device 1 | `esp32-sensor` | `MQTT_SENSOR_PASS` | `room/smoke`, `room/climate` | `room/control/calibrate` |
| ESP32 Device 2 | `esp32-actuator` | `MQTT_ACTUATOR_PASS` | `room/climate`, `room/status` | `room/smoke`, `room/control/fan`, `room/control/siren` |
| Backend | `backend` | `MQTT_BACKEND_PASS` | `room/#` | `room/#` |
| Aplikasi / web (viewer) | email | token login (JWT) | — | `room/#` |
| Aplikasi / web (admin) | email | token login (JWT) | `room/control/#` | `room/#` |

(`room/` = `aeroguard/room/`.)

- **Aplikasi/web tidak menyimpan password tetap.** Password MQTT = token JWT hasil login
  (`POST /api/v1/auth/login`), username = email. EMQX memverifikasi tanda tangan HS256 dengan
  `JWT_SECRET` yang sama dengan backend, membaca klaim `acl` (dibuat backend per peran di
  `token.ts`), dan memutus koneksi saat token kedaluwarsa (12 jam).
- **Anti-penyamaran:** EMQX mewajibkan klaim `email` = username MQTT, sehingga pengguna tidak bisa
  memakai username `backend`/`esp32-*` dengan token miliknya.
- Aturan `deny all` di akhir menolak semua topik/aksi yang tidak disebut.
- Token lama (dibuat sebelum fitur ini) tidak punya klaim `acl`; pengguna harus **login ulang**.
- Firmware membaca `MQTT_USER`/`MQTT_PASS` dari `mqtt_secrets.h` (salin dari
  `mqtt_secrets.example.h`, ada di `.gitignore`). Simulator: `--user`/`--password` atau env
  `MQTT_USER`/`MQTT_PASS`.
