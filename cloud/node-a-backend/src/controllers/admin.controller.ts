import { Request, Response } from 'express';
import { getAuth } from 'firebase-admin/auth';
import { canManageRoles } from '../auth/firebase';

type Role = 'admin' | 'viewer';

/** Ambil kode error Firebase tanpa untrusted cast ke dalam. */
function errorCode(err: unknown): string {
  if (err && typeof err === 'object' && 'code' in err && typeof err.code === 'string') {
    return err.code;
  }
  return '';
}


const ADMIN_EMAILS = (process.env.ADMIN_EMAILS || 'admin@gmail.com,teknisi@aeroguard.id')
  .split(',')
  .map((e) => e.trim().toLowerCase())
  .filter(Boolean);

/**
 * Daftar akun Firebase beserta role efektifnya.
 *
 * Role "efektif" mengikuti urutan yang sama dengan verifyIdToken:
 * custom claim `role` -> email di ADMIN_EMAILS -> viewer.
 */
export async function listUsers(_req: Request, res: Response) {
  if (!canManageRoles) {
    return res.status(503).json({
      message: 'Service account Firebase belum terpasang; kelola role tidak tersedia.',
    });
  }

  try {
    const result = await getAuth().listUsers(1000);
    const users = result.users.map((u) => {
      const email = (u.email || '').toLowerCase();
      const claim = (u.customClaims?.role as string | undefined) ?? '';
      const role: Role =
        claim === 'admin' || ADMIN_EMAILS.includes(email) ? 'admin' : 'viewer';
      return {
        uid: u.uid,
        email: u.email || '',
        name: u.displayName || '',
        role,
        claim: claim || null,
        fromAllowlist: ADMIN_EMAILS.includes(email),
        disabled: u.disabled,
        lastSignIn: u.metadata.lastSignInTime || null,
        created: u.metadata.creationTime || null,
      };
    });
    res.json({ count: users.length, admin_emails: ADMIN_EMAILS, users });
  } catch (err) {
    console.error('[admin] listUsers gagal:', err);
    res.status(500).json({ message: 'Gagal mengambil daftar pengguna Firebase.' });
  }
}

/**
 * Ubah role satu akun lewat custom claim `role`.
 *
 * Email yang terdaftar di ADMIN_EMAILS tetap admin meski claim-nya dihapus —
 * itu disengaja, supaya selalu ada jalur pemulihan bila claim salah diatur.
 */
export async function setUserRole(req: Request, res: Response) {
  if (!canManageRoles) {
    return res.status(503).json({
      message: 'Service account Firebase belum terpasang; kelola role tidak tersedia.',
    });
  }

  const { uid } = req.params;
  const role = String(req.body?.role ?? '').toLowerCase() as Role;
  if (!['admin', 'viewer'].includes(role)) {
    return res.status(400).json({ message: 'role harus "admin" atau "viewer"' });
  }
  if (!uid) return res.status(400).json({ message: 'uid wajib diisi' });

  try {
    const target = await getAuth().getUser(uid);
    if (target.email && ADMIN_EMAILS.includes(target.email.toLowerCase()) && role === 'viewer') {
      return res.status(409).json({
        message:
          'Email ini ada di ADMIN_EMAILS sehingga tetap admin. Hapus dulu dari .env bila ingin menurunkannya.',
      });
    }

    await getAuth().setCustomUserClaims(uid, { role });
    console.log(`[admin] ${target.email || uid} -> role="${role}" oleh ${req.user?.email}`);
    res.json({
      uid,
      email: target.email || '',
      role,
      note: 'Pengguna harus logout lalu login ulang agar role baru berlaku.',
    });
  } catch (err) {
    console.error('[admin] setUserRole gagal:', err);
    if (errorCode(err) === 'auth/user-not-found') {
      return res.status(404).json({ message: 'Pengguna tidak ditemukan.' });
    }
    res.status(500).json({ message: 'Gagal mengubah role pengguna.' });
  }
}
