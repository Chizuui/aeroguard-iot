# AGENTS.md — AeroGuard IoT

Dokumen handoff untuk agen berikutnya. Baca bagian 1–3 dulu; sisanya referensi.

---

## 1. Ringkasan proyek

Sistem deteksi dini kebakaran/asap untuk proyek PBL semester 3. Monorepo berisi
firmware ESP32, backend Express+TypeScript, PostgreSQL, broker MQTT, aplikasi
Flutter (Android + Web), dan dashboard monitoring web terpisah.

```
aeroguard-iot/
├── cloud/                    # Infrastruktur Docker (Node A/B/C)
│   ├── docker-compose.yml    # AKTIF: semua service produksi
│   ├── .env                  # rahasia, ada di VM saja (tidak di-commit)
│   ├── firebase-service-account.json   # di .gitignore
│   ├── node-a-backend/       # Express + TS
│   ├── node-b-database/      # init.sql PostgreSQL
│   ├── node-c-mqtt-backup/   # mosquitto.conf lama + backup-service
│   ├── portainer/            # compose Portainer (dipisah dari stack utama)
│   └── tunnel/               # config Cloudflare (referensi) + ngrok (pensiun)
├── hardware/
│   ├── node1_esp32_sensor/       # PlatformIO: MQ-2, MQ-135, DHT22, LED RGB
│   ├── node2_esp32_actuator/     # PlatformIO: DHT22, relay kipas, relay pompa, buzzer
│   ├── wokwi_full_system/        # sketch.ino simulasi Wokwi
│   ├── pcb/, kicad_pcb/          # skematik & PCB
│   └── casing_cad/               # spesifikasi enclosure
├── mobile_flutter/           # Satu pubspec, DUA entry point
│   ├── lib/main.dart                 # aplikasi mobile (JANGAN diubah tanpa diminta)
│   ├── lib/dashboard_web/main.dart   # dashboard web monitoring (entry terpisah)
│   ├── web_dashboard/index.html      # template HTML dashboard
│   └── web_dashboard/app/index.html  # halaman ambil token akses
├── docs/                     # SETUP_VM.md, MQTT_CONTRACT.md, AUTH_FIREBASE.md, dst.
└── web_dashboard/index.html  # (sisa lama di root, tidak dipakai)
```

---

## 2. Infrastruktur produksi

| Item | Nilai |
|---|---|
| **VM produksi (aktif)** | `chizui@<server-ip>` — Azure Ubuntu 24.04, hostname `projekan1`, sudo tanpa password |
| **VM lama (MATI)** | `<old-lan-ip>` — sudah di-shutdown, jangan dipakai |
| **Lokasi stack** | `~/aeroguard-iot/cloud` di VM produksi |
| **Web statis** | `/var/www/html` (Apache2, port 80) |
| **APK** | `/var/www/html/apk/aeroguard-latest.apk` |

### Domain (Cloudflare Tunnel, dashboard-managed)

| Hostname | Target |
|---|---|
| `api.chizuui.com` | `http://localhost:3000` (Express) |
| `mqtt.chizuui.com` | `http://localhost:8083` (EMQX WebSocket) — **WAJIB**, dipakai web dashboard |
| `panel.chizuui.com` | `http://localhost:80` (dashboard web) |
| `dashboard.chizuui.com` | `http://localhost:9000` (Portainer) |
| `emqx.chizuui.com` | `http://localhost:18083` (dashboard EMQX) |
| `route.chizuui.com` | `http://localhost:20128` (9router, tidak terkait proyek) |

Konfigurasi ingress diatur **di Cloudflare Zero Trust Dashboard**, bukan file
lokal. Tunnel token ada di `/etc/cloudflared/token` di VM; service
`cloudflared.service` (systemd) menjalankannya.

### Akses langsung tanpa tunnel

| Port | Dipakai oleh |
|---|---|
| `<server-ip>:1883` | ESP32 (TCP), aplikasi Android, simulator |
| `<server-ip>:5432` | HeidiSQL / pgAdmin (PostgreSQL) |
| `<server-ip>:9000` / `:9443` | Portainer |
| `<server-ip>:18083` | Dashboard EMQX |

**ngrok sudah dinonaktifkan** (`systemctl disable ngrok`). Port 1883 terbuka
langsung di NSG Azure, jadi tidak diperlukan lagi.

---

## 3. Kondisi yang sudah berjalan & terverifikasi

### Container (VM produksi)

