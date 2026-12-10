import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { currentEstimate, job, party, state } from './jobs.mjs';
import { money, requireCondition as check, role, version } from './support.mjs';

function view(row) {
  return { id: row.id, version: row.version, status: row.status, paymentBlocked: row.status !== 'resolved' };
}

export async function openDispute(db, actor, body, id) {
  const order = await job(db, id);
  party(order, actor, 'customer');
  state(order, 'handover');
  version(order, body.jobVersion);
  check(!order.dispute_open && body.reason.trim() && !body.evidenceIds?.length, 409, 'A reason and an undisputed handover are required');
  const dispute = await first(db, 'INSERT INTO disputes (id, job_id, reason) VALUES ($1, $2, $3) RETURNING *', [
    randomUUID(), id, body.reason.trim(),
  ]);
  await db.query('UPDATE jobs SET dispute_open = true, version = version + 1 WHERE id = $1', [id]);
  return view(dispute);
}

export async function readDispute(db, actor, id) {
  const order = await job(db, id);
  party(order, actor);
  const row = await first(db, "SELECT * FROM disputes WHERE job_id = $1 AND status <> 'resolved'", [id]);
  check(row, 404, 'No active dispute');
  const proposal = await first(db, "SELECT * FROM partial_acceptance_proposals WHERE dispute_id = $1 AND status IN ('pending', 'accepted')", [row.id]);
  return {
    ...view(row), reason: row.reason,
    ...(proposal && { partialProposal: {
      id: proposal.id, acceptedAmount: money(proposal.accepted_tiyn), reason: proposal.reason,
    } }),
  };
}

export async function proposeResolution(db, actor, body, id) {
  const hint = await first(db, 'SELECT job_id FROM disputes WHERE id = $1', [id]);
  check(hint, 404, 'Dispute not found');
  const order = await job(db, hint.job_id);
  party(order, actor, 'specialist');
  state(order, 'handover');
  const row = await first(db, 'SELECT * FROM disputes WHERE id = $1', [id]);
  version(row, body.version);
  if (body.kind === 'partial_acceptance') {
    const estimate = await currentEstimate(db, order.id);
    const accepted = BigInt(body.amount?.amountTiyn ?? 0);
    check(row.status === 'open' && body.reason.trim() && accepted > 0n &&
      accepted < BigInt(estimate.total_tiyn), 409, 'Укажите часть согласованной суммы и основание');
    await db.query(`
      INSERT INTO partial_acceptance_proposals (id, dispute_id, specialist_id, accepted_tiyn, reason)
      VALUES ($1, $2, $3, $4, $5)
    `, [randomUUID(), id, actor.id, accepted, body.reason.trim()]);
    return view(await first(db, "UPDATE disputes SET status = 'awaiting_agreement', version = version + 1 WHERE id = $1 RETURNING *", [id]));
  }
  check(row.status === 'open' && body.kind === 'repair' && body.reason.trim() && !body.amount, 409, 'An open dispute and a repair proposal are required');
  const result = await first(db, `
    UPDATE disputes SET status = 'correction', repair_reason = $2, version = version + 1 WHERE id = $1 RETURNING *
  `, [id, body.reason.trim()]);
  await db.query("UPDATE jobs SET status = 'in_progress', version = version + 1 WHERE id = $1", [order.id]);
  return view(result);
}

export async function referReturn(db, actor, body, id) {
  const hint = await first(db, 'SELECT job_id FROM disputes WHERE id = $1', [id]);
  check(hint, 404, 'Dispute not found');
  const order = await job(db, hint.job_id);
  party(order, actor, 'specialist');
  state(order, 'handover');
  const row = await first(db, 'SELECT * FROM disputes WHERE id = $1', [id]);
  version(row, body.version);
  check(row.status === 'open' && body.reason.trim(), 409, 'An open dispute and a reason are required');
  return view(await first(db, `
    UPDATE disputes SET status = 'return_review', repair_reason = $2, version = version + 1
    WHERE id = $1 RETURNING *
  `, [id, body.reason.trim()]));
}


export async function declinePartial(db, actor, body, id) {
  const hint = await first(db, 'SELECT job_id FROM disputes WHERE id = $1', [id]);
  check(hint, 404, 'Претензия не найдена');
  const order = await job(db, hint.job_id);
  party(order, actor, 'customer');
  state(order, 'handover');
  const row = await first(db, 'SELECT * FROM disputes WHERE id = $1', [id]);
  version(row, body.version);
  check(row.status === 'awaiting_agreement', 409, 'Нет предложения к рассмотрению');
  await db.query("UPDATE partial_acceptance_proposals SET status = 'declined' WHERE dispute_id = $1 AND status = 'pending'", [id]);
  return view(await first(db, "UPDATE disputes SET status = 'open', version = version + 1 WHERE id = $1 RETURNING *", [id]));
}

export async function supportQueue(db, actor) {
  role(actor, 'support');
  const { rows } = await db.query(`
    SELECT d.id, d.version, d.status, d.reason, d.created_at, j.id AS job_id,
      p.id AS payment_id, r.reviewed_at,
      CASE WHEN d.status = 'return_review' AND e.id IS NOT NULL
        THEN e.total_tiyn - COALESCE(a.accepted_tiyn, 0) END AS refund_tiyn
    FROM disputes d
    JOIN jobs j ON j.id = d.job_id
    LEFT JOIN payments p ON p.job_id = j.id
    LEFT JOIN estimates e ON e.id = p.estimate_id
    LEFT JOIN acceptances a ON a.job_id = j.id
    LEFT JOIN refund_reviews r ON r.dispute_id = d.id
    WHERE d.status <> 'resolved'
    ORDER BY d.created_at, d.id LIMIT 100
  `);
  return { items: rows.map((row) => ({
    id: row.id, version: row.version, status: row.status, jobId: row.job_id,
    createdAt: row.created_at.toISOString(), reason: row.reason,
    reviewApproved: Boolean(row.reviewed_at),
    ...(row.payment_id && { paymentId: row.payment_id }),
    ...(row.refund_tiyn !== null && { refundAmount: money(row.refund_tiyn) }),
  })) };
}
