import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { currentEstimate, job, move, party, state } from './jobs.mjs';
import { money, requireCondition as check, reserveBankEvent, role, version } from './support.mjs';

function paymentView(row, entry) {
  return { id: row.id, provider: 'kaspi', orderId: row.job_id, amount: money(entry.total_tiyn), purpose: 'work', status: row.status };
}

export async function invoice(db, actor, body, id) {
  const row = await job(db, id);
  party(row, actor, 'customer');
  state(row, 'estimate_agreed');
  version(row, body.version);
  const entry = await currentEstimate(db, id);
  const existing = await first(db, 'SELECT * FROM payments WHERE job_id = $1', [id]);
  const payment = existing ?? await first(db, `
    INSERT INTO payments (id, job_id, estimate_id) VALUES ($1, $2, $3) RETURNING *
  `, [randomUUID(), id, entry.id]);
  return paymentView(payment, entry);
}

export async function readPayment(db, actor, id) {
  const payment = await first(db, 'SELECT * FROM payments WHERE id = $1', [id]);
  check(payment, 404, 'Invoice not found');
  const row = await job(db, payment.job_id, false);
  party(row, actor);
  return paymentView(payment, await currentEstimate(db, row.id));
}

export async function registerPaymentOperation(db, actor, body, id) {
  role(actor, 'finance_sender');
  const payment = await first(db, 'SELECT job_id FROM payments WHERE id = $1', [id]);
  check(payment, 404, 'Счёт не найден');
  const order = await job(db, payment.job_id);
  state(order, 'estimate_agreed');
  const operation = await first(db, `
    INSERT INTO payment_bank_operations (payment_id, operation_id, organization_id, registered_by)
    VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING RETURNING *
  `, [id, body.operationId, body.organizationId, actor.id]);
  check(operation, 409, 'Операция уже привязана к счёту');
  return { paymentId: id, operationId: operation.operation_id, organizationId: operation.organization_id };
}

export async function confirmPayment(db, actor, body, id) {
  role(actor, 'finance_reviewer');
  const payment = await first(db, 'SELECT * FROM payments WHERE id = $1', [id]);
  check(payment, 404, 'Invoice not found');
  const row = await job(db, payment.job_id);
  const entry = await currentEstimate(db, row.id);
  check(body.amount.amountTiyn === Number(entry.total_tiyn), 409, 'Bank amount differs from agreed total');
  const previous = await first(db, 'SELECT * FROM payment_events WHERE payment_id = $1', [id]);
  if (previous) {
    const operation = await first(db, 'SELECT * FROM payment_bank_operations WHERE payment_id = $1', [id]);
    check(previous.event_id === body.eventId &&
      (!operation || (operation.operation_id === body.operationId &&
        operation.organization_id === body.organizationId && body.bankStatus === 'Processed')),
    409, 'Счёт уже подтверждён другим событием');
    const current = await first(db, 'SELECT * FROM payments WHERE id = $1', [id]);
    return paymentView(current, entry);
  }
  state(row, 'estimate_agreed');
  const operation = await first(db, 'SELECT * FROM payment_bank_operations WHERE payment_id = $1', [id]);
  check(operation && operation.operation_id === body.operationId &&
    operation.organization_id === body.organizationId && operation.registered_by !== actor.id &&
    body.bankStatus === 'Processed', 409, 'Статус, операция и организация должны совпадать с банковской сверкой');
  await reserveBankEvent(db, body.eventId, 'work_payment');
  const event = await first(db, `
    INSERT INTO payment_events (event_id, payment_id, amount_tiyn) VALUES ($1, $2, $3)
    ON CONFLICT DO NOTHING RETURNING event_id
  `, [body.eventId, id, entry.total_tiyn]);
  check(event, 409, 'Duplicate bank event');
  await db.query('INSERT INTO payment_bank_reconciliations (event_id, payment_id, reviewer_id) VALUES ($1, $2, $3)', [
    event.event_id, id, actor.id,
  ]);
  await db.query("UPDATE payments SET status = 'paid' WHERE id = $1", [id]);
  await move(db, row.id, 'paid');
  return paymentView({ ...payment, status: 'paid' }, entry);
}

