# AeroGuard IoT

Sistem deteksi dini kebakaran dan evakuasi asap otomatis berbasis **Multi-Node IoT** menggunakan protokol **MQTT**
(proyek PBL Semester 3, Teknik Komputer, Politeknik Negeri Jember).

Dua perangkat ESP32 (sensor dan aktuator) mengirim data lewat MQTT ke broker EMQX. Backend Express menyimpan data
ke MySQL dan menyediakan REST API. Aplikasi Flutter (Android dan web dari satu kode) menampilkan data real-time,
riwayat, dan mengendalikan kipas serta sirine.

## Daftar isi

1. [Arsitektur](#arsitektur)
2. [Struktur repositori](#struktur-repositori)
3. [Setup cloud (backend, database, broker)](#1-setup-cloud)
4. [Uji REST API: register, login, dan lainnya](#2-uji-rest-api)
5. [Setup hardware (ESP32)](#3-setup-hardware)
6. [Aplikasi Flutter](#4-aplikasi-flutter)
7. [Uji tanpa perangkat (simulator)](#5-uji-tanpa-perangkat)
8. [Troubleshooting](#troubleshooting)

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
   nginx load balancer :3000                       Aplikasi Flutter / Web
     ├─ backend-rest-1, backend-rest-2 (REST)      (MQTT WebSocket + REST)
     └─ backend-ingest (subscriber MQTT, analitik, push, backup)
                 ▼
      MySQL 8.0 (Node B)  ──►  Backup harian mysqldump (02:00 UTC, simpan 7 hari)
```

Status dihitung **di ESP32** (edge): `AMAN`, `WASPADA`, `BAHAYA`, ditambah `SENSOR_ERROR` bila sensor lepas/rusak.
Bila MQTT terputus lebih dari 15 detik saat status terakhir `BAHAYA`, Device 2 mengunci kipas dan sirine menyala
(**fail-safe lokal**).

Fitur utama:

- Deteksi asap/LPG (MQ-2), api (Flame Sensor), suhu dan kelembapan (DHT22) dengan auto-baseline dan moving average.
- Evakuasi otomatis: kipas exhaust dan sirine (putus-putus saat WASPADA, kontinu saat BAHAYA).
- Aplikasi Android dan web: dashboard real-time, grafik riwayat, ekspor CSV, tombol SOS, mode gelap,
  login sidik jari (Android), pembaruan aplikasi otomatis (OTA), tab Admin (kelola pengguna, backup & restore).
- Login sendiri (JWT HS256, kata sandi bcrypt) dengan peran **admin** (kontrol perangkat) dan **viewer** (hanya lihat).
- Autentikasi dan otorisasi MQTT per peran (lihat `docs/MQTT_CONTRACT.md` bagian 6).

## Struktur repositori

| Folder | Isi |
|---|---|
| `cloud/` | `docker-compose.yml`, backend `node-a-backend`, database `node-b-database`, backup `node-c-mqtt-backup`, load balancer `nginx/`, skrip `deploy/` |
| `hardware/device_1` | Firmware Device 1 (sensor) dan sketsa kalibrasi |
| `hardware/device_2` | Firmware Device 2 (aktuator) |
| `hardware/kicad_pcb`, `casing_cad` | PCB Device 1 dan 2 (KiCad 9) dan spesifikasi casing |
| `mobile_flutter/` | Aplikasi Flutter (`lib/main.dart`) dan dashboard web (`lib/dashboard_web/main.dart`) |
| `docs/` | Kontrak MQTT, checklist demo, diagram draw.io/SVG, modul belajar backend |
| `HANDOFF.md` | Dokumentasi teknis lengkap dan runbook operasional |

---

## 1. Setup cloud

### Prasyarat

- Server Linux (atau Windows dengan Docker Desktop) yang sudah terpasang **Docker** dan **Docker Compose v2**.
- Port terbuka: `3000` (REST API), `1883` (MQTT TCP), `8083` (MQTT WebSocket), `18083` (dashboard EMQX),
  MySQL `3306` dan phpMyAdmin `8081` sengaja hanya terikat ke `127.0.0.1` (akses lewat SSH tunnel).
- Python 3 (tanpa library tambahan) untuk skrip `deploy/setup_mqtt_auth.py`.

### Langkah

```bash
git clone <url-repo> aeroguard-iot
cd aeroguard-iot/cloud

# 1. Buat file konfigurasi rahasia
cp .env.example .env
nano .env            # isi semua nilai ISI_..., lalu:
chmod 600 .env
```

Isi minimal `.env`:

| Variabel | Keterangan |
|---|---|
| `DB_USER`, `DB_PASS`, `DB_NAME` | Akun MySQL. `DB_PASS` juga menjadi password root MySQL. |
| `JWT_SECRET` | String acak **minimal 16 karakter**. Kurang dari itu backend menolak login. |
| `JWT_TTL_HOURS` | Masa berlaku token (bawaan 168 jam = 7 hari). |
| `ADMIN_EMAILS` | Email (pisah koma) yang otomatis menjadi **admin** saat mendaftar. Email lain menjadi **viewer**. |
| `EMQX_DASH_USER`, `EMQX_DASH_PASS` | Login dashboard EMQX di port 18083. |
| `MQTT_BACKEND_PASS`, `MQTT_SENSOR_PASS`, `MQTT_ACTUATOR_PASS` | Password akun MQTT untuk backend, Device 1, Device 2. |

Gunakan huruf dan angka saja untuk password (hindari `$ # " ' \` `).

```bash
# 2. Build dan jalankan stack
docker compose build backend-ingest
docker compose up -d

# 3. Cek semua container berjalan
docker compose ps

# 4. Cek kesehatan backend
curl http://localhost:3000/api/v1/health

# 5. (Setelah firmware dan aplikasi siap) aktifkan login MQTT di EMQX
python3 deploy/setup_mqtt_auth.py

# 6. (Opsional) verifikasi seluruh stack
bash deploy/verify_stack.sh
```

Catatan:

- `mosquitto-legacy` (broker cadangan) dan `cloudflared-tunnel` ada di file tetapi memakai `profiles`,
  jadi tidak ikut `docker compose up -d`. Jalankan dengan `--profile legacy` / `--profile tunnel` bila perlu.
- Tabel database dibuat otomatis dari `node-b-database/init.sql` dan `001_users.sql` saat volume MySQL
  pertama kali dibuat. Bila volume sudah ada, skrip ini tidak dijalankan ulang.
- Push notification butuh `cloud/firebase-service-account.json`. Tanpa file itu backend tetap jalan,
  hanya `push: disabled` di health.
- `.env` dan `firebase-service-account.json` sudah di `.gitignore`. Jangan di-commit.

Alamat setelah stack berjalan:

| Layanan | URL |
|---|---|
| REST API | `http://<host>:3000/api/v1/...` |
| Swagger UI (uji API lewat browser) | `http://<host>:3000/docs` |
| Dashboard EMQX | `http://<host>:18083` |
| phpMyAdmin (auto-login) | `ssh -N -L 8081:localhost:8081 <user>@<host>`, lalu `http://localhost:8081` |
| MySQL (HeidiSQL/DBeaver) | koneksi **SSH tunnel** ke `<host>`, lalu `127.0.0.1:3306` |

---

## 2. Uji REST API

Semua contoh memakai `BASE=http://localhost:3000`. Ganti dengan IP server atau domain publik bila menguji dari luar.

Cara paling mudah tanpa terminal: buka **`http://<host>:3000/docs`** (Swagger UI), pilih endpoint,
klik **Try it out**, isi body, lalu **Execute**. Untuk endpoint yang butuh login, klik **Authorize** dan tempel token.

Di bawah ini contoh dengan `curl` (Linux/macOS/Git Bash) dan PowerShell.

### Format umum

- Body request dan respons berupa JSON.
- Endpoint yang butuh login memakai header `Authorization: Bearer <token>`.
- Error selalu berbentuk `{ "message": "..." }` (endpoint telemetri memakai `{ "error": "..." }`).

| Kode | Arti |
|---|---|
| 200 / 201 | Berhasil (201 untuk data baru dibuat) |
| 400 | Input tidak valid (email salah format, password lemah, dll.) |
| 401 | Belum login, token salah/kedaluwarsa, atau email/password salah |
| 403 | Login berhasil tetapi peran tidak cukup (viewer mengakses endpoint admin), atau akun dinonaktifkan |
| 409 | Konflik (email sudah terdaftar, proses backup lain sedang berjalan) |
| 500 | Kesalahan server/database |

### 2.1 Health check (publik)

```bash
curl $BASE/api/v1/health
```

```json
{ "status": "ok", "database": "up", "mqtt": "connected", "push": "enabled", "uptime_sec": 3600 }
```

`status` menjadi `degraded` bila database tidak bisa dihubungi.

### 2.2 Register

Aturan: email valid, password **minimal 8 karakter dan memuat huruf serta angka**. `name` opsional
(bila kosong diambil dari bagian depan email).

```bash
curl -X POST $BASE/api/v1/auth/register \
  -H "Content-Type: application/json" \
  -d '{"email":"budi@contoh.com","password":"rahasia123","name":"Budi"}'
```

PowerShell:

```powershell
$BASE = "http://localhost:3000"
Invoke-RestMethod -Method Post -Uri "$BASE/api/v1/auth/register" -ContentType "application/json" `
  -Body '{"email":"budi@contoh.com","password":"rahasia123","name":"Budi"}'
```

Respons sukses (`201 Created`):

```json
{
  "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIzIiwi...",
  "user": { "id": 3, "email": "budi@contoh.com", "name": "Budi", "role": "viewer" }
}
```

`role` menjadi `"admin"` bila email tercantum di `ADMIN_EMAILS` pada `.env`. Register langsung
mengembalikan token, jadi tidak perlu login lagi.

Respons gagal:

| Kode | Contoh `message` |
|---|---|
| 400 | `Format email tidak valid.` / `Kata sandi minimal 8 karakter.` / `Kata sandi harus memuat angka.` |
| 409 | `Email ini sudah terdaftar. Silakan masuk.` |

### 2.3 Login

```bash
curl -X POST $BASE/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"budi@contoh.com","password":"rahasia123"}'
```

PowerShell (sekaligus menyimpan token ke variabel):

```powershell
$res = Invoke-RestMethod -Method Post -Uri "$BASE/api/v1/auth/login" -ContentType "application/json" `
  -Body '{"email":"budi@contoh.com","password":"rahasia123"}'
$TOKEN = $res.token
$res.user
```

Respons sukses (`200 OK`):

```json
{
  "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIzIiwi...",
  "user": { "id": 3, "email": "budi@contoh.com", "name": "Budi", "role": "viewer" }
}
```

Respons gagal:

| Kode | `message` |
|---|---|
| 400 | `Email dan kata sandi wajib diisi.` |
| 401 | `Email atau kata sandi salah.` |
| 403 | `Akun ini dinonaktifkan administrator.` |

Isi token: JWT HS256 dengan klaim `sub` (id user), `email`, `role`, `iat`, `exp`, dan `acl` (izin MQTT).
Token yang sama dipakai aplikasi sebagai **password MQTT** ke EMQX. Isi token bisa dilihat di
[jwt.io](https://jwt.io) (jangan tempel token produksi ke situs pihak ketiga).

Simpan token untuk contoh berikutnya (bash):

```bash
TOKEN=$(curl -s -X POST $BASE/api/v1/auth/login -H "Content-Type: application/json" \
  -d '{"email":"budi@contoh.com","password":"rahasia123"}' | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])")
```

### 2.4 Profil dan ganti password (butuh login)

```bash
curl $BASE/api/v1/auth/me -H "Authorization: Bearer $TOKEN"
```

```json
{ "id": 3, "email": "budi@contoh.com", "name": "Budi", "role": "viewer" }
```

Tanpa token atau token salah: `401` `{ "message": "Sesi tidak valid, silakan masuk kembali" }`.
Token kedaluwarsa: `401` `{ "message": "Sesi kedaluwarsa, silakan masuk kembali" }`.

```bash
curl -X POST $BASE/api/v1/auth/password -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"current_password":"rahasia123","new_password":"rahasiaBaru456"}'
# -> { "ok": true }   atau 401 { "message": "Kata sandi saat ini salah." }
```

PowerShell untuk endpoint yang butuh login:

```powershell
$H = @{ Authorization = "Bearer $TOKEN" }
Invoke-RestMethod -Uri "$BASE/api/v1/auth/me" -Headers $H
```

### 2.5 Telemetri (butuh login, admin atau viewer)

Parameter `range`: `1h`, `6h`, `24h` (bawaan), `7d`, `30d`.

```bash
# Data terakhir
curl $BASE/api/v1/telemetry/latest -H "Authorization: Bearer $TOKEN"
```

```json
{
  "node_id": "ESP32-SENS-01", "smoke_adc": 120, "flame_pct": 0,
  "temperature": 28.4, "humidity": 61.2, "status": "AMAN",
  "recorded_at": "2026-12-06T08:15:02.000Z"
}
```

(`null` bila tabel masih kosong.)

```bash
# Riwayat (limit 1-2000, bawaan 200)
curl "$BASE/api/v1/telemetry/history?range=24h&limit=100" -H "Authorization: Bearer $TOKEN"
# -> { "range": "24h", "count": 100, "data": [ { "id": ..., "smoke_adc": ..., "status": "AMAN", "recorded_at": "..." }, ... ] }

# Ringkasan + 10 insiden terakhir
curl "$BASE/api/v1/telemetry/summary?range=7d" -H "Authorization: Bearer $TOKEN"
# -> { "range": "7d", "peak_smoke": 640, "avg_smoke": 118, "avg_temperature": 28.9,
#      "sample_count": 30211, "incidents": [ { "event_type": "...", "severity": "...", ... } ] }

# Ekspor CSV ke file
curl -o telemetri.csv "$BASE/api/v1/telemetry/export-csv?range=24h" -H "Authorization: Bearer $TOKEN"
# Isi: Timestamp,Smoke_ADC,Flame_Pct,Temperature_C,Humidity_Pct,Status
```

### 2.6 Kontrol perangkat (khusus admin)

Endpoint ini mem-publish perintah MQTT ke Device 2/Device 1. Akun **viewer** mendapat
`403` `{ "message": "Akses ditolak. Endpoint ini butuh peran \"admin\"." }`.

```bash
# Kipas: ON / OFF / AUTO
curl -X POST $BASE/api/v1/devices/fan -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"action":"ON"}'
# -> { "published": true, "action": "ON" }

# Sirine: ON / OFF / TEST (duration_sec untuk TEST, bawaan 3)
curl -X POST $BASE/api/v1/devices/siren -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"action":"TEST","duration_sec":3}'
# -> { "published": true, "action": "TEST", "duration_sec": 3 }

# Kalibrasi ulang baseline sensor Device 1 (lakukan di udara bersih)
curl -X POST $BASE/api/v1/devices/calibrate -H "Authorization: Bearer $TOKEN"
# -> { "published": true, "action": "CALIBRATE" }
```

`published: true` hanya berarti pesan terkirim ke broker. Pastikan perangkat benar-benar bereaksi
dengan melihat Serial Monitor atau field `fan_state` / `siren_state` di topik `climate`.

`ON`/`OFF` mengaktifkan *manual override*. Kirim `AUTO` agar kipas kembali mengikuti status sensor.

### 2.7 Kelola pengguna (khusus admin)

```bash
# Daftar pengguna
curl $BASE/api/v1/admin/users -H "Authorization: Bearer $TOKEN"
# -> { "count": 2, "users": [ { "id": 1, "uid": "1", "email": "...", "name": "...", "role": "admin",
#      "disabled": 0, "created": "...", "lastSignIn": "..." } ] }

# Buat akun baru
curl -X POST $BASE/api/v1/admin/users -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"email":"sinta@contoh.com","password":"sinta12345","name":"Sinta","role":"viewer"}'
# -> 201 { "uid": "4", "id": 4, "email": "sinta@contoh.com", "name": "Sinta", "role": "viewer" }

# Ubah peran
curl -X PATCH $BASE/api/v1/admin/users/4/role -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"role":"admin"}'

# Nonaktifkan / aktifkan akun
curl -X PATCH $BASE/api/v1/admin/users/4/status -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"disabled":true}'
# -> { "uid": "4", "disabled": true }

# Reset password pengguna lain
curl -X POST $BASE/api/v1/admin/users/4/password -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"password":"passwordBaru1"}'
# -> { "ok": true }

# Hapus pengguna
curl -X DELETE $BASE/api/v1/admin/users/4 -H "Authorization: Bearer $TOKEN"
# -> { "deleted": true, "uid": "4" }
```

Admin tidak bisa menurunkan, menonaktifkan, atau menghapus akunnya sendiri (respons `409`).

### 2.8 Backup dan restore database (khusus admin)

```bash
# Daftar backup
curl $BASE/api/v1/admin/backups -H "Authorization: Bearer $TOKEN"
# -> { "schedule": "Otomatis setiap hari 02:00 UTC (09:00 WIB)", "retentionDays": 7, "busy": false,
#      "backups": [ { "name": "...sql.gz", "kind": "manual", "size": 12345, "created": "..." } ] }

# Backup manual
curl -X POST $BASE/api/v1/admin/backups -H "Authorization: Bearer $TOKEN"
# -> { "name": "<nama-file-backup>" }

# Restore: body.confirm WAJIB sama persis dengan nama file (pengaman salah klik)
curl -X POST $BASE/api/v1/admin/backups/<nama-file>/restore -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"confirm":"<nama-file>"}'
```

Restore otomatis membuat backup pengaman kondisi sebelumnya. Restore **menimpa seluruh data**,
jadi jangan lakukan di server produksi tanpa alasan jelas.

### 2.9 Versi aplikasi (publik)

```bash
curl $BASE/api/v1/app/version     # info versi terbaru + changelog (dipakai fitur OTA)
curl -OJ $BASE/api/v1/app/download   # unduh APK terbaru
```

### Uji cepat alur lengkap

1. Register akun viewer, lalu panggil `/auth/me` → `role: "viewer"`.
2. Panggil `/devices/fan` dengan token viewer → harus `403`.
3. Register memakai email dari `ADMIN_EMAILS` → `role: "admin"`; `/devices/fan` → `published: true`.
4. Panggil `/telemetry/latest` tanpa header `Authorization` → harus `401`.

---

## 3. Setup hardware

### 3.1 Komponen

| Perangkat | Komponen | Pin ESP32 | Catatan |
|---|---|---|---|
| **Device 1** (sensor) | MQ-2 (AO) | GPIO34 | ADC1, aman dipakai bersama WiFi |
| | Flame Sensor (AO) | GPIO35 | ADC1, active-LOW (tegangan turun saat ada api) |
| | DHT22 (data) | GPIO4 | modul 3-pin sudah punya pull-up; sensor 4-pin mentah butuh pull-up 10 kΩ ke 3,3 V |
| | LED merah / kuning / hijau | GPIO25 / 26 / 27 | dengan resistor seri 220 Ω |
| **Device 2** (aktuator) | Relay kipas (IN) | GPIO14 | kipas di kontak NO atau NC, lihat 3.4 |
| | Buzzer sirine | GPIO27 | |
| | DHT22 (opsional) | GPIO4 | aktifkan dengan `#define HAS_DHT22 1` |

Board: **ESP32 DevKitC V4 (WROOM-32D)**. Catu daya eksternal **5 V 2 A** untuk pemanas MQ-2 dan koil relay,
dengan **GND bersama** ke ESP32. Keluaran analog MQ-2 dan Flame Sensor yang bekerja di 5 V harus lewat
pembagi tegangan 10 kΩ (seri) + 20 kΩ (ke GND) sebelum masuk ADC ESP32 (maksimal 3,3 V); detailnya di `hardware/kicad_pcb/README_KICAD_PCB.md`.

### 3.2 Siapkan Arduino IDE

1. Pasang **Arduino IDE 2.x**.
2. *File → Preferences → Additional boards manager URLs*, tambahkan:
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
3. *Tools → Board → Boards Manager*, cari **esp32** (Espressif Systems), pasang.
4. *Tools → Manage Libraries*, pasang:
   - **PubSubClient** (Nick O'Leary)
   - **ArduinoJson** (Benoit Blanchon, v6 atau v7)
   - **DHT sensor library** (Adafruit) + **Adafruit Unified Sensor**
5. Pilih board **ESP32 Dev Module** dan port COM yang sesuai. Bila port tidak muncul, pasang driver
   USB-serial (CP210x atau CH340, tergantung chip pada board).

### 3.3 Konfigurasi dan unggah firmware

| Perangkat | Sketsa |
|---|---|
| Device 1 | `hardware/device_1/AeroGuard_Sensor_MQTT.ino` |
| Device 1 (kalibrasi, opsional) | `hardware/device_1/AeroGuard_Kalibrasi_MQTT/AeroGuard_Kalibrasi_MQTT.ino` |
| Device 2 | `hardware/device_2/AeroGuard_Aktuator_MQTT/AeroGuard_Aktuator_MQTT.ino` |

Arduino IDE mewajibkan nama folder sama dengan nama file `.ino`. Saat membuka
`device_1/AeroGuard_Sensor_MQTT.ino`, IDE akan menawarkan membuat folder `AeroGuard_Sensor_MQTT`;
setujui, lalu salin `mqtt_secrets.h` ke folder baru itu juga.

Untuk tiap sketsa:

1. Salin `mqtt_secrets.example.h` menjadi `mqtt_secrets.h` di folder yang sama dengan `.ino`, lalu isi:
   ```cpp
   #define MQTT_USER "esp32-sensor"      // Device 2: "esp32-actuator"
   #define MQTT_PASS "isi sama dengan MQTT_SENSOR_PASS / MQTT_ACTUATOR_PASS di cloud/.env"
   ```
   `mqtt_secrets.h` sudah di `.gitignore`.
2. Ubah konfigurasi jaringan di bagian atas sketsa:
   - Device 1: `WIFI_SSID`, `WIFI_PASSWORD`, `MQTT_HOST` (IP server broker).
   - Device 2: isi `WIFI_LIST` (boleh beberapa SSID, dipilih yang sinyalnya terkuat) dan `MQTT_HOST`.
   - ESP32 hanya mendukung WiFi **2,4 GHz**.
3. Klik **Upload**. Bila upload macet di `Connecting....`, tahan tombol **BOOT** sampai mulai menulis.
4. Buka **Serial Monitor** pada **115200 baud** untuk melihat log koneksi WiFi, MQTT, dan pembacaan sensor.

### 3.4 Perilaku dan kalibrasi

- **Pemanasan:** MQ-2 butuh **60 detik** setelah menyala. Selama itu LED hijau berkedip pelan dan data
  dikirim dengan `preheated: false` (backend tidak menyimpannya).
- **Auto-baseline:** saat start, Device 1 merata-rata pembacaan udara bersih sebagai baseline. Nyalakan
  perangkat di udara bersih. Kalibrasi ulang bisa dipicu dari aplikasi atau `POST /api/v1/devices/calibrate`.
- **Ambang status** (ubah di bagian *KALIBRASI & THRESHOLD* sketsa Device 1):

  | Sensor | WASPADA | BAHAYA |
  |---|---|---|
  | MQ-2 | ADC > baseline + 130 | ADC > baseline + 400 |
  | Flame | intensitas ≥ 30 % | intensitas ≥ 60 % |

  Nilai ini disetel untuk miniatur triplek. Ruangan sungguhan perlu kalibrasi ulang.
- **Koreksi DHT22:** `DHT_TEMP_OFFSET` dan `DHT_HUM_OFFSET` bila pembacaan bias akibat panas MQ-2.
- **LED Device 1:** hijau = AMAN, kuning = WASPADA, merah = BAHAYA, merah+kuning berkedip = `SENSOR_ERROR`,
  hijau berkedip pelan = pemanasan atau offline.
- **Device 2:** mode AUTO mengikuti status dari topik `smoke`. `RELAY_ACTIVE_LOW` menyesuaikan modul relay,
  `FAN_OUTPUT_INVERTED = true` bila kipas dipasang di kontak NC (kipas menyala terbalik).
- **Fail-safe:** bila MQTT putus > 15 detik saat status terakhir BAHAYA, Device 2 tetap menyalakan kipas dan sirine.

### 3.5 Cek hardware terhubung

1. Serial Monitor Device 1 menunjukkan WiFi dan MQTT terhubung, lalu baris pembacaan tiap 2 detik.
2. Dashboard EMQX (`http://<host>:18083`) → *Clients*: `ESP32-SENS-01` dan `ESP32-ACT-01` berstatus connected.
3. `GET /api/v1/telemetry/latest` menunjukkan `recorded_at` terbaru (setelah masa pemanasan).
4. Uji api/asap: dekatkan api korek ke Flame Sensor atau semprot gas korek (tanpa menyalakan) ke MQ-2.
   Status naik ke WASPADA/BAHAYA, LED berubah, kipas dan sirine Device 2 menyala.

Topik dan isi payload MQTT lengkap: `docs/MQTT_CONTRACT.md`.

| Topik (`aeroguard/room/...`) | Arah | Isi |
|---|---|---|
| `smoke` | Device 1 → broker | `smoke_adc`, `smoke_ppm`, `flame_pct`, `status`, `preheated` (tiap 2 s) |
| `climate` | Device 1 dan 2 → broker | suhu, kelembapan; status kipas/sirine (tiap 3 s) |
| `control/fan` | App/backend → Device 2 | `ON` / `OFF` / `AUTO` |
| `control/siren` | App/backend → Device 2 | `ON` / `OFF` / `TEST` |
| `control/calibrate` | App/backend → Device 1 | hitung ulang baseline |
| `status` | Device 2 (LWT) | `{"node_id": "...", "online": true/false}` |

---

## 4. Aplikasi Flutter

Prasyarat: Flutter SDK (stable), Android SDK untuk build APK.

```bash
cd mobile_flutter
flutter pub get
flutter analyze && flutter test

# Android
flutter build apk --release --target-platform android-arm64

# Web dashboard
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn   # lihat web_dashboard/README.md
```

Alamat broker dan REST dapat diganti saat build (`--dart-define=MQTT_HOST=... --dart-define=REST_URL=...`)
atau lewat tab **Perangkat** di aplikasi. Login di aplikasi memakai akun yang sama dengan `/api/v1/auth/login`.

---

## 5. Uji tanpa perangkat

Simulator mengirim data palsu ke broker dengan akun Device 1:

```bash
pip install paho-mqtt
python cloud/deploy/simulate_sensors.py --scenario normal   # juga: warning, danger, random

# Broker lokal (bawaan skrip: mqtt.chizuui.com:443 lewat WebSocket)
python cloud/deploy/simulate_sensors.py --host localhost --port 1883 --scenario danger
```

Password diambil dari `MQTT_SENSOR_PASS` di `cloud/.env`, atau berikan lewat `--user esp32-sensor --password ...`.

Setelah itu `GET /api/v1/telemetry/latest` dan dashboard aplikasi menampilkan data simulasi.

---

## Troubleshooting

| Gejala | Penyebab umum |
|---|---|
| Container backend restart terus, log `JWT_SECRET wajib diisi` | `JWT_SECRET` kosong atau < 16 karakter di `.env` |
| `docker compose up` gagal `... wajib diisi di .env` | Variabel wajib di `.env` belum diisi |
| Health `database: down` | MySQL masih inisialisasi (tunggu ±30 detik) atau `DB_*` salah |
| Health `mqtt: disconnected` | Broker belum siap, atau `MQTT_BACKEND_PASS` tidak sama dengan akun di EMQX (jalankan ulang `setup_mqtt_auth.py`) |
| Register selalu `role: viewer` | Email tidak tercantum di `ADMIN_EMAILS`, atau akun sudah terlanjur dibuat sebelum `.env` diubah (ubah peran lewat `/admin/users/:uid/role`) |
| ESP32 `rc=5` / not authorized di Serial Monitor | `mqtt_secrets.h` salah atau `setup_mqtt_auth.py` belum dijalankan |
| ESP32 tidak terhubung WiFi | SSID 5 GHz, password salah, atau sinyal lemah |
| Data tidak masuk database | Sensor masih pemanasan (`preheated: false`) atau container `backend-ingest` mati |

## Dokumentasi lain

- `HANDOFF.md`: arsitektur, endpoint, proses rilis OTA, perintah operasional, masalah terbuka.
- `docs/MQTT_CONTRACT.md`: kontrak MQTT dan otorisasi.
- `docs/DEMO_CHECKLIST.md`: urutan demo.
- `docs/diagrams/`: diagram blok, flowchart, dan diagram I/O (draw.io dan SVG).
- `docs/modul_backend/`: modul belajar backend (PDF dan DOCX).
- `hardware/kicad_pcb/README_KICAD_PCB.md`: pemetaan pin PCB, rangkaian pembagi tegangan, dan hasil DRC.
