import crypto from 'crypto';

/**
 * Token akses JWT HS256 minimal — tanpa dependensi tambahan.
 *
 * Kenapa tidak memakai `jsonwebtoken`: satu-satunya kebutuhan kita adalah
 * sign/verify dengan satu secret dan klaim `sub`/`role`/`exp`. Implementasi
 * di bawah ~60 baris dan menghindari ketergantungan baru.
 */
export type MqttAcl = {
  permission: 'allow';
  action: 'publish' | 'subscribe';
  topic: string;
};

export type TokenPayload = {
  sub: string;   // id pengguna
  email: string;
  role: 'admin' | 'viewer';
  iat: number;
  exp: number;
  /** Izin MQTT untuk broker EMQX (token yang sama dipakai sebagai password MQTT). */
  acl?: MqttAcl[];
};

/**
 * Hak akses MQTT per peran. EMQX membaca klaim `acl` ini langsung dari token:
 * semua pengguna boleh membaca topik ruangan, hanya admin yang boleh mengirim
 * perintah ke perangkat (control/#).
 */
export function mqttAclFor(role: 'admin' | 'viewer'): MqttAcl[] {
  const acl: MqttAcl[] = [
    { permission: 'allow', action: 'subscribe', topic: 'aeroguard/room/#' },
  ];
  if (role === 'admin') {
    acl.push({ permission: 'allow', action: 'publish', topic: 'aeroguard/room/control/#' });
  }
  return acl;
}

// Masa berlaku token (jam), bisa diatur lewat JWT_TTL_HOURS. Bawaan 7 hari:
// 12 jam membuat pengguna terlempar ke login hampir tiap hari karena aplikasi
// belum punya refresh token. Token yang sama dipakai sebagai password MQTT.
const DEFAULT_TTL_SECONDS = (Number(process.env.JWT_TTL_HOURS) || 24 * 7) * 60 * 60;

function secret(): string {
  const s = process.env.JWT_SECRET;
  if (!s || s.length < 16) {
    // Jangan pernah jatuh ke secret bawaan yang bisa ditebak.
    throw new Error('JWT_SECRET wajib diisi minimal 16 karakter (lihat cloud/.env)');
  }
  return s;
}

function hmac(data: string): string {
  return crypto.createHmac('sha256', secret()).update(data).digest('base64url');
}

export function signToken(
  user: { id: number | string; email: string; role: 'admin' | 'viewer' },
  ttlSeconds = DEFAULT_TTL_SECONDS,
): string {
  const now = Math.floor(Date.now() / 1000);
  const payload: TokenPayload = {
    sub: String(user.id),
    email: user.email,
    role: user.role,
    iat: now,
    exp: now + ttlSeconds,
    acl: mqttAclFor(user.role),
  };
  const header = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' }), 'utf8')
    .toString('base64url');
  // payload identik per request (iat berbeda) -> tidak boleh di-cache
  const body = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const unsigned = `${header}.${body}`;
  return `${unsigned}.${hmac(unsigned)}`;
}

export class TokenError extends Error {
  constructor(message: string, readonly status = 401) {
    super(message);
  }
}

export function verifyToken(token: string): TokenPayload {
  const parts = token.split('.');
  if (parts.length !== 3) throw new TokenError('Token tidak valid');

  const [header, body, signature] = parts;
  const expected = hmac(`${header}.${body}`);

  // timingSafeEqual butuh panjang sama; bandingkan buffer agar tidak bocor waktu.
  const a = Buffer.from(signature);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    throw new TokenError('Token tidak valid');
  }

  let payload: TokenPayload;
  try {
    payload = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
  } catch {
    throw new TokenError('Token tidak valid');
  }

  if (!payload?.sub || !payload?.exp) throw new TokenError('Token tidak valid');
  if (payload.exp < Math.floor(Date.now() / 1000)) {
    throw new TokenError('Sesi kedaluwarsa, silakan masuk kembali');
  }
  return payload;
}

/** Aturan minimal yang sama di backend & aplikasi. */
export function validatePassword(password: string): string | null {
  if (password.length < 8) return 'Kata sandi minimal 8 karakter.';
  if (!/[A-Za-z]/.test(password)) return 'Kata sandi harus memuat huruf.';
  if (!/[0-9]/.test(password)) return 'Kata sandi harus memuat angka.';
  return null;
}

export function validateEmail(email: string): string | null {
  const e = email.trim();
  if (!e) return 'Email wajib diisi.';
  if (e.length > 254) return 'Email terlalu panjang.';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e)) return 'Format email tidak valid.';
  return null;
}
