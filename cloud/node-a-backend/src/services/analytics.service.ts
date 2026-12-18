import { pool } from '../db';

export type SmokeReading = {
  node_id: string;
  smoke_adc: number;
  /** Estimasi ppm dari Device 1; null bila firmware lama tidak mengirimnya. */
  smoke_ppm: number | null;
  flame_pct: number;
  status: string;
};

const WINDOW_SIZE = 5;
const RATE_OF_RISE_C_PER_MIN = 2.0;

const smokeWindow: number[] = [];
const tempHistory: { t: number; v: number }[] = [];

/** Simple moving average over the last N raw smoke readings. */
export function movingAverage(samples: number[], window = WINDOW_SIZE): number {
  const slice = samples.slice(-window);
  if (slice.length === 0) return 0;
  return Math.round(slice.reduce((a, b) => a + b, 0) / slice.length);
}

/** °C per minute across the last readings — drives the rate-of-rise incident. */
export function rateOfRise(): number {
  if (tempHistory.length < 2) return 0;
  const first = tempHistory[0];
  const last = tempHistory[tempHistory.length - 1];
  const minutes = (last.t - first.t) / 60000;
  return minutes <= 0 ? 0 : (last.v - first.v) / minutes;
}

export function recordTemperature(temperature: number): number {
  const now = Date.now();
  tempHistory.push({ t: now, v: temperature });
  // Keep the last 5 minutes only.
  while (tempHistory.length && now - tempHistory[0].t > 5 * 60 * 1000) {
    tempHistory.shift();
  }
  return rateOfRise();
}

export async function ingestSmoke(reading: SmokeReading, temperature: number, humidity: number) {
  smokeWindow.push(reading.smoke_adc);
  if (smokeWindow.length > WINDOW_SIZE) smokeWindow.shift();
  const smoothedSmoke = movingAverage(smokeWindow);

  await pool.query(
    `INSERT INTO telemetry_logs
       (node_id, smoke_adc, smoke_ppm, flame_pct, temperature, humidity, status)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
    [reading.node_id, smoothedSmoke, reading.smoke_ppm, reading.flame_pct, temperature, humidity, reading.status],
  );

  if (reading.status === 'BAHAYA') {
    await logIncident('SMOKE_DANGER', 'CRITICAL', 'Ambang asap/gas terlampaui', true);
  } else if (reading.status === 'WASPADA') {
    await logIncident('SMOKE_WARNING', 'WARNING', 'Asap/gas di atas ambang normal', false);
  }

  return smoothedSmoke;
}

export async function logIncident(
  eventType: string,
  severity: string,
  description: string,
  sirenTriggered: boolean,
) {
  // Debounce: skip if the same event type fired in the last 30 seconds.
  const [recent] = await pool.query<any[]>(
    `SELECT 1 FROM incident_events
      WHERE event_type = ? AND created_at > DATE_SUB(NOW(), INTERVAL 30 SECOND)
      LIMIT 1`,
    [eventType],
  );
  if (recent.length > 0) return;

  await pool.query(
    `INSERT INTO incident_events (event_type, severity, description, fan_triggered, siren_triggered)
     VALUES (?, ?, ?, ?, ?)`,
    [eventType, severity, description, severity === 'CRITICAL' ? 1 : 0, sirenTriggered ? 1 : 0],
  );
}

export async function checkRateOfRise(temperature: number) {
  const rate = recordTemperature(temperature);
  if (rate >= RATE_OF_RISE_C_PER_MIN) {
    await logIncident(
      'RATE_OF_RISE',
      'WARNING',
      `Suhu naik ${rate.toFixed(1)}°C/menit`,
      false,
    );
  }
  return rate;
}

export function rangeToHours(range: string): number {
  switch (range) {
    case '1h':
      return 1;
    case '6h':
      return 6;
    case '7d':
      return 24 * 7;
    case '30d':
      return 24 * 30;
    default:
      return 24;
  }
}

/**
 * Riwayat untuk grafik: seluruh rentang dibagi ke `limit` ember waktu yang
 * sama panjang. Asap/api diambil nilai puncak (lonjakan tidak hilang),
 * suhu/kelembapan dirata-rata, status mengikuti sampel dengan asap tertinggi.
 */
export async function history(range: string, limit: number) {
  const hours = rangeToHours(range);
  const bucketSec = Math.max(1, Math.ceil((hours * 3600) / limit));
  const [rows] = await pool.query<any[]>(
    `SELECT MIN(id) AS id,
            MAX(node_id) AS node_id,
            MAX(smoke_adc) AS smoke_adc,
            MAX(smoke_ppm) AS smoke_ppm,
            MAX(flame_pct) AS flame_pct,
            ROUND(AVG(temperature), 1) AS temperature,
            ROUND(AVG(humidity), 1) AS humidity,
            SUBSTRING_INDEX(GROUP_CONCAT(status ORDER BY smoke_ppm DESC), ',', 1) AS status,
            MIN(recorded_at) AS recorded_at
       FROM telemetry_logs
      WHERE recorded_at > DATE_SUB(NOW(), INTERVAL ? HOUR)
        AND smoke_ppm IS NOT NULL
      GROUP BY FLOOR(UNIX_TIMESTAMP(recorded_at) / ?)
      ORDER BY MIN(recorded_at) ASC`,
    [hours, bucketSec],
  );
  return rows;
}

export async function summary(range: string) {
  const [rows] = await pool.query<any[]>(
    `SELECT
       COALESCE(MAX(smoke_ppm), 0)        AS peak_smoke,
       COALESCE(ROUND(AVG(smoke_ppm)), 0) AS avg_smoke,
       COALESCE(ROUND(AVG(temperature), 1), 0) AS avg_temperature,
       COUNT(*)                            AS sample_count
     FROM telemetry_logs
     WHERE recorded_at > DATE_SUB(NOW(), INTERVAL ? HOUR)
       AND smoke_ppm IS NOT NULL`,
    [rangeToHours(range)],
  );
  return rows[0];
}

export async function recentIncidents(limit = 5) {
  const [rows] = await pool.query<any[]>(
    `SELECT id, event_type, severity, description, fan_triggered, siren_triggered, created_at
       FROM incident_events
      ORDER BY created_at DESC
      LIMIT ?`,
    [limit],
  );
  return rows;
}
