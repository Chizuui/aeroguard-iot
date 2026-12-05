# Modul Belajar & Persiapan Presentasi AeroGuard

Isi: (A) modul singkat, (B) alur login lengkap dengan kode, (C) perhitungan di firmware, (D) FAQ presentasi,
(E) hal yang harus dibenahi/diakui sebelum presentasi.
Semua kode di bawah dikutip dari repo ini; angka contoh dihitung ulang dari konstanta di firmware.

---

## A. Modul singkat

### A1. Gambaran sistem dalam 30 detik
Dua ESP32 → broker MQTT (EMQX) → backend Express + MySQL → aplikasi Flutter (Android + web).

| Lapisan | Peran | File kunci |
|---|---|---|
| Device 1 (sensor) | Baca MQ-2, Flame, DHT22; **hitung status di perangkat**; publish tiap 2 s/3 s | `hardware/device_1/AeroGuard_Sensor_MQTT.ino` |
| Device 2 (aktuator) | Terima status; nyalakan kipas (relay) dan sirine (buzzer); fail-safe lokal | `hardware/device_2/.../AeroGuard_Aktuator_MQTT.ino` |
| Broker EMQX | Perantara pesan; autentikasi (akun tetap + JWT) dan ACL per topik | `cloud/deploy/setup_mqtt_auth.py` |
| Backend (Node A) | Simpan telemetri, analitik, push FCM, REST API, JWT | `cloud/node-a-backend/src/` |
| Database (Node B) | MySQL 8: users + telemetri | `cloud/node-b-database/` |
| Aplikasi Flutter | Dashboard real-time (MQTT WebSocket) + REST + kontrol admin | `mobile_flutter/lib/` |

### A2. Konsep yang harus dikuasai
1. **MQTT publish/subscribe.** Pengirim dan penerima tidak saling kenal; semuanya lewat *topik*
   (`aeroguard/room/smoke`, `.../climate`, `.../control/fan`, ...). Alasan dipilih: ringan untuk ESP32, dan banyak
   klien (app, backend) bisa membaca data yang sama tanpa Device 1 tahu siapa saja mereka.
2. **Edge computing.** Status AMAN/WASPADA/BAHAYA dihitung di ESP32, bukan di cloud. Konsekuensi: alarm tetap
   bekerja walau internet mati. Cloud hanya mencatat dan memberi notifikasi.
3. **Fail-safe.** Device 2 menyimpan status terakhir. Bila MQTT putus > 15 detik *dan* status terakhir BAHAYA,
   kipas + sirine dikunci menyala.
4. **Histeresis/baseline adaptif.** Ambang tidak absolut, tetapi `baseline + offset`, dan baseline turun pelan saat
   AMAN supaya sensor tidak "meleset" karena drift.
5. **Moving average.** Rata-rata 6 sampel terakhir untuk meredam noise ADC.
6. **Deteksi gangguan sensor.** Kabel lepas / floating / short dikenali dari nilai ADC ekstrem atau lonjakan liar,
   statusnya `SENSOR_ERROR` (diperlakukan sebagai WASPADA di aktuator, kecuali BAHAYA yang sedang berjalan tidak
   diturunkan).
7. **JWT (HS256) + bcrypt + RBAC.** Password di-hash bcrypt; sesi berupa JWT bertanda tangan HMAC; dua peran:
   `admin` (boleh kontrol perangkat) dan `viewer` (hanya lihat).
8. **Satu token, dua fungsi.** JWT yang sama dipakai sebagai password MQTT; EMQX membaca klaim `acl` di dalamnya.

### A3. Tabel status (perilaku sistem)

| Status | Pemicu (Device 1) | Device 2 |
|---|---|---|
| AMAN | semua di bawah ambang | kipas OFF (kecuali manual), sirine OFF |
| WASPADA | MQ-2 > baseline+130 **atau** api ≥ 30% | sirine putus-putus (300 ms ON / 1200 ms OFF), kipas OFF |
| BAHAYA | MQ-2 > baseline+400 **atau** api ≥ 60% | kipas ON + sirine kontinu; mengalahkan override manual |
| SENSOR_ERROR | MQ-2 atau Flame rusak, tidak ada pemicu lain | diperlakukan WASPADA; tidak menurunkan BAHAYA |

---

## B. Alur login (aplikasi + backend)

### B1. Diagram ringkas

