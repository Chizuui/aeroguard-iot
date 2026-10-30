import { NextFunction, Request, Response } from 'express';

import { AuthError, AuthUser, verifyIdToken } from '../auth/firebase';

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      user?: AuthUser;
    }
  }
}

/**
 * Tukar ID token Firebase menjadi sesi backend.
 *
 * Flutter melakukan login di Firebase (email/password atau Google), lalu
 * mengirim ID token ke sini. Backend memverifikasi signature + audience,
 * membaca custom claim `role`, dan mengembalikan profil + token yang sama
 * untuk dipakai sebagai Bearer pada request berikutnya.
 */
export async function login(req: Request, res: Response) {
  const { idToken } = req.body ?? {};
  if (!idToken) {
    return res.status(400).json({ message: 'idToken wajib diisi' });
  }

  try {
    const user = await verifyIdToken(idToken);
    return res.json({
      token: idToken,
      user: {
        uid: user.uid,
        name: user.name,
        email: user.email,
        role: user.role,
        emailVerified: user.emailVerified,
      },
    });
  } catch (err) {
    if (err instanceof AuthError) {
      return res.status(err.status).json({ message: err.message });
    }
    console.error('[auth] verifikasi gagal:', err);
    return res.status(401).json({ message: 'Autentikasi gagal' });
  }
}

export async function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) {
    return res.status(401).json({ message: 'Sesi tidak valid, silakan masuk kembali' });
  }

  try {
    req.user = await verifyIdToken(token);
    return next();
  } catch (err) {
    if (err instanceof AuthError) {
      return res.status(err.status).json({ message: err.message });
    }
    console.error('[auth] middleware gagal:', err);
    return res.status(401).json({ message: 'Sesi tidak valid, silakan masuk kembali' });
  }
}

/** Guard untuk endpoint yang mengubah perangkat (fan, sirine, kalibrasi). */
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
