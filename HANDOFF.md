# HANDOFF — AeroGuard IoT (serah-terima lengkap)

Dokumen ini merangkum seluruh pekerjaan dari awal sampai kondisi terakhir, supaya
agen/pengembang berikutnya bisa lanjut tanpa membaca ulang riwayat percakapan.

Tanggal dokumen: **2026-11-30** (lihat bagian 18 untuk perubahan terbaru)
Branch aktif: **`refactor/unified-web-android`**
Repo: `https://github.com/Chizuui/aeroguard-iot` (privat)

---

## 0. Ringkasan satu paragraf

AeroGuard adalah sistem deteksi dini kebakaran/asap untuk proyek PBL. Dua perangkat
ESP32 (sensor dan aktuator) mengirim data lewat MQTT ke broker EMQX; backend Express
menyimpannya ke MySQL dan menyajikan REST API; aplikasi Flutter (Android **dan** web
dari satu kode) serta dashboard web menampilkan data dan mengendalikan kipas/sirine.
Autentikasi memakai JWT milik sendiri (Firebase sudah dihapus). Semua berjalan di
satu VM Azure dengan Cloudflare Tunnel untuk domain publik.

---

## 1. Arsitektur & alur data

```
 Device 1 (ESP32)                     Device 2 (ESP32)
 MQ-2, Flame Sensor, DHT22            Relay kipas (GPIO14), buzzer (GPIO27)
 LED merah/kuning/putih               [DHT22 opsional, HAS_DHT22=0]
        │ publish smoke (2 s)                 │ publish climate (3 s)
        │ publish climate (3 s)               │ subscribe smoke + control/*
        ▼                                     ▼
   ┌──────────────────────────────────────────────────┐
   │  EMQX 5.8.5  (Node C)                            │
   │  1883 TCP · 8083 WS (/mqtt) · 8084 WSS · 18083   │
   └───────┬───────────────────────────┬──────────────┘
           │ subscribe                 │ WSS 443 (Cloudflare)
           ▼                           ▼
   ┌───────────────┐            ┌──────────────────────┐
   │ Backend Node A│            │ Aplikasi Flutter     │
   │ Express :3000 │            │ (Android + Web)      │
   │ JWT + bcrypt  │            │ Dashboard web        │
   └───────┬───────┘            └──────────────────────┘
           │ INSERT / SELECT
           ▼
   ┌───────────────┐   mysqldump 02:00
   │ MySQL 8.0     │──────────────► backup-service
   │ Node B :3306  │
   └───────────────┘
```

Alur penting:

| Kejadian | Jalur |
|---|---|
| Data sensor | ESP32 → EMQX → backend, aplikasi, dashboard (bersamaan) |
| Simpan riwayat | backend → MySQL |
| Riwayat/grafik | aplikasi/dashboard → REST `/telemetry/history` → MySQL |
| Ekspor CSV | REST `/telemetry/export-csv` |
| Kontrol kipas/sirine | app/dashboard → MQTT `control/*` (langsung) atau REST `/devices/*` (cadangan) |
| Status node online | LWT Device 2 di `aeroguard/room/status` |
| Update aplikasi | REST `/app/version` → unduh APK → installer Android |

**Riwayat TIDAK diambil dari MQTT.** MQTT hanya membawa kondisi saat ini.

---

## 2. Infrastruktur produksi

| Item | Nilai |
|---|---|
| VM produksi | `chizui@20.92.116.74` (Azure, Ubuntu 24.04, hostname `projekan1`, sudo tanpa password) |
| VM lama | `192.168.54.80` — **sudah dimatikan**, jangan dipakai |
| Lokasi stack | `~/aeroguard-iot/cloud` di VM |
| Web statis | `/var/www/html` (Apache2 :80) |
| APK | `/var/www/html/apk/aeroguard-latest.apk` |
| phpMyAdmin | `:8081` (auto-login, tanpa halaman login) |
| Portainer | `:9000` / `:9443` |
| Dashboard EMQX | `:18083` |

### Domain (Cloudflare Tunnel, dashboard-managed)

| Hostname | Target | Isi |
|---|---|---|
| `api.chizuui.com` | `http://localhost:3000` | REST API |
| `mqtt.chizuui.com` | `http://localhost:8083` | MQTT WebSocket — **wajib** untuk web & Android (WSS 443) |
| `panel.chizuui.com` | `http://localhost:80` | Dashboard web |
| `dashboard.chizuui.com` | `http://localhost:9000` | Portainer |
| `emqx.chizuui.com` | `http://localhost:18083` | Dashboard EMQX |
| `route.chizuui.com` | `http://localhost:20128` | 9router (tidak terkait proyek) |

