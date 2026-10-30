"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.getHistory = getHistory;
exports.getSummary = getSummary;
exports.exportCsv = exportCsv;
exports.getLatest = getLatest;
const analytics_service_1 = require("../services/analytics.service");
const db_1 = require("../db");
function parseLimit(raw, fallback = 200) {
    const n = Number(raw);
    return Number.isFinite(n) && n > 0 && n <= 2000 ? Math.floor(n) : fallback;
}
async function getHistory(req, res) {
    try {
        const range = String(req.query.range ?? '24h');
        const rows = await (0, analytics_service_1.history)(range, parseLimit(req.query.limit));
        res.json({ range, count: rows.length, data: rows });
    }
    catch (err) {
        console.error('[history]', err);
        res.status(500).json({ error: 'Gagal mengambil data riwayat' });
    }
}
async function getSummary(req, res) {
    try {
        const range = String(req.query.range ?? '24h');
        const [stats, incidents] = await Promise.all([(0, analytics_service_1.summary)(range), (0, analytics_service_1.recentIncidents)(10)]);
        res.json({
            range,
            peak_smoke: Number(stats.peak_smoke),
            avg_smoke: Number(stats.avg_smoke),
            avg_temperature: Number(stats.avg_temperature),
            sample_count: Number(stats.sample_count),
            incidents,
        });
    }
    catch (err) {
        console.error('[summary]', err);
        res.status(500).json({ error: 'Gagal menghitung ringkasan' });
    }
}
async function exportCsv(req, res) {
    try {
        const range = String(req.query.range ?? '24h');
        const result = await db_1.pool.query(`SELECT recorded_at, smoke_adc, co_adc, temperature, humidity, status
         FROM telemetry_logs
        WHERE recorded_at > NOW() - $1::interval
        ORDER BY recorded_at ASC`, [(0, analytics_service_1.rangeToInterval)(range)]);
        const escape = (v) => {
            const s = String(v ?? '');
            return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
        };
        const lines = ['Timestamp,Smoke_ADC,CO_ADC,Temperature_C,Humidity_Pct,Status'];
        for (const r of result.rows) {
            lines.push([
                new Date(r.recorded_at).toISOString(),
                r.smoke_adc,
                r.co_adc,
                r.temperature,
                r.humidity,
                r.status,
            ]
                .map(escape)
                .join(','));
        }
        const filename = `aeroguard_telemetry_${range}_${new Date().toISOString().slice(0, 10)}.csv`;
        res.setHeader('Content-Type', 'text/csv; charset=utf-8');
        res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
        res.status(200).send(lines.join('\n') + '\n');
    }
    catch (err) {
        console.error('[export-csv]', err);
        res.status(500).json({ error: 'Gagal mengekspor CSV' });
    }
}
async function getLatest(req, res) {
    try {
        const result = await db_1.pool.query(`SELECT node_id, smoke_adc, co_adc, temperature, humidity, status, recorded_at
         FROM telemetry_logs
        ORDER BY recorded_at DESC
        LIMIT 1`);
        res.json(result.rows[0] ?? null);
    }
    catch (err) {
        console.error('[latest]', err);
        res.status(500).json({ error: 'Gagal mengambil telemetri terbaru' });
    }
}
