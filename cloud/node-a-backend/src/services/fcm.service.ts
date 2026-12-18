// Push notification ke aplikasi Android lewat FCM HTTP v1.
//
// Tanpa SDK: akun layanan Firebase (file JSON) dipakai menandatangani JWT RS256,
// ditukar menjadi access token OAuth2, lalu pesan dikirim ke topik. API lama
// (`/fcm/send` + server key) sudah dimatikan Google, jadi tidak bisa dipakai lagi.
//
// Aktif bila FCM_SERVICE_ACCOUNT menunjuk ke file JSON akun layanan yang valid.
import crypto from 'crypto';
import fs from 'fs';

const ACCOUNT_PATH = process.env.FCM_SERVICE_ACCOUNT || '';
const TOPIC = process.env.FCM_TOPIC || 'aeroguard_alerts';

// Sensor BAHAYA mengirim data tiap beberapa detik; satu push per menit cukup.
// ponytail: cooldown global; bahaya -> aman -> bahaya dalam 1 menit tidak dikirim ulang.
const COOLDOWN_MS = 60_000;

type Account = { project_id: string; client_email: string; private_key: string };

let account: Account | null | undefined; // undefined = belum dibaca
let cached: { token: string; expiresAt: number } | null = null;
let lastSentAt = 0;

function loadAccount(): Account | null {
  if (account !== undefined) return account;
  let loaded: Account | null = null;
  if (ACCOUNT_PATH) {
    try {
      const raw = JSON.parse(fs.readFileSync(ACCOUNT_PATH, 'utf8'));
      if (raw.project_id && raw.client_email && raw.private_key) loaded = raw;
      else console.error('[fcm] file akun layanan tidak lengkap');
    } catch (err) {
      console.error('[fcm] gagal membaca akun layanan:', (err as Error).message);
    }
  }
  account = loaded;
  return loaded;
}

export function isPushEnabled(): boolean {
  return loadAccount() !== null;
}

async function accessToken(acc: Account): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expiresAt - 60 > now) return cached.token;

  const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const unsigned = `${enc({ alg: 'RS256', typ: 'JWT' })}.${enc({
    iss: acc.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })}`;
  const signature = crypto.createSign('RSA-SHA256').update(unsigned).sign(acc.private_key, 'base64url');

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${signature}`,
    }),
  });
  if (!res.ok) throw new Error(`token ditolak (${res.status}): ${await res.text()}`);
  const json = (await res.json()) as { access_token: string; expires_in: number };
  cached = { token: json.access_token, expiresAt: now + json.expires_in };
  return cached.token;
}

// Satu pintu kirim ke topik; `type` dibaca aplikasi (FIRE_ALERT / WARNING / ALERT_CLEAR).
async function push(data: Record<string, string>): Promise<boolean> {
  const acc = loadAccount();
  if (!acc) {
    console.log(`[fcm] nonaktif, tidak dikirim: ${data.type}`);
    return false;
  }
  try {
    const token = await accessToken(acc);
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${acc.project_id}/messages:send`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify({
        message: {
          topic: TOPIC,
          // Data saja (tanpa "notification") supaya aplikasi sendiri yang menampilkan
          // alarm berprioritas tinggi, bahkan saat aplikasi tertutup.
          data,
          // TTL pendek: alarm usang tidak boleh muncul berjam-jam kemudian.
          android: { priority: 'HIGH', ttl: '120s' },
        },
      }),
    });
    if (!res.ok) {
      console.error('[fcm] push ditolak:', res.status, await res.text());
      return false;
    }
    return true;
  } catch (err) {
    console.error('[fcm] push gagal:', err);
    return false;
  }
}

export async function sendFireAlert(title: string, body: string): Promise<boolean> {
  if (!isPushEnabled() || Date.now() - lastSentAt < COOLDOWN_MS) return false;
  const ok = await push({ type: 'FIRE_ALERT', title, body });
  if (ok) lastSentAt = Date.now();
  return ok;
}

// Dipanggil hanya pada transisi status, jadi tidak perlu cooldown.
export const sendWarning = (body: string) => push({ type: 'WARNING', title: 'WASPADA AeroGuard', body });
export const sendClear = () => push({ type: 'ALERT_CLEAR' });
