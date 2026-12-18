import path from 'node:path';
import { fileURLToPath } from 'node:url';
import dotenv from 'dotenv';
import mysql from 'mysql2/promise';

const currentDir = path.dirname(fileURLToPath(import.meta.url));
const backendRoot = path.resolve(currentDir, '..');
dotenv.config({ path: path.join(backendRoot, '.env') });

const host = process.env.DB_HOST || '127.0.0.1';
const port = Number(process.env.DB_PORT || 3306);
const database = (process.env.DB_DATABASE || 'germination_chamber').replace(/`/g, '');
const adminUser =
  process.env.DB_MIGRATION_USERNAME ||
  process.env.DB_TEST_ADMIN_USERNAME ||
  'root';
const adminPassword =
  process.env.DB_MIGRATION_PASSWORD ||
  process.env.DB_TEST_ADMIN_PASSWORD ||
  '';
const runtimeUser = (process.env.DB_USERNAME || 'gc_backend').trim();
const runtimePassword = (process.env.DB_PASSWORD || '').trim();

const statusOnly = process.argv.includes('--status');
const targetHosts = ['127.0.0.1', 'localhost'];

if (!runtimeUser || runtimeUser.toLowerCase() === 'root') {
  console.error(
    "[db:setup-user] DB_USERNAME harus berupa akun non-root (misal 'gc_backend').",
  );
  process.exit(1);
}
if (!statusOnly && !runtimePassword) {
  console.error('[db:setup-user] DB_PASSWORD pada backend/.env tidak boleh kosong.');
  process.exit(1);
}

async function main() {
  const adminConn = await mysql.createConnection({
    host,
    port,
    user: adminUser,
    password: adminPassword,
  });

  try {
    const [existingUsers] = await adminConn.query(
      'SELECT user, host FROM mysql.user WHERE user = ? ORDER BY host ASC',
      [runtimeUser],
    );
    const existingHostSet = new Set(existingUsers.map((u) => u.host));

    if (statusOnly) {
      console.log(
        `[db:setup-user] Status akun '${runtimeUser}' pada ${host}:${port}: ${existingUsers.length} host terdaftar.`,
      );
      for (const h of targetHosts) {
        const exists = existingHostSet.has(h);
        console.log(`  - '${runtimeUser}'@'${h}': ${exists ? 'EXISTS' : 'MISSING'}`);
        if (exists) {
          const [grants] = await adminConn.query(
            `SHOW GRANTS FOR ${adminConn.escape(runtimeUser)}@${adminConn.escape(h)}`,
          );
          for (const g of grants) {
            console.log(`      ${Object.values(g)[0]}`);
          }
        }
      }
      return;
    }

    for (const allowedHost of targetHosts) {
      if (!existingHostSet.has(allowedHost)) {
        await adminConn.query('CREATE USER ?@? IDENTIFIED BY ?', [
          runtimeUser,
          allowedHost,
          runtimePassword,
        ]);
        console.log(`[db:setup-user] Created user '${runtimeUser}'@'${allowedHost}'.`);
      } else {
        console.log(
          `[db:setup-user] User '${runtimeUser}'@'${allowedHost}' already exists (password preserved unchanged).`,
        );
      }

      // Least-privilege DML only on target operational database (no DROP, ALTER, CREATE, or global grants)
      await adminConn.query(
        `GRANT SELECT, INSERT, UPDATE, DELETE ON \`${database}\`.* TO ?@?`,
        [runtimeUser, allowedHost],
      );
    }

    await adminConn.query('FLUSH PRIVILEGES');
  } finally {
    await adminConn.end();
  }

  // Verify runtime connection using least-privilege account
  const verifyConn = await mysql.createConnection({
    host,
    port,
    user: runtimeUser,
    password: runtimePassword,
    database,
  });
  try {
    const [rows] = await verifyConn.query(
      'SELECT CURRENT_USER() AS currentUser, DATABASE() AS activeDb',
    );
    console.log(
      `[db:setup-user] Verified runtime connection: ${JSON.stringify(rows[0])}`,
    );
  } finally {
    await verifyConn.end();
  }
}

main().catch((err) => {
  console.error(`[db:setup-user] Failed: ${err.message}`);
  process.exit(1);
});