function payoutView(row, reference) {
  return {
    id: row.id, version: row.version, status: row.status, amount: money(row.amount_tiyn),
    ...(reference && { bankReferenceMasked: '…' + reference.slice(-4) }),
  };
}

export async function requestPayout(db, actor, body) {
  const row = await job(db, body.jobId);
  party(row, actor, 'specialist');
  state(row, 'accepted');
  check(!row.dispute_open, 409, 'Open dispute');
  version(row, body.jobVersion);
  const acceptance = await first(db, 'SELECT accepted_tiyn, commission_tiyn FROM acceptances WHERE job_id = $1', [row.id]);
  const result = await first(db, `
    INSERT INTO payouts (id, job_id, amount_tiyn) VALUES ($1, $2, $3)
    ON CONFLICT (job_id) DO NOTHING RETURNING *
  `, [randomUUID(), row.id, BigInt(acceptance.accepted_tiyn) - BigInt(acceptance.commission_tiyn)]);
  check(result, 409, 'Payout already requested');
  return payoutView(result);
}

async function payout(db, id, lock) {
  const hint = await first(db, 'SELECT job_id FROM payouts WHERE id = $1', [id]);
  check(hint, 404, 'Payout request not found');
  const order = await job(db, hint.job_id, lock);
  const row = await first(db, 'SELECT * FROM payouts WHERE id = $1' + (lock ? ' FOR UPDATE' : ''), [id]);
  return { row, order };
}

export async function readPayout(db, actor, id) {
  const { row, order } = await payout(db, id, false);
  if (!['finance_sender', 'finance_reviewer'].includes(actor.operator_role)) party(order, actor, 'specialist');
  const transfer = await first(db, 'SELECT bank_reference FROM synthetic_bank_transfers WHERE payout_id = $1', [id]);
  return payoutView(row, transfer?.bank_reference);
}

export async function recordTransfer(db, actor, body, id) {
  role(actor, 'finance_sender');
  const { row, order } = await payout(db, id, true);
  state(order, 'accepted');
  check(!order.dispute_open && row.status === 'requested', 409, 'Payout cannot be submitted');
  version(row, body.version);
  const transfer = await first(db, `
    INSERT INTO synthetic_bank_transfers (bank_reference, payout_id, amount_tiyn, sender_id)
    VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING RETURNING bank_reference
  `, [body.bankReference, id, row.amount_tiyn, actor.id]);
  check(transfer, 409, 'Bank reference already used');
  return payoutView(await first(db, `
    UPDATE payouts SET status = 'transfer_submitted', version = version + 1 WHERE id = $1 RETURNING *
  `, [id]), transfer.bank_reference);
}

export async function reconcile(db, actor, body, id) {
  role(actor, 'finance_reviewer');
  const { row, order } = await payout(db, id, true);
  state(order, 'accepted');
  check(!order.dispute_open && row.status === 'transfer_submitted', 409, 'Submitted payout required');
  version(row, body.version);
  const transfer = await first(db, 'SELECT * FROM synthetic_bank_transfers WHERE payout_id = $1', [id]);
  check(transfer?.bank_reference === body.bankReference && transfer.amount_tiyn === row.amount_tiyn &&
    transfer.sender_id !== actor.id && body.verificationEvidenceId === 'statement:' + transfer.bank_reference, 409, 'Independent statement does not match');
  await db.query('INSERT INTO payout_confirmations (payout_id, bank_reference, reviewer_id) VALUES ($1, $2, $3)', [
    id, transfer.bank_reference, actor.id,
  ]);
  return payoutView(await first(db, `
    UPDATE payouts SET status = 'confirmed', version = version + 1 WHERE id = $1 RETURNING *
  `, [id]), transfer.bank_reference);
}