```
[LoginScreen] --email,password--> AppState.login()
      └─> AuthService.signIn()  ──POST /api/v1/auth/login──>  auth.controller.login()
                                                                 ├─ SELECT user (LOWER(email))
                                                                 ├─ bcrypt.compare (selalu dijalankan)
                                                                 ├─ cek disabled → 403
                                                                 └─ signToken() → {token, user}
      <── {token, user} ──────────────────────────────────────────┘
AppState._adoptSession(): setToken + simpan sesi (SharedPreferences)
      ├─ semua request REST: header  Authorization: Bearer <token>   → requireAuth()
      └─ MQTT connect: username = email, password = token  → EMQX verifikasi JWT + ACL dari klaim "acl"
Saat app dibuka lagi: boot() → loadSession() → restoreSession() → GET /auth/me
Token habis / akun dinonaktifkan → server 401 → interceptor → _expireSession() → kembali ke LoginScreen
```

### B2. Tabel database (`cloud/node-b-database/001_users.sql`)
```sql
CREATE TABLE IF NOT EXISTS users (
    id            INT AUTO_INCREMENT PRIMARY KEY,
    email         VARCHAR(254) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,                 -- hash bcrypt, bukan password asli
    display_name  VARCHAR(100) NOT NULL DEFAULT '',
    role          VARCHAR(20) NOT NULL DEFAULT 'viewer',
    photo_url     TEXT,
    disabled      TINYINT(1) NOT NULL DEFAULT 0, -- akun bisa dinonaktifkan admin
    created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_login_at DATETIME NULL,
    CONSTRAINT chk_users_role CHECK (role IN ('admin', 'viewer'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
```

### B3. Sisi aplikasi

**1) Layar login → `AppState.login`** (`mobile_flutter/lib/features/auth/presentation/login_screen.dart`)
```dart
Future<void> _submit() async {
  if (!(_formKey.currentState?.validate() ?? false)) return;   // validasi form lokal dulu
  final state = AppScope.read(context);
  await _run(() => state.login(
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      ));
}
```
`_run` menampilkan indikator sibuk, memanggil aksi, lalu pindah ke dashboard; `AuthException`/`ApiException`
ditampilkan sebagai pesan error di layar.

**2) `AuthService` mengirim request** (`mobile_flutter/lib/core/auth/auth_service.dart`)
```dart
Future<({AuthSession session, String token})> signIn({
  required String email,
  required String password,
}) =>
    _submit('/api/v1/auth/login', {
      'email': email.trim().toLowerCase(),
      'password': password,
    });

Future<...> _submit(String path, Map<String, dynamic> body) async {
  try {
    final res = await _dio.post<Map<String, dynamic>>(path, data: body);
    final data = res.data ?? const {};
    final user = (data['user'] as Map?)?.cast<String, dynamic>() ?? const {};
    final session = AuthSession(
      id: (user['id'] as num?)?.toInt() ?? 0,
      email: '${user['email'] ?? body['email']}',
      displayName: ...,
      role: '${user['role'] ?? 'viewer'}',
      photoUrl: user['photo_url'] as String?,
    );
    final token = '${data['token'] ?? ''}';
    if (token.isEmpty) throw const AuthException('Server tidak mengirim token.');
    return (session: session, token: token);
  } on DioException catch (e) {
    throw AuthException(_message(e), code: _code(e));   // 401→invalid-credentials, 403→disabled, 409→email-in-use
  }
}
```

**3) Menyimpan sesi** (`mobile_flutter/lib/core/state/app_state.dart`)
```dart
Future<String> _adoptSession(AuthSession session, {required String token}) async {
  api.setToken(token);          // dipakai header Authorization di semua request REST
  _storedToken = token;
  _authenticated = true;
  _userRole = session.role;
  ...
  await _persistSession();      // simpan token+profil ke SharedPreferences
  unawaited(notifier.requestPermissions());
  unawaited(PushService.subscribe());   // daftar topik push FCM
  notifyListeners();            // main.dart: home berganti ke MainNavigationScaffold
  return _userName;
}
```

**4) Token dipakai di REST dan MQTT**
```dart
// api_client.dart
Options get _authOptions => Options(
      headers: {if (_token != null) 'Authorization': 'Bearer $_token'},
    );

// app_state.dart  -> connectMqtt()
final ok = await mqtt.connect(
  host: _settings.mqttHost, port: _settings.mqttPort, clientId: _settings.clientId,
  username: _userEmail,      // username MQTT = email
  password: api.token,       // password MQTT = JWT
);
```

