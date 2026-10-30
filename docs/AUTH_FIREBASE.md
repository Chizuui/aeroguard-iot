# Autentikasi Firebase — AeroGuard

Sistem identitas memakai **Firebase Authentication**. FluttermwVD handles login;
Node A memverifikasi token yang sama.

```
Flutter (firebase_auth)                    Node A (Express)
  ├─ signInWithEmailAndPassword  ─┐
  └─ signInWithGoogle (popup/WIS) ─┴─→ idToken ──→ POST /api/v1/auth/login
                                                    ├─ verifyIdToken (firebase-admin)
                                                    ├─ baca custom claim "role"
                                                    └─ balas { token, user{uid,name,email,role} }
                                                        ↓
                        GET /api/v1/telemetry/*  ── Bearer <idToken> ──→ verifikasi ulang tiap request
```

## 1. Project & app

| Item | Nilai |
| :--- | :--- |
| Project ID | `aeroguard-iot-pbl` |
| Project number | `351126181147` |
| Android app ID | `1:351126181147:android:2e92f87d60688d6ea4efbe` |
| Web app ID | `1:351126181147:web:c5be117938bbe21da4efbe` |
| Package Android | `id.aeroguard.aeroguard_mobile` |
| Auth domain | `aeroguard-iot-pbl.firebaseapp.com` |
| Provider aktif | Email/Password, Google |

SHA-1 debug keystore sudah didaftarkan (`apps:android:sha:create`) agar Google
Sign-In di Android diterima.

File konfigurasi:
- `mobile_flutter/android/app/google-services.json` — Android
- `mobile_flutter/lib/core/config/firebase_options.dart` — hasil `flutterfire configure` (Android + Web)

## 2. Role: custom claims

Role ditanam sebagai custom claim di ID token — **bukan** di database Node B.
Node A cukup membaca `payload.role` tanpa query ke mana pun.

| Role | Akses |
| :--- | :--- |
| `admin` | baca + kendali perangkat (fan, sirine, kalibrasi) |
| `viewer` | baca saja (riwayat, dashboard, ekspor CSV) |

Default user **tanpa** klaim = `viewer` (aman). Untuk memberi admin:

```bash
cd cloud/deploy
npm install
export FIREBASE_SERVICE_ACCOUNT=/path/ke/firebase-service-account.json
node set_custom_claims.mjs teknisi@aeroguard.id admin
```

Pengguna harus **logout lalu login lagi** — token lama masih membawa klaim lama.

### Admin otomatis (opsional)
Kalau ingin email tertentu otomatis jadi admin tanpa klaim manual, tambahkan di
`cloud/node-a-backend/src/auth/firebase.ts` pada baris `const role = ...`:

```ts
const role = claims.role === 'admin' || decoded.email === 'teknisi@aeroguard.id'
  ? 'admin'
  : 'viewer';
```

## 3. Service account (dipakai untuk FCM push & set claims)

1. Firebase Console → **Project Settings → Service accounts → Generate new private key** → JSON.
2. Simpan sebagai `cloud/firebase-service-account.json` (sudah di-`.gitignore`).
3. `cloud/firebase-service-account.example.json` menunjukkan strukturnya.

Service account **tidak** diperlukan untuk verifikasi token — `firebase-admin`
mengambil sertifikat publik Google secara otomatis. Yang dibutuhkannya hanya
`FIREBASE_PROJECT_ID`.

## 4. Node A — environment

```bash
# cloud/.env
FIREBASE_PROJECT_ID=aeroguard-iot-pbl
FIREBASE_SERVICE_ACCOUNT=/run/secrets/firebase-service-account.json
FCM_TOPIC=aeroguard_alerts
```

`docker-compose.yml` sudah mem-mount `./firebase-service-account.json` ke
`/run/secrets/`. Kalau file belum ada, buat placeholder dulu supaya mount tidak
gagal:

```bash
cp cloud/firebase-service-account.example.json cloud/firebase-service-account.json
```

> Tanpa service account, `GET /api/v1/health` melaporkan `"push": "disabled"` —
> login tetap jalan normal, hanya push yang mati.

## 5. Perilaku per platform

| Platform | Login Google | Catatan |
| :--- | :--- | :--- |
| Android | `google_sign_in` 7.x `authenticate()` | Butuh SHA-1 didaftarkan (sudah dilakukan) |
| Web | `signInWithPopup(GoogleAuthProvider())` | `GoogleSignIn` tidak diinisialisasi di web — memanggilnya bikin halaman hang |
| Keduanya | Email/password | Provider native Firebase |

Domain web yang harus ada di **Authorized Domains** (Console → Authentication →
Settings): `localhost` (untuk debug), domain produksimu, dan domain Firebase
sendiri.

## 6. Web — konfigurasi tambahan

Google Sign-In di web butuh OAuth client web (sudah ada dari
`apps:create WEB`) dan domain terotorisasi. Kalau muncul
`[firebase_auth/unauthorized-domain]`, tambahkan domain **tanpa port** ke
Authorized Domains.

## 7. Yang sudah diverifikasi

- ID token dari Firebase diterima Node A → `200` dengan profil user + role.
- Tanpa token → `401`.
- Token palsu → `401` ("Token tidak valid").
- `viewer` memanggil `POST /api/v1/devices/fan` → `403` dengan pesan jelas.
- `GET /api/v1/auth/me` → profil user dari token.
- `flutter analyze` bersih, `flutter test` 10/10 lulus, APK + web build sukses.

## 8. Yang belum diverifikasi

- **Google Sign-In di perangkat nyata** — butuh HP yang terhubung dan SHA-1
  release (untuk build rilis, daftar SHA-1 keystore rilis juga).
- **FCM push** — butuh service account + izin Android 13 (`POST_NOTIFICATIONS`).
- **Role `admin` via custom claims** — butuh service account untuk menulis klaim;
  script-nya sudah ada di `cloud/deploy/set_custom_claims.mjs` tapi belum
  dijalankan di environment ini (tidak ada service account).
