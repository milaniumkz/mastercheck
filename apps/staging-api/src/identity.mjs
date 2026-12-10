import { findService } from './catalog.mjs';
import { createHmac, randomUUID, timingSafeEqual } from 'node:crypto';
import { first, transaction } from './db.mjs';
import { digest, requireCondition as check, role, token, version } from './support.mjs';

const demoPeople = new Map([
  ['+70000000001', null],
  ['+70000000002', null],
  ['+70000000003', 'moderator'],
  ['+70000000004', 'finance_sender'],
  ['+70000000005', 'finance_reviewer'],
  ['+70000000006', 'inspector'],
  ['+70000000007', 'support'],
]);

const screenOtpSecret = process.env.MASTERCHECK_STAGE === 'synthetic' &&
  /^[0-9a-f]{64}$/.test(process.env.MASTERCHECK_SCREEN_OTP_SECRET ?? '')
  ? Buffer.from(process.env.MASTERCHECK_SCREEN_OTP_SECRET, 'hex')
  : null;

function screenDigest(purpose, value) {
  return createHmac('sha256', screenOtpSecret).update(purpose + ':' + value).digest();
}

function screenCode(challengeId) {
  return String(screenDigest('otp', challengeId).readUInt32BE() % 1_000_000).padStart(6, '0');
}

export function challenge({ phone }, key) {
  const screen = !demoPeople.has(phone);
  check(!screen || screenOtpSecret && /^\+7[67]\d{9}$/.test(phone), 403, 'Use a synthetic staging account');
  const accountKey = screen ? 'screen:' + screenDigest('account', phone).toString('hex') : phone;
  check(typeof key === 'string' && /^[\x21-\x7e]{12,128}$/.test(key), 400, 'Idempotency-Key required');
  return transaction(async (db) => {
    const id = await first(db, `
      INSERT INTO otp_challenges (id, phone, expires_at, command_key)
      VALUES ($1, $2, now() + interval '5 minutes', $3)
      ON CONFLICT (phone, command_key) DO NOTHING RETURNING id, expires_at
    `, [randomUUID(), accountKey, key]);
    const row = id ?? await first(db, 'SELECT id, expires_at FROM otp_challenges WHERE phone = $1 AND command_key = $2', [accountKey, key]);
    check(Date.parse(row.expires_at) > Date.now(), 409, 'Request a new code');
    return {
      challengeId: row.id,
      retryAfterSeconds: 0,
      expiresAt: row.expires_at.toISOString(),
      ...(screen && { screenCode: screenCode(row.id) }),
    };
  });
}

export async function verify({ challengeId, code }) {
  const result = await transaction(async (db) => {
    const pending = await first(db, 'SELECT *, expires_at > now() AS valid FROM otp_challenges WHERE id = $1 FOR UPDATE', [challengeId]);
    if (!pending?.valid || pending.used || pending.attempts >= 5) return null;
    await db.query('UPDATE otp_challenges SET attempts = attempts + 1 WHERE id = $1', [challengeId]);
    const screen = pending.phone.startsWith('screen:');
    if (screen && !screenOtpSecret) return null;
    const expected = screen ? screenCode(challengeId) : '246810';
    if (!timingSafeEqual(Buffer.from(code), Buffer.from(expected))) return null;
    await db.query('UPDATE otp_challenges SET used = true WHERE id = $1', [challengeId]);
    await db.query('INSERT INTO accounts VALUES ($1, $2, $3) ON CONFLICT (phone) DO NOTHING', [
      randomUUID(), pending.phone, demoPeople.get(pending.phone) ?? null,
    ]);
    const account = await first(db, 'SELECT id FROM accounts WHERE phone = $1', [pending.phone]);
    const accessToken = token();
    await db.query("INSERT INTO sessions VALUES ($1, $2, now() + interval '1 hour')", [digest(accessToken), account.id]);
    return { accessToken, refreshToken: token(), expiresInSeconds: 3600 };
  });
  check(result, 401, 'Invalid or expired synthetic OTP');
  return result;
}

export async function roles(db, actor) {
  const application = await first(db, 'SELECT status FROM applications WHERE account_id = $1', [actor.id]);
  return { customer: !actor.operator_role, specialist: application?.status ?? 'none' };
}

function applicationView(row) {
  return {
    id: row.id, version: row.version, status: row.status,
    identity: row.identity_confirmed ? 'confirmed' : 'not_started',
    workIds: row.work_ids, portfolio: row.portfolio, requestedChanges: row.requested_changes ? [row.requested_changes] : [],
  };
}

export async function application(db, actor) {
  check(!actor.operator_role, 403, 'Customer account required');
  await db.query('INSERT INTO applications (id, account_id) VALUES ($1, $2) ON CONFLICT (account_id) DO NOTHING', [randomUUID(), actor.id]);
  return applicationView(await first(db, 'SELECT * FROM applications WHERE account_id = $1', [actor.id]));
}

async function draft(db, actor, expected) {
  const row = await first(db, 'SELECT * FROM applications WHERE account_id = $1 FOR UPDATE', [actor.id]);
  check(row && ['draft', 'changes'].includes(row.status), 409, 'Draft required');
  version(row, expected);
  return row;
}