**5) Masuk otomatis saat aplikasi dibuka** (`boot()` lalu `restoreSession()`)
```dart
Future<bool> restoreSession({bool bypassBiometric = false}) async {
  final token = _storedToken;
  if (token == null || token.isEmpty) return false;

  final isBio = await storage.isBiometricEnabled();
  if (isBio && !bypassBiometric) return false;   // bila sidik jari aktif, tunggu verifikasi dulu

  api.setToken(token);
  _authenticated = true;
  ...
  try {
    final profile = await api.me();              // GET /api/v1/auth/me : role terbaru dari server
    _userRole = profile.role;
  } catch (e) {
    if (_storedToken == null) return false;      // 401 → interceptor sudah logout
    // luring: tetap pakai sesi lokal
  }
  ...
}
```
Login sidik jari **bukan** login terpisah: `local_auth` hanya membuka kunci token yang sudah tersimpan
(`restoreSession(bypassBiometric: true)`). Tanpa token tersimpan, tombolnya tidak muncul.

**6) Sesi habis = satu tempat untuk semua endpoint** (`api_client.dart`)
```dart
_dio.interceptors.add(InterceptorsWrapper(onError: (e, handler) {
  if (e.response?.statusCode == 401 && _token != null) onUnauthorized?.call();
  handler.next(e);
}));
```
`onUnauthorized` → `AppState._expireSession()` → `logout(keepBiometric: true)` → `main.dart` mengganti layar
ke `LoginScreen` dengan pesan "Sesi berakhir. Silakan masuk kembali."

### B4. Sisi backend

**1) Route** (`cloud/node-a-backend/src/index.ts`)
```ts
app.post('/api/v1/auth/register', register);
app.post('/api/v1/auth/login', login);
app.get('/api/v1/auth/me', requireAuth, me);
app.post('/api/v1/auth/password', requireAuth, changeOwnPassword);

// kontrol perangkat: login + peran admin
app.post('/api/v1/devices/fan', requireAuth, requireRole('admin'), (req, res) => { ... });
```

**2) `login`** (`cloud/node-a-backend/src/controllers/auth.controller.ts`)
```ts
export async function login(req: Request, res: Response) {
  const email = String(req.body?.email ?? '').trim().toLowerCase();
  const password = String(req.body?.password ?? '');
  if (!email || !password) return res.status(400).json({ message: 'Email dan kata sandi wajib diisi.' });

  const [rows] = await pool.query<any[]>('SELECT * FROM users WHERE LOWER(email) = ? LIMIT 1', [email]);
  const row: UserRow | undefined = rows[0];

  // Tetap jalankan bcrypt walau user tidak ada, supaya waktu respons serupa
  // dan penyerang tidak bisa menebak email terdaftar dari latensi.
  const hash = row?.password_hash ?? '$2a$10$invalid...';
  const ok = await bcrypt.compare(password, hash);

  if (!row || !ok) return res.status(401).json({ message: 'Email atau kata sandi salah.' });
  if (row.disabled) return res.status(403).json({ message: 'Akun ini dinonaktifkan administrator.' });

  await pool.query('UPDATE users SET last_login_at = CURRENT_TIMESTAMP WHERE id = ?', [row.id]);
  const user = profileOf(row);
  return res.json({ token: signToken({ id: user.id, email: user.email, role: user.role }), user });
}
```
Poin teknis: query memakai **placeholder `?`** (anti SQL injection); pesan error 401 sama untuk "email tidak ada"
dan "password salah" (anti user enumeration); bcrypt tetap dijalankan untuk email palsu (anti timing attack).

**3) `register`** (ringkas): validasi email/password → cek duplikat (409) → role = `admin` hanya bila email ada di
env `ADMIN_EMAILS`, selain itu `viewer` → `bcrypt.hash(password, 10)` → `INSERT` → kembalikan token (201).
```ts
const role = isAdminEmail(email) ? 'admin' : 'viewer';
const hash = await bcrypt.hash(password, BCRYPT_ROUNDS);   // BCRYPT_ROUNDS = 10
```
Aturan password (`token.ts`): minimal 8 karakter, memuat huruf dan angka.

**4) Membuat token JWT** (`cloud/node-a-backend/src/auth/token.ts`, tanpa library `jsonwebtoken`)
```ts
export function signToken(user, ttlSeconds = DEFAULT_TTL_SECONDS) {   // bawaan 7 hari
  const now = Math.floor(Date.now() / 1000);
  const payload = {
    sub: String(user.id), email: user.email, role: user.role,
    iat: now, exp: now + ttlSeconds,
    acl: mqttAclFor(user.role),          // izin MQTT dibaca EMQX dari sini
  };
  const header = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
  const body = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const unsigned = `${header}.${body}`;
  return `${unsigned}.${hmac(unsigned)}`;  // hmac = HMAC-SHA256(JWT_SECRET)
}
```
Struktur token: `base64url(header).base64url(payload).tandatangan`. Payload hanya **di-encode, tidak dienkripsi**;
keamanannya ada pada tanda tangan, jadi jangan simpan rahasia di payload.

