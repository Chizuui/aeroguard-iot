# Checklist Demo & Ujian

Dipakai saat presentasi. Semua item harus bisa ditunjukkan langsung.

## A. Persiapan (H-1)

- [ ] VM menyala, IP dicatat: `______________`
- [ ] `cd ~/aeroguard-iot/cloud && docker compose up -d --build`
- [ ] `./deploy/verify_stack.sh` → semua PASS
- [ ] `flutter build apk --release` selesai, APK terpasang di HP
- [ ] HP dan VM satu jaringan Wi-Fi/LAN
- [ ] Board Node 1 & Node 2 terpasang, adaptor 5 V 2 A tersedia
- [ ] Korek/obat nyamuk aman untuk simulasi asap (jauh dari detektor gedung)

## B. Urutan Demo (≈12 menit)

1. **Arsitektur (1 mnt)** — tunjukkan `docs/` dan `docker compose ps` (5 container).
2. **Login (1 mnt)** — validasi form (kosongkan email → error), masuk dengan kredensial, tunjukkan chip status server.
3. **Dashboard aman (2 mnt)** — gauge Asap/LPG dan Sensor Api, suhu, kelembapan, chip koneksi.
4. **Riwayat (2 mnt)** — ganti filter 24 Jam / 7 Hari; tunjukkan chart, ringkasan, ekspor CSV lalu buka file.
5. **Denah 3D (1 mnt)** — toggle lapisan partikel asap & aliran ventilasi.
6. **Pemicu bahaya (2 mnt)** — dekatkan asap ke MQ-2: dashboard berubah **BAHAYA**, kipas menyala, layar SOS muncul, sirene berbunyi.
7. **Snooze (1 mnt)** — tekan snooze; jelaskan alarm senyap tapi status tetap bahaya.
8. **Perangkat (1 mnt)** — uji koneksi, simpan konfigurasi, restart app → konfigurasi masih tersimpan.
9. **Backup & tunnel (1 mnt)** — `ls -lh /backups`, buka URL publik.

## C. Pertanyaan yang Sering Muncul

| Pertanyaan | Jawaban ringkas |
| :--- | :--- |
| Mengapa 3 node terpisah? | Memisahkan beban API, penyimpanan, dan broker; masing-masing bisa diskalakan/di-restart sendiri. |
| Bagaimana moving average dihitung? | 5 sampel terakhir di backend (Node A) dan 10 sampel di firmware; nilai masuk DB sudah halus. |
| Apa itu rate-of-rise? | Perubahan suhu per menit dari window 5 menit; ≥ 2 °C/mnt memicu insiden `RATE_OF_RISE`. |
| Bagaimana bila internet mati? | MQTT lokal tetap jalan di LAN. Bila broker hilang > 15 s dan suhu > 50 °C, Node 2 mengaktifkan relay + sirine sendiri (fail-safe lokal). |
| Apakah data aman? | Endpoint telemetri butuh Bearer token; password tidak disimpan di aplikasi; DB tidak diekspos ke publik. |
| Mengapa bukan 3D penuh? | Denah memakai isometrik 2.5D karena kebutuhan hanya menunjukkan posisi node dan ventilasi; engine 3D menambah ≥ 5 MB tanpa manfaat fungsional. |
| Bagaimana kalau sensor belum dikalibrasi? | Nilai dilaporkan sebagai indeks relatif; ambang ditetapkan dari pengujian ruang bersih dan bisa diubah di satu tempat (`AppConfig` + firmware). |

## D. Batasan yang Harus Disebutkan Jujur

- FCM push belum aktif di aplikasi (butuh `google-services.json`); hanya notifikasi lokal.
- Login Google belum dikonfigurasi — tombol menampilkan pesan.
- Biometrik berjalan lokal di perangkat, tidak diverifikasi server.
- Firmware sudah lengkap tetapi pengujian hanya pada simulator bila board belum tersedia.