Ingress diatur **di Cloudflare Zero Trust Dashboard**, bukan file lokal. Service
`cloudflared.service` membaca token di `/etc/cloudflared/token`.

### Port langsung tanpa tunnel

| Port | Dipakai |
|---|---|
| `20.92.116.74:1883` | ESP32 (TCP), simulator |
| `20.92.116.74:3306` | MySQL (HeidiSQL/pgAdmin) |
| `20.92.116.74:8081` | phpMyAdmin |
| `20.92.116.74:9000/9443` | Portainer |
| `20.92.116.74:18083` | EMQX |

**ngrok sudah dinonaktifkan** (`systemctl disable ngrok`). Port 1883 terbuka langsung
di NSG Azure.

### Container yang berjalan

| Container | Image | Port |
|---|---|---|
| `aeroguard_node_a_backend` | build lokal | 3000 |
| `aeroguard_node_b_db` | mysql:8.0 | 3306 |
| `aeroguard_node_c_mqtt` | emqx/emqx:5.8.5 | 1883, 8083, 18083 |
| `aeroguard_node_c_backup` | build lokal | — (cron 02:00) |
| `aeroguard_phpmyadmin` | phpmyadmin:latest | 8081 |
| `portainer` | portainer/portainer-ce:lts | 9000, 9443 |
| `mosquitto-legacy` | eclipse-mosquitto:2.0 | **tidak dijalankan** (cadangan) |

### Variabel `.env` di VM (kunci saja, nilai rahasia)

`DB_USER`, `DB_PASS`, `DB_NAME`, `JWT_SECRET`, `ADMIN_EMAILS`, `FCM_SERVER_KEY`,
`FCM_TOPIC`, `CLOUDFLARE_TUNNEL_TOKEN`, `FIREBASE_PROJECT_ID`,
`FIREBASE_SERVICE_ACCOUNT` (dua yang terakhir sisa lama, tidak dipakai lagi).

---

## 3. Struktur repo (ringkas)

```
aeroguard-iot/
├── cloud/
│   ├── docker-compose.yml           stack produksi (MySQL, EMQX, phpMyAdmin, backup, ...)
│   ├── .env.example                 template konfigurasi (semua nilai sensitif dari .env)
│   ├── node-a-backend/              Express + TypeScript
│   │   ├── version.json             versi & changelog OTA (di-mount, tanpa rebuild)
│   │   └── src/
│   │       ├── index.ts             routing + MQTT ingest
│   │       ├── db.ts                pool mysql2
│   │       ├── swagger.ts           dokumentasi OpenAPI
│   │       ├── auth/token.ts        JWT HS256, klaim acl MQTT, validasi email/password
│   │       ├── controllers/         auth, telemetry, admin, app
│   │       └── services/            analytics, fcm
│   ├── node-b-database/             init.sql + 001_users.sql (MySQL)
│   ├── node-c-mqtt-backup/          backup_cron.sh (mysqldump), restore.sh, mosquitto (cadangan)
│   ├── portainer/                   compose terpisah
│   └── deploy/                      simulate_sensors.py, setup_mqtt_auth.py, verify_stack.sh
├── hardware/
│   ├── device_1/                    firmware Device 1 (sensor)
│   │   ├── AeroGuard_Sensor_MQTT.ino       ← aktif
│   │   └── AeroGuard_Kalibrasi_MQTT/       varian kalibrasi
│   ├── device_2/AeroGuard_Aktuator_MQTT/   firmware Device 2 (aktuator) ← aktif
│   ├── kicad_pcb/                   PCB Device 1 dan 2 (KiCad 9, DRC bersih) + pratinjau SVG/PDF
│   └── casing_cad/                  spesifikasi casing
├── mobile_flutter/                  satu pubspec, dua entry point
│   ├── lib/main.dart                aplikasi (Android + Web)
│   ├── lib/dashboard_web/           dashboard web
│   └── web_dashboard/               template index.html untuk build web
├── 3d_model/                        sumber model denah 3D (.blend, .glb)
├── docs/                            MQTT_CONTRACT, DEMO_CHECKLIST, diagram (draw.io/SVG), modul backend
└── HANDOFF.md                       dokumen ini
```

> Branch `submission/clean-source` adalah versi yang sudah dirapikan. Folder lama (Wokwi, firmware PlatformIO,
> `cloud/distributed`, diagram usang, skrip Firebase) masih ada di riwayat branch `refactor/unified-web-android`.

---

## 4. Backend (Node A)

Express 4 + TypeScript, pool `mysql2`, MQTT `mqtt` v5.

