import { pool } from './db.mjs';
import { migrate } from './migrations.mjs';

try {
  await migrate();
} finally {
  await pool.end();
}