**5) Memverifikasi token** (`verifyToken`)
```ts
const expected = hmac(`${header}.${body}`);
const a = Buffer.from(signature), b = Buffer.from(expected);
if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) throw new TokenError('Token tidak valid');
...
if (payload.exp < Math.floor(Date.now() / 1000)) throw new TokenError('Sesi kedaluwarsa, silakan masuk kembali');
```
Perbandingan `timingSafeEqual` mencegah serangan timing pada tanda tangan.

**6) Middleware `requireAuth` dan `requireRole`**
```ts
export function requireAuth(req, res, next) {
  const header = req.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return res.status(401).json({ message: 'Sesi tidak valid, silakan masuk kembali' });
  const payload = verifyToken(token);                       // tanda tangan + kedaluwarsa
  // Baca ulang dari DB agar perubahan role / penonaktifan langsung berlaku
  pool.query('SELECT * FROM users WHERE id = ? LIMIT 1', [payload.sub]).then(([rows]) => {
    const row = rows[0];
    if (!row || row.disabled) return res.status(401).json({ message: 'Akun tidak aktif. ...' });
    req.user = profileOf(row);                              // role diambil dari DB, bukan dari token
    return next();
  });
}

export function requireRole(role: 'admin') {
  return (req, res, next) =>
    req.user?.role !== role ? res.status(403).json({ message: `Akses ditolak...` }) : next();
}
```
Perbedaan kode status: **401** = tidak terautentikasi (token tidak ada/salah/habis) → app logout;
**403** = terautentikasi tapi tidak berhak (viewer menekan kontrol) → app hanya menampilkan pesan.

### B5. Otorisasi di MQTT (kenapa token berisi `acl`)
```ts
export function mqttAclFor(role) {
  const acl = [{ permission: 'allow', action: 'subscribe', topic: 'aeroguard/room/#' }];
  if (role === 'admin')
    acl.push({ permission: 'allow', action: 'publish', topic: 'aeroguard/room/control/#' });
  return acl;
}
```
EMQX dikonfigurasi (`setup_mqtt_auth.py`) agar memverifikasi JWT dengan `JWT_SECRET` yang sama,
membaca klaim `acl`, memutus koneksi saat token kedaluwarsa (`disconnect_after_expire`), dan
mewajibkan klaim `email` = username MQTT (`verify_claims: {"email": "${username}"}`) sehingga pengguna tidak bisa
menyamar sebagai akun tetap seperti `backend` atau `esp32-sensor`.
Akibatnya viewer yang mencoba publish ke `control/fan` ditolak **oleh broker**, bukan hanya oleh aplikasi.

---

## C. Perhitungan di kode hardware

Semua dari `hardware/device_1/AeroGuard_Sensor_MQTT.ino` kecuali dinyatakan lain. ADC ESP32 = 12 bit (0–4095),
atenuasi MQ-2 6 dB (`ADC_VREF = 2.2 V`).

### C1. Moving average (filter noise)
```cpp
int push(int value) {
  buf[index] = value;
  if (filled < FILTER_SAMPLES) filled++;
  index = (index + 1) % FILTER_SAMPLES;     // buffer melingkar
  long sum = 0;
  for (int i = 0; i < filled; i++) sum += buf[i];
  return (int)(sum / filled);
}
```
`FILTER_SAMPLES = 6`. Rumus: `rata = (x1+...+x6)/6`. Kecil sengaja, agar respons gas tetap cepat
(kompromi kecepatan vs kehalusan). Backend punya filter serupa (jendela 5) di `analytics.service.ts`.

### C2. Baseline awal dan rekalibrasi
Setelah warm-up (`WARMUP_MS = 60000` = **60 detik**; komentar di kode menulis 120 detik, itu salah/usang):
```cpp
for (int i = 0; i < 10; i++) { totalMQ2 += analogRead(MQ2_PIN); totalFlame += analogRead(FLAME_PIN); delay(100); }
baselineMQ2   = totalMQ2 / 10;     // rata-rata 10 sampel udara bersih
baselineFlame = totalFlame / 10;
```
Fungsi yang sama (`recalibrateBaseline`, 10 sampel × 50 ms) dipanggil oleh perintah MQTT `control/calibrate`.

