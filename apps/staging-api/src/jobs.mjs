import { findService } from './catalog.mjs';
import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { money, requireCondition as check, version } from './support.mjs';

export const defaultCommissionBps = 1200;

export async function job(db, id, lock = true) {
  const row = await first(db, 'SELECT * FROM jobs WHERE id = $1' + (lock ? ' FOR UPDATE' : ''), [id]);
  check(row, 404, 'Job not found');
  return row;
}

export function party(row, actor, expected) {
  const customer = row.customer_id === actor.id;
  const specialist = row.specialist_id === actor.id;
  check(expected === 'customer' ? customer : expected === 'specialist' ? specialist : customer || specialist, 403, 'Job access forbidden');
}

export function state(row, expected) {
  check(row.status === expected, 409, 'Job state conflict');
}

export function currentEstimate(db, jobId) {
  return first(db, 'SELECT * FROM estimates WHERE job_id = $1 ORDER BY version DESC LIMIT 1', [jobId]);
}

export function move(db, id, status) {
  return first(db, 'UPDATE jobs SET status = $2, version = version + 1 WHERE id = $1 RETURNING *', [id, status]);
}

async function jobView(db, row) {
  const estimate = await currentEstimate(db, row.id);
  const payment = await first(db, 'SELECT id FROM payments WHERE job_id = $1', [row.id]);
  const acceptance = row.status === 'accepted'
    ? await first(db, `
      SELECT a.accepted_tiyn, a.partial_proposal_id, r.rating, r.comment
      FROM acceptances a LEFT JOIN order_reviews r USING (job_id)
      WHERE a.job_id = $1
    `, [row.id])
    : null;
  const delivery = await first(db, `
    SELECT handovers.note, order_photos.id AS photo_id FROM handovers
    LEFT JOIN order_photos ON order_photos.handover_id = handovers.id
    WHERE handovers.job_id = $1 ORDER BY handovers.revision DESC LIMIT 1
  `, [row.id]);
  return {
    id: row.id, version: row.version, status: row.status, title: row.details.summary,
    disputeOpen: row.dispute_open, categoryId: row.category_id,
    ...(estimate && { estimateId: estimate.id }),
    ...(payment && { paymentId: payment.id }),
    ...(delivery && { handover: { note: delivery.note, photoId: delivery.photo_id } }),
    ...(acceptance?.rating && { review: { rating: acceptance.rating, comment: acceptance.comment } }),
    ...(acceptance && { acceptance: { amount: money(acceptance.accepted_tiyn), partial: acceptance.partial_proposal_id !== null } }),
  };
}

export async function createJob(db, actor, body) {
  check(!actor.operator_role, 403, 'Customer account required');
  check(findService(body.categoryId), 400, 'Выберите услугу из каталога');
  check(body.cityId === 'pavlodar' && body.addressId === 'synthetic-address', 400, 'Выберите учебный адрес в Павлодаре');
  const row = await first(db, `
    INSERT INTO jobs (id, customer_id, category_id, details)
    VALUES ($1, $2, $3, $4) RETURNING *
  `, [randomUUID(), actor.id, body.categoryId, JSON.stringify(body)]);
  return jobView(db, row);
}

export async function listOrders(db, actor, { role, history, cursor }) {
  check(!actor.operator_role, 403, 'Список доступен участникам заказов');
  check(role === 'customer' || role === 'specialist', 400, 'Выберите роль заказа');
  check(history === 'true' || history === 'false', 400, 'Выберите раздел заказов');
  check(cursor === undefined || (typeof cursor === 'string' &&
    /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(cursor)), 400, 'Недействительная страница заказов');
  const owner = role === 'customer' ? 'customer_id' : 'specialist_id';
  const pageSize = 20;
  const { rows } = await db.query(`
    SELECT id, status, category_id, details->>'summary' AS title
    FROM jobs
    WHERE ${owner} = $1 AND (status IN ('accepted', 'cancelled')) = $2
      AND ($3::uuid IS NULL OR
        (COALESCE(created_at, '-infinity'::timestamptz), id) <
        (SELECT COALESCE(created_at, '-infinity'::timestamptz), id
         FROM jobs WHERE id = $3 AND ${owner} = $1))
    ORDER BY COALESCE(created_at, '-infinity'::timestamptz) DESC, id DESC
    LIMIT $4
  `, [actor.id, history === 'true', cursor ?? null, pageSize + 1]);
  return {
    items: rows.slice(0, pageSize).map(row => ({
      id: row.id, title: row.title, status: row.status, categoryId: row.category_id,
    })),
    nextCursor: rows.length > pageSize ? rows[pageSize - 1].id : null,
  };
}

export async function readJob(db, actor, id) {
  const row = await job(db, id, false);
  party(row, actor);
  return jobView(db, row);
}

