import { createApp } from './app.mjs';
import { pool, profile } from './db.mjs';

const { rows: [database] } = await pool.query('SELECT name FROM mastercheck_auth_profile');
if (database?.name !== profile) throw new Error('Run migrations with the matching runtime profile before starting the API');
const app = await createApp({ serveFrontends: true });
await app.listen(Number(process.env.MASTERCHECK_API_PORT ?? 8790), process.env.MASTERCHECK_API_BIND ?? '127.0.0.1');
console.log('MasterCheck API listening on ' + await app.getUrl());

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.once(signal, async () => {
    await app.close();
    await pool.end();
  });
}