| Container | Image | Port host |
|---|---|---|
| `aeroguard_node_a_backend` | build lokal | 3000 |
| `aeroguard_node_b_db` | postgres:15-alpine | 5432 |
| `aeroguard_node_c_mqtt` | emqx/emqx:5.8.5 | 1883, 8083, 18083 |
| `aeroguard_node_c_backup` | build lokal | — (cron 02:00) |
| `portainer` | portainer/portainer-ce:lts | 9000, 9443 |

`mosquitto-legacy` ada di compose tapi **tidak dijalankan** (cadangan).

### Verifikasi terakhir

- `GET /api/v1/health` → `{"status":"ok","database":"up","mqtt":"connected"}`
- Publish MQTT lewat TCP `:1883` dan WSS `mqtt.chizuui.com:443` → masuk DB
- Dashboard `https://panel.chizuui.com/` → HTTP 200
- Swagger `https://api.chizuui.com/docs/` → HTTP 200
- Endpoint admin tanpa token → 401
- Service account Firebase terbaca, list 7 user berhasil

---

## 4. Kontrak MQTT (JANGAN diubah tanpa alasan kuat)

Sumber kebenaran: `docs/MQTT_CONTRACT.md`.

| Topik | Arah | Isi |
|---|---|---|
| `aeroguard/room/smoke` | Node 1 → broker | `smoke_adc`, `co_adc`, `status`, `preheated`, `timestamp` (2 detik) |
| `aeroguard/room/climate` | Node 2 → broker | `temperature`, `humidity`, `fan_state`, `siren_state` (3 detik) |
| `aeroguard/room/control/fan` | app/backend → Node 2 | `{action: ON\|OFF\|AUTO}` |
| `aeroguard/room/control/siren` | app/backend → Node 2 | `{action: ON\|OFF\|TEST, duration_sec}` |
| `aeroguard/room/status` | Node 2 (LWT) | `{node_id, online}` |

Ambang status dihitung **di ESP32** (edge): `AMAN` < 200 ADC, `WASPADA` ≥ 200,
`BAHAYA` ≥ 300 (asap) atau ≥ 200 (CO) atau ≥ 50 °C.

WebSocket MQTT memakai **path `/mqtt`**, port `8083`. Ini sama untuk Mosquitto
maupun EMQX, jadi jangan diganti.

---

## 5. Endpoint REST (Express, port 3000)

| Method | Path | Auth |
|---|---|---|
| GET | `/api/v1/health` | publik |
| GET | `/api/v1/app/version` | publik |
| GET | `/api/v1/app/download` | publik (stream APK) |
| POST | `/api/v1/auth/login` | publik (tukar Firebase ID token) |
| GET | `/api/v1/auth/me` | Bearer |
| GET | `/api/v1/telemetry/latest` | Bearer |
| GET | `/api/v1/telemetry/history?range=&limit=` | Bearer |
| GET | `/api/v1/telemetry/summary?range=` | Bearer |
| GET | `/api/v1/telemetry/export-csv?range=` | Bearer |
| GET | `/api/v1/admin/users` | Bearer + admin |
| PATCH | `/api/v1/admin/users/:uid/role` | Bearer + admin |
| POST | `/api/v1/devices/fan` | Bearer + admin |
| POST | `/api/v1/devices/siren` | Bearer + admin |

`range` yang didukung: `1h`, `6h`, `24h`, `7d`, `30d`.

Swagger interaktif: `https://api.chizuui.com/docs/`.

---

## 6. Autentikasi & role

Firebase project **`aeroguard-iot-pbl`**. Login di aplikasi mobile atau di
`https://panel.chizuui.com/app/` (halaman HTML kecil yang memanggil Identity
Toolkit langsung dengan API key web publik).

Urutan penentuan role (di `cloud/node-a-backend/src/auth/firebase.ts`):

1. Custom claim `role === 'admin'` → admin
2. Email terdaftar di env `ADMIN_EMAILS` → admin
3. Selain itu → **viewer** (default aman)

Role diubah lewat dashboard: tombol **Kelola user** di top bar (hanya muncul
untuk akun admin). Backend memanggil `setCustomUserClaims`. Pengguna harus
logout/login ulang agar token baru membawa claim baru.

`ADMIN_EMAILS` default: `admin@gmail.com,teknisi@aeroguard.id`.

