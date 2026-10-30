"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const http_1 = __importDefault(require("http"));
const express_1 = __importDefault(require("express"));
const cors_1 = __importDefault(require("cors"));
const mqtt_1 = __importDefault(require("mqtt"));
const db_1 = require("./db");
const auth_controller_1 = require("./controllers/auth.controller");
const telemetry_controller_1 = require("./controllers/telemetry.controller");
const analytics_service_1 = require("./services/analytics.service");
const fcm_service_1 = require("./services/fcm.service");
const app = (0, express_1.default)();
app.use((0, cors_1.default)());
app.use(express_1.default.json());
// ---- Health / status -------------------------------------------------------
app.get('/api/v1/health', async (_req, res) => {
    let database = 'down';
    try {
        await db_1.pool.query('SELECT 1');
        database = 'up';
    }
    catch {
        /* reported below */
    }
    res.json({
        status: database === 'up' ? 'ok' : 'degraded',
        database,
        mqtt: mqttClient.connected ? 'connected' : 'disconnected',
        push: (0, fcm_service_1.isPushEnabled)() ? 'enabled' : 'disabled',
        uptime_sec: Math.round(process.uptime()),
    });
});
// ---- Auth ------------------------------------------------------------------
app.post('/api/v1/auth/login', auth_controller_1.login);
app.get('/api/v1/auth/me', auth_controller_1.requireAuth, (req, res) => res.json(req.user));
// ---- Telemetry (auth required) ---------------------------------------------
app.get('/api/v1/telemetry/latest', auth_controller_1.requireAuth, telemetry_controller_1.getLatest);
app.get('/api/v1/telemetry/history', auth_controller_1.requireAuth, telemetry_controller_1.getHistory);
app.get('/api/v1/telemetry/summary', auth_controller_1.requireAuth, telemetry_controller_1.getSummary);
app.get('/api/v1/telemetry/export-csv', auth_controller_1.requireAuth, telemetry_controller_1.exportCsv);
// ---- Device commands (admin only) ------------------------------------------
app.post('/api/v1/devices/fan', auth_controller_1.requireAuth, (0, auth_controller_1.requireRole)('admin'), (req, res) => {
    const action = String(req.body?.action ?? '').toUpperCase();
    if (!['ON', 'OFF', 'AUTO'].includes(action)) {
        return res.status(400).json({ message: 'action harus ON, OFF, atau AUTO' });
    }
    mqttClient.publish('aeroguard/room/control/fan', JSON.stringify({ target: 'exhaust_fan', action, source: 'rest_api' }));
    return res.json({ published: true, action });
});
app.post('/api/v1/devices/siren', auth_controller_1.requireAuth, (0, auth_controller_1.requireRole)('admin'), (req, res) => {
    const action = String(req.body?.action ?? 'TEST').toUpperCase();
    const durationSec = Number(req.body?.duration_sec ?? 3);
    mqttClient.publish('aeroguard/room/control/siren', JSON.stringify({ action, duration_sec: durationSec }));
    return res.json({ published: true, action, duration_sec: durationSec });
});
// ---- MQTT ingest -----------------------------------------------------------
const mqttClient = mqtt_1.default.connect(`mqtt://${process.env.MQTT_HOST || 'localhost'}:${process.env.MQTT_PORT || 1883}`, { reconnectPeriod: 5000, clientId: `aeroguard-backend-${process.pid}` });
let lastClimate = { temperature: 28.0, humidity: 60.0 };
mqttClient.on('connect', () => {
    console.log('Backend terhubung ke Broker MQTT');
    mqttClient.subscribe(['aeroguard/room/smoke', 'aeroguard/room/climate'], (err) => {
        if (err)
            console.error('Gagal subscribe:', err.message);
    });
});
mqttClient.on('error', (err) => {
    console.error('MQTT error:', err.message);
});
mqttClient.on('message', async (topic, message) => {
    try {
        const data = JSON.parse(message.toString());
        if (topic === 'aeroguard/room/smoke') {
            if (data.preheated === false)
                return; // sensor masih pemanasan MQ
            await (0, analytics_service_1.ingestSmoke)({
                node_id: data.node_id,
                smoke_adc: Number(data.smoke_adc),
                co_adc: Number(data.co_adc),
                status: data.status,
            }, lastClimate.temperature, lastClimate.humidity);
            if (data.status === 'BAHAYA') {
                await (0, fcm_service_1.sendFireAlert)('PERINGATAN KEBAKARAN AeroGuard', `Asap ${data.smoke_adc} PPM terdeteksi di Ruang Utama`);
            }
        }
        else if (topic === 'aeroguard/room/climate') {
            const temperature = Number(data.temperature);
            const humidity = Number(data.humidity);
            if (!Number.isFinite(temperature) || !Number.isFinite(humidity))
                return;
            lastClimate = { temperature, humidity };
            await (0, analytics_service_1.checkRateOfRise)(temperature);
        }
    }
    catch (err) {
        console.error('Gagal memproses pesan MQTT:', err instanceof Error ? err.message : err);
    }
});
const PORT = Number(process.env.PORT || 3000);
const server = http_1.default.createServer(app);
server.listen(PORT, () => {
    console.log(`Backend server berjalan pada port ${PORT}`);
});
function shutdown() {
    console.log('Mematikan server...');
    mqttClient.end(true);
    db_1.pool.end().finally(() => server.close(() => process.exit(0)));
}
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
