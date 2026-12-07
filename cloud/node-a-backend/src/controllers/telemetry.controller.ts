import { Request, Response } from 'express';
import {
  history,
  summary,
  recentIncidents,
  rangeToHours,
} from '../services/analytics.service';
import { pool } from '../db';

function parseLimit(raw: unknown, fallback = 200): number {
  const n = Number(raw);
  return Number.isFinite(n) && n > 0 && n <= 2000 ? Math.floor(n) : fallback;
}

export async function getHistory(req: Request, res: Response) {
  try {
    const range = String(req.query.range ?? '24h');
    const rows = await history(range, parseLimit(req.query.limit));
    res.json({ range, count: rows.length, data: rows });
  } catch (err) {
    console.error('[history]', err);
    res.status(500).json({ error: 'Gagal mengambil data riwayat' });
  }
}

export async function getSummary(req: Request, res: Response) {
  try {
    const range = String(req.query.range ?? '24h');
    const [stats, incidents] = await Promise.all([summary(range), recentIncidents(10)]);
    res.json({
      range,
      peak_smoke: Number(stats.peak_smoke),
      avg_smoke: Number(stats.avg_smoke),
      avg_temperature: Number(stats.avg_temperature),
      sample_count: Number(stats.sample_count),
      incidents,
    });
  } catch (err) {
    console.error('[summary]', err);
    res.status(500).json({ error: 'Gagal menghitung ringkasan' });
  }
}

export async function exportCsv(req: Request, res: Response) {
  try {
    const range = String(req.query.range ?? '24h');
    const [rows] = await pool.query<any[]>(
      `SELECT recorded_at, smoke_adc, smoke_ppm, flame_pct, temperature, humidity, status
         FROM telemetry_logs
        WHERE recorded_at > DATE_SUB(NOW(), INTERVAL ? HOUR)
        ORDER BY recorded_at ASC`,
      [rangeToHours(range)],
    );

    const escape = (v: unknown) => {
      const s = String(v ?? '');
      return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
    };

    const lines = ['Timestamp,Smoke_Index,Smoke_PPM,Flame_Pct,Temperature_C,Humidity_Pct,Status'];
    for (const r of rows) {
      lines.push(
        [
          new Date(r.recorded_at).toISOString(),
          r.smoke_adc,
          r.smoke_ppm,
          r.flame_pct,
          r.temperature,
          r.humidity,
          r.status,
        ]
          .map(escape)
          .join(','),
      );
    }

    const filename = `aeroguard_telemetry_${range}_${new Date().toISOString().slice(0, 10)}.csv`;
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
    res.status(200).send(lines.join('\n') + '\n');
  } catch (err) {
    console.error('[export-csv]', err);
    res.status(500).json({ error: 'Gagal mengekspor CSV' });
  }
}

export async function getLatest(req: Request, res: Response) {
  try {
    const [rows] = await pool.query<any[]>(
      `SELECT node_id, smoke_adc, smoke_ppm, flame_pct, temperature, humidity, status, recorded_at
         FROM telemetry_logs
        ORDER BY recorded_at DESC
        LIMIT 1`,
    );
    res.json(rows[0] ?? null);
  } catch (err) {
    console.error('[latest]', err);
    res.status(500).json({ error: 'Gagal mengambil telemetri terbaru' });
  }
}