export async function assign(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'customer');
  state(row, 'draft');
  version(row, body.version);
  check(body.specialistId !== actor.id, 409, 'A different specialist is required');
  const approved = await first(db, `
    SELECT account_id FROM category_approvals JOIN applications USING (account_id)
    WHERE account_id = $1 AND category_id = $2
  `, [body.specialistId, row.category_id]);
  check(approved, 409, 'Мастер ещё не одобрен для этой услуги');
  return jobView(db, await first(db, `
    UPDATE jobs SET specialist_id = $2, status = 'assigned', version = version + 1 WHERE id = $1 RETURNING *
  `, [id, body.specialistId]));
}

function estimateView(estimate) {
  return {
    id: estimate.id, jobId: estimate.job_id, version: estimate.version, works: estimate.works,
    total: money(estimate.total_tiyn), commissionRateBps: estimate.rate_bps,
    commission: money(estimate.commission_tiyn),
    ...(Object.keys(estimate.terms).length && { terms: estimate.terms }),
    masterNet: money(BigInt(estimate.total_tiyn) - BigInt(estimate.commission_tiyn)),
  };
}

export async function readEstimate(db, actor, id) {
  const row = await job(db, id, false);
  party(row, actor);
  const estimate = await currentEstimate(db, id);
  check(estimate, 404, 'Estimate not found');
  return estimateView(estimate);
}

export async function estimate(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'specialist');
  state(row, 'assigned');
  version(row, body.jobVersion);
  const total = body.works.reduce((sum, work) => sum + BigInt(work.amount.amountTiyn), 0n);
  check(total >= 2n && total <= BigInt(Number.MAX_SAFE_INTEGER), 400, 'Invalid estimate total');
  check(body.works.every((work) => work.title.trim() && work.acceptanceCriteria.trim()), 400, 'Work and acceptance criteria required');
  const prior = await currentEstimate(db, id);
  const commissionBps = defaultCommissionBps;
  const commission = (total * BigInt(commissionBps) + 5000n) / 10000n;
  const terms = { ...body.terms };
  if (terms.materials !== undefined) {
    terms.materials = terms.materials.trim();
    check(terms.materials, 400, 'Укажите условия по материалам');
  }
  const entry = await first(db, `
    INSERT INTO estimates (id, job_id, version, works, total_tiyn, rate_bps, commission_tiyn, terms)
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *
  `, [
    randomUUID(), id, (prior?.version ?? 0) + 1, JSON.stringify(body.works), total, commissionBps, commission, JSON.stringify(terms),
  ]);
  await move(db, id, 'assigned');
  return estimateView(entry);
}

export async function consent(db, actor, body, id) {
  const entry = await first(db, 'SELECT * FROM estimates WHERE id = $1', [id]);
  check(entry, 404, 'Estimate not found');
  const row = await job(db, entry.job_id);
  party(row, actor);
  state(row, 'assigned');
  version(entry, body.version);
  check((await currentEstimate(db, row.id)).id === id, 409, 'Estimate is no longer current');
  await db.query('INSERT INTO estimate_consents (estimate_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [id, actor.id]);
  const { count } = await first(db, 'SELECT count(*)::int AS count FROM estimate_consents WHERE estimate_id = $1', [id]);
  if (count === 2) await move(db, row.id, 'estimate_agreed');
  return estimateView(entry);
}

export async function startWork(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'specialist');
  state(row, 'paid');
  version(row, body.version);
  return jobView(db, await move(db, id, 'in_progress'));
}

export async function handover(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'specialist');
  state(row, 'in_progress');
  version(row, body.jobVersion);
  check(body.note.trim(), 400, 'Handover note required');
  await db.query(`
    INSERT INTO handovers (id, job_id, note, evidence_ids, revision)
    SELECT $1, $2, $3, $4, COALESCE(MAX(revision), 0) + 1 FROM handovers WHERE job_id = $2
  `, [randomUUID(), id, body.note, JSON.stringify(body.evidenceIds ?? [])]);
  if (row.dispute_open) {
    await db.query("UPDATE disputes SET status = 'resolved', version = version + 1 WHERE job_id = $1 AND status = 'correction'", [id]);
    await db.query('UPDATE jobs SET dispute_open = false WHERE id = $1', [id]);
  }
  return jobView(db, await move(db, id, 'handover'));
}

