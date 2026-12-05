# AeroGuard IoT

Sistem deteksi dini kebakaran dan evakuasi asap otomatis berbasis **Multi-Node IoT** menggunakan protokol **MQTT**
(proyek PBL Semester 3, Teknik Komputer, Politeknik Negeri Jember).

Dua perangkat ESP32 (sensor dan aktuator) mengirim data lewat MQTT ke broker EMQX. Backend Express menyimpan data
ke MySQL dan menyediakan REST API. Aplikasi Flutter (Android dan web dari satu kode) menampilkan data real-time,
riwayat, denah 3D, dan mengendalikan kipas serta sirine.

## Arsitektur

```
 Device 1 (ESP32)                         Device 2 (ESP32)
 MQ-2 · Flame Sensor · DHT22              Relay kipas · Buzzer sirine
 LED merah / kuning / hijau
        │ publish smoke (2 s), climate (3 s)      ▲ perintah kipas / sirine
        ▼                                         │
 ┌───────────────────────────  Broker MQTT EMQX  ───────────────────────────┐
 └───────────────┬──────────────────────────────────────────┬───────────────┘
                 ▼                                          ▼
      Backend Node A (Express + TS)                 Aplikasi Flutter / Web
      REST API, JWT, analitik, OTA                  (MQTT WebSocket + REST)
                 ▼
      MySQL 8.0 (Node B)  ──►  Backup harian mysqldump (02:00, simpan 7 hari)
```

Status dihitung **di ESP32** (edge): `AMAN`, `WASPADA`, `BAHAYA`. Bila MQTT terputus lebih dari 15 detik saat status
terakhir `BAHAYA`, Device 2 mengunci kipas dan sirine menyala (**fail-safe lokal**).

## Fitur utama

- Deteksi asap/LPG (MQ-2), api (Flame Sensor), suhu dan kelembapan (DHT22) dengan auto-baseline dan filter moving average.
- Evakuasi otomatis: kipas exhaust dan sirine (pola putus-putus saat WASPADA, kontinu saat BAHAYA).
- Aplikasi Android dan web: dashboard real-time, denah 3D, grafik riwayat, ekspor CSV, tombol SOS, mode gelap,
  login sidik jari (Android), pembaruan aplikasi otomatis (OTA).
- Login sendiri (JWT HS256, kata sandi bcrypt) dengan peran **admin** (kontrol perangkat) dan **viewer** (hanya lihat).
- Autentikasi dan otorisasi MQTT per peran (lihat `docs/MQTT_CONTRACT.md` bagian 6).
- Stack terkontainerisasi Docker, diekspos lewat Cloudflare Tunnel.

## Struktur repositori

| Folder | Isi |
|---|---|
| `cloud/` | `docker-compose.yml`, backend `node-a-backend`, database `node-b-database`, backup `node-c-mqtt-backup`, skrip `deploy/` |
| `hardware/device_1`, `device_2` | Firmware ESP32 (Arduino) untuk sensor dan aktuator |
| `hardware/kicad_pcb`, `casing_cad` | PCB Device 1 dan 2 (KiCad 9) dengan pratinjau, dan spesifikasi casing |
| `mobile_flutter/` | Aplikasi Flutter (`lib/main.dart`) dan dashboard web (`lib/dashboard_web/main.dart`) |
| `3d_model/` | Sumber model denah 3D |
| `docs/` | Kontrak MQTT, checklist demo, diagram draw.io/SVG, modul belajar backend |
| `HANDOFF.md` | Dokumentasi teknis lengkap dan runbook operasional |

## Perangkat keras

| | Komponen | Pin ESP32 |
|---|---|---|
| **Device 1** (sensor) | MQ-2 (analog) | GPIO34 |
| | Flame Sensor (analog, active-LOW) | GPIO35 |
| | DHT22 | GPIO4 |
| | LED merah / kuning / hijau | GPIO25 / 26 / 27 |
| **Device 2** (aktuator) | Relay kipas | GPIO14 |
| | Buzzer sirine | GPIO27 |

