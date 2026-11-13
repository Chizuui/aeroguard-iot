# Penjelasan System Design AeroGuard (versi sederhana)

Dokumen pendamping untuk `docs/diagrams/aeroguard_simple_arsitektur.drawio`.
Ditulis singkat dan berurutan mengikuti gambar: **dari kiri (perangkat) ke kanan (aplikasi)**.

> Status: seluruh bagian perangkat IoT (**2 × ESP32 WROOM-32D 38-pin**) masih **RENCANA**
> — firmware sudah ada, tetapi belum dirakit/di-upload. Backend, database, broker, dan
> aplikasi Flutter sudah berjalan di VPS.

---

## 1. Gambaran satu kalimat

> Dua ESP32 membaca sensor dan mengirim JSON lewat MQTT ke broker di VPS;
> backend memproses, mencatat ke PostgreSQL, lalu aplikasi Flutter menampilkan hasilnya.

Mengapa dibagi seperti ini: ESP32 cukup **membaca & mengirim**, sedangkan
perhitungan berat (rata-rata, tren suhu, riwayat) dikerjakan **server**. Aplikasi HP
hanya menampilkan — ini yang disebut *thin client*.

---

## 2. Isi kotak di diagram, satu per satu

### Kotak 1 — NODE 1 · SENSOR *(masih rencana)*
- Perangkat: **ESP32 WROOM-32D 38-pin** + **MQ-2** (asap/LPG) + **MQ-135** (CO/kualitas udara) + **DHT22** (suhu & kelembapan).
- Membaca sensor analog → dikonversi ke angka 0–4095.
- Menentukan status **AMAN / WASPADA / BAHAYA** di perangkat (ambang: asap ≥200/≥300, CO ≥100/≥200).
- Setiap **2 detik** mengirim JSON ke topik `aeroguard/room/smoke`, termasuk field `status`.
- Saat BAHAYA, LED RGB di perangkat menyala merah.

### Kotak 2 — NODE 2 · AKTUATOR *(masih rencana)*
- Perangkat: **ESP32 WROOM-32D 38-pin** (board sama) + **DHT22**.
- Membaca suhu & kelembapan, lalu setiap **3 detik** mengirim ke topik `aeroguard/room/climate`
  beserta status aktuator (`fan_state`, `siren_state`).
- Aktuatornya (relay kipas, sirine, pompa) memang ada, tetapi **sengaja tidak digambar** karena
  diagram ini fokus pada alur data.

### Kotak 3 — BROKER MQTT · MOSQUITTO
- Berada di VPS (`<server-ip>`), port **1883** (TCP) dan **8083** (WebSocket).
- Tugasnya hanya **meneruskan pesan** ke semua pihak yang berlangganan topik tersebut.
- Kunci pengelompokan data adalah **nama topik**, bukan alamat IP:
  `aeroguard/room/smoke` dan `aeroguard/room/climate`.

### Kotak 4 — BACKEND · NODE A
- Aplikasi **Node.js + TypeScript**, berjalan di port **3000**.
- Berlangganan kedua topik di atas (*consume*).
- Memproses:
  - **moving average** → meredam lonjakan sesaat supaya tidak dianggap bahaya,
  - **rate-of-rise** → mendeteksi suhu naik cepat (≥2 °C/menit),
  - **catat insiden** dengan *debounce* 30 detik (satu kejadian tidak dicatat berkali-kali).
- Menyediakan **REST API** `/api/v1/*` (latest, history, summary, export-csv) di `:3000/docs`.

### Kotak 5 — DATABASE · NODE B
- **PostgreSQL 15**.
- `telemetry_logs` → semua pembacaan sensor tersimpan dengan waktu.
- `incident_events` → catatan kejadian bahaya (jenis, tingkat, waktu).

### Kotak 6 — BACKUP · NODE C
- Setiap hari pukul **02:00** menjalankan `pg_dump` dan menyimpan file `.sql.gz`.
- Jika database rusak, data bisa dipulihkan dari file backup.

### Kotak 7 — APLIKASI FLUTTER
- Data **live** (gauge, status) masuk lewat **MQTT**: `<server-ip>:1883` di jaringan lokal,
  atau `mqtt.chizuui.com:443` (WebSocket) dari luar.
- Data **riwayat & ekspor CSV** diambil lewat **REST API**, bukan MQTT.
- Tampilan: Dashboard, Denah 3D, Riwayat, Perangkat.

---

## 3. Perjalanan satu paket data (urutannya)

```
[1] Sensor MQ-2 membaca asap           → angka ADC
[2] ESP32 menilai → status "WASPADA"
[3] ESP32 menyusun JSON → publish ke broker (topik aeroguard/room/smoke)
[4] Broker meneruskan ke backend yang berlangganan
[5] Backend: rata-rata + cek tren suhu → susun baris data
[6] Backend menyimpan ke PostgreSQL (telemetry_logs)
[7] Broker juga meneruskan paket yang sama langsung ke aplikasi Flutter
[8] Aplikasi menampilkan gauge & warna status, tanpa menghitung ulang
```

Contoh isi JSON yang dikirim Node 1:

```json
{
  "node_id": "ESP32-SENS-01",
  "smoke_adc": 142,
  "co_adc": 38,
  "status": "AMAN",
  "preheated": true,
  "timestamp": 1729420000
}
```

---

## 4. Jawaban singkat untuk pertanyaan "datanya dikirim ke mana?"

| Pertanyaan | Jawaban |
| :--- | :--- |
| Dikirim ke mana? | Ke **broker MQTT** di VPS, topik `aeroguard/room/smoke` dan `aeroguard/room/climate` |
| Siapa yang menerima? | **Backend Node A** dan **aplikasi Flutter** (keduanya berlangganan topik yang sama) |
| Diproses di mana? | Status AMAN/WASPADA/BAHAYA **di ESP32**; rata-rata, tren, dan riwayat **di backend Node A** |
| Disimpan di mana? | **PostgreSQL Node B**, diari backup ke file `.sql.gz` oleh Node C |
| Ditampilkan di mana? | **Aplikasi Flutter** (live via MQTT, riwayat via REST) |

---

## 5. Batasan yang jujur

- **Kedua ESP32 belum dirakit** — angka di diagram masih rencana implementasi.
- Data terakhir di database berasal dari uji simulasi, bukan dari perangkat fisik.
- Akses MQTT dari luar memakai tunnel (ngrok/Cloudflare); **nomor port ngrok bisa berubah**
  setiap agent di-restart, sedangkan `mqtt.chizuui.com:443` (Cloudflare) tetap.
- Perintah aktuator dari aplikasi sudah ada di backend, tetapi sengaja tidak digambar
  karena diagram ini murni alur data sensor.