### C3. Baseline adaptif (exponential moving average)
Hanya dijalankan saat status AMAN, tiap 2 detik.
```cpp
// MQ-2: hanya turun (udara makin bersih), tidak pernah naik
int next = (baselineMQ2 * 9 + smoke) / 10;          // 90% lama + 10% baru
baselineMQ2 = (next < baselineMQ2) ? next : (baselineMQ2 - 1);

// Flame: ikut naik cepat, turun lambat
if (flameRaw > baselineFlame)          baselineFlame = (baselineFlame * 4 + flameRaw) / 5;     // bobot 20%
else if (baselineFlame - flameRaw <= 80) baselineFlame = (baselineFlame * 19 + flameRaw) / 20;  // bobot 5%
```
Mengapa MQ-2 hanya turun: kalau baseline boleh naik, asap yang naik pelan akan "dianggap normal" dan alarm tidak
pernah menyala. Baseline Flame yang bergeser > 80 poin tidak diikuti, supaya api sungguhan tidak ikut dianggap baseline.

### C4. Klasifikasi status MQ-2
```text
WASPADA : smoke > baseline + 130
BAHAYA  : smoke > baseline + 400
```
Contoh: baseline = 400 → WASPADA bila ADC > 530, BAHAYA bila ADC > 800.

### C5. Flame sensor → persen
Sensor aktif-LOW: makin ada IR (api), nilai ADC makin **turun**.
```cpp
int drop = baselineFlame - raw;
if (drop <= FLAME_NOISE_MARGIN) return 0;                       // margin noise 220
int fullDrop = min(FLAME_FULL_DROP, max(100, baselineFlame - 150));  // FLAME_FULL_DROP = 2100
float ratio = constrain((float)drop / (float)fullDrop, 0.0f, 1.0f);
return (int)roundf(ratio * 100.0f);
```
Rumus: `persen = round( (baseline − raw) / fullDrop × 100 )`, dibatasi 0–100, dan 0 bila penurunan ≤ 220.
Contoh dengan baseline 3800 (fullDrop = 2100): raw 3500 → drop 300 (> 220, lolos margin) → 14%; raw 3700 → drop 100 → 0%; raw 3000 → 38% (WASPADA); raw 2400 → 67% (BAHAYA); raw 1700 → 100%.
Ambang: WASPADA ≥ 30%, BAHAYA ≥ 60%.

### C6. ADC → tegangan → resistansi sensor Rs
```cpp
float v = raw * ADC_VREF / 4095.0f;            // V = ADC × 2.2 / 4095
if (v < 0.01f) v = 0.01f;                      // cegah bagi nol
return MQ2_RL_KOHM * (MQ2_VC - v) / v;         // Rs = RL × (Vc − V) / V   (RL = 5 kΩ, Vc = 5 V)
```
Ini rumus pembagi tegangan: modul MQ-2 menyusun Rs seri dengan RL, sehingga tegangan keluaran di RL
`V = Vc × RL/(Rs+RL)`, dibalik menjadi `Rs = RL × (Vc − V)/V`. Makin banyak gas, Rs turun, V naik.

### C7. Rs → PPM (kurva log-log)
```cpp
float ratio = mq2Resistance(raw) / mq2Resistance(safeBase);   // Rs / R0 (R0 = Rs saat udara bersih = baseline)
float ppm = powf(10.0f, MQ2_M * log10f(ratio) + MQ2_B);       // M = -0.47, B = 1.37
return (int)constrain(ppm, 0.0f, 10000.0f);
```
Rumus: `log10(ppm) = m · log10(Rs/R0) + b`, sehingga `ppm = 10^(m·log10(Rs/R0) + b)`.
Contoh (baseline 400, hasil hitung ulang): ADC 530 → ±26 ppm; ADC 800 → ±33 ppm; ADC 1200 → ±41 ppm.
Perhatikan: `ratio < 1` saat ada gas, `log10(ratio)` negatif, `m` negatif, jadi eksponen naik.

**Catatan jujur untuk penguji:** angka PPM ini **indikatif, bukan terkalibrasi**. R0 diambil dari udara ruangan saat boot
(bukan 1000 ppm di datasheet), kurva yang dipakai kurva LPG, `ADC_VREF = 2.2` adalah asumsi, dan kita tidak punya
gas referensi. Keputusan status memakai **selisih ADC**, bukan PPM. PPM hanya ditampilkan.

### C8. Skala grafik dashboard (`scaleToUi`) → field `smoke_adc`
Memetakan selisih ADC ke skala 0–1000 yang dipakai UI, interpolasi linier per segmen dengan titik
(0 → 0, +130 → 200, +400 → 300) dan batas 1000:
```text
delta ≤ 0          : 0 + delta·0/130  (dibatasi ≥ 0)
0 < delta ≤ 130    : 0   + delta × (200−0)/130
130 < delta ≤ 400  : 200 + (delta−130) × (300−200)/(400−130)
delta > 400        : 300 + (delta−400) × 100/270   (maks 1000)
```
Jadi field JSON `smoke_adc` **bukan ADC mentah** (ADC mentah ada di `smoke_raw_adc`). Ambang UI 200/300 sengaja sama
dengan ambang status.

