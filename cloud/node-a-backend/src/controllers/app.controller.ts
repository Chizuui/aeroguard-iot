import fs from 'fs';
import path from 'path';
import { Request, Response } from 'express';

interface VersionConfig {
  latest_version: string;
  version_code: number;
  min_supported_version: string;
  force_update: boolean;
  release_date: string;
  download_url: string;
  file_size_mb: number;
  changelog: string[];
}

const DEFAULT_CONFIG: VersionConfig = {
  latest_version: 'v2.5.0',
  version_code: 25,
  min_supported_version: 'v2.0.0',
  force_update: false,
  release_date: '2026-11-08',
  download_url: 'https://api.chizuui.com/api/v1/app/download',
  file_size_mb: 60.6,
  changelog: [
    'Label ambang bahaya di grafik riwayat diperjelas (Ambang Bahaya Asap 300 PPM)',
    'Fitur ekspor berkas telemetri ke format CSV',
    'Peningkatan akurasi skala nilai sensor dan stabilitas koneksi MQTT',
  ],
};

const CONFIG_PATH = path.resolve(__dirname, '../../version.json');
const APK_FALLBACK_PATHS = [
  path.resolve(__dirname, '../../uploads/aeroguard-latest.apk'),
  '/var/www/html/apk/aeroguard-latest.apk',
  path.resolve(process.cwd(), 'uploads/aeroguard-latest.apk'),
];

function getVersionConfig(): VersionConfig {
  if (fs.existsSync(CONFIG_PATH)) {
    try {
      const content = fs.readFileSync(CONFIG_PATH, 'utf-8');
      return { ...DEFAULT_CONFIG, ...JSON.parse(content) };
    } catch (e) {
      console.warn('[app-update] Gagal membaca version.json, menggunakan default:', e);
    }
  }
  return DEFAULT_CONFIG;
}

/**
 * GET /api/v1/app/version
 * Mengembalikan informasi versi terbaru, changelog, dan link unduhan APK.
 */
export async function getLatestVersion(_req: Request, res: Response) {
  const config = getVersionConfig();

  // Cek jika ukuran file APK aktual tersedia untuk update field file_size_mb
  for (const p of APK_FALLBACK_PATHS) {
    if (fs.existsSync(p)) {
      try {
        const stats = fs.statSync(p);
        config.file_size_mb = Number((stats.size / (1024 * 1024)).toFixed(1));
      } catch {}
      break;
    }
  }

  res.json(config);
}
export async function downloadLatestApk(_req: Request, res: Response) {
  let apkPath: string | null = null;

  for (const p of APK_FALLBACK_PATHS) {
    if (fs.existsSync(p)) {
      apkPath = p;
      break;
    }
  }

  if (!apkPath) {
    return res.status(404).json({
      error: 'Berkas APK rilis belum tersedia di server. Silakan hubungi administrator.',
    });
  }

  const stat = fs.statSync(apkPath);
  res.writeHead(200, {
    'Content-Type': 'application/vnd.android.package-archive',
    'Content-Length': stat.size,
    'Content-Disposition': 'attachment; filename="aeroguard-latest.apk"',
  });

  const stream = fs.createReadStream(apkPath);
  stream.pipe(res);
}
