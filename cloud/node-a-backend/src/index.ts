import http from 'http';
import os from 'os';
import express from 'express';
import cors from 'cors';
import mqtt from 'mqtt';
import { pool } from './db';
import {
  login,
  register,
  me,
  requireAuth,
  requireRole,
} from './controllers/auth.controller';
import {
  listUsers,
  setUserRole,
  resetUserPassword,
  changeOwnPassword,
  createUser,
  setUserStatus,
  deleteUser,
} from './controllers/admin.controller';
import {
  listBackups,
  createBackup,
  restoreBackup,
} from './controllers/backup.controller';
import {
  getHistory,
  getSummary,
  exportCsv,
  getLatest,
} from './controllers/telemetry.controller';
import {
  getLatestVersion,
  downloadLatestApk,
} from './controllers/app.controller';
import {
  ingestSmoke,
  checkRateOfRise,
} from './services/analytics.service';
import { sendFireAlert, sendWarning, sendClear, isPushEnabled } from './services/fcm.service';
import swaggerUi from 'swagger-ui-express';
import { swaggerDocument } from './swagger';

const app = express();
app.use(cors());
app.use(express.json());

// ---- Swagger UI (Interactive API Docs & Test Page) --------------------------
app.use('/docs', swaggerUi.serve, swaggerUi.setup(swaggerDocument));
app.get('/', (_req, res) => res.redirect('/docs'));
// ---- Health / status -------------------------------------------------------
app.get('/api/v1/health', async (_req, res) => {
  let database = 'down';
  try {
    await pool.query('SELECT 1');
    database = 'up';
  } catch {
    /* reported below */
  }
  res.json({
    status: database === 'up' ? 'ok' : 'degraded',
    database,
    mqtt: mqttClient.connected ? 'connected' : 'disconnected',
    push: isPushEnabled() ? 'enabled' : 'disabled',
    uptime_sec: Math.round(process.uptime()),
  });
});

// ---- App Version & OTA Update (Public) -------------------------------------
app.get('/api/v1/app/version', getLatestVersion);
app.get('/api/v1/app/download', downloadLatestApk);

// ---- Auth (akun sendiri, bukan Firebase) ------------------------------------
app.post('/api/v1/auth/register', register);
app.post('/api/v1/auth/login', login);
app.get('/api/v1/auth/me', requireAuth, me);
app.post('/api/v1/auth/password', requireAuth, changeOwnPassword);

// ---- Telemetry (auth required) ---------------------------------------------
app.get('/api/v1/telemetry/latest', requireAuth, getLatest);
app.get('/api/v1/telemetry/history', requireAuth, getHistory);
app.get('/api/v1/telemetry/summary', requireAuth, getSummary);
app.get('/api/v1/telemetry/export-csv', requireAuth, exportCsv);

// ---- Admin: kelola role pengguna (admin only) -------------------------------
app.get('/api/v1/admin/users', requireAuth, requireRole('admin'), listUsers);
app.post('/api/v1/admin/users', requireAuth, requireRole('admin'), createUser);
app.patch('/api/v1/admin/users/:uid/role', requireAuth, requireRole('admin'), setUserRole);
app.patch('/api/v1/admin/users/:uid/status', requireAuth, requireRole('admin'), setUserStatus);
app.delete('/api/v1/admin/users/:uid', requireAuth, requireRole('admin'), deleteUser);
app.post(
  '/api/v1/admin/users/:uid/password',
  requireAuth,
  requireRole('admin'),
  resetUserPassword,
);

// ---- Admin: backup & restore database ---------------------------------------
app.get('/api/v1/admin/backups', requireAuth, requireRole('admin'), listBackups);
app.post('/api/v1/admin/backups', requireAuth, requireRole('admin'), createBackup);
app.post(
  '/api/v1/admin/backups/:name/restore',
  requireAuth,
  requireRole('admin'),
  restoreBackup,
);

// ---- Device commands (admin only) ------------------------------------------
app.post('/api/v1/devices/fan', requireAuth, requireRole('admin'), (req, res) => {
  const action = String(req.body?.action ?? '').toUpperCase();
  if (!['ON', 'OFF', 'AUTO'].includes(action)) {
    return res.status(400).json({ message: 'action harus ON, OFF, atau AUTO' });
  }
  mqttClient.publish(
    'aeroguard/room/control/fan',
    JSON.stringify({ target: 'exhaust_fan', action, source: 'rest_api' }),
  );
  return res.json({ published: true, action });
});

app.post('/api/v1/devices/siren', requireAuth, requireRole('admin'), (req, res) => {
  const action = String(req.body?.action ?? 'TEST').toUpperCase();
  const durationSec = Number(req.body?.duration_sec ?? 3);
  mqttClient.publish(
    'aeroguard/room/control/siren',
    JSON.stringify({ action, duration_sec: durationSec }),
  );
  return res.json({ published: true, action, duration_sec: durationSec });
});

