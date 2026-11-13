# AeroGuard — Platform Keamanan Kebakaran & Asap berbasis IoT

Sistem deteksi dini kebakaran untuk ruangan tertutup (lab, gudang, kantin) yang
menggabungkan **perangkat tepi ESP32**, **backend terdistribusi berbasis Docker**,
**broker MQTT**, **aplikasi Flutter**, dan **dashboard monitoring web**.

Status: **berjalan di production** (`20.92.116.74`, domain `*.chizuui.com`).
Untuk ringkasan serah-terima teknis, baca `AGENTS.md`.

---

## Daftar isi

1. [Apa yang dibangun](#1-apa-yang-dibangun)
2. [Arsitektur](#2-arsitektur)
3. [Struktur folder lengkap](#3-struktur-folder-lengkap)
4. [Kontrak MQTT](#4-kontrak-mqtt)
5. [REST API](#5-rest-api)
6. [Autentikasi & role](#6-autentikasi--role)
7. [Wiring hardware](#7-wiring-hardware)
8. [Cara menjalankan — backend (Docker)](#8-cara-menjalankan--backend-docker)
9. [Cara menjalankan — firmware ESP32](#9-cara-menjalankan--firmware-esp32)
10. [Cara menjalankan — aplikasi Flutter](#10-cara-menjalankan--aplikasi-flutter)
11. [Cara menjalankan — dashboard web](#11-cara-menjalankan--dashboard-web)
12. [Data dummy untuk demo](#12-data-dummy-untuk-demo)
13. [Tunnel & domain publik](#13-tunnel--domain-publik)
14. [Database & backup](#14-database--backup)
15. [Auto-update APK](#15-auto-update-apk)
16. [Status implementasi](#16-status-implementasi)
17. [Troubleshooting](#17-troubleshooting)

---

## 1. Apa yang dibangun

Ruangan dipantau oleh dua perangkat:

- **Node 1 (sensor)** — membaca asap (MQ-2), gas (MQ-135), suhu & kelembapan
  (DHT22). Menilai sendiri kondisi ruangan jadi `AMAN` / `WASPADA` / `BAHAYA`
  dan menyalakan LED RGB sebagai indikator lokal. Mengirim data tiap 2 detik.
- **Node 2 (aktuator)** — menerima perintah dari MQTT untuk menyalakan kipas
  pembuangan dan sirine, plus melaporkan suhu/kelembapan tiap 3 detik. Punya
  *fail-safe*: bila koneksi putus lebih dari 15 detik dan suhu > 50 °C, sirine
  dinyalakan mandiri.

Data mengalir ke broker, lalu disiarkan ke tiga konsumen sekaligus: **backend**
(menyimpan ke PostgreSQL), **aplikasi mobile**, dan **dashboard web**. Riwayat
dan ekspor CSV selalu diambil dari database lewat REST API, bukan dari MQTT.

---

## 2. Arsitektur

```mermaid
graph LR
    subgraph EDGE["Perangkat tepi"]
        N1["Node 1<br/>ESP32 + MQ-2 + MQ-135 + DHT22<br/>LED RGB"]
        N2["Node 2<br/>ESP32 + DHT22<br/>relay kipas · relay pompa · buzzer"]
    end

    subgraph VM["VM Azure 20.92.116.74 · Docker"]
        BROKER["Node C<br/>EMQX 5.8.5<br/>1883 · 8083 · 18083"]
        API["Node A<br/>Express + TypeScript<br/>:3000"]
        DB[("Node B<br/>PostgreSQL 15<br/>:5432")]
        BAK["Backup service<br/>pg_dump 02:00"]
        WEB["Apache :80<br/>dashboard + APK"]
    end

    subgraph CLIENT["Klien"]
        APP["Aplikasi Flutter<br/>Android"]
        DASH["Dashboard Web<br/>panel.chizuui.com"]
    end

    N1 -->|"publish smoke + status"| BROKER
    N2 -->|"publish climate"| BROKER
    BROKER -->|"perintah fan/siren"| N2
    BROKER -->|"subscribe"| API
    BROKER -->|"WSS"| DASH
    BROKER -->|"TCP"| APP
    API -->|"INSERT"| DB
    DB -->|"dump harian"| BAK
    APP -->|"REST: riwayat, CSV"| API
    DASH -->|"REST: riwayat, CSV, admin"| API
    WEB -->|"sajikan UI"| DASH
```

Alur singkat:

| Kejadian | Jalur |
|---|---|
| Sensor membaca | ESP32 → MQTT broker → backend, aplikasi, dashboard (bersamaan) |
| Simpan riwayat | backend → PostgreSQL |
| Buka grafik riwayat | dashboard/aplikasi → REST `/telemetry/history` → PostgreSQL |
| Ekspor CSV | dashboard/aplikasi → REST `/telemetry/export-csv` |
| Kontrol kipas/sirine | dashboard/aplikasi → REST `/devices/*` → backend → MQTT → Node 2 |
| Backup | cron 02:00 → `pg_dump` → volume `backup_volume` |

---

## 3. Struktur folder lengkap

```text
aeroguard-iot/
│
├── README.md                     ← dokumen ini
├── AGENTS.md                     ← ringkasan serah-terima teknis
├── firebase.json                 ← konfigurasi Firebase project
├── .firebaserc                   ← project default: aeroguard-iot-pbl
│
├── cloud/                        ── INFRASTRUKTUR (Docker)
│   ├── docker-compose.yml        ← stack aktif: Node A/B/C, backup, tunnel
│   ├── .env.example              ← template kredensial (salin jadi .env)
│   ├── firebase-service-account.example.json
│   │
│   ├── node-a-backend/           ── Node A · REST API + MQTT ingest
│   │   ├── Dockerfile            ← multi-stage: build TS → runtime node
│   │   ├── package.json
│   │   ├── tsconfig.json
│   │   ├── version.json          ← versi + changelog untuk auto-update APK
│   │   └── src/
│   │       ├── index.ts          ← entry point, routing, MQTT subscriber
│   │       ├── db.ts             ← connection pool PostgreSQL
│   │       ├── swagger.ts        ← definisi OpenAPI
│   │       ├── auth/
│   │       │   └── firebase.ts   ← verifikasi ID token + baca role
│   │       ├── controllers/
│   │       │   ├── auth.controller.ts        ← login, requireAuth, requireRole
│   │       │   ├── telemetry.controller.ts   ← latest, history, summary, CSV
│   │       │   ├── app.controller.ts         ← versi & download APK
│   │       │   └── admin.controller.ts       ← daftar user, ubah role
│   │       └── services/
│   │           ├── analytics.service.ts      ← moving average, rate-of-rise
│   │           └── fcm.service.ts            ← push notifikasi (opsional)
│   │
│   ├── node-b-database/
│   │   └── init.sql              ← skema telemetry_logs & incident_events
│   │
│   ├── node-c-mqtt-backup/       ── Node C · broker lama + backup
│   │   ├── mosquitto/config/mosquitto.conf   ← konfigurasi Mosquitto (cadangan)
│   │   └── backup-service/
│   │       ├── Dockerfile
│   │       ├── backup_cron.sh    ← pg_dump harian 02:00, retensi 7 hari
│   │       └── restore.sh        ← pemulihan dari file .sql.gz
│   │
│   ├── portainer/
│   │   └── docker-compose.yml    ← GUI kelola Docker (dipisah dari stack utama)
│   │
│   ├── tunnel/
│   │   ├── config.yml            ← contoh Cloudflare Tunnel (locally-managed)
│   │   └── ngrok.yml             ← contoh ngrok (sudah pensiun)
│   │
│   ├── deploy/                   ── skrip bantu
│   │   ├── simulate_sensors.py   ← simulator sensor untuk demo
│   │   ├── set_custom_claims.mjs ← CLI ubah role via service account
│   │   ├── verify_stack.sh       ← smoke test stack
│   │   ├── setup_ssh_key.sh
│   │   ├── package.json
│   │   └── package-lock.json
│   │
│   └── distributed/              ── varian multi-VM (arsip, tidak dipakai)
│       ├── vm1-backend/
│       ├── vm2-database/
│       └── vm3-broker-backup/
│
├── hardware/                     ── PERANGKAT TEPI
│   ├── node1_esp32_sensor/
│   │   ├── platformio.ini        ← board esp32dev, lib PubSubClient + ArduinoJson
│   │   └── src/main.cpp          ← baca MQ-2/MQ-135, klasifikasi, publish
│   │
│   ├── node2_esp32_actuator/
│   │   ├── platformio.ini        ← board esp32dev, + DHT sensor library
│   │   └── src/main.cpp          ← DHT22, relay kipas, relay pompa, buzzer
│   │
│   ├── wokwi_full_system/
│   │   ├── sketch.ino            ← simulasi gabungan kedua node
│   │   └── diagram.json
│   │
│   ├── pcb/
│   │   ├── README_PCB.md         ← panduan desain PCB
│   │   ├── generate_schematic.py
│   │   └── schematic_pinout.png
│   │
│   ├── kicad_pcb/                ← proyek KiCad (.kicad_pcb, .kicad_sch, gerber)
│   │   └── 3dmodels/
│   │
│   └── casing_cad/
│       └── README_CASING.md      ← parameter cetak 3D (PETG, infill, toleransi)
│
├── mobile_flutter/               ── APLIKASI (Android + Web)
│   ├── pubspec.yaml
│   ├── analysis_options.yaml
│   ├── android/                  ← konfigurasi Android (google-services.json)
│   ├── web/                      ← template web bawaan Flutter
│   ├── web_dashboard/
│   │   ├── index.html            ← template dashboard (dipakai saat build)
│   │   └── app/index.html        ← halaman kecil untuk mengambil token akses
│   └── lib/
│       ├── main.dart             ← ENTRY POINT APLIKASI MOBILE
│       ├── dashboard_web/
│       │   └── main.dart         ← ENTRY POINT DASHBOARD WEB (terpisah)
│       ├── core/
│       │   ├── auth/auth_service.dart        ← Firebase Auth + Google Sign-In
│       │   ├── config/
│       │   │   ├── app_config.dart           ← host/port/topik/threshold
│       │   │   └── firebase_options.dart
│       │   ├── models/telemetry.dart
│       │   ├── network/
│       │   │   ├── api_client.dart           ← REST ke Node A
│       │   │   ├── mqtt_service.dart         ← subscribe & publish MQTT
│       │   │   ├── mqtt_client_factory.dart
│       │   │   ├── mqtt_client_factory_io.dart    ← Android: TCP/WS
│       │   │   └── mqtt_client_factory_web.dart   ← Web: WebSocket /mqtt
│       │   ├── services/
│       │   │   ├── notification_service.dart
│       │   │   └── local_storage.dart
│       │   ├── state/
│       │   │   ├── app_state.dart            ← satu sumber kebenaran
│       │   │   └── app_scope.dart
│       │   └── theme/aeroguard_theme.dart    ← Material 3 + warna keselamatan
│       ├── features/
│       │   ├── dashboard/                    ← gauge asap, CO, suhu, ringkasan
│       │   ├── history/                      ← grafik riwayat + ekspor CSV
│       │   ├── alert/                        ← SOS & peringatan
│       │   ├── floorplan_3d/                 ← denah isometrik 2.5D
│       │   ├── profile/
│       │   ├── settings_mqtt/                ← atur broker & REST URL
│       │   ├── auth/presentation/login_screen.dart
│       │   └── main_navigation_scaffold.dart
│       └── shared/widgets/                   ← komponen UI bersama
│
├── docs/                         ── DOKUMENTASI
│   ├── SETUP_VM.md               ← langkah install VM/VPS dari nol
│   ├── MQTT_CONTRACT.md          ← sumber kebenaran topik & payload
│   ├── AUTH_FIREBASE.md          ← setup Firebase & role
│   ├── DEMO_CHECKLIST.md         ← urutan demo saat sidang
│   ├── WOKWI_SIMULATION.md
│   ├── AeroGuard_Alur_Kerja_Aplikasi.docx
│   ├── AeroGuard_Alur_Kerja_Simple_Diagrams.docx
│   ├── AeroGuard_Komunikasi_App_ke_Server.docx
│   └── diagrams/
│       ├── README_DRAWIO.md
│       ├── PENJELASAN_ARSITEKTUR_SIMPLE.md
│       ├── aeroguard_final.drawio            ← alur sistem final
│       ├── aeroguard_arsitektur.drawio
│       ├── aeroguard_dfd.drawio
│       ├── aeroguard_use_case.drawio
│       ├── aeroguard_simple_arsitektur.drawio
│       ├── aeroguard_simple_arsitektur_LENGKAP.drawio
│       ├── aeroguard_simple_arsitektur_revisi_1.drawio
│       └── aeroguard_simple_dfd.drawio
│
├── web_dashboard/
│   └── index.html                ← sisa versi lama (HTML/CSS/JS murni, tidak dipakai)
│
├── Wokwi/                        ── proyek Wokwi per perangkat
│   ├── Device 1 AeroGuard/
│   └── Device 2 AeroGuard/
│
├── 3d_model/                     ← model Blender & glTF denah ruangan
│   ├── concept 1.blend
│   ├── comcept 2.blend
│   └── floorplan_room.glb
│
└── mcp-servers/
    └── kicad-mcp/                ← tooling MCP untuk KiCad (tidak terkait runtime)
```

---

## 4. Kontrak MQTT

Sumber kebenaran lengkap: `docs/MQTT_CONTRACT.md`.

| Topik | Arah | Frekuensi |
|---|---|---|
| `aeroguard/room/smoke` | Node 1 → broker | 2 detik |
| `aeroguard/room/climate` | Node 2 → broker | 3 detik |
| `aeroguard/room/control/fan` | app/backend → Node 2 | sesuai perintah |
| `aeroguard/room/control/siren` | app/backend → Node 2 | sesuai perintah |
| `aeroguard/room/status` | Node 2 (LWT) | saat connect/disconnect |

Contoh payload:

```json
// aeroguard/room/smoke
{"node_id":"ESP32-SENS-01","smoke_adc":142,"co_adc":38,"status":"AMAN",
 "preheated":true,"uptime_sec":1240,"timestamp":1729420000}

// aeroguard/room/climate
{"node_id":"ESP32-ACT-01","temperature":28.4,"humidity":62.0,
 "fan_state":false,"siren_state":false,"timestamp":1729420000}

// aeroguard/room/control/fan
{"target":"exhaust_fan","action":"ON","source":"flutter_admin"}

// aeroguard/room/control/siren
{"action":"TEST","duration_sec":3}
```

Ambang status (dihitung di firmware, bukan di server):

| Besaran | WASPADA | BAHAYA |
|---|---:|---:|
| MQ-2 asap | ≥ 200 ADC | ≥ 300 ADC |
| MQ-135 gas | ≥ 100 ADC | ≥ 200 ADC |
| Suhu | ≥ 35 °C | ≥ 50 °C |

Port broker: **1883** TCP, **8083** WebSocket dengan path **`/mqtt`**, **8084** WSS.
Path `/mqtt` wajib sama di Mosquitto maupun EMQX — jangan diubah.

---

## 5. REST API

Base: `https://api.chizuui.com` (production) atau `http://20.92.116.74:3000`.
Dokumentasi interaktif: `/docs`.

| Method | Path | Auth | Keterangan |
|---|---|---|---|
| GET | `/api/v1/health` | publik | status DB, MQTT, uptime |
| GET | `/api/v1/app/version` | publik | versi + changelog + URL APK |
| GET | `/api/v1/app/download` | publik | stream berkas APK |
| POST | `/api/v1/auth/login` | publik | tukar Firebase ID token |
| GET | `/api/v1/auth/me` | Bearer | profil + role dari token |
| GET | `/api/v1/telemetry/latest` | Bearer | satu baris terbaru |
| GET | `/api/v1/telemetry/history` | Bearer | `?range=24h&limit=300` |
| GET | `/api/v1/telemetry/summary` | Bearer | puncak, rata-rata, insiden |
| GET | `/api/v1/telemetry/export-csv` | Bearer | `?range=24h` → `text/csv` |
| GET | `/api/v1/admin/users` | Bearer + admin | daftar akun Firebase |
| PATCH | `/api/v1/admin/users/:uid/role` | Bearer + admin | ubah role |
| POST | `/api/v1/devices/fan` | Bearer + admin | `{action: ON\|OFF\|AUTO}` |
| POST | `/api/v1/devices/siren` | Bearer + admin | `{action: TEST, duration_sec}` |

Nilai `range`: `1h`, `6h`, `24h`, `7d`, `30d`.

Contoh cepat:

```bash
curl https://api.chizuui.com/api/v1/health
curl "https://api.chizuui.com/api/v1/telemetry/history?range=24h&limit=10" \
     -H "Authorization: Bearer <ID_TOKEN>"
```

---

## 6. Autentikasi & role

Firebase project **`aeroguard-iot-pbl`**. Provider: email/password dan Google.

```mermaid
sequenceDiagram
    participant U as Pengguna
    participant F as Firebase Auth
    participant A as Node A
    U->>F: login (email/password atau Google)
    F-->>U: ID token JWT (±1 jam)
    U->>A: POST /auth/login {idToken}
    A->>F: verifikasi tanda tangan (firebase-admin)
    A-->>U: profil + role (admin/viewer)
    U->>A: request berikutnya (Bearer token)
```

Urutan penentuan role:

1. Custom claim `role === 'admin'` di token → **admin**
2. Email terdaftar di env `ADMIN_EMAILS` → **admin**
3. Selain itu → **viewer** (default aman, hanya baca)

Role diubah lewat tombol **Kelola user** di dashboard web (hanya tampil untuk
akun admin). Pengguna harus logout/login ulang karena token lama masih membawa
claim lama.

Prasyarat untuk mengelola role: file service account Firebase di
`cloud/firebase-service-account.json` (unduh dari Firebase Console → Project
settings → Service accounts → Generate new private key). File ini sudah ada di
`.gitignore` — **jangan pernah di-commit**.

---

## 7. Wiring hardware

**Node 1 — ESP32 WROOM-32D 38-pin (sensor)**

| Komponen | Pin modul | GPIO |
|---|---|---|
| MQ-2 (asap) | AOUT | **34** (ADC1), pembagi 10k/10k |
| MQ-135 (gas/CO) | AOUT | **35** (ADC1), pembagi 10k/10k |
| DHT22 | DATA | **4** (pull-up 10k) |
| RGB LED | R / G / B | **25 / 26 / 27** (220 Ω) |

**Node 2 — ESP32 WROOM-32D 38-pin (aktuator)**

| Komponen | Pin modul | GPIO |
|---|---|---|
| DHT22 | DATA | **4** (pull-up 10k) |
| Relay kipas | IN | **5** (modul active-LOW) |
| Relay pompa | IN | **18** |
| Buzzer aktif | + | **16** |

> **Peringatan daya:** heater MQ-2/MQ-135 dan koil relay **wajib** memakai
> adaptor 5 V 2 A terpisah dengan GND bersama. Jangan mengambil daya dari pin
> 5 V USB MCU — brownout dan pembacaan ADC melayang.

Detail: `hardware/pcb/README_PCB.md`, `hardware/casing_cad/README_CASING.md`.

---

## 8. Cara menjalankan — backend (Docker)

### 8.1 Prasyarat VM

Ubuntu 22.04/24.04, minimal 2 GB RAM, 20 GB disk. Apache2 untuk web statis.

```bash
# Docker Engine + Compose plugin
sudo apt-get update
sudo apt-get install -y ca-certificates curl gnupg lsb-release
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
sudo chmod a+r /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io \
                        docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker $USER
```

### 8.2 Siapkan berkas konfigurasi

```bash
cd cloud
cp .env.example .env
nano .env          # isi DB_PASS, FIREBASE_PROJECT_ID, ADMIN_EMAILS
```

Berkas yang **tidak** boleh di-commit (semua sudah di `.gitignore`):

- `cloud/.env`
- `cloud/firebase-service-account.json`

### 8.3 Nyalakan stack

```bash
docker compose up -d
docker compose ps
```

Container yang muncul:

| Container | Port | Fungsi |
|---|---|---|
| `aeroguard_node_a_backend` | 3000 | Express API |
| `aeroguard_node_b_db` | 5432 | PostgreSQL 15 |
| `aeroguard_node_c_mqtt` | 1883, 8083, 18083 | EMQX |
| `aeroguard_node_c_backup` | — | cron `pg_dump` 02:00 |

### 8.4 Verifikasi

```bash
curl http://localhost:3000/api/v1/health
# {"status":"ok","database":"up","mqtt":"connected",...}

curl -o /dev/null -w '%{http_code}\n' http://localhost:3000/docs/   # 200
```

### 8.5 Buka firewall

```bash
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 3000/tcp
sudo ufw allow 1883/tcp
sudo ufw allow 5432/tcp
sudo ufw allow 9000/tcp     # Portainer
sudo ufw allow 18083/tcp    # dashboard EMQX
sudo ufw enable
```

Di cloud (Azure/AWS), port yang sama juga harus dibuka di **NSG / security group**.

### 8.6 Portainer (opsional, GUI kelola Docker)

```bash
cd cloud/portainer
docker volume create portainer_data
docker compose up -d
```

Buka `http://<ip>:9000`, buat akun admin saat pertama kali. Ada batas 5 menit
untuk menyelesaikan setup; kalau lewat, container di-restart untuk membuka kunci.

---

## 9. Cara menjalankan — firmware ESP32

### 9.1 Prasyarat

- VS Code + ekstensi **PlatformIO**
- Dua board ESP32 WROOM-32D 38-pin
- Adaptor 5 V 2 A untuk sensor gas + relay

### 9.2 Isi kredensial

Edit `hardware/node1_esp32_sensor/src/main.cpp` (baris ~20–28):

```cpp
const char* WIFI_SSID     = "nama-wifi";
const char* WIFI_PASSWORD = "password-wifi";
const char* MQTT_HOST     = "20.92.116.74";   // IP publik VM
const uint16_t MQTT_PORT  = 1883;
```

Lakukan hal yang sama di `hardware/node2_esp32_actuator/src/main.cpp`.

> Node 2 (ESP8266/ESP32) memakai **TCP polos** karena modul tidak memuat
> sertifikat TLS. Jadi harus lewat IP publik `20.92.116.74:1883`, bukan
> `mqtt.chizuui.com:443`.

### 9.3 Build & upload

```bash
cd hardware/node1_esp32_sensor
pio run -t upload
pio device monitor        # 115200 baud
```

Ulangi untuk `hardware/node2_esp32_actuator`.

### 9.4 Uji tanpa perangkat (Wokwi)

Buka `hardware/wokwi_full_system/sketch.ino` di [wokwi.com](https://wokwi.com),
sesuaikan `MQTT_HOST`, lalu jalankan. Detail: `docs/WOKWI_SIMULATION.md`.

---

## 10. Cara menjalankan — aplikasi Flutter

### 10.1 Prasyarat

Flutter 3.4x, Android SDK. Cek dengan `flutter doctor`.

### 10.2 Ambil dependensi

```bash
cd mobile_flutter
flutter pub get
```

### 10.3 Jalankan

```bash
flutter run -d chrome                 # versi web
flutter run -d <device-id>            # Android
flutter devices                       # daftar perangkat
```

### 10.4 Konfigurasi server

Aplikasi start dalam **Mode Demo** (data disimulasikan). Untuk data nyata:

1. Tab **Perangkat** → matikan **Mode Demo**
2. Isi host broker: `20.92.116.74`, port `1883`
3. Isi REST URL: `http://20.92.116.74:3000` (atau `https://api.chizuui.com`)
4. Klik **Simpan Konfigurasi** (tersimpan di `shared_preferences`)

Nilai default ada di `lib/core/config/app_config.dart`.

### 10.5 Build APK

```bash
flutter build apk --release
# hasil: build/app/outputs/flutter-apk/app-release.apk
```

Saat ini APK terbaru tersedia di `http://20.92.116.74/apk/aeroguard-latest.apk`.

---

## 11. Cara menjalankan — dashboard web

Dashboard web adalah **entry point terpisah** di `lib/dashboard_web/main.dart`.
Aplikasi mobile tidak tersentuh.

### 11.1 Mode pengembangan

```bash
cd mobile_flutter
flutter run -d chrome -t lib/dashboard_web/main.dart
```

### 11.2 Build rilis

```bash
cd mobile_flutter
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn
```

`flutter build web` menimpa `index.html` dengan template aplikasi. Ganti dulu:

```bash
python - <<'PY'
src = open('web_dashboard/index.html', encoding='utf-8').read().replace('$FLUTTER_BASE_HREF', '/')
open('build/web/index.html', 'w', encoding='utf-8').write(src)
PY
```

### 11.3 Pasang di server

```bash
scp build/web/main.dart.js build/web/index.html user@host:/tmp/
ssh user@host "sudo cp /tmp/main.dart.js /tmp/index.html /var/www/html/ && \
               sudo chown www-data:www-data /var/www/html/main.dart.js /var/www/html/index.html"
```

Kalau ada perubahan aset (ikon/font), salin seluruh `build/web/*` dan bersihkan
dulu `assets/`, `canvaskit/`, `flutter*.js` lama di `/var/www/html`.

### 11.4 Akses produksi

| URL | Isi |
|---|---|
| `https://panel.chizuui.com/` | Dashboard monitoring |
| `https://panel.chizuui.com/app/` | Halaman ambil token akses |
| `https://api.chizuui.com/docs/` | Swagger API |
| `https://dashboard.chizuui.com/` | Portainer |

Kartu sensor tampil tanpa login (MQTT langsung). Riwayat, grafik, tabel, dan
ekspor CSV butuh token — ambil lewat halaman `/app/` lalu klik **Buka dashboard**.
Token berlaku ±1 jam.

---

## 12. Data dummy untuk demo

Simulator mengirim payload persis seperti firmware asli.

```bash
pip install paho-mqtt
python cloud/deploy/simulate_sensors.py
```

| Skenario | Perintah | Efek |
|---|---|---|
| Dinamis (default) | `--scenario random` | Naik-turun, sesekali melonjak |
| Normal | `--scenario normal` | AMAN, asap ~150, suhu ~30 °C |
| Waspada | `--scenario warning` | WASPADA, asap ~240, suhu ~38 °C |
| Kebakaran | `--scenario danger` | BAHAYA, asap ~450, suhu > 55 °C |

Opsi lain:

```bash
# interval 1 detik
python cloud/deploy/simulate_sensors.py --scenario danger --interval 1

# lewat TCP lokal (tanpa TLS)
python cloud/deploy/simulate_sensors.py --host 20.92.116.74 --port 1883 --scenario normal
```

Hentikan dengan **Ctrl + C**.

---

## 13. Tunnel & domain publik

Tunnel memakai **Cloudflare Tunnel** dengan mode *dashboard-managed* (konfigurasi
diatur di Cloudflare Zero Trust, bukan file lokal).

### 13.1 Pasang cloudflared di server

```bash
# token diambil dari Zero Trust → Networks → Tunnels → nama tunnel
sudo mkdir -p /etc/cloudflared
echo "<TUNNEL_TOKEN>" | sudo tee /etc/cloudflared/token > /dev/null
sudo chmod 600 /etc/cloudflared/token

sudo tee /etc/systemd/system/cloudflared.service > /dev/null <<'EOF'
[Unit]
Description=Cloudflare Tunnel client
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/cloudflared --no-autoupdate tunnel --protocol http2 run --token-file /etc/cloudflared/token
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now cloudflared
```

### 13.2 Daftar hostname yang dipakai

| Hostname | Target | Keterangan |
|---|---|---|
| `api.<domain>` | `http://localhost:3000` | REST API |
| `mqtt.<domain>` | `http://localhost:8083` | **wajib**, WebSocket MQTT untuk web |
| `panel.<domain>` | `http://localhost:80` | dashboard web |
| `dashboard.<domain>` | `http://localhost:9000` | Portainer |
| `emqx.<domain>` | `http://localhost:18083` | dashboard EMQX |

Semua memakai **Type: HTTP**. Memilih HTTPS pada port yang melayani HTTP
menghasilkan **502 Bad Gateway**.

### 13.3 Catatan

- **ngrok sudah tidak dipakai.** Port 1883 terbuka langsung di NSG, jadi ESP32
  dan aplikasi Android menembak IP publik tanpa perantara.
- Jangan mengarahkan `mqtt.<domain>` ke port 18083 — dashboard web akan mati.
- Sebaiknya lindungi `dashboard.<domain>` dan `emqx.<domain>` dengan Cloudflare
  Access agar tidak terbuka untuk publik.

---

## 14. Database & backup

### 14.1 Skema

`cloud/node-b-database/init.sql` membuat dua tabel di schema `public`:

| Tabel | Isi |
|---|---|
| `telemetry_logs` | `node_id`, `smoke_adc`, `co_adc`, `temperature`, `humidity`, `status`, `recorded_at` |
| `incident_events` | `event_type`, `severity`, `description`, `created_at` |

### 14.2 Akses manual (HeidiSQL / pgAdmin / psql)

| Field | Nilai |
|---|---|
| Network type | **PostgreSQL** (bukan MySQL) |
| Host | `20.92.116.74` |
| Port | `5432` |
| User | `aeroguard_user` |
| Password | lihat `cloud/.env` (`DB_PASS`) |
| Database | **`aeroguard_db`** |

Kalau daftar tabel terlihat kosong, kamu sedang terhubung ke database `postgres`.
Isi field **Databases** dengan `aeroguard_db`, lalu buka folder `public`.

Lewat terminal:

```bash
docker exec -it aeroguard_node_b_db psql -U aeroguard_user -d aeroguard_db
```

### 14.3 Backup

Container `aeroguard_node_c_backup` menjalankan cron tiap **02:00** (WIB):

```
pg_dump -h node-b-database -U aeroguard_user aeroguard_db | gzip > /backups/aeroguard_db_<timestamp>.sql.gz
```

Retensi 7 hari. Pemulihan:

```bash
docker exec -it aeroguard_node_c_backup /restore.sh /backups/<file>.sql.gz
```

---

## 15. Auto-update APK

Endpoint publik untuk mendistribusikan versi baru:

```bash
curl https://api.chizuui.com/api/v1/app/version
```

```json
{
  "latest_version": "v2.5.0",
  "version_code": 25,
  "min_supported_version": "v2.0.0",
  "force_update": false,
  "release_date": "2026-11-08",
  "download_url": "https://api.chizuui.com/api/v1/app/download",
  "file_size_mb": 60.6,
  "changelog": [
    "Label ambang bahaya di grafik riwayat diperjelas",
    "Fitur ekspor berkas telemetri ke format CSV",
    "Peningkatan akurasi skala nilai sensor"
  ]
}
```

### 15.1 Merilis versi baru

1. Build APK baru dan salin ke server:

   ```bash
   cp build/app/outputs/flutter-apk/app-release.apk aeroguard-latest.apk
   scp aeroguard-latest.apk user@host:/var/www/html/apk/
   ssh user@host "sudo chown www-data:www-data /var/www/html/apk/aeroguard-latest.apk"
   ```

2. Perbarui `cloud/node-a-backend/version.json` (versi + changelog). File ini
   di-mount ke container, jadi **tanpa rebuild**.

3. Cek hasilnya lewat `/api/v1/app/version`.

> Sisi Flutter untuk dialog pembaruan (versi + changelog + unduh) **belum
> dibuat**. Rencananya memakai `package_info_plus` + `open_filex`.

---

## 16. Status implementasi

| Bagian | Status |
|---|---|
| Firmware Node 1 & Node 2 | Kode lengkap; **`MQTT_HOST` masih placeholder**, belum di-flash ke perangkat fisik |
| Wokwi simulasi | Siap pakai |
| Backend REST + MQTT ingest | Berjalan di production |
| Analitik (moving average, rate-of-rise) | Berjalan, insiden tercatat otomatis |
| Autentikasi Firebase | Berjalan (email/password + Google) |
| Kelola role admin/viewer | Berjalan, bisa dari dashboard web |
| Ekspor CSV | Berjalan, dari aplikasi dan dashboard |
| Aplikasi Flutter (6 layar) | Selesai; `flutter analyze` menyisakan 1 warning lama di `profile_dialog.dart` |
| Dashboard web monitoring | Berjalan, dark mode, grafik interaktif, ekspor CSV |
| EMQX + dashboard broker | Berjalan (menggantikan Mosquitto; Mosquitto disimpan sebagai cadangan) |
| PostgreSQL + backup harian | Berjalan |
| Cloudflare Tunnel | Berjalan untuk 5 subdomain |
| ngrok | Dinonaktifkan |
| Portainer | Berjalan |
| Push notification FCM | Endpoint siap, service account sudah ada; klien baru notifikasi lokal |
| Auto-update APK di aplikasi | Endpoint siap, sisi Flutter belum |
| PCB & casing 3D | Desain dan panduan siap, belum dicetak |

---

## 17. Troubleshooting

| Gejala | Penyebab umum | Solusi |
|---|---|---|
| `502 Bad Gateway` di browser | Rute tunnel memakai `HTTPS` untuk port yang melayani HTTP | Ubah Service Type ke **HTTP** |
| Dashboard kosong/hitam di bawah top bar | Layout crash karena `Expanded` di dalam `SingleChildScrollView` | Pakai `SizedBox` dengan tinggi eksplisit |
| Kartu sensor tidak terisi | WebSocket MQTT gagal | Cek indikator `MQTT` di kanan atas; pastikan `mqtt.<domain>` mengarah ke port 8083 |
| Grafik/tabel kosong, tertulis "perlu token" | Token tidak ada atau kedaluwarsa (1 jam) | Ambil ulang lewat `/app/` |
| Tooltip grafik tidak muncul | `getTooltipItems` mengembalikan jumlah item berbeda dengan `touchedSpots` | Kembalikan `null` untuk baris kedua |
| Teks sumbu kanan bertumpuk | Dua sumbu Y dengan interval berbeda | Sumbu kanan dimatikan, nilai detail lewat tooltip |
| Tabel kosong di HeidiSQL | Terhubung ke database `postgres` | Isi *Databases* dengan `aeroguard_db`, buka schema `public` |
| Portainer `unhealthy` | Image from-scratch tanpa shell/wget | Healthcheck sudah dihapus; status `running` cukup |
| ESP32 gagal konek | `MQTT_HOST` masih `YOUR_VPS_IP` | Isi `20.92.116.74`, port `1883` |
| `flutter` error `shared.sh` | Path repo mengandung `{` | Jalankan `flutter.bat` langsung dari folder SDK |
| `web_dashboard/index.html` root | Sisa versi lama, tidak dipakai | Boleh dihapus |
| Backend gagal build (`error TS`) | Tipe/huruf besar-kecil salah | Cek log: `docker compose build node-a-backend` |

Perintah diagnosis cepat di server:

```bash
docker compose ps
docker compose logs --tail 50 node-a-backend
docker exec -i aeroguard_node_b_db psql -U aeroguard_user -d aeroguard_db \
  -c "SELECT count(*) FROM telemetry_logs;"
sudo journalctl -u cloudflared -n 30 --no-pager
curl -s http://localhost:3000/api/v1/health
```

---

## Lisensi & kredit

Proyek mata kuliah **PBL Semester 3**. Stack: PlatformIO · Express + TypeScript ·
PostgreSQL · EMQX · Flutter + Firebase · Cloudflare Tunnel · Docker · Apache.
