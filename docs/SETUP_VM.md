# Setup VM / VPS — AeroGuard 3-Node Cluster

Semua langkah dijalankan **di dalam VM/VPS** (Ubuntu 22.04 LTS / 24.04 LTS), bukan di laptop.
Target: satu VM menjalankan Node A (backend), Node B (PostgreSQL), Node C (Mosquitto + backup), plus tunnel publik.

---

## 0. Yang Dibutuhkan

| Kebutuhan | Minimum | Catatan |
| :--- | :--- | :--- |
| OS | Ubuntu Server 22.04 / 24.04 LTS | 64-bit |
| RAM | 2 GB | 4 GB bila menjalankan build Flutter di VM juga |
| Disk | 20 GB | image Docker + database + backup |
| Jaringan | Bridged / Public IP | port 3000, 1883, 8083, 5432 |
| Akun | user non-root dengan `sudo` | contoh `aeroguard` |

---

## 1. Membuat VM (VirtualBox / VMware / cloud)

**VirtualBox:**
1. *New → Type: Linux, Version: Ubuntu (64-bit)*.
2. RAM 4096 MB, CPU 2 core, disk 30 GB (VDI, dynamically allocated).
3. *Settings → Network → Adapter 1: Bridged Adapter, "Realtek PCIe GbE Family"* — supaya VM dapat IP LAN sendiri (dibutuhkan agar HP bisa konek langsung).
4. Pasang ISO Ubuntu 22.04.3 LTS → install → *Install OpenSSH Server* (centang saat instalasi).
5. Setelah login:

```bash
ip -4 addr show            # catat IP, mis. 192.168.1.50
sudo apt update && sudo apt -y upgrade
```

**VPS (contoh Ubuntu di DigitalOcean/Linode/OVH):** lewati pembuatan VM, langsung login sebagai root, lalu ubah `root` → user biasa dengan sudo.

---

## 2. Mengirim Folder Proyek ke VM

**Opsi A — rsync (Linux/macOS):**
```bash
rsync -avz --exclude 'node_modules' --exclude 'build' --exclude '.dart_tool' \
  aeroguard-iot/ aeroguard@IP-VM:/home/aeroguard/aeroguard-iot/
```

**Opsi B — SCP dari Windows (PowerShell):**
```powershell
scp -r "D:\...\aeroguard-iot" aeroguard@IP-VM:/home/aeroguard/
```

**Opsi C — ZIP (tanpa tool):** compress folder `aeroguard-iot` jadi `.zip`, kirim via WinSCP/FileZilla ke `/home/aeroguard/`, lalu `unzip` di VM.

---

## 3. Instalasi Docker (Engine + Compose v2)

```bash
# Hapus versi lama bila ada
sudo apt remove -y docker docker-engine docker.io containerd runc 2>/dev/null

# Repositori resmi Docker
sudo apt install -y ca-certificates curl gnupg
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
sudo chmod a+r /etc/apt/keyrings/docker.gpg

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
  https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Izinkan user biasa memakai docker tanpa sudo
sudo usermod -aG docker $USER
newgrp docker            # atau logout-login ulang
```

Verifikasi:
```bash
docker --version && docker compose version
```

---

## 4. Menyalakan Kluster 3-Node

```bash
cd ~/aeroguard-iot/cloud

# Siapkan kredensial
cp .env.example .env
nano .env          # ganti DB_PASS, AUTH_PASSWORD, (opsional) CLOUDFLARE_TUNNEL_TOKEN

# Build + start semua service
docker compose up -d --build

# Status
docker compose ps
```

Service yang harus hidup:

| Container | Peran | Port host |
| :--- | :--- | :--- |
| `aeroguard_node_a_backend` | REST API + MQTT ingest | 3000 |
| `aeroguard_node_b_db` | PostgreSQL 15 | 5432 |
| `aeroguard_node_c_mqtt` | Mosquitto | 1883 (TCP), 8083 (WS) |
| `aeroguard_node_c_backup` | Cron `pg_dump` harian | — |
| `aeroguard_cloudflare_tunnel` | Tunnel publik | 443/7844 |

**Belum punya token Cloudflare?** Tunnel akan gagal start. Komentari blok `cloudflared-tunnel` di `docker-compose.yml` ( prefixed `#`) sementara, atau isi `CLOUDFLARE_TUNNEL_TOKEN`.

---

## 5. Verifikasi Stack

```bash
cd ~/aeroguard-iot/cloud

# 1) Health backend
curl -s http://localhost:3000/api/v1/health | python3 -m json.tool
#    yang diharapkan: {"status":"ok","database":"up","mqtt":"connected", ...}

# 2) Login (mengambil token REST)
TOKEN=$(curl -s -X POST http://localhost:3000/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"teknisi@aeroguard.id","password":"aeroguard123"}' \
  | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])")
echo "TOKEN=$TOKEN"

# 3) Riwayat (butuh token)
curl -s -H "Authorization: Bearer $TOKEN" \
  "http://localhost:3000/api/v1/telemetry/history?range=24h" | head -c 400

# 4) Ekspor CSV
curl -s -H "Authorization: Bearer $TOKEN" \
  "http://localhost:3000/api/v1/telemetry/export-csv?range=24h" -o telemetry.csv && head -3 telemetry.csv

# 5) MQTT round-trip
docker exec aeroguard_node_c_mqtt mosquitto_sub -h localhost -t 'aeroguard/room/#' -v -C 5
```

