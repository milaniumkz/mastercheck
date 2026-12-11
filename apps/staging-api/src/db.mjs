import pg from 'pg';

export const profile = process.env.MASTERCHECK_STAGE;
if (!['synthetic', 'provider-auth'].includes(profile) || !process.env.DATABASE_URL) {
  throw new Error('Set an explicit supported MASTERCHECK_STAGE and DATABASE_URL');
}

export const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL });

export async function transaction(run) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    const result = await run(db);
    await db.query('COMMIT');
    return result;
  } catch (error) {
    await db.query('ROLLBACK');
    throw error;
  } finally {
    db.release();
  }
}

export async function first(db, sql, values = []) {
  const { rows } = await db.query(sql, values);
  return rows[0];
}