### Endpoint

| Method | Path | Auth |
|---|---|---|
| GET | `/api/v1/health` | publik |
| GET | `/api/v1/app/version` | publik |
| GET | `/api/v1/app/download` | publik (stream APK) |
| POST | `/api/v1/auth/register` | publik |
| POST | `/api/v1/auth/login` | publik |
| GET | `/api/v1/auth/me` | Bearer |
| POST | `/api/v1/auth/password` | Bearer |
| GET | `/api/v1/telemetry/latest` | Bearer |
| GET | `/api/v1/telemetry/history?range=&limit=` | Bearer |
| GET | `/api/v1/telemetry/summary?range=` | Bearer |
| GET | `/api/v1/telemetry/export-csv?range=` | Bearer |
| GET | `/api/v1/admin/users` | Bearer + admin |
| POST | `/api/v1/admin/users` | Bearer + admin |
| PATCH | `/api/v1/admin/users/:uid/role` | Bearer + admin |
| PATCH | `/api/v1/admin/users/:uid/status` | Bearer + admin |
| DELETE | `/api/v1/admin/users/:uid` | Bearer + admin |
| POST | `/api/v1/admin/users/:uid/password` | Bearer + admin |
| POST | `/api/v1/devices/fan` | Bearer + admin |
| POST | `/api/v1/devices/siren` | Bearer + admin |
| POST | `/api/v1/devices/calibrate` | Bearer + admin |

`range`: `1h`, `6h`, `24h`, `7d`, `30d`.
Swagger: `https://api.chizuui.com/docs/`.

### Autentikasi (bukan Firebase lagi)

- Password: **bcrypt** (10 rounds) di tabel `users`.
- Token: **JWT HS256**, umur 12 jam, secret dari `JWT_SECRET` (wajib ≥16 karakter;
  server menolak start bila kosong).
- `requireAuth` membaca ulang user dari DB tiap request → perubahan role/penonaktifan
  langsung berlaku tanpa menunggu token kedaluwarsa.
- Urutan role: kolom `users.role` → `admin` | `viewer`. Saat registrasi, email yang ada
  di `ADMIN_EMAILS` otomatis jadi `admin`.
- Tidak ada reset password via email; admin mereset lewat dashboard.

### Analitik

- `ingestSmoke()` menyimpan `smoke_adc` hasil **moving average 5 sampel** backend.
- `logIncident()` mencatat `SMOKE_DANGER`, `SMOKE_WARNING`, `RATE_OF_RISE` dengan
  debounce 30 detik.
- `checkRateOfRise()` memakai riwayat suhu 5 menit.

---

## 5. Database (MySQL 8.0)

Tabel di database `aeroguard_db`, schema default (tanpa `public` seperti PostgreSQL).

| Tabel | Isi |
|---|---|
| `telemetry_logs` | `node_id`, `smoke_adc`, `flame_pct`, `temperature`, `humidity`, `status`, `recorded_at` |
| `incident_events` | `event_type`, `severity`, `description`, `fan_triggered`, `siren_triggered`, `created_at` |
| `users` | `id`, `email`, `password_hash`, `display_name`, `role`, `photo_url`, `disabled`, `created_at`, `last_login_at` |

Akses HeidiSQL/DBeaver: host `20.92.116.74`, port **3306**, user `aeroguard_user`,
database `aeroguard_db`. phpMyAdmin di `:8081` sudah auto-login.

Backup: container `aeroguard_node_c_backup`, `mysqldump` tiap **02:00**, retensi 7 hari,
file di volume `backup_volume`. Restore: `docker exec -it aeroguard_node_c_backup /restore.sh <file>`.

---

## 6. Kontrak MQTT

Sumber kebenaran: `docs/MQTT_CONTRACT.md`.

| Topik | Arah | Frekuensi |
|---|---|---|
| `aeroguard/room/smoke` | Device 1 → broker | 2 s |
| `aeroguard/room/climate` | Device 1 & 2 → broker | 3 s |
| `aeroguard/room/control/fan` | app/backend → Device 2 | perintah |
| `aeroguard/room/control/siren` | app/backend → Device 2 | perintah |
| `aeroguard/room/control/calibrate` | backend → Device 1 | perintah (ulang baseline) |
| `aeroguard/room/status` | Device 2 (LWT) | connect/disconnect |

Payload:

```json
// smoke
{"node_id":"ESP32-SENS-01","smoke_adc":233,"co_adc":12,"flame_pct":12,
 "flame_detected":false,"flame_raw_adc":3480,"smoke_raw_adc":725,"smoke_ppm":0,
 "status":"AMAN","preheated":true,"uptime_sec":333,"timestamp":1795480913,
 "baseline_mq2":725}
// co_adc = alias lama dari flame_pct (kompatibilitas APK lama), jangan dihapus dulu

// climate (Device 1 — suhu/kelembaban)
{"node_id":"ESP32-SENS-01","temperature":24.0,"humidity":58.6,"timestamp":1795480913}

// climate (Device 2 — status aktuator)
{"node_id":"ESP32-ACT-01","fan_state":true,"siren_state":false,"mode":"manual","timestamp":...}

// control/fan
{"target":"exhaust_fan","action":"ON","source":"flutter_app"}

// control/siren
{"action":"TEST","duration_sec":3}
```

Catatan penting:
- **Device 1 dan Device 2 sama-sama publish `climate` dengan field berbeda.** Aplikasi
  wajib hanya memperbarui field yang ada (sudah diperbaiki di `mqtt_service.dart`).
- Backend **mengabaikan** `climate` tanpa `temperature`/`humidity` yang valid.
- Path WebSocket **`/mqtt`** pada port 8083/8084/443. Jangan diubah.

Ambang status (dihitung di firmware):

| Besaran | WASPADA | BAHAYA |
|---|---:|---:|
| MQ-2 | baseline + 350 | baseline + 1000 |
| Flame Sensor | ≥ 30 % | ≥ 60 % |

Histeresis 12 pada pembacaan flame menahan status agar LED tidak berkedip.

---

## 7. Firmware

### Device 1 — `hardware/device_1/AeroGuard_Sensor_MQTT.ino`

- Pin: MQ-2 **34**, Flame Sensor **35** (ADC1, active-LOW), DHT22 **4**,
  LED merah **25**, kuning **26**, putih **27**. **MQ-135 sudah dibuang.**
- Warm-up **60 detik** (LED putih berkedip), lalu auto-baseline rata-rata 10 sampel.
- Filter moving average **15 sampel** (`FILTER_SAMPLES`), histeresis flame **12**.
- Konversi MQ-2 ADC→ppm (`smoke_ppm`): RL 5 kΩ, Vc 5 V, kurva log M=-0.47, B=1.37
  (perkiraan LPG, **belum diverifikasi datasheet**).
- Terima `control/calibrate` untuk menghitung ulang baseline (10 sampel).
- Publish `smoke` tiap 2 s, `climate` tiap 3 s.
- WiFi: daftar `WIFI_LIST` (multi-SSID), scan 2.4 GHz, pilih sinyal terkuat, cetak
  daftar SSID terkompilasi saat boot, non-blocking (`serviceWifi()` juga dipanggil
  selama warm-up).
- Serial mencetak `Status sistem: ...` yang **sama** dengan LED dan MQTT.

### Device 2 — `hardware/device_2/AeroGuard_Aktuator_MQTT.ino`

- Pin: relay **14** (active-LOW), buzzer **27**. DHT22 opsional (`#define HAS_DHT22 0`).
- `RELAY_ACTIVE_LOW = true`, `FAN_OUTPUT_INVERTED = true` (kabel kipas di kontak **NC**).
  Ubah ke `false` bila kipas dipindah ke kontak **NO**.
- WiFi sama dengan Device 1.
- Subscribe `smoke`, `control/fan`, `control/siren`; LWT di `status`.
- Perilaku:

| Status | Kipas | Buzzer |
|---|---|---|
| AMAN | mati (kecuali override manual) | mati |
| WASPADA | mati | **putus-putus** 300 ms bunyi / 1.200 ms diam |
| BAHAYA | nyala | **terus** |

- `control/fan`: `ON`/`OFF` mengaktifkan override manual, `AUTO` melepasnya.
- `control/siren`: `ON`, `OFF`, `TEST` (durasi 1–30 s, lalu kembali ke pola status).
- Fail-safe lokal: MQTT hilang > 15 s saat status terakhir BAHAYA → kipas + sirine nyala.
- Self-test boot: kipas menyala 700 ms lalu bip pendek.

### Firmware lama
Firmware PlatformIO (`node1_esp32_sensor`, `node2_esp32_actuator`) dan sketsa Wokwi sudah dihapus dari
branch rapi karena memakai pemetaan pin dan sensor lama; lihat riwayat Git bila diperlukan.

---

## 8. Aplikasi Flutter

Satu pubspec, dua entry point:
- `lib/main.dart` — aplikasi Android **dan** web (sejak refactor, web bisa di-build
  dari sini).
- `lib/dashboard_web/main.dart` — dashboard web khusus (lebih lengkap: login view,
  admin users, device settings, floorplan, history, SOS overlay, desktop layout).

