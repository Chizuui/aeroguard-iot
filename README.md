# AeroGuard — Distributed IoT Fire & Smoke Safety Platform

Monorepo untuk proyek PBL: sistem deteksi dini kebakaran berbasis **2 × ESP32 WROOM-32D (38-pin)**, backend **3-node Docker**, dan aplikasi **Flutter Material 3**.

```
aeroguard-iot/
├── cloud/           # Node A (backend), Node B (PostgreSQL), Node C (MQTT + backup), tunnel
├── hardware/        # Firmware PlatformIO, skematik PCB, spesifikasi casing
├── mobile_flutter/  # Aplikasi Android + Web (Material 3, 6 layar)
├── docs/            # Panduan setup VM, kontrak MQTT, auth Firebase, checklist demo
├── firebase.json    # Provider Auth (email/password + Google)
└── .firebaserc      # Project default: aeroguard-iot-pbl
```

---

## 1. Arsitektur Singkat

```
  Node 1: ESP32 WROOM-32D   Node 2: ESP32 WROOM-32D   VM / VPS (4 container)
 ┌──────────────┐         ┌────────────────┐        ┌────────────────────────┐
 │ MQ-2  (34)   │         │ DHT22 (4)      │  MQTT  │ NODE C  Mosquitto      │
 │ MQ-135(35)   │──┐      │ Relay (5)      │◄──────►│         1883 / 8083 WS │
 │ RGB   (25-27)│  │      │ Buzzer(16)     │        │          + pg_dump cron│
 └──────────────┘  │      └────────────────┘        ├────────────────────────┤
                   └────────► aeroguard/room/* ───►│ NODE A  Express + TS   │
                                                    │         :3000          │
                                                    ├────────────────────────┤
                                                    │ NODE B  PostgreSQL 15  │
                                                    └────────────────────────┘
                                                          ▲
                                      Flutter (REST :3000 + MQTT 1883 / WS 8083)
```

| Peran | Isi |
| :--- | :--- |
| Node A | `cloud/node-a-backend` — REST API, ingest MQTT, moving average, rate-of-rise, ekspor CSV |
| Node B | `cloud/node-b-database` — PostgreSQL 15, tabel `telemetry_logs`, `incident_events` |
| Node C | `cloud/node-c-mqtt-backup` — Mosquitto 1883/8083 + backup harian `pg_dump` |
| Bonus | `cloudflared` (Cloudflare Tunnel) + contoh konfigurasi ngrok |

---

## 2. Konfigurasi Pin (ringkas)

**Node 1 — ESP32 WROOM-32D 38-pin (sensor & hazard)**

| Komponen | Pin modul | GPIO ESP32 |
| :--- | :--- | :--- |
| MQ-2 (asap & LPG) | AOUT | **GPIO 34** (ADC1), pembagi 10k/10k |
| MQ-135 (udara & CO) | AOUT | **GPIO 35** (ADC1), pembagi 10k/10k |
| RGB LED common cathode | R / G / B | **25 / 26 / 27** (220 Ω) |
| RGB LED | COM | GND |

**Node 2 — ESP32 WROOM-32D 38-pin (lingkungan & aktuasi)**

| Komponen | Pin modul | GPIO ESP32 |
| :--- | :--- | :--- |
| DHT22 | DATA (pin D2) | **GPIO 4** (pull-up 10k) |
| Relay 1-channel → exhaust fan | IN (pin D1) | **GPIO 5** (modul active-LOW) |
| Active buzzer 5V | + (pin D0) | **GPIO 16** |
| Relay VCC & fan | 5V eksternal 2A | GND bersama dengan MCU |

> **Peringatan daya:** heater MQ-2/MQ-135 dan koil relay **wajib** memakai adaptor 5 V 2 A terpisah dengan GND bersama. Jangan mengambil daya dari pin 5 V USB MCU — brownout dan pembacaan ADC melayang.

Detail lengkap: `hardware/pcb/README_PCB.md`, `hardware/casing_cad/README_CASING.md`, gambar `hardware/pcb/schematic_pinout.png`.

---

## 3. Kontrak MQTT

| Topik | Arah | Payload contoh |
| :--- | :--- | :--- |
| `aeroguard/room/smoke` | Node 1 → semua | `{"node_id":"ESP32-SENS-01","smoke_adc":142,"co_adc":38,"status":"AMAN","preheated":true,"uptime_sec":1240,"timestamp":1729420000}` |
| `aeroguard/room/climate` | Node 2 → semua | `{"node_id":"ESP32-ACT-01","temperature":28.4,"humidity":62.0,"fan_state":false,"siren_state":false,"timestamp":1729420000}` |
| `aeroguard/room/control/fan` | app/API → Node 2 | `{"target":"exhaust_fan","action":"ON","source":"flutter_admin"}` |
| `aeroguard/room/control/siren` | app/API → Node 2 | `{"action":"TEST","duration_sec":3}` |
| `aeroguard/room/status` | Node 2 LWT | `{"node_id":"ESP32-ACT-01","online":false}` |

