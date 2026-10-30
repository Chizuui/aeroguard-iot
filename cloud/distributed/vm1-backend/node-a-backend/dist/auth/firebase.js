"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.AuthError = void 0;
exports.verifyIdToken = verifyIdToken;
const app_1 = require("firebase-admin/app");
const auth_1 = require("firebase-admin/auth");
/**
 * Verifikasi Firebase ID token.
 *
 * firebase-admin mengambil sertifikat publik Google otomatis, jadi Node A
 * hanya butuh PROJECT_ID — tidak perlu service account untuk verifikasi.
 * (Service account hanya dibutuhkan untuk FCM push dan menulis custom claims.)
 */
const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'aeroguard-iot-pbl';
if ((0, app_1.getApps)().length === 0) {
    (0, app_1.initializeApp)({ projectId: PROJECT_ID });
}
class AuthError extends Error {
    constructor(message, status = 401) {
        super(message);
        this.status = status;
    }
}
exports.AuthError = AuthError;
/**
 * ID token Firebase membawa custom claims di payload. Klaim `role` ditanam
 * lewat `cloud/deploy/set_custom_claims.mjs`.
 * Tanpa klaim -> `viewer` (hanya baca), bukan `admin`.
 */
async function verifyIdToken(idToken) {
    if (!idToken)
        throw new AuthError('ID token wajib disertakan');
    let decoded;
    try {
        decoded = await (0, auth_1.getAuth)().verifyIdToken(idToken);
    }
    catch (err) {
        const code = err.code ?? '';
        const message = err instanceof Error ? err.message : 'Token tidak valid';
        if (code === 'auth/id-token-expired' || message.includes('expired')) {
            throw new AuthError('Sesi kedaluwarsa, silakan masuk kembali');
        }
        if (code === 'auth/argument-error' || code === 'auth/invalid-id-token') {
            throw new AuthError('Token tidak valid');
        }
        throw new AuthError('Token ditolak: ' + message);
    }
    if (!decoded?.uid)
        throw new AuthError('Token tidak memiliki uid');
    const claims = decoded;
    const role = claims.role === 'admin' ? 'admin' : 'viewer';
    return {
        uid: decoded.uid,
        email: typeof decoded.email === 'string' ? decoded.email : '',
        name: typeof decoded.name === 'string' && decoded.name ? decoded.name : 'Teknisi AeroGuard',
        role,
        emailVerified: decoded.email_verified === true,
    };
}