### Fitur aplikasi
- Login/registrasi sendiri (JWT), tanpa Firebase/Google.
- Sesi disimpan di `shared_preferences` (localStorage di web) → auto-login.
- **Mode Demo** (default `false`): simulasi lokal, ditandai jelas di UI.
- Dashboard: peta status, gauge Asap/LPG + indikator Sensor Api IR, kartu suhu/kelembapan, kontrol kipas,
  pompa (standby), uji sirine, tombol SOS.
- Riwayat: grafik `fl_chart`, ringkasan, ekspor CSV via `share_plus`.
- Denah 3D (`model_viewer_plus` + `CustomPainter`).
- Tab **Perangkat**: atur broker host/port, REST URL, mode demo, uji koneksi,
  kalibrasi sensor, tes sirine, putar exhaust.
- **Dark mode** + **login sidik jari** (Android saja, `local_auth`).
- **OTA updater**: cek `/api/v1/app/version`, dialog changelog, unduh, buka installer
  (`open_filex`, butuh izin `REQUEST_INSTALL_PACKAGES`).

### Konfigurasi default (`lib/core/config/app_config.dart`)

```dart
defaultMqttHost = 'mqtt.chizuui.com'   // via --dart-define MQTT_HOST
defaultMqttPort = 443                  // WSS lewat Cloudflare
defaultRestUrl  = 'https://api.chizuui.com'  // via --dart-define REST_URL
```

Port 1883 mentah **tidak** di-proxy Cloudflare, jadi Android memakai WSS 443.

### Versi terpasang
`pubspec.yaml` → `1.0.6+31`, `appVersion = 'v2.5.6'`, APK **23,6 MB** (build arm64).

---

## 9. Dashboard web

- Kode: `mobile_flutter/lib/dashboard_web/` (~4.500 baris) — login, dashboard desktop,
  riwayat, denah, pengaturan perangkat, kelola user, overlay SOS, helper notifikasi.
- Template HTML: `mobile_flutter/web_dashboard/index.html` (wajib dipakai setelah build,
  karena `flutter build web` menimpa `index.html`).
- Deploy ke `/var/www/html` di VM.

Build:

```bash
cd mobile_flutter
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn
python - <<'PY'
src = open('web_dashboard/index.html', encoding='utf-8').read().replace('$FLUTTER_BASE_HREF', '/')
open('build/web/index.html', 'w', encoding='utf-8').write(src)
PY
```

Kalau ada perubahan aset, hapus dulu `assets/`, `canvaskit/`, `flutter*.js` di
`/var/www/html` sebelum menyalin.

---

## 10. Proses rilis OTA

1. Naikkan versi: `pubspec.yaml` → `version: X.Y.Z+CODE` dan `AppConfig.appVersion`.
2. `flutter build apk --release` (atau `--target-platform android-arm64` untuk ukuran kecil).
3. Upload APK ke VM: `/var/www/html/apk/aeroguard-latest.apk`.
4. Perbarui `cloud/node-a-backend/version.json` (di-mount, **tanpa rebuild container**).
5. Verifikasi: `curl https://api.chizuui.com/api/v1/app/version`.
6. Aplikasi akan menampilkan dialog pembaruan saat dibuka.

`version.json` sekarang: `v2.5.6`, `version_code 31`, ukuran 23.6 MB.

---

## 11. Simulator & pengujian

```bash
pip install paho-mqtt

# default: WSS mqtt.chizuui.com:443, skenario random
python cloud/deploy/simulate_sensors.py

python cloud/deploy/simulate_sensors.py --scenario normal
python cloud/deploy/simulate_sensors.py --scenario warning   # WASPADA
python cloud/deploy/simulate_sensors.py --scenario danger    # BAHAYA
python cloud/deploy/simulate_sensors.py --scenario danger --interval 1

# lewat TCP langsung
python cloud/deploy/simulate_sensors.py --host 20.92.116.74 --port 1883 --scenario danger
```

Payload simulator mengikuti firmware: `smoke_adc`, `flame_pct` (+ alias `co_adc`),
`flame_detected`, `smoke_ppm`. Ambang: flame ≥30 WASPADA, ≥60 BAHAYA.

Simulator **tidak lagi** mengirim `fan_state`/`siren_state` palsu — status aktuator
hanya boleh berasal dari Device 2.

**Saat menguji Device 2, matikan Device 1 dulu**, karena Device 1 mengirim `AMAN`
tiap 2 detik yang akan mematikan alarm bergantian.

---

## 12. Keputusan besar yang sudah diambil