app.post('/api/v1/devices/calibrate', requireAuth, requireRole('admin'), (_req, res) => {
  mqttClient.publish(
    'aeroguard/room/control/calibrate',
    JSON.stringify({ action: 'CALIBRATE', source: 'rest_api' }),
  );
  return res.json({ published: true, action: 'CALIBRATE' });
});

// ---- MQTT ingest -----------------------------------------------------------
const mqttClient = mqtt.connect(
  `mqtt://${process.env.MQTT_HOST || 'localhost'}:${process.env.MQTT_PORT || 1883}`,
  {
    reconnectPeriod: 5000,
    // hostname unik per container; process.pid sama (1) di tiap replika dan saling menendang di broker.
    clientId: `aeroguard-backend-${os.hostname()}`,
    // Akun MQTT khusus backend (broker menolak koneksi tanpa login bila auth aktif).
    username: process.env.MQTT_USER || undefined,
    password: process.env.MQTT_PASS || undefined,
  },
);

// Hanya SATU instance (backend-ingest) yang boleh subscribe: analitik (moving average,
// rate-of-rise, lastStatus) memakai state memori, jadi tidak boleh dibagi antar replika.
const MQTT_INGEST = process.env.MQTT_INGEST !== 'false';

let lastClimate = { temperature: 28.0, humidity: 60.0 };

mqttClient.on('connect', () => {
  console.log(`Backend terhubung ke Broker MQTT (ingest=${MQTT_INGEST})`);
  if (!MQTT_INGEST) return; // replika REST hanya publish perintah aktuator
  mqttClient.subscribe(['aeroguard/room/smoke', 'aeroguard/room/climate'], (err) => {
    if (err) console.error('Gagal subscribe:', err.message);
  });
});

mqttClient.on('error', (err) => {
  console.error('MQTT error:', err.message);
  // mqtt.js berhenti mencoba ulang setelah CONNACK ditolak; broker yang baru restart
  // bisa menolak sesaat sebelum autentikasinya siap, jadi coba lagi manual.
  if (/not authorized|bad user/i.test(err.message)) setTimeout(() => mqttClient.reconnect(), 5000);
});

let lastStatus = 'AMAN'; // ponytail: dalam memori; setelah restart backend dianggap AMAN

mqttClient.on('message', async (topic, message) => {
  try {
    const data = JSON.parse(message.toString());

    if (topic === 'aeroguard/room/smoke') {
      if (data.preheated === false) return; // sensor masih pemanasan MQ
      await ingestSmoke(
        {
          node_id: data.node_id,
          smoke_adc: Number(data.smoke_adc),
          smoke_ppm: Number.isFinite(Number(data.smoke_ppm)) ? Math.round(Number(data.smoke_ppm)) : null,
          flame_pct: Number(data.flame_pct ?? data.co_adc),
          status: data.status,
        },
        lastClimate.temperature,
        lastClimate.humidity,
      );
      // Push hanya saat status berganti: WASPADA muncul, kembali AMAN menghapus notifikasi.
      if (data.status !== lastStatus) {
        if (data.status === 'AMAN' && lastStatus !== 'AMAN') void sendClear();
        else if (data.status === 'WASPADA') {
          void sendWarning(`Status WASPADA di Ruang Utama • asap ${data.smoke_ppm ?? '-'} ppm • api ${Number(data.flame_pct ?? data.co_adc)}%`);
        }
        lastStatus = data.status;
      }
      if (data.status === 'BAHAYA') {
        await sendFireAlert(
          'PERINGATAN KEBAKARAN AeroGuard',
          `Status BAHAYA di Ruang Utama • asap ${data.smoke_ppm ?? '-'} ppm • api ${Number(data.flame_pct ?? data.co_adc)}%`,
        );
      }
    } else if (topic === 'aeroguard/room/climate') {
      const temperature = Number(data.temperature);
      const humidity = Number(data.humidity);
      if (!Number.isFinite(temperature) || !Number.isFinite(humidity)) return;
      lastClimate = { temperature, humidity };
      await checkRateOfRise(temperature);
    }
  } catch (err) {
    console.error('Gagal memproses pesan MQTT:', err instanceof Error ? err.message : err);
  }
});

const PORT = Number(process.env.PORT || 3000);
const server = http.createServer(app);
server.listen(PORT, () => {
  console.log(`Backend server berjalan pada port ${PORT}`);
});

function shutdown() {
  console.log('Mematikan server...');
  mqttClient.end(true);
  pool.end().finally(() => server.close(() => process.exit(0)));
}
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
