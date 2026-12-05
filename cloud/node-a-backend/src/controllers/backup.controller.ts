import { spawn } from 'child_process';
import fs from 'fs';
import path from 'path';
import { pipeline } from 'stream/promises';
import zlib from 'zlib';
import { Request, Response } from 'express';

// Volume yang sama dengan backup-service (cron harian 02:00 UTC, simpan 7 hari).
const BACKUP_DIR = process.env.BACKUP_DIR || '/backups';

type BackupKind = 'auto' | 'manual' | 'prerestore';

/**
 * Validasi nama file dari request + tentukan jenisnya.
 * Format yang dibuat sistem:
 *   aeroguard_db_YYYYMMDD_HHMMSS.sql.gz             -> auto (cron)
 *   aeroguard_db_YYYYMMDD_HHMMSS_manual.sql.gz      -> manual (tombol admin)
 *   aeroguard_db_YYYYMMDD_HHMMSS_prerestore.sql.gz  -> pengaman sebelum restore
 * Kembalikan null untuk nama lain (termasuk "../", path, ekstensi lain).
 */
export function parseBackupName(name: string): BackupKind | null {
  const m = /^aeroguard_db_\d{8}_\d{6}(?:_(manual|prerestore))?\.sql\.gz$/.exec(name);
  return m ? ((m[1] as BackupKind | undefined) ?? 'auto') : null;
}

let busy = false; // ponytail: kunci satu proses; cukup untuk satu VM satu backend.

const dbArgs = () => [
  '-h', process.env.DB_HOST || 'localhost',
  '-P', process.env.DB_PORT || '3306',
  '-u', process.env.DB_USER || 'aeroguard_user',
];
const dbEnv = () => ({ ...process.env, MYSQL_PWD: process.env.DB_PASS || '' });

/** Jalankan perintah, kembalikan Promise yang gagal bila exit code != 0. */
function run(cmd: string, args: string[]) {
  const child = spawn(cmd, args, { env: dbEnv() });
  let stderr = '';
  child.stderr.on('data', (d) => (stderr += d));
  const done = new Promise<void>((resolve, reject) => {
    child.on('error', reject);
    child.on('close', (code) =>
      code === 0 ? resolve() : reject(new Error(stderr.trim() || `${cmd} exit ${code}`)),
    );
  });
  return { child, done };
}

async function dump(kind: 'manual' | 'prerestore'): Promise<string> {
  const ts = new Date().toISOString().replace(/[-:]/g, '').replace('T', '_').slice(0, 15);
  const name = `aeroguard_db_${ts}_${kind}.sql.gz`;
  const tmp = path.join(BACKUP_DIR, `${name}.part`);
  const { child, done } = run('mysqldump', [
    ...dbArgs(),
    '--single-transaction',
    process.env.DB_NAME || 'aeroguard_db',
  ]);
  try {
    await Promise.all([
      pipeline(child.stdout, zlib.createGzip(), fs.createWriteStream(tmp)),
      done,
    ]);
    await fs.promises.rename(tmp, path.join(BACKUP_DIR, name));
    return name;
  } catch (err) {
    await fs.promises.rm(tmp, { force: true });
    throw err;
  }
}

async function guarded(res: Response, work: () => Promise<unknown>) {
  if (busy) {
    return res.status(409).json({ message: 'Proses backup/restore lain sedang berjalan.' });
  }
  busy = true;
  try {
    res.json(await work());
  } catch (err) {
    console.error('[backup] gagal:', err);
    res.status(500).json({ message: `Gagal: ${(err as Error).message}` });
  } finally {
    busy = false;
  }
}

/** GET /api/v1/admin/backups */
export async function listBackups(_req: Request, res: Response) {
  try {
    const names = await fs.promises.readdir(BACKUP_DIR);
    const backups = await Promise.all(
      names
        .filter((n) => parseBackupName(n))
        .map(async (n) => {
          const st = await fs.promises.stat(path.join(BACKUP_DIR, n));
          return { name: n, kind: parseBackupName(n), size: st.size, created: st.mtime };
        }),
    );
    backups.sort((a, b) => b.created.getTime() - a.created.getTime());
    res.json({
      schedule: 'Otomatis setiap hari 02:00 UTC (09:00 WIB)',
      retentionDays: 7,
      busy,
      backups,
    });
  } catch (err) {
    console.error('[backup] list gagal:', err);
    res.status(500).json({ message: 'Folder backup tidak bisa dibaca.' });
  }
}

/** POST /api/v1/admin/backups — backup manual. */
export function createBackup(req: Request, res: Response) {
  return guarded(res, async () => {
    const name = await dump('manual');
    console.log(`[backup] ${name} dibuat oleh ${req.user?.email}`);
    return { name };
  });
}

/** POST /api/v1/admin/backups/:name/restore  body: { confirm: <nama file> } */
export function restoreBackup(req: Request, res: Response) {
  const name = String(req.params.name);
  if (!parseBackupName(name)) {
    return res.status(400).json({ message: 'Nama file backup tidak valid.' });
  }
  if (req.body?.confirm !== name) {
    return res.status(400).json({ message: 'Konfirmasi tidak cocok dengan nama file.' });
  }
  const file = path.join(BACKUP_DIR, name);
  if (!fs.existsSync(file)) {
    return res.status(404).json({ message: 'File backup tidak ditemukan.' });
  }

  return guarded(res, async () => {
    const safety = await dump('prerestore'); // gagal di sini = restore tidak dijalankan
    const { child, done } = run('mysql', [...dbArgs(), process.env.DB_NAME || 'aeroguard_db']);
    await Promise.all([
      pipeline(fs.createReadStream(file), zlib.createGunzip(), child.stdin),
      done,
    ]);
    console.log(`[backup] restore ${name} oleh ${req.user?.email}; pengaman: ${safety}`);
    return { restored: name, safetyBackup: safety };
  });
}