| Keputusan | Alasan | Konsekuensi |
|---|---|---|
| Firebase Auth → JWT sendiri | Ingin login/registrasi biasa, satu jalur Android+web, tanpa dependensi cloud | Akun Firebase lama tidak bisa dimigrasi; pengguna harus daftar ulang |
| PostgreSQL → MySQL 8.0 | Permintaan pengguna + phpMyAdmin | Query diubah (`?`, `DATE_SUB`, `insertId`); backup `mysqldump` |
| Mosquitto → EMQX 5.8.5 | Dashboard broker bawaan | RAM ~170 MB (vs 8 MB); Mosquitto disimpan sebagai `mosquitto-legacy` |
| ngrok → tidak dipakai | Port 1883 terbuka langsung di NSG | Tidak ada perantara; URL stabil |
| Satu entry point Flutter untuk Android+web | Mengurangi duplikasi | Plugin native dipisah/`kIsWeb`; `main.dart` berubah |
| `defaultMqttPort = 443` | Cloudflare tidak mem-proxy TCP 1883 | Android memakai WSS; ESP32 tetap TCP 1883 |

---

## 13. Bug yang pernah terjadi (jangan diulang)

1. **`Expanded` di dalam `SingleChildScrollView` atau `AlertDialog.actions`** → seluruh
   halaman/dialog crash (layar abu-abu). Pakai `SizedBox` tinggi eksplisit.
2. **`getTooltipItems` fl_chart** harus mengembalikan jumlah item = jumlah `touchedSpots`,
   kalau tidak tooltip tidak muncul.
3. **Dua sumbu Y dengan interval berbeda** membuat label bertumpuk; sumbu kanan dimatikan,
   detail lewat tooltip.
4. **`auth.configure()` lupa dipanggil** → login memakai URL default yang salah.
5. **`climate` tanpa `temperature`** dulu membuat aplikasi menampilkan 0 °C; sekarang
   hanya field yang ada yang diperbarui.
6. **`WIFI_LIST` kosong/gagal** → firmware lama tidak mencetak jaringan terlihat sehingga
   sulit didiagnosis; sekarang semua SSID dicetak + daftar terkompilasi.
7. **`WiFi.begin()` berulang saat masih connecting** → `sta is connecting, cannot set config`.
   Gunakan state machine non-blocking.
8. **`#if HAS_DHT22` dengan `const bool`** tidak pernah aktif; harus `#define`.
9. **Kipas terbalik** karena kabel di kontak NC; diselesaikan dengan `FAN_OUTPUT_INVERTED`.
10. **AMAN tidak mematikan sirine** karena blok AMAN dilewati saat override manual aktif.
11. **Portainer selalu `unhealthy`** karena image from-scratch tanpa shell; healthcheck dihapus.
12. **phpMyAdmin** awalnya `https://localhost:18083` → 502; harus `http://`.
13. **`firebase-admin` butuh Node ≥ 22**, image masih Node 20 (sekarang tidak dipakai lagi).

---

## 14. Masalah terbuka / kandidat berikutnya

1. **Data aplikasi ≠ data ESP (temuan terakhir).** Penyebab utama: **Mode Demo masih
   aktif** di aplikasi (badge "Mode Demo • 24 Jam"), sehingga yang tampil adalah simulasi
   lokal (175 PPM, 29.8 °C), bukan MQTT (233 ADC, 24.0 °C). Matikan di tab **Perangkat**.
   Penyebab sekunder: backend menyimpan `smoke_adc` hasil rata-rata 5 sampel, jadi angka
   di riwayat/grafik sedikit berbeda dari nilai instan di Serial Monitor.
2. **Satuan.** `smoke_adc` adalah indeks hasil skala; `smoke_ppm` baru estimasi dari
   kurva MQ-2 (konstanta M/B/RL perlu dicek ke datasheet atau dosen).
3. **Ambang dashboard vs firmware.** Garis bahaya di grafik memakai 300 ADC, sedangkan
   firmware BAHAYA di `baseline + 1000` (~1.700). Status tetap benar (dari field `status`),
   tetapi garis grafik menyesatkan.
4. **Autentikasi MQTT**: kode siap, broker produksi belum diaktifkan (lihat bagian 19 dan runbook peralihan).
5. **Cloudflare Access** belum dipasang untuk `dashboard.chizuui.com` dan
   `emqx.chizuui.com` — keduanya hanya dilindungi password.
6. **phpMyAdmin tanpa halaman login** (auto-login). Hapus `PMA_USER`/`PMA_PASSWORD`
   di compose bila akan diekspos publik.
7. **`cloud/firebase-service-account.json`** sudah tidak dipakai backend, boleh dihapus
   dari VM (jangan pernah di-commit).
