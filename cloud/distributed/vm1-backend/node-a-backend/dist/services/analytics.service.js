"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.movingAverage = movingAverage;
exports.rateOfRise = rateOfRise;
exports.recordTemperature = recordTemperature;
exports.ingestSmoke = ingestSmoke;
exports.logIncident = logIncident;
exports.checkRateOfRise = checkRateOfRise;
exports.rangeToInterval = rangeToInterval;
exports.history = history;
exports.summary = summary;
exports.recentIncidents = recentIncidents;
const db_1 = require("../db");
const WINDOW_SIZE = 5;
const RATE_OF_RISE_C_PER_MIN = 2.0;
const smokeWindow = [];
const tempHistory = [];
/** Simple moving average over the last N raw smoke readings. */
function movingAverage(samples, window = WINDOW_SIZE) {
    const slice = samples.slice(-window);
    if (slice.length === 0)
        return 0;
    return Math.round(slice.reduce((a, b) => a + b, 0) / slice.length);
}
/** °C per minute across the last readings — drives the rate-of-rise incident. */
function rateOfRise() {
    if (tempHistory.length < 2)
        return 0;
    const first = tempHistory[0];
    const last = tempHistory[tempHistory.length - 1];
    const minutes = (last.t - first.t) / 60000;
    return minutes <= 0 ? 0 : (last.v - first.v) / minutes;
}
function recordTemperature(temperature) {
    const now = Date.now();
    tempHistory.push({ t: now, v: temperature });
    // Keep the last 5 minutes only.
    while (tempHistory.length && now - tempHistory[0].t > 5 * 60 * 1000) {
        tempHistory.shift();
    }
    return rateOfRise();
}
async function ingestSmoke(reading, temperature, humidity) {
    smokeWindow.push(reading.smoke_adc);
    if (smokeWindow.length > WINDOW_SIZE)
        smokeWindow.shift();
    const smoothedSmoke = movingAverage(smokeWindow);
    await db_1.pool.query(`INSERT INTO telemetry_logs
       (node_id, smoke_adc, co_adc, temperature, humidity, status)
     VALUES ($1, $2, $3, $4, $5, $6)`, [reading.node_id, smoothedSmoke, reading.co_adc, temperature, humidity, reading.status]);
    if (reading.status === 'BAHAYA') {
        await logIncident('SMOKE_DANGER', 'CRITICAL', 'Ambang asap/gas terlampaui', true);
    }
    else if (reading.status === 'WASPADA') {
        await logIncident('SMOKE_WARNING', 'WARNING', 'Asap/gas di atas ambang normal', false);
    }
    return smoothedSmoke;
}
async function logIncident(eventType, severity, description, sirenTriggered) {
    // Debounce: skip if the same event type fired in the last 30 seconds.
    const recent = await db_1.pool.query(`SELECT 1 FROM incident_events
      WHERE event_type = $1 AND created_at > NOW() - INTERVAL '30 seconds'
      LIMIT 1`, [eventType]);
    if (recent.rowCount)
        return;
    await db_1.pool.query(`INSERT INTO incident_events (event_type, severity, description, fan_triggered, siren_triggered)
     VALUES ($1, $2, $3, $4, $5)`, [eventType, severity, description, severity === 'CRITICAL', sirenTriggered]);
}
async function checkRateOfRise(temperature) {
    const rate = recordTemperature(temperature);
    if (rate >= RATE_OF_RISE_C_PER_MIN) {
        await logIncident('RATE_OF_RISE', 'WARNING', `Suhu naik ${rate.toFixed(1)}°C/menit`, false);
    }
    return rate;
}
function rangeToInterval(range) {
    switch (range) {
        case '7d':
            return '7 days';
        case '30d':
            return '30 days';
        default:
            return '24 hours';
    }
}
async function history(range, limit) {
    const result = await db_1.pool.query(`SELECT id, node_id, smoke_adc, co_adc, temperature, humidity, status, recorded_at
       FROM telemetry_logs
      WHERE recorded_at > NOW() - $1::interval
      ORDER BY recorded_at DESC
      LIMIT $2`, [rangeToInterval(range), limit]);
    return result.rows.reverse();
}
async function summary(range) {
    const result = await db_1.pool.query(`SELECT
       COALESCE(MAX(smoke_adc), 0)        AS peak_smoke,
       COALESCE(ROUND(AVG(smoke_adc)), 0) AS avg_smoke,
       COALESCE(ROUND(AVG(temperature)::numeric, 1), 0) AS avg_temperature,
       COUNT(*)                            AS sample_count
     FROM telemetry_logs
     WHERE recorded_at > NOW() - $1::interval`, [rangeToInterval(range)]);
    return result.rows[0];
}
async function recentIncidents(limit = 5) {
    const result = await db_1.pool.query(`SELECT id, event_type, severity, description, fan_triggered, siren_triggered, created_at
       FROM incident_events
      ORDER BY created_at DESC
      LIMIT $1`, [limit]);
    return result.rows;
}
