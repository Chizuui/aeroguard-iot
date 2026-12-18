# Dashboard web AeroGuard

Dashboard monitoring web berasal dari **kode Flutter yang sama** dengan aplikasi Android
(`lib/dashboard_web/main.dart` sebagai titik masuk), jadi tampilan, login, dan kontrol perangkat
mengikuti aplikasi. File di folder ini hanya `index.html`, template halaman untuk `flutter build web`.

## Build dan deploy

```bash
cd mobile_flutter
flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn

# flutter build menimpa index.html dengan template aplikasi mobile; ganti dengan template dashboard
python - <<'PY'
src = open('web_dashboard/index.html', encoding='utf-8').read().replace('$FLUTTER_BASE_HREF', '/')
open('build/web/index.html', 'w', encoding='utf-8').write(src)
PY

# salin ke server (Apache /var/www/html)
scp build/web/main.dart.js build/web/index.html <user>@<server>:/tmp/
ssh <user>@<server> "sudo cp /tmp/main.dart.js /tmp/index.html /var/www/html/"
```

Jika ada perubahan aset (ikon/font), salin seluruh `build/web/`. Setelah deploy, muat ulang dengan Ctrl + F5.

## Sumber data

| Bagian | Sumber |
|---|---|
| Status dan pembacaan sensor, kipas, sirine | MQTT over WebSocket (`wss://mqtt.<domain>:443`, path `/mqtt`), login memakai token JWT pengguna |
| Ringkasan, grafik, tabel riwayat, ekspor CSV | REST `/api/v1/telemetry/*` (Bearer token) |
| Kontrol kipas/sirine/kalibrasi | MQTT atau REST; hanya peran **admin** |

Riwayat tidak diambil dari MQTT (MQTT hanya membawa kondisi saat ini); data lampau dibaca dari
MySQL lewat backend.