export async function identity(db, actor, body) {
  const row = await draft(db, actor, body.version);
  await db.query('UPDATE applications SET identity_confirmed = true, version = version + 1 WHERE id = $1', [row.id]);
  return { checkId: randomUUID(), status: 'confirmed' };
}

export async function editApplication(db, actor, body, step) {
  const row = await draft(db, actor, body.version);
  check(['works', 'portfolio'].includes(step), 400, 'Unknown application step');
  check(step === 'works' ? Array.isArray(body.workIds) : Array.isArray(body.portfolio), 400, 'Missing step data');
  const works = step === 'works' ? body.workIds : row.work_ids;
  check(works.every(findService), 400, 'Выберите услуги из каталога');
  const existing = await approvedIds(db, row.account_id);
  check(existing.every((id) => works.includes(id)), 409, 'Одобренные услуги уже закреплены за мастером');
  const portfolio = step === 'portfolio' ? body.portfolio : row.portfolio.filter((item) => works.includes(item.categoryId));
  check(portfolio.every((item) => works.includes(item.categoryId) && item.title.trim() && item.description.trim()), 400, 'Укажите описание работы по выбранной услуге');
  const updated = await first(db, `
    UPDATE applications SET work_ids = $2, portfolio = $3, version = version + 1
    WHERE id = $1 RETURNING *
  `, [row.id, [...new Set(works)], JSON.stringify(portfolio)]);
  return applicationView(updated);
}

export async function submit(db, actor, body) {
  const row = await draft(db, actor, body.version);
  const approved = await approvedIds(db, row.account_id);
  check(row.work_ids.some((id) => !approved.includes(id)), 409, 'Добавьте новую услугу для проверки');
  check(row.identity_confirmed && row.work_ids.length && row.work_ids.every(
    (category) => row.portfolio.some((item) => item.categoryId === category),
  ), 409, 'Подтвердите документ и добавьте портфолио для каждой выбранной услуги');
  return applicationView(await first(db, "UPDATE applications SET status = 'review', requested_changes = NULL, version = version + 1 WHERE id = $1 RETURNING *", [row.id]));
}

export async function requestChanges(db, actor, body, id) {
  role(actor, 'moderator');
  const row = await first(db, 'SELECT * FROM applications WHERE id = $1 FOR UPDATE', [id]);
  check(row?.status === 'review' && body.reason.trim(), 409, 'Нужна анкета на проверке и комментарий модератора');
  version(row, body.version);
  const reason = body.reason.trim();
  const updated = await first(db, `
    UPDATE applications SET status = 'changes', requested_changes = $2, version = version + 1
    WHERE id = $1 RETURNING *
  `, [id, reason]);
  await db.query('INSERT INTO application_review_notes (application_id, version, moderator_id, reason) VALUES ($1, $2, $3, $4)', [
    id, updated.version, actor.id, reason,
  ]);
  return applicationView(updated);
}

export async function approve(db, actor, body, id) {
  role(actor, 'moderator');
  const row = await first(db, 'SELECT * FROM applications WHERE id = $1 FOR UPDATE', [id]);
  check(row?.status === 'review' && row.work_ids.includes(body.categoryId) && findService(body.categoryId), 409, 'Выберите услугу из отправленной на проверку анкеты');
  version(row, body.version);
  const inserted = await first(db, 'INSERT INTO category_approvals VALUES ($1, $2, $3) ON CONFLICT DO NOTHING RETURNING category_id', [row.account_id, body.categoryId, actor.id]);
  check(inserted, 409, 'Эта услуга уже одобрена');
  const approved = await approvedIds(db, row.account_id);
  const status = row.work_ids.every((category) => approved.includes(category)) ? 'approved' : 'review';
  const updated = await first(db, 'UPDATE applications SET status = $2, version = version + 1 WHERE id = $1 RETURNING *', [id, status]);
  return { ...applicationView(updated), specialistId: row.account_id };
}


async function approvedIds(db, accountId) {
  const { rows } = await db.query('SELECT category_id FROM category_approvals WHERE account_id = $1', [accountId]);
  return rows.map(({ category_id }) => category_id);
}

export async function reviewApplication(db, actor, id) {
  role(actor, 'moderator');
  const row = await first(db, 'SELECT * FROM applications WHERE id = $1', [id]);
  check(row && row.status !== 'draft', 404, 'Submitted application not found');
  return {
    ...applicationView(row), specialistId: row.account_id,
    services: row.work_ids.map(findService), approvedIds: await approvedIds(db, row.account_id),
  };
}

export async function reopen(db, actor, body) {
  const row = await first(db, 'SELECT * FROM applications WHERE account_id = $1 FOR UPDATE', [actor.id]);
  check(row?.status === 'approved', 409, 'Approved application required');
  version(row, body.version);
  return applicationView(await first(db, "UPDATE applications SET status = 'draft', version = version + 1 WHERE id = $1 RETURNING *", [row.id]));
}
