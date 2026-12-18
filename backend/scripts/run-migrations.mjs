import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';
import mysql from 'mysql2/promise';

const currentDir = path.dirname(fileURLToPath(import.meta.url));
const backendRoot = path.resolve(currentDir, '..');
dotenv.config({ path: path.join(backendRoot, '.env') });

const host = process.env.DB_HOST || '127.0.0.1';
const port = Number(process.env.DB_PORT || 3306);
const database = process.env.DB_DATABASE || 'germination_chamber';
const user =
  process.env.DB_MIGRATION_USERNAME ||
  process.env.DB_TEST_ADMIN_USERNAME ||
  process.env.DB_USERNAME ||
  'root';
const password =
  process.env.DB_MIGRATION_PASSWORD ||
  process.env.DB_TEST_ADMIN_PASSWORD ||
  process.env.DB_PASSWORD ||
  '';

const dryRun = process.argv.includes('--status');

async function main() {
  const conn = await mysql.createConnection({
    host,
    port,
    user,
    password,
    database,
    multipleStatements: true,
  });

  try {
    await conn.query(`
      CREATE TABLE IF NOT EXISTS \`_migrations\` (
        \`id\` INT UNSIGNED NOT NULL AUTO_INCREMENT,
        \`migration_name\` VARCHAR(255) NOT NULL,
        \`executed_at\` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        PRIMARY KEY (\`id\`),
        UNIQUE KEY \`uk_migration_name\` (\`migration_name\`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    const [appliedRows] = await conn.query(
      'SELECT migration_name FROM `_migrations` ORDER BY id ASC',
    );
    const appliedSet = new Set(appliedRows.map((r) => r.migration_name));

    const migrationsDir = path.join(backendRoot, 'src', 'database', 'migrations');
    const files = fs
      .readdirSync(migrationsDir)
      .filter((f) => f.endsWith('.sql') && !f.endsWith('.rollback.sql'))
      .sort();

    const pending = files.filter((f) => !appliedSet.has(f));
    console.log(
      `[db:migrate] Database '${database}' (${host}:${port}): ${appliedSet.size} applied, ${pending.length} pending.`,
    );
    for (const f of files) {
      console.log(`  - [${appliedSet.has(f) ? 'APPLIED' : 'PENDING'}] ${f}`);
    }

    if (dryRun) {
      return;
    }

    for (const file of pending) {
      const sql = fs.readFileSync(path.join(migrationsDir, file), 'utf8');
      console.log(`[db:migrate] Applying ${file}...`);
      await conn.query(sql);
      await conn.query(
        'INSERT INTO `_migrations` (`migration_name`) VALUES (?) ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3)',
        [file],
      );
      console.log(`[db:migrate] Applied ${file} successfully.`);
    }
  } finally {
    await conn.end();
  }
}

main().catch((err) => {
  console.error(`[db:migrate] Failed: ${err.message}`);
  process.exit(1);
});
