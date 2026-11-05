# AeroGuard — Model Desain (draw.io)

Folder ini berisi model desain AeroGuard IoT dalam format **draw.io (`.drawio`, XML)** sehingga bisa dibuka, diedit, dan dipresentasikan langsung di **[app.diagrams.net](https://app.diagrams.net)** — **tanpa aktuator** (relay kipas, pompa, sirine tidak digambarkan), fokus pada alur data: *data dikirim ke mana dan diproses di mana*.

## File

| File | Isi |
|---|---|
| `aeroguard_arsitektur.drawio` | Model arsitektur 4 layer: Edge Device → Broker MQTT → Backend Node A → PostgreSQL → Client |
| `aeroguard_dfd.drawio` | DFD Level 0 (Konteks) + Level 1 (proses P1–P6), notasi Gane–Sarson |
| `aeroguard_use_case.drawio` | Use case diagram fitur pemantauan (kirim telemetri, dashboard, riwayat, ekspor CSV, notifikasi, login biometrik) |
| `generate_drawio.py` | Script generator; ubah koordinat/teks lalu jalankan `python docs/diagrams/generate_drawio.py` |
| `arsitektur_data_flow.png`, `dfd_aeroguard.png` | Versi gambar (dicetak dari model yang sama) |

## cara Membuka

1. Buka **https://app.diagrams.net**.
2. **File → Open From → Device**, pilih file `.drawio` di folder ini.
3. Bisa langsung diedit (drag, ganti warna, tambah shape). Setiap shape sudah berupa elemen **native draw.io** (bukan gambar), jadi teks, panah, dan konektornya bisa dipindah.

Alternatif: pasang ekstensi VS Code **Draw.io Integration**, lalu buka file `.drawio` di editor.

## Ekspor

Di draw.io: **File → Export as → PNG / SVG / PDF**, centang *Include a copy of my diagram* supaya file bisa diedit kembali.

## Ringkasan isi diagram arsitektur

- **Layer 1 — Edge Device:** Device 1 membaca MQ-2 + MQ-135 + DHT22 lalu mengirim JSON ke topik `aeroguard/room/smoke` tiap 2 detik; Device 2 membaca DHT22 lalu mengirim ke `aeroguard/room/climate` tiap 3 detik.
- **Layer 2 — Broker MQTT Mosquitto (Node C / VM3):** meneruskan publish device ke subscriber (backend) via TCP 1883 / WebSocket 8083.
- **Layer 3 — Backend Node A (:3000):** MQTT Consumer → Analytics Engine (moving average 5 sampel, rate-of-rise suhu) → Evaluasi hazard state → **simpan** ke PostgreSQL Node B (VM2) → REST API `/api/v1/telemetry/*`.
- **Layer 4 — Client:** aplikasi Flutter (REST + MQTT untuk gauge realtime) dan dashboard Swagger di `:3000/docs`.
- **Backup:** Node C menjalankan `pg_dump` harian 02:00 ke file `.sql.gz`.