export async function accept(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'customer');
  state(row, 'handover');
  version(row, body.jobVersion);
  const entry = await currentEstimate(db, id);
  check(body.estimateId === entry.id && body.estimateVersion === entry.version, 409, 'Подтвердите актуальную смету');
  const accepted = BigInt(body.acceptedAmount.amountTiyn);
  let proposal;
  if (body.agreedPartialResolutionId) {
    proposal = await first(db, `
      SELECT p.* FROM partial_acceptance_proposals p JOIN disputes d ON d.id = p.dispute_id
      WHERE p.id::text = $1 AND d.job_id = $2 AND d.status = 'awaiting_agreement' AND p.status = 'pending'
    `, [body.agreedPartialResolutionId, id]);
    check(row.dispute_open && proposal && accepted === BigInt(proposal.accepted_tiyn), 409, 'Сумма должна совпасть с предложением');
  } else {
    check(!row.dispute_open && accepted === BigInt(entry.total_tiyn), 409, 'Подтвердите полную сумму согласованной сметы');
  }
  const commission = proposal ? (accepted * BigInt(entry.rate_bps) + 5000n) / 10000n : BigInt(entry.commission_tiyn);
  await db.query(`
    INSERT INTO acceptances (job_id, estimate_id, customer_id, accepted_tiyn, commission_tiyn, partial_proposal_id)
    VALUES ($1, $2, $3, $4, $5, $6)
  `, [id, entry.id, actor.id, accepted, commission, proposal?.id ?? null]);
  if (proposal) {
    await db.query("UPDATE partial_acceptance_proposals SET status = 'accepted' WHERE id = $1", [proposal.id]);
    await db.query("UPDATE disputes SET status = 'return_review', version = version + 1 WHERE id = $1", [proposal.dispute_id]);
    return jobView(db, await move(db, id, 'handover'));
  }
  return jobView(db, await move(db, id, 'accepted'));
}

export async function reviewOrder(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'customer');
  state(row, 'accepted');
  const result = await first(db, `
    INSERT INTO order_reviews (job_id, rating, comment) VALUES ($1, $2, $3)
    ON CONFLICT (job_id) DO NOTHING RETURNING rating, comment
  `, [id, body.rating, body.comment.trim()]);
  check(result, 409, 'Отзыв по этому заказу уже сохранён');
  return result;
}

export async function readChat(db, actor, { before, after }, id) {
  const row = await job(db, id, false);
  party(row, actor);
  check(row.specialist_id, 409, 'Чат доступен после назначения мастера');
  const validCursor = (value) => value === undefined ||
    (typeof value === 'string' && /^[1-9][0-9]{0,18}$/.test(value) && BigInt(value) <= 9223372036854775807n);
  check(validCursor(before) && validCursor(after) && !(before && after), 400, 'Недействительная страница чата');
  const { rows } = await db.query(`
    SELECT seq, body, created_at, sender_id = $2 AS mine,
           CASE WHEN sender_id = $3 THEN 'customer' ELSE 'specialist' END AS sender_role,
           to_char(created_at AT TIME ZONE 'Asia/Almaty', 'DD.MM.YYYY HH24:MI') AS local_time
    FROM job_chat_messages WHERE job_id = $1
      AND ($4::bigint IS NULL OR seq < $4)
      AND ($5::bigint IS NULL OR seq > $5)
    ORDER BY seq ${after ? 'ASC' : 'DESC'} LIMIT 101
  `, [id, actor.id, row.customer_id, before ?? null, after ?? null]);
  const page = rows.slice(0, 100);
  if (!after) page.reverse();
  return {
    hasOlder: !after && rows.length > 100,
    messages: page.map(item => ({
    id: item.seq, text: item.body, mine: item.mine, createdAt: item.created_at.toISOString(),
      senderRole: item.sender_role, localTime: item.local_time,
    })),
  };
}

export async function sendChat(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor);
  check(row.specialist_id, 409, 'Чат доступен после назначения мастера');
  const message = body.text.trim();
  check(message.length > 0, 400, 'Введите сообщение');
  const result = await first(db, `
    INSERT INTO job_chat_messages (job_id, sender_id, body) VALUES ($1, $2, $3)
    RETURNING seq
  `, [id, actor.id, message]);
  return { id: result.seq };
}

export async function readAssignedSpecialist(db, actor, id) {
  const row = await job(db, id, false);
  party(row, actor);
  check(row.specialist_id, 404, 'Мастер не назначен');
  const profile = await first(db, `
    SELECT a.portfolio, EXISTS (
      SELECT 1 FROM category_approvals c WHERE c.account_id = a.account_id
      AND c.category_id = $2
    ) AS approved
    FROM applications a WHERE a.account_id = $1
  `, [row.specialist_id, row.category_id]);
  check(profile, 404, 'Анкета мастера недоступна');
  const rating = await first(db, `
    SELECT count(*)::int AS count, round(avg(r.rating), 1)::float8 AS average
    FROM order_reviews r JOIN jobs j ON j.id = r.job_id
    WHERE j.specialist_id = $1 AND j.category_id = $2 AND j.status = 'accepted'
  `, [row.specialist_id, row.category_id]);
  return {
    service: findService(row.category_id)?.name,
    approved: profile.approved,
    rating,
    portfolio: profile.portfolio.filter(item => item.categoryId === row.category_id),
  };
}
