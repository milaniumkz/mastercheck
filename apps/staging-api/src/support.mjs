import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { HttpException } from '@nestjs/common';
import { first, transaction } from './db.mjs';

export const digest = (value) => createHash('sha256').update(value).digest('hex');
export const token = () => randomBytes(32).toString('base64url');
export const money = (amountTiyn) => ({ currency: 'KZT', amountTiyn: Number(amountTiyn) });

export function requireCondition(condition, status, detail) {
  if (!condition) {
    const codes = { 400: 'invalid_request', 401: 'unauthorized', 403: 'forbidden', 404: 'not_found', 409: 'conflict', 429: 'rate_limited', 503: 'provider_unavailable' };
    throw new HttpException({ code: codes[status], message: detail, requestId: randomUUID() }, status);
  }
}

export function version(row, expected) {
  requireCondition(row.version === expected, 409, 'Version conflict');
}

export function role(actor, expected) {
  requireCondition(actor.operator_role === expected, 403, 'Role forbidden');
}

export async function authenticate(db, request) {
  const match = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(request.headers.authorization ?? '');
  requireCondition(match, 401, 'Session required');
  const actor = await first(db, `
    SELECT accounts.* FROM sessions JOIN accounts ON accounts.id = sessions.account_id
    WHERE token_hash = $1 AND expires_at > now()
  `, [digest(match[1])]);
  requireCondition(actor, 401, 'Session expired');
  Object.defineProperty(actor, 'session_hash', { value: digest(match[1]) });
  return actor;
}

function canonical(value) {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.keys(value).sort().map((key) => [key, canonical(value[key])]));
  }
  return value;
}

export function authenticated(request, run, options = {}) {
  return transaction(async (db) => {
    const actor = await authenticate(db, request);
    if (!options.idempotent) return run(db, actor);

    const key = request.headers['idempotency-key'];
    requireCondition(typeof key === 'string' && /^[\x21-\x7e]{12,128}$/.test(key), 400, 'Idempotency-Key required');
    const fingerprint = digest(JSON.stringify([request.method, request.path, canonical(request.body)]));
    await db.query('SELECT pg_advisory_xact_lock(hashtextextended($1, 0))', [actor.id + ':' + key]);
    const receipt = await first(db, 'SELECT * FROM command_receipts WHERE actor_id = $1 AND command_key = $2', [actor.id, key]);
    if (receipt) {
      requireCondition(receipt.fingerprint === fingerprint, 409, 'Idempotency key reused for a different request');
      return receipt.result;
    }
    const result = await run(db, actor);
    await db.query('INSERT INTO command_receipts VALUES ($1, $2, $3, $4)', [actor.id, key, fingerprint, JSON.stringify(result)]);
    return result;
  });
}

export async function reserveBankEvent(db, eventId, kind) {
  const inserted = await first(db, `
    INSERT INTO bank_event_ids (id, kind) VALUES ($1, $2) ON CONFLICT DO NOTHING RETURNING id
  `, [eventId, kind]);
  requireCondition(inserted, 409, 'Duplicate bank event');
}