**Catatan penting:** service account Firebase sekarang dipakai sungguhan. File
`cloud/firebase-service-account.json` di-mount ke container di
`/run/secrets/firebase-service-account.json`. File ini ada di `.gitignore`,
jangan pernah di-commit.

---

## 7. Cara kerja sehari-hari

### Deploy ulang backend setelah mengubah kode TypeScript

```bash
# dari laptop, upload file yang berubah
scp cloud/node-a-backend/src/... chizui@$SERVER:/tmp/

# di VM
ssh chizui@$SERVER
cp /tmp/<file> ~/aeroguard-iot/cloud/node-a-backend/src/<path>
cd ~/aeroguard-iot/cloud
sudo docker compose build node-a-backend
sudo docker compose up -d --no-deps node-a-backend
sudo docker logs --tail 20 aeroguard_node_a_backend
```

### Build & deploy dashboard web

```bash
cd mobile_flutter
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn

# ganti index.html hasil build dengan template dashboard
python - <<'PY'
src = open('web_dashboard/index.html', encoding='utf-8').read().replace('$FLUTTER_BASE_HREF', '/')
open('build/web/index.html', 'w', encoding='utf-8').write(src)
PY

scp build/web/main.dart.js build/web/index.html chizui@$SERVER:/tmp/
ssh chizui@$SERVER "sudo cp /tmp/main.dart.js /tmp/index.html /var/www/html/ && sudo chown www-data:www-data /var/www/html/main.dart.js /var/www/html/index.html"
```

Jika ada perubahan aset (ikon/font), salin seluruh `build/web/` dan bersihkan
dulu `assets/`, `canvaskit/`, `flutter*.js` di `/var/www/html`.

### Build APK dan publikasikan untuk auto-update

```bash
cd mobile_flutter
flutter build apk --release
scp build/app/outputs/flutter-apk/app-release.apk chizui@$SERVER:/var/www/html/apk/aeroguard-latest.apk
ssh chizui@$SERVER "sudo chown www-data:www-data /var/www/html/apk/aeroguard-latest.apk"
```

Lalu perbarui `cloud/node-a-backend/version.json` (versi + changelog). Endpoint
`/api/v1/app/version` membaca file itu tanpa perlu rebuild container karena
file di-mount.

### Kirim data dummy untuk demo

```bash
python cloud/deploy/simulate_sensors.py                    # default: WSS domain
python cloud/deploy/simulate_sensors.py --scenario danger --interval 1
python cloud/deploy/simulate_sensors.py --host $SERVER --port 1883 --scenario normal
```

Butuh `pip install paho-mqtt`.

### Akses database

HeidiSQL → PostgreSQL, host `<server-ip>`, port `5432`, db `aeroguard_db`,
user `aeroguard_user`. **Tabel ada di schema `public`**, bukan di database
`postgres`. Password ada di `.env` VM.

### Rollback broker ke Mosquitto

```bash
cd ~/aeroguard-iot/cloud
sudo docker compose stop node-c-mqtt
sudo docker compose up -d mosquitto-legacy
```

---

## 8. Status build & lint

| Target | Perintah | Kondisi terakhir |
|---|---|---|
| Dashboard web | `flutter analyze lib/dashboard_web` | bersih |
| Aplikasi mobile | `flutter analyze lib` | 1 warning **lama** di `features/profile/presentation/profile_dialog.dart:88` (`use_build_context_synchronously`) — sudah ada sebelum pekerjaan ini |
| Backend | `npm run build` di container | sukses |

Catatan Flutter di mesin ini: jalankan lewat
`E:/Tools/flutter_sdk/flutter/bin/flutter.bat`, **bukan** `flutter` biasa
(script bash-nya rusak karena path mengandung `{`).

---

## 9. Keputusan & jebakan yang sudah pernah kena

1. **Jangan arahkan `mqtt.chizuui.com` ke 18083.** Web dashboard butuh endpoint
   WebSocket MQTT di sana. Dashboard EMQX pakai subdomain sendiri. Dan service
   EMQX harus `HTTP`, bukan `HTTPS` — kalau `https://localhost:18083` hasilnya
   **502 Bad Gateway** (port itu HTTP saja).
2. **EMQX memakai ~170 MB RAM**; Mosquitto hanya ~8 MB. VM punya 3.8 GB.
3. **`Expanded` di dalam `SingleChildScrollView` menyebabkan layout crash** —
   seluruh body dashboard jadi hitam. Pakai `SizedBox` dengan tinggi eksplisit.