### C9. Deteksi gangguan sensor (debounce berbasis hitungan)
Loop berjalan ±100 Hz (`delay(10)`), jadi hitungan sampel = waktu.
```text
MQ-2 abnormal bila: raw ≥ 4050  ATAU  (baseline > 30 dan raw ≤ 2)  ATAU  |raw − raw_sebelumnya| > 1200
Flame abnormal bila: raw ≤ 35   ATAU  |raw − raw_sebelumnya| > 1500
```
`faultCount ≥ 15` berturut-turut (±150 ms) → sensor ditandai rusak. `okCount ≥ 100` (±1 s) → pulih otomatis.
Tujuan debounce: satu lonjakan sesaat tidak memicu SENSOR_ERROR.

### C10. DHT22
Valid bila bukan NaN, suhu −40…80 °C, kelembapan 0…100%. Nilai akhir = baca + offset
(`DHT_TEMP_OFFSET`, `DHT_HUM_OFFSET`, saat ini 0.0). Di backend: laju kenaikan suhu
`(suhu_akhir − suhu_awal) / selisih_menit` dalam jendela 5 menit; ≥ 2 °C/menit membuat insiden `RATE_OF_RISE`.

### C11. Pewaktuan dan fail-safe (Device 2)
| Parameter | Nilai |
|---|---|
| Publish smoke / climate | 2 s / 3 s |
| Pulsa sirine WASPADA | 300 ms ON, 1200 ms OFF |
| Fail-safe | MQTT putus > 15 s (`MQTT_LOST_FAILSAFE_MS`) dan `lastHazard == BAHAYA` |
| Percobaan WiFi | timeout 20 s (D1) / retry 10 s (D1) dan 15 s (D2) |
```cpp
bool linkLost = !mqtt.connected() && (millis() - lastMqttAlive > MQTT_LOST_FAILSAFE_MS);
if (linkLost && strcmp(lastHazard, "BAHAYA") == 0 && !failsafeLatched) {
  failsafeLatched = true; setFan(true); setSirenMode(SIREN_CONT);
}
```
Pola waktu memakai `millis() - waktuTerakhir >= interval` (non-blocking), bukan `delay()` panjang, agar loop
tetap membaca sensor dan melayani MQTT.

---

## D. FAQ presentasi (pertanyaan yang paling mungkin + jawaban)

### Arsitektur dan desain
**1. Kenapa MQTT, bukan HTTP?**
Pub/sub ringan, header kecil, koneksi persisten, cocok untuk ESP32, dan satu publish bisa dibaca banyak pihak
(backend, app, aktuator). Pada HTTP, tiap klien harus polling. Ada keterbatasan: MQTT tidak punya riwayat bawaan, jadi
backend yang menyimpan ke MySQL.

**2. Kenapa status dihitung di ESP32, bukan di cloud?**
Supaya keputusan keselamatan tidak bergantung pada internet dan latensi. Cloud hanya pencatat dan pemberi notifikasi.

**3. Apa yang terjadi kalau internet/broker mati?**
Device 1 tetap menghitung status dan menyalakan LED lokal. Device 2 punya fail-safe: bila MQTT hilang > 15 detik dan
status terakhir BAHAYA, kipas + sirine dikunci menyala. *Batasan yang harus diakui:* jika Device 2 tidak pernah menerima
BAHAYA sebelum koneksi putus, ia tidak bisa tahu ada kebakaran. Perangkat tidak berbicara langsung satu sama lain.

**4. Kenapa dua ESP32?**
Sensor di titik pantau, aktuator di dekat kipas/sirine; dipisah supaya penempatan fleksibel dan kegagalan satu node tidak
mematikan yang lain. Biaya: ketergantungan pada jaringan antar node (lihat pertanyaan 3).

**5. Kenapa Docker dan Cloudflare Tunnel?**
Layanan terisolasi dan mudah dipindah/dipulihkan (`docker compose`). Tunnel mengekspos REST/WebSocket tanpa membuka
port. MQTT TCP 1883 langsung ke IP VPS (sesuai komentar di firmware).

### Sensor dan perhitungan
**6. Kenapa memakai baseline + offset, bukan ambang tetap?**
Nilai ADC MQ-2 berbeda tiap unit, suhu, dan umur sensor. Ambang tetap menyebabkan false alarm atau alarm terlambat.

**7. Kenapa baseline MQ-2 hanya boleh turun?**
Kalau boleh naik, asap yang meningkat pelan akan ikut menjadi "normal". Baseline juga hanya diperbarui saat AMAN.

