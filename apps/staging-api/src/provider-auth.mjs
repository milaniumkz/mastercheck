import { createHmac, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { first, transaction } from './db.mjs';
import { digest, requireCondition as check, token } from './support.mjs';

const mobile = /^\+7[67]\d{9}$/;
const cooldown = 60;
const maxAttempts = 5;

export function providerAuth({ send, secret, adminPhone, dailyLimit = 1000 }) {
  if (!/^[0-9a-f]{64}$/i.test(secret ?? '') || !mobile.test(adminPhone ?? '') ||
      !Number.isSafeInteger(dailyLimit) || dailyLimit < 1) {
    throw new Error('Configure a random 32-byte hexadecimal OTP secret, the administrator phone and a positive delivery limit');
  }
  const secretBytes = Buffer.from(secret, 'hex');
  const mac = (id, code) => createHmac('sha256', secretBytes).update(id + ':' + code).digest('hex');
  const unavailable = () => check(false, 503, 'Не удалось подтвердить отправку. Попробуйте через минуту.');

  async function challenge(body, key) {
    check(mobile.test(body.phone), 400, 'Введите мобильный номер Казахстана в формате +7XXXXXXXXXX');
    check(typeof key === 'string' && /^[\x21-\x7e]{12,128}$/.test(key), 400, 'Idempotency-Key required');
    const fingerprint = digest(JSON.stringify([body.phone, body.channel, body.consentVersion, body.locale]));
    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    const reservation = await transaction(async (db) => {
      await db.query('SELECT pg_advisory_xact_lock(29401009)');
      const replay = await first(db, 'SELECT * FROM provider_otp_challenges WHERE phone = $1 AND command_key = $2', [body.phone, key]);
      if (replay) {
        check(replay.fingerprint === fingerprint, 409, 'Запрос с этим ключом уже использован');
        return { row: replay, sendNow: false };
      }
      const usage = await first(db, `
        SELECT count(*) FILTER (WHERE created_at > now() - interval '1 day')::int AS total,
          count(*) FILTER (WHERE phone = $1 AND created_at > now() - interval '15 minutes')::int AS for_phone,
          count(*) FILTER (WHERE phone = $1 AND created_at > now() - interval '60 seconds')::int AS recent
        FROM provider_otp_challenges WHERE created_at > now() - interval '1 day'
      `, [body.phone]);
      check(usage.total < dailyLimit && usage.for_phone < 5 && !usage.recent, 429, 'Слишком много запросов кода. Попробуйте позже.');
      const id = randomUUID();
      const row = await first(db, `
        INSERT INTO provider_otp_challenges (id, phone, command_key, fingerprint, code_mac, expires_at)
        VALUES ($1, $2, $3, $4, $5, now() + interval '5 minutes') RETURNING *
      `, [id, body.phone, key, fingerprint, mac(id, code)]);
      return { row, sendNow: true };
    });
    const { row, sendNow } = reservation;
    if (sendNow) {
      try {
        await send({ phone: row.phone, code });
      } catch {
        await transaction(async (db) => {
          await db.query("UPDATE provider_otp_challenges SET delivery = 'failed' WHERE id = $1", [row.id]);
          await db.query(`
            INSERT INTO whatsapp_delivery_incidents (id, kind) VALUES ($1, 'authentication_delivery')
            ON CONFLICT (kind) WHERE resolved_at IS NULL
            DO UPDATE SET failures = whatsapp_delivery_incidents.failures + 1, last_failed_at = now()
          `, [randomUUID()]);
        });
        unavailable();
      }
      await transaction(async (db) => {
        // Share the lock with verification so a previous code cannot be consumed after replacement.
        await db.query('SELECT pg_advisory_xact_lock(29401009)');
        await db.query('UPDATE provider_otp_challenges SET used = true WHERE phone = $1 AND id <> $2 AND created_at <= $3', [row.phone, row.id, row.created_at]);
        await db.query("UPDATE provider_otp_challenges SET delivery = 'sent' WHERE id = $1", [row.id]);
        await db.query(`
          UPDATE whatsapp_delivery_incidents SET resolved_at = now()
          WHERE kind = 'authentication_delivery' AND resolved_at IS NULL AND last_failed_at < $1
        `, [row.created_at]);
      });
    } else if (row.delivery !== 'sent') {
      unavailable();
    }
    return { challengeId: row.id, retryAfterSeconds: cooldown, expiresAt: row.expires_at.toISOString() };
  }

  async function verify({ challengeId, code }) {
    const result = await transaction(async (db) => {
      await db.query('SELECT pg_advisory_xact_lock(29401009)');
      const row = await first(db, `
        SELECT *, expires_at > now() AS valid FROM provider_otp_challenges
        WHERE id = $1 AND delivery = 'sent' FOR UPDATE
      `, [challengeId]);
      if (!row?.valid || row.used || row.attempts >= maxAttempts) return null;
      await db.query('UPDATE provider_otp_challenges SET attempts = attempts + 1 WHERE id = $1', [row.id]);
      if (!timingSafeEqual(Buffer.from(mac(row.id, code)), Buffer.from(row.code_mac))) return null;
      await db.query('UPDATE provider_otp_challenges SET used = true WHERE id = $1', [row.id]);
      const operator = row.phone === adminPhone ? 'moderator' : null;
      await db.query(`
        INSERT INTO accounts (id, phone, operator_role) VALUES ($1, $2, $3)
        ON CONFLICT (phone) DO UPDATE SET operator_role = EXCLUDED.operator_role
      `, [randomUUID(), row.phone, operator]);
      const account = await first(db, 'SELECT id FROM accounts WHERE phone = $1', [row.phone]);
      const accessToken = token();
      await db.query("INSERT INTO sessions VALUES ($1, $2, now() + interval '1 hour')", [digest(accessToken), account.id]);
      return { accessToken, expiresInSeconds: 3600 };
    });
    check(result, 401, 'Неверный или просроченный код');
    return result;
  }

  return { challenge, verify };
}