8. **PCB baru (2026-11-30)** sudah sesuai pin firmware, tetapi tidak memuat DC jack, sekering, kapasitor, dioda flyback,
   atau pull-up DHT22; catu 5 V diambil dari pin ESP32. Berkas `.kicad_sch`/`.kicad_pro` tidak ada. Lihat `README_KICAD_PCB.md`.

---

## 15. Perintah operasional

### Deploy backend setelah mengubah TypeScript

```bash
scp cloud/node-a-backend/src/<file> chizui@20.92.116.74:/tmp/
ssh chizui@20.92.116.74
cp /tmp/<file> ~/aeroguard-iot/cloud/node-a-backend/src/<path>
cd ~/aeroguard-iot/cloud
sudo docker compose build node-a-backend
sudo docker compose up -d --no-deps node-a-backend
sudo docker logs --tail 30 aeroguard_node_a_backend
curl -s http://localhost:3000/api/v1/health
```

### Melihat status

```bash
ssh chizui@20.92.116.74
sudo docker compose -f ~/aeroguard-iot/cloud/docker-compose.yml ps
curl -s http://localhost:3000/api/v1/health
sudo docker exec aeroguard_node_b_db mysql -u aeroguard_user -p"$DB_PASS" aeroguard_db \
  -e "SELECT count(*) FROM telemetry_logs;"
```

### Rollback broker ke Mosquitto

```bash
cd ~/aeroguard-iot/cloud
sudo docker compose stop node-c-mqtt
sudo docker compose up -d mosquitto-legacy
```

### Membuat admin pertama

Cara paling mudah: tambahkan emailnya ke `ADMIN_EMAILS` di `cloud/.env`, jalankan ulang backend, lalu
daftar lewat aplikasi atau `POST /api/v1/auth/register`; akun itu otomatis menjadi admin.
Mengubah akun yang sudah ada:

```bash
sudo docker exec -it aeroguard_node_b_db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" aeroguard_db   -e "UPDATE users SET role=\"admin\" WHERE email=\"admin@contoh.id\";"'
```

---

## 16. Aturan kerja untuk agen berikutnya

- **Jangan commit**: `cloud/.env`, `cloud/firebase-service-account.json`, token tunnel,
  file APK hasil build.
- **Jangan ubah** nama topik MQTT, port, atau path WebSocket `/mqtt` — firmware yang
  sudah ter-upload dan APK yang sudah tersebar bergantung padanya.
- **Jangan ubah** `mobile_flutter/lib/main.dart` atau `lib/features/**` tanpa diminta
  eksplisit; dashboard web punya entry point sendiri.
- Setelah mengubah backend: `build` → `up -d --no-deps node-a-backend` → cek `/health`.
- Setelah mengubah dashboard web: ingatkan pengguna **Ctrl + F5**.
- Setelah mengubah firmware: **upload ulang ke perangkat**, lalu periksa Serial Monitor;
  jangan berasumsi berhasil.
- Verifikasi dengan bukti nyata (curl, log container, query MySQL, Serial Monitor),
  bukan asumsi.
- Bahasa komunikasi dengan pengguna: **Indonesia**.
- Catatan lingkungan: Flutter di mesin ini dijalankan lewat
  `E:/Tools/flutter_sdk/flutter/bin/flutter.bat` (path repo mengandung `{` sehingga
  script bash Flutter rusak). ADB tersedia; perangkat `EAK7W4IRIBGQSGCI`.

---

## 17. Verifikasi terakhir (2026-11-28)

| Uji | Hasil |
|---|---|
| `GET /api/v1/health` | `{"status":"ok","database":"up","mqtt":"connected"}` |
| `GET /api/v1/app/version` | `v2.5.6`, `version_code 31` |
| Container | backend, MySQL, EMQX, backup, phpMyAdmin, Portainer — semua Up |
| Tabel MySQL | `telemetry_logs`, `incident_events`, `users` |
| Domain | `api.`, `mqtt.`, `panel.`, `dashboard.`, `emqx.`, `route.` aktif di tunnel |
| Dashboard web | `https://panel.chizuui.com/` HTTP 200 |

---

## 18. Perubahan 2026-11-30 (sensor MQ-135 → Flame Sensor di semua lapisan)

Device 1 tidak lagi memakai MQ-135; diganti Flame Sensor (GPIO35). Dampak yang sudah ditangani:

