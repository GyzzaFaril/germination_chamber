import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';

const currentDir = path.dirname(fileURLToPath(import.meta.url));
const backendRoot = path.resolve(currentDir, '..');
dotenv.config({ path: path.join(backendRoot, '.env') });

const host = process.env.DB_HOST || '127.0.0.1';
const port = String(process.env.DB_PORT || 3306);
const database = (process.env.DB_DATABASE || 'germination_chamber').trim();
const adminUser =
  process.env.DB_MIGRATION_USERNAME ||
  process.env.DB_TEST_ADMIN_USERNAME ||
  'root';
const adminPassword =
  process.env.DB_MIGRATION_PASSWORD ||
  process.env.DB_TEST_ADMIN_PASSWORD ||
  '';

const candidatePaths = [
  'mysqldump',
  'C:\\Program Files\\MySQL\\MySQL Server 8.0\\bin\\mysqldump.exe',
];

let mysqldumpBin = null;
for (const candidate of candidatePaths) {
  if (candidate === 'mysqldump') {
    try {
      execFileSync(candidate, ['--version'], { stdio: 'ignore' });
      mysqldumpBin = candidate;
      break;
    } catch {
      // fallback to absolute Windows path
    }
  } else if (fs.existsSync(candidate)) {
    mysqldumpBin = candidate;
    break;
  }
}

if (!mysqldumpBin) {
  console.error('[db:backup] mysqldump binary not found.');
  process.exit(1);
}

const backupsDir = path.join(backendRoot, 'backups');
fs.mkdirSync(backupsDir, { recursive: true });

const now = new Date();
const pad = (n) => String(n).padStart(2, '0');
const ts = `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}_${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
const outFile = path.join(backupsDir, `${database}_pre_006_${ts}.sql`);

const dumpBuffer = execFileSync(
  mysqldumpBin,
  [
    `-h${host}`,
    `-P${port}`,
    `-u${adminUser}`,
    '--single-transaction',
    '--routines',
    '--triggers',
    '--set-gtid-purged=OFF',
    database,
  ],
  {
    env: { ...process.env, MYSQL_PWD: adminPassword },
    maxBuffer: 128 * 1024 * 1024,
  },
);

fs.writeFileSync(outFile, dumpBuffer);
const stats = fs.statSync(outFile);
const tail = dumpBuffer.subarray(Math.max(0, dumpBuffer.length - 256)).toString('utf8');

if (stats.size === 0 || !tail.includes('Dump completed')) {
  console.error(`[db:backup] Backup verification failed for ${outFile}`);
  process.exit(1);
}

console.log(
  `[db:backup] Full SQL backup verified: ${outFile} (${stats.size} bytes)`,
);