4. **`getTooltipItems` di `fl_chart` harus mengembalikan panjang yang sama**
   dengan jumlah `touchedSpots`, kalau tidak tooltip tidak muncul sama sekali.
5. **Teks di `HorizontalLineLabel` bertumpuk** kalau dua sumbu Y punya interval
   berbeda; sumbu kanan sengaja dimatikan.
6. **Image Portainer tidak punya shell/wget/curl**, jadi healthcheck apa pun
   akan selalu `unhealthy`. Healthcheck sudah dihapus.
7. **File `.env` di VM punya CRLF/LF campuran** — edit via `nano` di VM, bukan
   sed dari Windows, dan jangan sampai line ending berubah saat upload.
8. **`flutter build web` menimpa `index.html`** dengan template aplikasi mobile.
   Selalu ganti dengan `web_dashboard/index.html` setelah build.
9. **`firebase-admin` minta Node ≥ 22**, sedangkan image memakai Node 20. Muncul
   warning `EBADENGINE` di build tapi runtime tetap jalan. Kalau suatu saat
   gagal, naikkan base image ke `node:22-alpine`.
10. **Database default saat connect HeidiSQL adalah `postgres`**, bukan
    `aeroguard_db` — isi field *Databases* dengan `aeroguard_db`.

---

## 10. Yang BELUM dikerjakan (kandidat next step)

1. **Firmware masih placeholder.** Ketiga file ini masih berisi
   `MQTT_HOST = "YOUR_VPS_IP"`:
   - `hardware/node1_esp32_sensor/src/main.cpp:27`
   - `hardware/node2_esp32_actuator/src/main.cpp:29`
   - `hardware/wokwi_full_system/sketch.ino:33`

   Ganti menjadi `<server-ip>` (ESP8266 Node 2 tidak bisa TLS, jadi harus TCP
   polos ke port 1883).
2. **Default host aplikasi masih placeholder `your-server-host`** di
   `mobile_flutter/lib/core/config/app_config.dart`. Isi saat build dengan
   `--dart-define=MQTT_HOST=$SERVER --dart-define=REST_URL=http://$SERVER:3000`,
   atau lewat tab **Perangkat** di aplikasi (tersimpan di shared_preferences).
3. **Auto-update di aplikasi belum ada.** Endpoint backend sudah siap
   (`/api/v1/app/version` + `/download`), tapi Flutter belum memanggilnya.
   Rencana: `package_info_plus` + `ota_update`/`open_filex`, dialog changelog.
4. **Autentikasi MQTT.** Broker masih anonim
   (`EMQX_ALLOW_ANONYMOUS=true`). Kalau dipaksakan, firmware + Flutter +
   simulator perlu username/password.
5. **Cloudflare Access belum dipasang** untuk `dashboard.chizuui.com` (Portainer)
   dan `emqx.chizuui.com`. Saat ini terlindungi password, tapi idealnya dibatasi
   per-email.
6. **Dashboard web masih read-only.** Tombol kontrol kipas/sirine belum ada,
   padahal endpoint `POST /api/v1/devices/*` sudah tersedia untuk admin.
7. **`web_dashboard/index.html` di root repo** adalah sisa versi lama
   (HTML/CSS/JS murni) dan tidak dipakai. Boleh dihapus.
8. **`cloud/tunnel/config.yml`** masih memakai hostname contoh
   `api.aeroguard.example.com`. Tunnel produksi dikelola lewat dashboard
   Cloudflare, jadi file itu hanya referensi — tidak dibaca oleh service.

---

## 11. Aturan kerja untuk agen berikutnya

- **Jangan mengubah `mobile_flutter/lib/main.dart` dan `lib/features/**`** tanpa
  diminta eksplisit. Dashboard web punya entry point sendiri.
- **Jangan commit** `cloud/firebase-service-account.json`, `cloud/.env`, atau
  token tunnel.
- **Jangan mengubah nama topik MQTT, port, atau path WebSocket** — banyak
  komponen bergantung padanya (firmware, APK yang sudah tersebar, dashboard).
- Setelah mengubah backend, **selalu** `docker compose build` lalu
  `up -d --no-deps node-a-backend`, dan cek `/api/v1/health`.
- Setelah mengubah dashboard, ingatkan pengguna untuk **Ctrl + F5**.
- Verifikasi dengan bukti nyata (curl/log/DB query), bukan asumsi.
- Bahasa komunikasi dengan pengguna: **Indonesia**.