**8. Dari mana rumus PPM?**
Pembagi tegangan untuk Rs, lalu kurva log-log datasheet MQ-2 (`log10 ppm = m·log10(Rs/R0)+b`, m = −0.47, b = 1.37).
Jawab jujur: angkanya indikatif karena R0 diambil dari udara bersih ruangan dan tidak dikalibrasi dengan gas referensi.
Penentu status adalah selisih ADC.

**9. Kenapa nilai PPM kecil (puluhan) padahal alarm sudah BAHAYA?**
Karena kurvanya log dan R0 diambil dari baseline sendiri; perubahan Rs/R0 yang kecil menghasilkan PPM puluhan.
Ini tanda PPM bukan ukuran absolut. Jangan mengklaim "akurat dalam ppm".

**10. Kenapa moving average 6 sampel?**
Meredam noise ADC ESP32 tanpa membuat respons lambat. Dengan loop ±10 ms dan filter per iterasi, jendelanya ±60 ms.
Kompromi: terlalu besar → deteksi gas terlambat; terlalu kecil → noise lolos.

**11. Bagaimana mendeteksi sensor lepas?**
Nilai ADC ekstrem (≥ 4050 atau ≤ 2 / ≤ 35) atau lonjakan > 1200–1500 antar-sampel, harus konsisten 15 sampel (±150 ms)
agar tidak salah deteksi. Pulih setelah 100 sampel normal (±1 s). Hasil: status `SENSOR_ERROR`, bukan alarm palsu.

**12. Kenapa `SENSOR_ERROR` tidak menurunkan BAHAYA?**
Sensor bisa rusak justru karena kebakaran. Aktuator menolak turun dari BAHAYA saat menerima SENSOR_ERROR.

**13. Flame sensor kenapa bisa meleset?**
Cahaya ruangan (IR) memengaruhi pembacaan. Dikurangi dengan `FLAME_NOISE_MARGIN = 220` dan baseline adaptif.

**14. Kenapa tidak ada sensor asap fotoelektrik / CO?**
Batasan biaya dan lingkup PBL. MQ-2 sensitif terhadap banyak gas (LPG, asap, alkohol), jadi bisa memicu false positive.
Ini keterbatasan yang diakui.

**15. Berapa lama dari asap muncul sampai alarm?**
Tidak ada angka terukur di repo. Secara desain: sampling ±10 ms, filter 6 sampel, publish tiap 2 s. **Jangan menyebut
angka detik tanpa pengukuran.** Siapkan ukur sebelum hari-H bila ingin menyebutnya.

### Login dan keamanan
**16. Kenapa JWT, bukan session cookie?**
Backend stateless dan token yang sama bisa dipakai sebagai password MQTT. Biaya: token tidak bisa dicabut sebelum
kedaluwarsa (lihat 19).

**17. Bagaimana password disimpan?**
Hash bcrypt (10 putaran, salt otomatis). Password asli tidak disimpan dan tidak bisa dibalik; hanya dibandingkan lewat
`bcrypt.compare`.

**18. Kenapa pesan login salah selalu sama?**
Mencegah user enumeration. bcrypt tetap dijalankan untuk email yang tidak ada supaya waktu respons tidak membocorkannya.

**19. Bagaimana kalau admin menonaktifkan akun saat token masih berlaku?**
REST langsung ditolak, karena `requireAuth` membaca ulang user dari DB tiap request (`disabled` / `role`).
*Celah:* untuk **MQTT**, hak akses diambil dari klaim `acl` di token, sehingga perubahan peran/penonaktifan baru berlaku di
MQTT setelah token kedaluwarsa (default 7 hari) atau aplikasi login ulang.

**20. Apa perbedaan admin dan viewer, dan di mana ditegakkan?**
Admin boleh kontrol kipas/sirine/kalibrasi dan kelola user; viewer hanya lihat. Ditegakkan di dua tempat:
`requireRole('admin')` di REST dan ACL EMQX di MQTT. UI menyembunyikan tombol sebagai kenyamanan, bukan sebagai
pengaman.

**21. Apakah token aman disimpan di aplikasi?**
Disimpan di `SharedPreferences` (bukan keystore terenkripsi). Pada Android tanpa root cukup terisolasi per aplikasi,
tetapi `flutter_secure_storage` lebih tepat. Ini perbaikan yang diakui, belum dikerjakan.

**22. Apa itu 401 dan 403 di sini?**
401 = tidak punya sesi yang sah, aplikasi otomatis logout. 403 = punya sesi, tetapi perannya tidak cukup, aplikasi
hanya menampilkan penolakan.

