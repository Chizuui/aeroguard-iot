# Dashboard Monitoring Web (Flutter Web)

Dashboard **hanya untuk memantau**. Tidak ada login, tidak ada tombol kontrol
aktuator. Aplikasi mobile (`lib/main.dart`) tidak tersentuh — dashboard ini punya
entry point sendiri: `lib/dashboard_web/main.dart`.

## Menjalankan

```bash
cd mobile_flutter

# Mode pengembangan (hot reload)
flutter run -d chrome -t lib/dashboard_web/main.dart

# Build rilis (hasil di build/web)
flutter build web --release -t lib/dashboard_web/main.dart \
  --dart-define=BACKEND_URL=http://<server-ip>:3000 \
  --dart-define=MQTT_HOST=<server-ip> \
  --dart-define=MQTT_WS_PORT=8083
```

Alamat server bisa diganti lewat `--dart-define` tanpa mengubah kode; nilai
default-nya `your-server-host`; isi lewat `--dart-define` atau tab Perangkat di aplikasi.

## Sumber data

| Bagian dashboard | Sumber |
|---|---|
| AMAN / WASPADA / BAHAYA, kotak asap, gas, suhu, kelembapan, kipas, sirine | MQTT **WebSocket** `ws://<server-ip>:8083` (atau `wss://mqtt.<domain>:443`), topik `aeroguard/room/smoke` + `aeroguard/room/climate` |
| Ringkasan (puncak, rata-rata, jumlah sampel, kejadian) | REST `GET /api/v1/telemetry/summary?range=…` |
| Grafik & tabel | REST `GET /api/v1/telemetry/history?range=…&limit=300` |

Endpoint riwayat dan ringkasan dilindungi Bearer (Firebase ID token). Dashboard
hanya monitoring, jadi token dimasukkan **sekali** dan disimpan di localStorage:

1. Login aplikasi mobile → salin ID token (atau ambil dari Firebase).
2. Buka `http://<server-ip>/#token=<ID_TOKEN>` sekali. Token langsung disimpan
   dan parameter `#token` dibersihkan dari URL.
3. Bisa juga lewat tombol **Masukkan token** di kanan atas; tombol **Hapus token**
   ada di dialog yang sama.

Tanpa token, kartu sensor (MQTT) tetap live; ringkasan, grafik, dan tabel
menampilkan status **"perlu token"**.

Riwayat **tidak** diambil dari MQTT: MQTT hanya membawa kondisi saat ini,
sedangkan data lampau dibaca dari PostgreSQL lewat backend.

## Catatan teknis

- `http: ^1.2.2` ditambahkan ke `pubspec.yaml` karena `mqtt_client` versi web
  memakai `package:http` untuk WebSocket. Tidak ada dependensi mobile yang berubah.
- `web_dashboard/index.html` dipakai sebagai template (`--base-href`) supaya
  `web/index.html` milik aplikasi mobile tidak ikut berubah.
- Backend sudah mengirim header CORS (`cors()`), jadi browser di laptop lain
  boleh memanggil `:3000` secara langsung.