Skrip otomatisnya: `cloud/deploy/verify_stack.sh`.

---

## 6. Simulasi Sensor (tanpa hardware)

Agar demo end-to-end jalan sebelum board terpasang, jalankan simulator yang mem-*publish* payload persis seperti firmware:

```bash
cd ~/aeroguard-iot/cloud/deploy
pip3 install paho-mqtt
python3 simulate_sensors.py --host localhost --port 1883
```

Opsi:
- `--scenario normal` (default) — asap & suhu gently naik-turun
- `--scenario danger` — memicu `BAHAYA` → fan & siren menyala
- `--interval 2` — detik antar publish

Perintah contrôle dari shell:
```bash
docker exec aeroguard_node_c_mqtt mosquitto_pub -h localhost \
  -t 'aeroguard/room/control/fan' -m '{"target":"exhaust_fan","action":"ON","source":"cli"}'

docker exec aeroguard_node_c_mqtt mosquitto_pub -h localhost \
  -t 'aeroguard/room/control/siren' -m '{"action":"TEST","duration_sec":3}'
```

---

## 7. Domain Publik (TLS)

### 7a. Cloudflare Tunnel — token (paling mudah)

1. Dashboard Cloudflare → **Zero Trust → Networks → Tunnels → Create a tunnel** → pilih *Cloudflared*.
2. Beri nama `aeroguard`, pilih OS *Docker*, salin **token** (panjang, format base64).
3. Di VM: `nano ~/aeroguard-iot/cloud/.env` → `CLOUDFLARE_TUNNEL_TOKEN=<token>`.
4. Di dashboard, tambahkan **Public Hostname**:

   | Subdomain | Type | Service |
   | :--- | :--- | :--- |
   | `api` | HTTP | `http://node-a-backend:3000` |
   | `mqtt` | HTTP | `http://node-c-mqtt:8083` |

   > Port 8083 adalah listener WebSocket Mosquitto. Tambahkan *Path* `mqtt` bila perlu, atau biarkan root.

5. `docker compose up -d cloudflared-tunnel` lalu cek `docker compose logs -f cloudflared-tunnel`.

Hasil: `https://api.domain-kamu.com/api/v1/health` dan `wss://mqtt.domain-kamu.com:8083/mqtt`.

### 7b. Cloudflare Tunnel — file konfigurasi (lokal)

```bash
# di VM
sudo mkdir -p /etc/cloudflared
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" | \
  sudo tee /etc/apt/sources.list.d/cloudflared.list
sudo apt update && sudo apt install -y cloudflared

cloudflared tunnel login
cloudflared tunnel create aeroguard
# salin <UUID>.json ke ~/aeroguard-iot/cloud/tunnel/
nano ~/aeroguard-iot/cloud/tunnel/config.yml   # isi credentials-file & hostname

cloudflared tunnel route dns aeroguard api.domain-kamu.com
cloudflared tunnel route dns aeroguard mqtt.domain-kamu.com
cloudflared tunnel run --config ~/aeroguard-iot/cloud/tunnel/config.yml
```

### 7c. ngrok — tidak dipakai lagi

ngrok sudah dinonaktifkan di VM Azure (`systemctl disable ngrok`). Alasannya:

- Port `1883` sudah terbuka langsung di NSG Azure, jadi ESP32 dan aplikasi Android
  bisa menembak `20.92.116.74:1883` tanpa perantara (lebih rendah latensi dan
  tidak terkena batas kuota ngrok gratis).
- Web dashboard tetap butuh WebSocket TLS ke `wss://mqtt.chizuui.com:443`, dan itu
  dilayani Cloudflare Tunnel — bukan ngrok.

Kalau suatu saat port 1883 harus ditutup, ngrok bisa dihidupkan kembali:

```bash
sudo systemctl enable --now ngrok
ngrok api tunnels list   # lihat URL tcp:// publik yang baru
```

Ingat: URL ngrok gratis berubah setiap restart, jadi firmware perlu di-upload ulang
dengan host yang baru. Karena itu jalur IP publik lebih disarankan.

---

## 8. Firewall

```bash
sudo ufw allow OpenSSH
sudo ufw allow 3000/tcp      # REST API (atau restrict ke IP sendiri)
sudo ufw allow 1883/tcp      # MQTT TCP
sudo ufw allow 8083/tcp      # MQTT WebSocket
sudo ufw allow 5432/tcp      # PostgreSQL (ideanya hanya dari jaringan internal)
sudo ufw enable
```