Catu daya eksternal 5 V 2 A (common GND) untuk pemanas sensor dan koil relay. Ambang status:
MQ-2 `baseline + 130` (WASPADA) dan `baseline + 400` (BAHAYA); Flame Sensor 30 % dan 60 %.

## Kontrak MQTT (ringkas)

| Topik (`aeroguard/room/...`) | Arah | Isi |
|---|---|---|
| `smoke` | Device 1 → broker | `smoke_adc`, `smoke_ppm`, `flame_pct`, `status`, `preheated` (tiap 2 s) |
| `climate` | Device 1 dan 2 → broker | suhu, kelembapan; status kipas/sirine (tiap 3 s) |
| `control/fan` | App/backend → Device 2 | `ON` / `OFF` / `AUTO` |
| `control/siren` | App/backend → Device 2 | `ON` / `OFF` / `TEST` |
| `control/calibrate` | App/backend → Device 1 | hitung ulang baseline |
| `status` | Device 2 (LWT) | online / offline |

Detail payload, ambang, dan hak akses: `docs/MQTT_CONTRACT.md`.

## REST API (backend, port 3000)

Dokumentasi interaktif (Swagger UI) tersedia di `/docs`.

| Method | Path | Akses |
|---|---|---|
| GET | `/api/v1/health` | publik |
| GET | `/api/v1/app/version`, `/api/v1/app/download` | publik |
| POST | `/api/v1/auth/register`, `/api/v1/auth/login` | publik |
| GET / POST | `/api/v1/auth/me`, `/api/v1/auth/password` | login |
| GET | `/api/v1/telemetry/latest`, `history`, `summary`, `export-csv` | login |
| GET / POST / PATCH / DELETE | `/api/v1/admin/users...` | admin |
| POST | `/api/v1/devices/fan`, `siren`, `calibrate` | admin |

## Menjalankan

### 1. Cloud (di server Linux dengan Docker)

```bash
cd cloud
cp .env.example .env        # isi semua nilai, lalu: chmod 600 .env
docker compose up -d node-a-backend node-b-database phpmyadmin node-c-mqtt backup-service
curl localhost:3000/api/v1/health
python3 deploy/setup_mqtt_auth.py   # aktifkan login MQTT (setelah firmware dan aplikasi siap)
```

Penting: `docker compose up -d` tanpa nama service ikut menyalakan broker cadangan dan tunnel; sebutkan service
seperti di atas. Berkas `.env` tidak boleh di-commit.

### 2. Firmware

Di tiap folder sketsa, salin `mqtt_secrets.example.h` menjadi `mqtt_secrets.h` dan isi password
(sama dengan `MQTT_*_PASS` di `cloud/.env`). Isi `WIFI_LIST` dan `MQTT_HOST` di sketsa, lalu unggah dengan
Arduino IDE. Library: `PubSubClient`, `ArduinoJson`, `DHT sensor library`.

### 3. Aplikasi Flutter

```bash
cd mobile_flutter
flutter pub get
flutter analyze && flutter test
flutter build apk --release --target-platform android-arm64
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn   # lihat web_dashboard/README.md
```

Alamat broker dan REST dapat diganti saat build (`--dart-define=MQTT_HOST=... --dart-define=REST_URL=...`)
atau lewat tab **Perangkat** di aplikasi.

### 4. Uji tanpa perangkat

```bash
pip install paho-mqtt
python cloud/deploy/simulate_sensors.py --scenario normal   # juga: warning, danger
```

## Dokumentasi lain

- `HANDOFF.md`: arsitektur, endpoint, proses rilis OTA, perintah operasional, masalah terbuka.
- `docs/MQTT_CONTRACT.md`: kontrak MQTT dan otorisasi.
- `docs/DEMO_CHECKLIST.md`: urutan demo.
- `docs/diagrams/`: diagram blok, flowchart, dan diagram I/O (draw.io dan SVG).
- `docs/modul_backend/`: modul belajar backend (PDF dan DOCX).
- `hardware/kicad_pcb/README_KICAD_PCB.md`: pemetaan pin PCB, rangkaian pembagi tegangan, dan hasil DRC.
