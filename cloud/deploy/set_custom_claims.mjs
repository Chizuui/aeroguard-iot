/**
 * Tanam custom claim `role` pada user Firebase Auth.
 *
 * Contoh:
 *   node set_custom_claims.mjs teknisi@aeroguard.id admin
 *   node set_custom_claims.mjs viewer@example.com viewer
 *
 * Claim dibaca Node A dari ID token — tidak perlu query database per request.
 * Pengguna harus login ulang (token lama masih membawa claim lama) setelah
 * claim diubah.
 *
 * Butuh kredensial service account:
 *   export FIREBASE_SERVICE_ACCOUNT=/path/firebase-service-account.json
 */
import { readFileSync } from 'node:fs';
import { cert, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const [, , email, role = 'viewer'] = process.argv;

if (!email) {
  console.error('Usage: node set_custom_claims.mjs <email> [admin|viewer]');
  process.exit(1);
}
if (!['admin', 'viewer'].includes(role)) {
  console.error('Role harus "admin" atau "viewer".');
  process.exit(1);
}

const projectId = process.env.FIREBASE_PROJECT_ID || 'aeroguard-iot-pbl';
const credentialPath = process.env.FIREBASE_SERVICE_ACCOUNT;

if (getApps().length === 0) {
  initializeApp(
    credentialPath
      ? { credential: cert(JSON.parse(readFileSync(credentialPath, 'utf8'))), projectId }
      : { projectId },
  );
}

const auth = getAuth();

try {
  const user = await auth.getUserByEmail(email);
  await auth.setCustomUserClaims(user.uid, { role });
  console.log(`OK  ${email} (${user.uid}) -> role="${role}"`);
  console.log('Pengguna perlu logout/login ulang agar token baru berlaku.');
} catch (err) {
  console.error('Gagal:', err.message);
  process.exit(1);
}