Kalau memakai tunnel publik, port 3000/1883/8083 bisa dibatasi ke jaringan internal saja.

---

## 9. Jadwal Backup (Node C)

Backup service sudah berisi cron `0 2 * * *` (02:00 tiap hari) → `pg_dump` ke volume `backup_volume`, retensi 7 hari.

Periksa manual:
```bash
docker exec aeroguard_node_c_backup sh -c '/backup_cron.sh'
docker exec aeroguard_node_c_backup ls -lh /backups
```

Salin keluar dari VM (opsional):
```bash
docker cp aeroguard_node_c_backup:/backups/aeroguard_db_YYYYmmdd_HHMMSS.sql.gz ./backup-$(date +%F).sql.gz
```

---

## 10. Menjalankan Aplikasi Flutter (Android + Web)

Di **laptop/HP**, bukan di VM (kecuali mau build di server):

```bash
cd aeroguard-iot/mobile_flutter
flutter pub get

# Android (device tersambung via USB / Wi-Fi)
flutter devices
flutter run -d <device-id>

# Web (debug di Chrome)
flutter run -d chrome
```

Isi konfigurasi di tab **Perangkat**:

| Field | Nilai (Android, device wifi) | Nilai (web) |
| :--- | :--- | :--- |
| Broker Host | `IP-VM` (mis. `192.168.1.50`) | `IP-VM` |
| Port | `8083` (WS) atau `1883` (TCP) | `8083` (WS) |
| REST API URL | `http://IP-VM:3000` | `http://IP-VM:3000` |

> Emulator Android: `10.0.2.2` = komputer host. `localhost` di HP = HP itu sendiri, bukan VM.

Login demo: `teknisi@aeroguard.id` / `aeroguard123` (ubah di `cloud/.env` → `AUTH_EMAIL` / `AUTH_PASSWORD`).

---

## 11. Menjalankan Firmware

Di VS Code + PlatformIO:

1. Buka folder `hardware/node1_esp32_sensor` → edit `src/main.cpp`:
   ```cpp
   const char* WIFI_SSID = "NAMA_WIFI";
   const char* WIFI_PASSWORD = "PASSWORD_WIFI";
   const char* MQTT_HOST = "192.168.1.50";   // IP VM
   ```
2. Upload (Ctrl+U) → Serial Monitor 115200 → tunggu log "Pre-heating selesai".
3. Ulangi untuk `hardware/node2_esp32_actuator` (board sama: ESP32 WROOM-32D 38-pin; WIFI + MQTT_HOST sama).

---

## 12. Checklist Demo (nilai presentasi)

- [ ] `docker compose ps` → 5 container `Up`.
- [ ] `/api/v1/health` → `status: ok`, `mqtt: connected`.
- [ ] Simulator atau firmware publishing → dashboard Flutter berubah tiap 2 detik.
- [ ] Chart Riwayat menampilkan kurva smoke + suhu dari data yang sama.
- [ ] Ekspor CSV menghasilkan file berisi header + baris data.
- [ ] `--scenario danger` → dashboard berubah `BAHAYA`, kipas & siren menyala, layar SOS muncul.
- [ ] Tab Perangkat → "Uji Koneksi" berhasil, konfigurasi tersimpan setelah app restart.
- [ ] Backup: `docker exec aeroguard_node_c_backup ls -lh /backups` berisi `.sql.gz`.
- [ ] Tunnel publik: `https://api.domain-kamu.com/api/v1/health` terbuka dari jaringan luar.
- [ ] Baterai/adaptor: sensor MQ & relay memakai 5 V 2 A terpisah, GND bersama.

---

## 13. Troubleshooting

| Gejala | Penyebab & Solusi |
| :--- | :--- |
| `docker compose up` gagal: port 5432 dipakai | `sudo ss -lntp \| grep 5432` → hentikan service postgres lokal (`sudo systemctl stop postgresql`) |
| Backend `mqtt: disconnected` | `docker compose logs node-c-mqtt` → pastikan `mosquitto.conf` ter-mount (volume read-only) |
| `database: down` | `docker compose logs node-b-database` → cek password di `.env` sama dengan volume lama (password tidak berubah pada volume existing) |
| Flutter tidak konek | `10.0.2.2` hanya untuk emulator. Di HP pakai IP LAN VM; cek firewall `ufw` |
| Web: "WebSocket ditolak" | Mosquitto harus punya `listener 8083 / protocol websockets` (sudah ada di `mosquitto.conf`) dan app memakai port 8083 |
| CSV kosong | Rentang waktu tidak ada data → jalankan simulator lebih dulu |
| Cloudflare tunnel gagal | `CLOUDFLARE_TUNNEL_TOKEN` kosong / container restart loop → cek `docker compose logs cloudflared-tunnel` |
| MQTT belum ada data di DB | `preheated:false` → backend sengaja mengabaikan data sebelum pre-heating 20 detik selesai |
