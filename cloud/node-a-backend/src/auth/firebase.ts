import { getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

/**
 * Verifikasi Firebase ID token.
 *
 * firebase-admin mengambil sertifikat publik Google otomatis, jadi Node A
 * hanya butuh PROJECT_ID — tidak perlu service account untuk verifikasi.
 * (Service account hanya dibutuhkan untuk FCM push dan menulis custom claims.)
 */
const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'aeroguard-iot-pbl';

if (getApps().length === 0) {
  initializeApp({ projectId: PROJECT_ID });
}

export type AuthUser = {
  uid: string;
  email: string;
  name: string;
  role: 'admin' | 'viewer';
  emailVerified: boolean;
};

export class AuthError extends Error {
  constructor(message: string, readonly status = 401) {
    super(message);
  }
}

/**
 * ID token Firebase membawa custom claims di payload. Klaim `role` ditanam
 * lewat `cloud/deploy/set_custom_claims.mjs`.
 * Tanpa klaim -> `viewer` (hanya baca), bukan `admin`.
 */
export async function verifyIdToken(idToken: string): Promise<AuthUser> {
  if (!idToken) throw new AuthError('ID token wajib disertakan');

  let decoded;
  try {
    decoded = await getAuth().verifyIdToken(idToken);
  } catch (err) {
    const code = (err as { code?: string }).code ?? '';
    const message = err instanceof Error ? err.message : 'Token tidak valid';
    if (code === 'auth/id-token-expired' || message.includes('expired')) {
      throw new AuthError('Sesi kedaluwarsa, silakan masuk kembali');
    }
    if (code === 'auth/argument-error' || code === 'auth/invalid-id-token') {
      throw new AuthError('Token tidak valid');
    }
    throw new AuthError('Token ditolak: ' + message);
  }

  if (!decoded?.uid) throw new AuthError('Token tidak memiliki uid');

  const claims = decoded as unknown as Record<string, unknown>;
  const email = typeof decoded.email === 'string' ? decoded.email.toLowerCase() : '';
  // Role admin: bila memiliki custom claim role='admin', atau email terdaftar di ADMIN_EMAILS
  const adminEmails = (process.env.ADMIN_EMAILS || 'admin@gmail.com,teknisi@aeroguard.id')
    .split(',')
    .map((e) => e.trim().toLowerCase());
  const isAdmin = claims.role === 'admin' || adminEmails.includes(email);
  const role = isAdmin ? 'admin' : 'viewer';
  return {
    uid: decoded.uid,
    email: typeof decoded.email === 'string' ? decoded.email : '',
    name: typeof decoded.name === 'string' && decoded.name ? decoded.name : 'Teknisi AeroGuard',
    role,
    emailVerified: decoded.email_verified === true,
  };
}