| Lapisan | Perubahan |
|---|---|
| Database (VM) | `telemetry_logs.co_adc` di-rename ke **`flame_pct`** (`ALTER TABLE ... RENAME COLUMN`). Backup: `~/telemetry_logs_before_rename.sql.gz` di VM. Baris sebelum 2026-11-29 masih berisi nilai MQ-135. |
| `init.sql` | kolom baru `flame_pct` |
| Backend | `index.ts`, `analytics.service.ts`, `telemetry.controller.ts` memakai `flame_pct`; ingest membaca `flame_pct ?? co_adc`. Header CSV: `Timestamp,Smoke_ADC,Flame_Pct,...`. Sudah di-build dan jalan di VM. |
| Aplikasi/web | tidak perlu diubah; `mqtt_service.dart` sudah membaca `flame_pct` lebih dulu (fallback `co_adc`/`mq135`). Nama internal `airAqi`, `airWarning/airDanger` sengaja dibiarkan. |
| Simulator | payload dan ambang diganti ke flame (lihat bagian 11) |
| Dokumen | `docs/MQTT_CONTRACT.md` diperbarui; laporan Word diperbaiki terpisah (`LAPORAN AeroGuard_revisi_3.docx`, di luar repo) |

Sisa yang belum dikerjakan:
- Hapus alias `co_adc` dari firmware/simulator setelah semua APK lama diperbarui.
- Laporan: cek label di Gambar 3.2 (Device 2 masih tertulis "active-LOW"), konfirmasi nilai
  resistor PCB (terlihat 2×10k, 2×20k, 3×220), tanggal pelaksanaan, dan placeholder hasil uji.
- Konfirmasi konstanta relay Device 2 (`RELAY_ACTIVE_LOW`, `FAN_OUTPUT_INVERTED`) sesuai modul relay yang terpasang.
- Notifikasi push masih `disabled` di `/api/v1/health`.

Verifikasi: health `ok` (database up, MQTT connected); 5 paket simulator skenario `normal`
masuk ke `telemetry_logs` dengan `flame_pct` terisi (id 28593–28597, data uji).

---

## 19. Autentikasi MQTT (dibuat 2026-11-30, STATUS: kode siap, broker produksi BELUM diaktifkan)

Latar belakang: broker anonim membuat RBAC bisa dilewati, karena aplikasi/web mengirim perintah
kipas/sirine/kalibrasi langsung lewat MQTT (REST hanya cadangan). Detail izin: `docs/MQTT_CONTRACT.md` bagian 6.

Sudah selesai dan sudah di-deploy:
- Backend: token JWT membawa klaim `acl` per peran; backend terhubung ke MQTT sebagai user `backend`.
- `cloud/.env` di VM: `MQTT_BACKEND_PASS`, `MQTT_SENSOR_PASS`, `MQTT_ACTUATOR_PASS` sudah terisi.
- Dashboard web baru (`/var/www/html/main.dart.js`) sudah mengirim token sebagai password MQTT.
- Skrip `cloud/deploy/setup_mqtt_auth.py` diuji di broker EMQX sementara: anonim ditolak, akun tetap
  sesuai ACL, viewer tidak bisa publish `control/#`, admin bisa, penyamaran `backend` ditolak.

Yang membuat peralihan "tiba-tiba mematikan semua klien lama" sehingga TIDAK dijalankan otomatis:
ESP32 yang sudah ter-flash, APK lama, dan web lama (tab terbuka) akan ditolak setelah skrip dijalankan.

### Runbook peralihan (go-live)
1. Flash Device 1 dan Device 2 dengan firmware baru. Di tiap folder sketsa, salin
   `mqtt_secrets.example.h` -> `mqtt_secrets.h`, isi password dari `cloud/.env` di VM
   (`MQTT_SENSOR_PASS` untuk Device 1, `MQTT_ACTUATOR_PASS` untuk Device 2).
2. Build dan bagikan APK baru (lihat bagian 10), naikkan `version.json`.
3. Di VM (folder `~/aeroguard-iot/cloud`): `python3 deploy/setup_mqtt_auth.py`
4. Cek: `curl -s localhost:3000/api/v1/health` (mqtt connected), Serial Monitor kedua ESP32
   ("MQTT terhubung"), data baru masuk `telemetry_logs`, login aplikasi/web lalu kipas bisa dikontrol (admin).
5. Pengguna lama harus **login ulang** (token lama tidak punya klaim `acl`).

### Rollback
Di EMQX dashboard (Access Control -> Authentication), hapus/nonaktifkan kedua authenticator
(built_in_database dan jwt), atau jalankan `docker compose up -d --force-recreate node-c-mqtt`
setelah menghapus volume `emqx_data` (menghapus semua konfigurasi EMQX).

Catatan: `WIFI_PASSWORD` di sketsa firmware masih tertulis langsung di Git.
