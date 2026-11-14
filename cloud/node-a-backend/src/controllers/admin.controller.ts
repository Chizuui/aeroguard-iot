import bcrypt from 'bcryptjs';
import { Request, Response } from 'express';

import { pool } from '../db';
import { validatePassword } from '../auth/token';

type UserRow = {
  id: number;
  email: string;
  display_name: string;
  role: 'admin' | 'viewer';
  disabled: boolean;
  created_at: string;
  last_login_at: string | null;
};

/** GET /api/v1/admin/users — daftar akun dari tabel `users`. */
export async function listUsers(_req: Request, res: Response) {
  try {
    const [rows] = await pool.query<any[]>(
      `SELECT id, email, display_name, role, disabled, created_at, last_login_at
         FROM users
        ORDER BY created_at ASC`,
    );
    res.json({
      count: rows.length,
      users: rows.map((r: UserRow) => ({
        id: r.id,
        uid: String(r.id), // nama lama dipertahankan agar UI web tidak berubah
        email: r.email,
        name: r.display_name,
        role: r.role,
        disabled: r.disabled,
        created: r.created_at,
        lastSignIn: r.last_login_at,
      })),
    });
  } catch (err) {
    console.error('[admin] listUsers gagal:', err);
    res.status(500).json({ message: 'Gagal mengambil daftar pengguna.' });
  }
}

/** PATCH /api/v1/admin/users/:uid/role — ubah role satu akun. */
export async function setUserRole(req: Request, res: Response) {
  const targetId = Number(req.params.uid);
  const role = String(req.body?.role ?? '').toLowerCase();

  if (!Number.isInteger(targetId) || targetId <= 0) {
    return res.status(400).json({ message: 'ID pengguna tidak valid.' });
  }
  if (!['admin', 'viewer'].includes(role)) {
    return res.status(400).json({ message: 'role harus "admin" atau "viewer"' });
  }
  if (String(req.user?.id) === String(targetId) && role !== 'admin') {
    return res.status(409).json({
      message: 'Tidak dapat menurunkan role akun sendiri. Minta admin lain.',
    });
  }

  try {
    const [updated] = await pool.query<any>(
      'UPDATE users SET role = ? WHERE id = ?',
      [role, targetId],
    );
    if (!updated.affectedRows) {
      return res.status(404).json({ message: 'Pengguna tidak ditemukan.' });
    }
    const [rows] = await pool.query<any[]>(
      'SELECT id, email, display_name, role FROM users WHERE id = ? LIMIT 1',
      [targetId],
    );
    const row = rows[0];
    console.log(`[admin] ${row.email} -> role="${role}" oleh ${req.user?.email}`);
    res.json({
      uid: String(row.id),
      email: row.email,
      role: row.role,
      note: 'Perubahan langsung berlaku pada permintaan berikutnya.',
    });
  } catch (err) {
    console.error('[admin] setUserRole gagal:', err);
    res.status(500).json({ message: 'Gagal mengubah role pengguna.' });
  }
}

/** POST /api/v1/admin/users/:uid/password — reset kata sandi oleh admin. */
export async function resetUserPassword(req: Request, res: Response) {
  const targetId = Number(req.params.uid);
  const password = String(req.body?.password ?? '');
  if (!Number.isInteger(targetId) || targetId <= 0) {
    return res.status(400).json({ message: 'ID pengguna tidak valid.' });
  }
  const error = validatePassword(password);
  if (error) return res.status(400).json({ message: error });

  try {
    const hash = await bcrypt.hash(password, 10);
    const [rows] = await pool.query<any[]>(
      'SELECT email FROM users WHERE id = ? LIMIT 1',
      [targetId],
    );
    if (rows.length === 0) {
      return res.status(404).json({ message: 'Pengguna tidak ditemukan.' });
    }
    await pool.query('UPDATE users SET password_hash = ? WHERE id = ?', [hash, targetId]);
    console.log(`[admin] sandi ${rows[0].email} direset oleh ${req.user?.email}`);
    res.json({ ok: true });
  } catch (err) {
    console.error('[admin] resetUserPassword gagal:', err);
    res.status(500).json({ message: 'Gagal mengatur ulang kata sandi.' });
  }
}

/** POST /api/v1/auth/password — ganti kata sandi sendiri. */
export async function changeOwnPassword(req: Request, res: Response) {
  const current = String(req.body?.current_password ?? '');
  const next = String(req.body?.new_password ?? '');
  if (!req.user) return res.status(401).json({ message: 'Sesi tidak valid.' });

  const error = validatePassword(next);
  if (error) return res.status(400).json({ message: error });

  try {
    const [rows] = await pool.query<any[]>(
      'SELECT password_hash FROM users WHERE id = ? LIMIT 1',
      [req.user.id],
    );
    const hash = rows[0]?.password_hash;
    if (!hash || !(await bcrypt.compare(current, hash))) {
      return res.status(401).json({ message: 'Kata sandi saat ini salah.' });
    }
    await pool.query('UPDATE users SET password_hash = ? WHERE id = ?', [
      await bcrypt.hash(next, 10),
      req.user.id,
    ]);
    res.json({ ok: true });
  } catch (err) {
    console.error('[auth] changeOwnPassword gagal:', err);
    res.status(500).json({ message: 'Gagal mengubah kata sandi.' });
  }
}
