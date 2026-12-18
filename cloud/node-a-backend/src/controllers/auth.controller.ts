import bcrypt from 'bcryptjs';
import { NextFunction, Request, Response } from 'express';

import { pool } from '../db';
import {
  signToken,
  validateEmail,
  validatePassword,
  verifyToken,
  TokenError,
} from '../auth/token';

export type AuthUser = {
  id: number;
  email: string;
  name: string;
  role: 'admin' | 'viewer';
};

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      user?: AuthUser;
    }
  }
}

const BCRYPT_ROUNDS = 10;

type UserRow = {
  id: number;
  email: string;
  password_hash: string;
  display_name: string;
  role: 'admin' | 'viewer';
  disabled: boolean;
};

function profileOf(row: UserRow) {
  return {
    id: row.id,
    email: row.email,
    name: row.display_name || row.email.split('@')[0],
    role: row.role,
  };
}

/** Daftar email yang otomatis admin saat pertama kali mendaftar. */
function isAdminEmail(email: string): boolean {
  return (process.env.ADMIN_EMAILS || '')
    .split(',')
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean)
    .includes(email.toLowerCase());
}

// ---- POST /api/v1/auth/register -------------------------------------------
export async function register(req: Request, res: Response) {
  const email = String(req.body?.email ?? '').trim().toLowerCase();
  const password = String(req.body?.password ?? '');
  const name = String(req.body?.name ?? '').trim().slice(0, 100);

  const emailError = validateEmail(email);
  if (emailError) return res.status(400).json({ message: emailError });
  const passwordError = validatePassword(password);
  if (passwordError) return res.status(400).json({ message: passwordError });

  try {
    const [existing] = await pool.query<any[]>(
      'SELECT 1 FROM users WHERE LOWER(email) = ? LIMIT 1',
      [email],
    );
    if (existing.length > 0) {
      return res.status(409).json({ message: 'Email ini sudah terdaftar. Silakan masuk.' });
    }

    const role = isAdminEmail(email) ? 'admin' : 'viewer';
    const hash = await bcrypt.hash(password, BCRYPT_ROUNDS);
    const [resInsert] = await pool.query<any>(
      `INSERT INTO users (email, password_hash, display_name, role)
       VALUES (?, ?, ?, ?)`,
      [email, hash, name || email.split('@')[0], role],
    );

    const user = {
      id: resInsert.insertId as number,
      email,
      name: name || email.split('@')[0],
      role: role as 'admin' | 'viewer',
    };
    console.log(`[auth] akun baru: ${email} (${role})`);
    return res.status(201).json({ token: signToken({ id: user.id, email, role }), user });
  } catch (err) {
    console.error('[auth] register gagal:', err);
    return res.status(500).json({ message: 'Pendaftaran gagal. Coba lagi.' });
  }
}

// ---- POST /api/v1/auth/login ----------------------------------------------
export async function login(req: Request, res: Response) {
  const email = String(req.body?.email ?? '').trim().toLowerCase();
  const password = String(req.body?.password ?? '');

  if (!email || !password) {
    return res.status(400).json({ message: 'Email dan kata sandi wajib diisi.' });
  }

  try {
    const [rows] = await pool.query<any[]>(
      'SELECT * FROM users WHERE LOWER(email) = ? LIMIT 1',
      [email],
    );
    const row: UserRow | undefined = rows[0];

    // Tetap jalankan bcrypt walau user tidak ada, supaya waktu respons serupa
    // dan penyerang tidak bisa menebak email terdaftar dari latensi.
    const hash = row?.password_hash ?? '$2a$10$invalidinvalidinvalidinvalidinvalidinvalidinvalidinvalidinv';
    const ok = await bcrypt.compare(password, hash);

    if (!row || !ok) {
      return res.status(401).json({ message: 'Email atau kata sandi salah.' });
    }
    if (row.disabled) {
      return res.status(403).json({ message: 'Akun ini dinonaktifkan administrator.' });
    }

    await pool.query('UPDATE users SET last_login_at = CURRENT_TIMESTAMP WHERE id = ?', [row.id]);

    const user = profileOf(row);
    return res.json({ token: signToken({ id: user.id, email: user.email, role: user.role }), user });
  } catch (err) {
    console.error('[auth] login gagal:', err);
    return res.status(500).json({ message: 'Masuk gagal. Coba lagi.' });
  }
}

// ---- GET /api/v1/auth/me ---------------------------------------------------
export async function me(req: Request, res: Response) {
  return res.json(req.user);
}

// ---- Middleware ------------------------------------------------------------
export function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) {
    return res.status(401).json({ message: 'Sesi tidak valid, silakan masuk kembali' });
  }

  let payload;
  try {
    payload = verifyToken(token);
  } catch (err) {
    if (err instanceof TokenError) return res.status(err.status).json({ message: err.message });
    return res.status(401).json({ message: 'Sesi tidak valid, silakan masuk kembali' });
  }

  // Baca ulang dari DB agar perubahan role / penonaktifan langsung berlaku,
  // tanpa menunggu token kedaluwarsa.
  pool
    .query<any[]>('SELECT * FROM users WHERE id = ? LIMIT 1', [payload.sub])
    .then(([rows]) => {
      const row: UserRow | undefined = rows[0];
      if (!row || row.disabled) {
        return res.status(401).json({ message: 'Akun tidak aktif. Silakan masuk kembali.' });
      }
      req.user = profileOf(row);
      return next();
    })
    .catch((err) => {
      console.error('[auth] middleware gagal:', err);
      return res.status(500).json({ message: 'Gagal memeriksa sesi.' });
    });
}

/** Guard untuk endpoint yang mengubah perangkat (fan, sirine, kelola user). */
export function requireRole(role: 'admin') {
  return (req: Request, res: Response, next: NextFunction) => {
    if (req.user?.role !== role) {
      return res.status(403).json({
        message: `Akses ditolak. Endpoint ini butuh peran "${role}".`,
      });
    }
    return next();
  };
}
