import { createHash } from 'node:crypto';
import { readFile, readdir } from 'node:fs/promises';
import { first, profile, transaction } from './db.mjs';

export async function migrate() {
  await transaction(async (db) => {
    await db.query('SELECT pg_advisory_xact_lock(29401001)');
    await db.query(
      'CREATE TABLE IF NOT EXISTS mastercheck_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())',
    );
    await db.query('ALTER TABLE mastercheck_migrations ADD COLUMN IF NOT EXISTS checksum text');
    const directory = new URL('../migrations/', import.meta.url);
    const files = (await readdir(directory)).filter((name) => /^\d+_.+\.sql$/.test(name)).sort();
    for (const name of files) {
      const sql = await readFile(new URL(name, directory), 'utf8');
      const checksum = createHash('sha256').update(sql).digest('hex');
      const applied = await first(db, 'SELECT checksum FROM mastercheck_migrations WHERE name = $1', [name]);
      if (applied) {
        if (applied.checksum && applied.checksum !== checksum) {
          throw new Error('Applied migration no longer matches image: ' + name);
        }
        if (!applied.checksum) {
          await db.query('UPDATE mastercheck_migrations SET checksum = $2 WHERE name = $1', [name, checksum]);
        }
        continue;
      }
      await db.query(sql);
      await db.query('INSERT INTO mastercheck_migrations (name, checksum) VALUES ($1, $2)', [name, checksum]);
    }
    const recorded = await first(db, 'SELECT name FROM mastercheck_auth_profile');
    if (recorded && recorded.name !== profile) {
      throw new Error('Database has been initialized for another runtime profile');
    }
    if (!recorded) {
      if (profile === 'provider-auth' && await first(db, 'SELECT id FROM accounts UNION ALL SELECT id FROM otp_challenges LIMIT 1')) {
        throw new Error('The provider profile requires an empty, dedicated database');
      }
      await db.query('INSERT INTO mastercheck_auth_profile (name) VALUES ($1)', [profile]);
    }
  });
}