**23. Bagaimana login sidik jari bekerja?**
Sidik jari hanya membuka token yang sudah tersimpan (OS memverifikasi biometrik, aplikasi tidak menyimpan sidik jari).
Setelah logout manual, fitur dimatikan dan token dihapus.

**24. Bagaimana mencegah orang menyamar sebagai ESP32 / backend di MQTT?**
Broker menolak koneksi anonim. Akun tetap (`esp32-sensor`, `esp32-actuator`, `backend`) di database EMQX; pengguna
aplikasi wajib `email` di token = username MQTT, dan email selalu mengandung `@`, sehingga tidak bisa memakai nama akun
tetap.

### Aplikasi dan backend
**25. Bagaimana data real-time sampai ke aplikasi?**
Aplikasi subscribe ke topik `smoke`, `climate`, dan `status` (`mqtt_service.dart`) lewat MQTT WebSocket; riwayat dan ringkasan lewat REST dari MySQL.

**26. Dari mana notifikasi push?**
Backend subscribe `smoke`; saat status berganti memanggil FCM: WASPADA mengirim peringatan, kembali AMAN menghapus
notifikasi (`sendClear`), BAHAYA mengirim alarm. `lastStatus` disimpan di memori, jadi setelah restart backend dianggap AMAN.

**27. Bagaimana pembaruan aplikasi (OTA)?**
Aplikasi memanggil `/api/v1/app/version` dan mengunduh APK dari `/api/v1/app/download`, keduanya publik.

**28. Bagaimana data dicadangkan?**
`mysqldump` harian pukul 02:00, disimpan 7 hari (container `backup-service`).

**29. Kenapa tidak ada Firebase Auth lagi?**
Satu jalur login untuk Android dan web, tanpa plugin khusus, dan token yang sama bisa dipakai di MQTT.

### Pertanyaan jebakan
**30. "Sistem ini bisa menggantikan alarm kebakaran bersertifikat?"** Tidak. Ini prototipe edukasi tanpa sertifikasi
(mis. standar detektor asap), sensor MQ-2 tidak terkalibrasi laboratorium, dan diuji pada miniatur.

**31. "Sudah diuji dengan api sungguhan?"** Jawab sesuai fakta pengujian kalian. Kode menyebut kalibrasi untuk
**miniatur triplek** (semprotan gas korek, api kertas). Jangan mengklaim pengujian ruangan nyata.

**32. "Apa yang akan diperbaiki jika ada waktu?"** Token di secure storage, refresh token dan pencabutan token,
rate limit login, kalibrasi PPM dengan gas referensi, TLS pada MQTT (saat ini TCP 1883 tanpa enkripsi), sensor asap
fotoelektrik sebagai pembanding, OTA firmware.

---

## E. Yang harus dibenahi atau dikoreksi sebelum presentasi

Urut dari yang paling berisiko:

1. **Password WiFi tertulis di firmware yang di-commit.** `WIFI_PASSWORD` ada langsung di
   `AeroGuard_Sensor_MQTT.ino` (file ini tracked di git, dan riwayat git menyimpannya). Ganti password hotspot setelah
   presentasi dan pindahkan ke `mqtt_secrets.h` yang di-ignore. Jangan perlihatkan layar kode itu di slide.
2. **README tidak sinkron dengan kode.** README menyebut ambang MQ-2 `baseline + 350 / + 1000`, kode memakai
   `+130 / +400`. Penguji yang membaca README lalu kode akan melihat selisihnya. Samakan salah satunya (kode adalah
   sumber kebenaran). README juga menyebut "LED putih"; kode memakai LED **hijau** (GPIO 27).
3. **Komentar warm-up salah.** Kode `WARMUP_MS = 60000` (60 detik), komentar menyebut 120 detik/2 menit. Ada juga
   `;;` ganda pada baris itu (tidak error, tetapi tampak ceroboh).
4. **Tidak ada rate limit pada `/auth/login`.** Brute force password terhadap satu email tidak dibatasi
   (`cors()` juga terbuka untuk semua origin). Siapkan jawaban jujur bila ditanya.
5. **MQTT 1883 tanpa TLS.** Token JWT (yang menjadi password MQTT) dan kredensial ESP32 lewat jaringan tanpa enkripsi
   pada jalur ESP32 → VPS. Untuk lewat Cloudflare/WebSocket aplikasi, TLS ditangani tunnel.
6. **Perubahan belum di-commit:** dua file `.ino` masih berstatus modified, dan `docs/` berisi file baru. Pastikan versi
   yang dipresentasikan sama dengan yang ter-upload ke ESP32 dan yang ada di repo.
