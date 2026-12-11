import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { currentEstimate, job, move, state } from './jobs.mjs';
import { money, requireCondition as check, reserveBankEvent, role, version } from './support.mjs';

function view(row) {
  return { id: row.id, status: row.status, amount: money(row.amount_tiyn), paymentId: row.payment_id };
}

export async function approveReturn(db, actor, body, id) {
  role(actor, 'support');
  const hint = await first(db, 'SELECT job_id FROM disputes WHERE id = $1', [id]);
  check(hint, 404, 'Dispute not found');
  const order = await job(db, hint.job_id);
  state(order, 'handover');
  const dispute = await first(db, 'SELECT * FROM disputes WHERE id = $1', [id]);
  version(dispute, body.version);
  check(order.dispute_open && dispute.status === 'return_review' && body.reason.trim(), 409, 'Referred dispute and a review reason required');
  const review = await first(db, `
    INSERT INTO refund_reviews (dispute_id, reviewer_id, reason) VALUES ($1, $2, $3)
    ON CONFLICT DO NOTHING RETURNING dispute_id
  `, [id, actor.id, body.reason.trim()]);
  check(review, 409, 'Return review already recorded');
  await db.query('UPDATE disputes SET version = version + 1 WHERE id = $1', [id]);
  return { id, version: dispute.version + 1, status: dispute.status, paymentBlocked: true };
}

export async function requestRefund(db, actor, body) {
  role(actor, 'finance_sender');
  const payment = await first(db, 'SELECT job_id FROM payments WHERE id = $1', [body.paymentId]);
  check(payment, 404, 'Payment not found');
  const order = await job(db, payment.job_id);
  state(order, 'handover');
  const dispute = await first(db, 'SELECT * FROM disputes WHERE id = $1 AND job_id = $2', [body.disputeResolutionId, order.id]);
  const entry = await currentEstimate(db, order.id);
  const paid = await first(db, "SELECT id FROM payments WHERE id = $1 AND status = 'paid'", [body.paymentId]);
  const approved = await first(db, 'SELECT dispute_id FROM refund_reviews WHERE dispute_id = $1', [body.disputeResolutionId]);
  const partial = await first(db, "SELECT accepted_tiyn FROM partial_acceptance_proposals WHERE dispute_id = $1 AND status = 'accepted'", [body.disputeResolutionId]);
  const expected = BigInt(entry.total_tiyn) - BigInt(partial?.accepted_tiyn ?? 0);
  check(order.dispute_open && dispute?.status === 'return_review' && approved && paid && body.reason.trim() &&
    BigInt(body.amount.amountTiyn) === expected, 409, 'Сумма возврата должна совпасть с итогом согласованного разбора');
  const refund = await first(db, `
    INSERT INTO refunds (id, payment_id, dispute_id, requested_by, amount_tiyn, reason, status)
    VALUES ($1, $2, $3, $4, $5, $6, 'return_pending') RETURNING *
  `, [randomUUID(), body.paymentId, dispute.id, actor.id, expected, body.reason.trim()]);
  await db.query("UPDATE payments SET status = 'return_pending' WHERE id = $1", [body.paymentId]);
  return view(refund);
}

export async function confirmRefund(db, actor, body, id) {
  role(actor, 'finance_reviewer');
  const hint = await first(db, 'SELECT job_id FROM refunds JOIN payments ON payments.id = refunds.payment_id WHERE refunds.id = $1', [id]);
  check(hint, 404, 'Refund not found');
  const order = await job(db, hint.job_id);
  const refund = await first(db, 'SELECT * FROM refunds WHERE id = $1', [id]);
  check(refund.requested_by !== actor.id && refund.payment_id === body.paymentId &&
    BigInt(body.amount.amountTiyn) === BigInt(refund.amount_tiyn), 409, 'Statement does not match the original payment and amount');
  const previous = await first(db, 'SELECT id FROM refund_events WHERE refund_id = $1', [id]);
  if (previous) {
    check(previous.id === body.eventId, 409, 'Refund already confirmed');
    return view(refund);
  }
  state(order, 'handover');
  await reserveBankEvent(db, body.eventId, 'work_refund');
  const event = await first(db, `
    INSERT INTO refund_events (id, refund_id, confirmed_by, amount_tiyn) VALUES ($1, $2, $3, $4)
    ON CONFLICT DO NOTHING RETURNING id
  `, [body.eventId, id, actor.id, refund.amount_tiyn]);
  check(event, 409, 'Duplicate bank event');
  const partial = await first(db, "SELECT id FROM partial_acceptance_proposals WHERE dispute_id = $1 AND status = 'accepted'", [refund.dispute_id]);
  await db.query('UPDATE payments SET status = $2 WHERE id = $1', [
    refund.payment_id, partial ? 'partially_refunded' : 'refunded',
  ]);
  await db.query("UPDATE disputes SET status = 'resolved', version = version + 1 WHERE id = $1", [refund.dispute_id]);
  await db.query('UPDATE jobs SET dispute_open = false WHERE id = $1', [order.id]);
  await move(db, order.id, partial ? 'accepted' : 'cancelled');
  return view(await first(db, "UPDATE refunds SET status = 'confirmed' WHERE id = $1 RETURNING *", [id]));
}