`action` fan: `ON` / `OFF` / `AUTO`. Status sensor: `AMAN` / `WASPADA` / `BAHAYA`.

Ambang firmware dan aplikasi (disamakan):

| Besaran | Waspada | Bahaya |
| :--- | ---: | ---: |
| MQ-2 (PPM terkalibrasi) | 200 | 300 |
| MQ-135 (AQI) | 100 | 200 |
| Suhu | 35 °C | 50 °C |

---

## 4. Menjalankan Cepat

**Aplikasi Flutter (lokal, tanpa backend):**

```bash
cd mobile_flutter
flutter pub get
flutter run -d chrome      # atau flutter run -d <android-device>
```

Default aplikasi sekarang mengarah ke server VPS (`192.168.54.80`, MQTT 1883 / WebSocket 8083, REST `:3000`). Aplikasi start dalam **Mode Demo** (data disimulasikan, ditandai jelas di UI). Untuk data nyata: tab **Perangkat** → matikan Mode Demo → pastikan host/port broker dan REST URL benar → **Simpan Konfigurasi**.

Cek cepat kesehatan backend: `curl http://192.168.54.80:3000/api/v1/health`.

**Backend 3-node:** lihat `docs/SETUP_VM.md` (langkah lengkap untuk VM/VPS Ubuntu).

**Firmware:** buka `hardware/node1_esp32_sensor` atau `hardware/node2_esp32_actuator` di VS Code + PlatformIO. **Kedua board memakai ESP32 WROOM-32D 38-pin (DevKit V1, `board = esp32dev`)**. Sesuaikan `WIFI_SSID`, `WIFI_PASSWORD`, `MQTT_HOST` (IP VPS, mis. `192.168.54.80`), lalu upload.

---

## 5. Status Implementasi (jujur)

| Bagian | Status |
| :--- | :--- |
| 6 layar Flutter + navigasi 4 tab | Selesai, `flutter analyze` bersih, 10 tes lulus |
| Gauge radial MQ-2/MQ-135, line chart `fl_chart` | Selesai, memakai data yang sama dengan ringkasan |
| Ekspor CSV | Mengambil bytes asli dari `GET /api/v1/telemetry/export-csv`; ditolak dengan pesan jelas saat Mode Demo |
| MQTT live di Flutter | Selesai (WS 8083 untuk web, WS/TCP untuk Android) — belum diuji terhadap broker nyata di sesi ini |
| **Auth Firebase** | **Selesai.** Email/password + Google Sign-In (popup di web, Credential Manager di Android). Project `aeroguard-iot-pbl`. Node A memverifikasi ID token; role lewat custom claim `admin`/`viewer`. Detail: `docs/AUTH_FIREBASE.md` |
| Role & otorisasi | `viewer` (baca) vs `admin` (kendali perangkat). Guard di Node A (`403`) + guard di aplikasi |
| Push notification FCM | Endpoint backend siap (HTTP v1 + service account), klien Flutter hanya notifikasi lokal — service account belum dipasang |
| Denah 3D | Isometrik `CustomPainter` (2.5D); tidak memakai engine 3D penuh |
| Firmware | Lengkap, belum di-flash pada perangkat fisik |
| Docker 3-node | Konfigurasi lengkap, **tidak dijalankan** di sesi ini (lihat `docs/SETUP_VM.md`) |

---

## 6. Struktur File Penting

```
cloud/docker-compose.yml                       # 3 node + cloudflared
cloud/.env.example                             # kredensial & token tunnel
cloud/node-a-backend/src/index.ts              # REST + MQTT ingest
cloud/node-a-backend/src/services/analytics.service.ts
cloud/node-b-database/init.sql                 # skema time-series + insiden
cloud/node-c-mqtt-backup/backup-service/backup_cron.sh
cloud/tunnel/config.yml                        # Cloudflare Tunnel lokal
cloud/tunnel/ngrok.yml                         # alternatif ngrok
hardware/node1_esp32_sensor/src/main.cpp
hardware/node2_esp32_actuator/src/main.cpp
mobile_flutter/lib/core/state/app_state.dart   # satu sumber kebenaran
mobile_flutter/lib/core/network/mqtt_service.dart
mobile_flutter/lib/core/auth/auth_service.dart # Firebase Auth + Google Sign-In
mobile_flutter/lib/features/...
docs/SETUP_VM.md
docs/AUTH_FIREBASE.md
firebase.json                                # config provider Auth
```
