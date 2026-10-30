# AeroGuard Mobile (Flutter)

Aplikasi Android + Web untuk AeroGuard. Material 3, `useMaterial3: true`, seed biru `#1B6EF3`.

## Menjalankan

```bash
flutter pub get
flutter run -d chrome            # web
flutter run -d <android-device>  # Android
flutter test                     # 7 tes
flutter analyze                  # harus bersih
```

## Struktur

```
lib/
├── core/
│   ├── config/app_config.dart      # topik MQTT, ambang, default koneksi
│   ├── models/telemetry.dart       # HazardLevel + snapshot + point
│   ├── network/
│   │   ├── api_client.dart         # REST Node A (login, history, summary, CSV, command)
│   │   ├── mqtt_service.dart       # stream snapshot dari broker
│   │   ├── mqtt_client_factory.dart    # conditional export (web vs io)
│   │   ├── mqtt_client_factory_web.dart
│   │   └── mqtt_client_factory_io.dart
│   ├── services/
│   │   ├── local_storage.dart      # shared_preferences
│   │   └── notification_service.dart
│   ├── state/
│   │   ├── app_state.dart          # satu sumber kebenaran (ChangeNotifier)
│   │   └── app_scope.dart          # InheritedNotifier
│   └── theme/aeroguard_theme.dart  # ColorScheme + SafetyColors ThemeExtension
├── features/
│   ├── auth/presentation/login_screen.dart
│   ├── dashboard/presentation/dashboard_screen.dart
│   ├── alert/presentation/{alert_sos_screen,alert_sos_bottom_sheet}.dart
│   ├── floorplan_3d/presentation/{floorplan_view_screen,widgets/isometric_room_painter}.dart
│   ├── history/presentation/history_analytics_screen.dart
│   ├── settings_mqtt/presentation/device_settings_screen.dart
│   └── main_navigation_scaffold.dart
├── shared/widgets/{aeroguard_app_bar,gauge_radial_indicator,status_widgets}.dart
└── main.dart
```

**State management:** `ChangeNotifier` + `InheritedNotifier`, bukan Riverpod/Bloc. Alasannya: hanya ada satu store global dan enam layar; menambah paket state-management untuk itu hanya menambah lapisan tanpa manfaat. Titik gantinya jelas (`AppScope`), jadi migrasi nanti tidak menyentuh UI.

## Mode Demo vs Live

| | Mode Demo (default) | Mode Live |
| :--- | :--- | :--- |
| Sumber data | generator lokal di `AppState` | MQTT broker + REST API |
| Chip status | `Mode Demo` (kuning) | `MQTT Live` (hijau) / `Gagal Terhubung` |
| Ekspor CSV | ditolak dengan pesan jelas | bytes asli dari server |
| Notifikasi | tidak ada | notifikasi lokal saat level BAHAYA |

Ubah di tab **Perangkat → Mode Demo**.

## Catatan build Android

- `minSdk = 24`, `coreLibraryDesugaring` aktif (syarat `flutter_local_notifications`).
- `MainActivity` extends `FlutterFragmentActivity` (syarat BiometricPrompt `local_auth`).
- `android:usesCleartextTraffic="true"` agar `http://IP-VM:3000` dan `ws://IP-VM:8083` jalan saat demo LAN. **Matikan untuk produksi** dan pakai HTTPS/WSS dari Cloudflare Tunnel.
- **Catatan path:** Gradle di Windows gagal (`GradleWrapperMain` / cache lock) bila path proyek mengandung `;`, `{`, atau `}`. Path `pbl;_2` memicu masalah itu. Di path bersih (`pbl_2`) `flutter build apk --debug` berjalan normal tanpa tambahan apa pun. Bila kamu memindahkan proyek ke folder dengan karakter tersebut, pakai junction:

  ```powershell
  mklink /J C:\ag "<path-ke>\mobile_flutter"
  cd C:\ag
  flutter build apk --debug
  ```

## Yang belum terintegrasi (jujur)

- **Login Google** — tidak ada OAuth client ID; tombol menampilkan pesan.
- **Firebase Cloud Messaging** — tidak ada `google-services.json`; hanya notifikasi lokal.
- **Biometrik** — verifikasi lokal perangkat, tidak divalidasi server.
- **Denah 3D** — isometrik `CustomPainter`, bukan engine 3D; cukup untuk menunjukkan posisi node dan aliran ventilasi.

## Izin & sensor

`lib/core/config/app_config.dart` menyimpan topik, ambang, dan default host/port. Semua angka yang terlihat di UI berasal dari sini atau dari `AppState`, bukan literal yang tersebar di widget.
