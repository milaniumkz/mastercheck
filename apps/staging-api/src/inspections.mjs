import { randomUUID } from 'node:crypto';
import { first } from './db.mjs';
import { currentEstimate, job, party, state } from './jobs.mjs';
import { money, requireCondition as check, reserveBankEvent, role, version } from './support.mjs';

function inspectionView(row) {
  return { id: row.id, version: row.version, status: row.status, paymentIntentId: row.invoice_id, slotId: row.slot_id };
}

function reportView(row) {
  return { id: row.id, version: row.version, result: row.result };
}

export async function quote(db, actor, id) {
  const order = await job(db, id);
  party(order, actor, 'customer');
  state(order, 'handover');
  const { rows } = await db.query(`
    SELECT date::text || '-1000Z' AS slot
    FROM generate_series(1, 5) day
    CROSS JOIN LATERAL (SELECT (now() AT TIME ZONE 'UTC')::date + day AS date) d
    WHERE NOT EXISTS (SELECT 1 FROM inspections WHERE status <> 'cancelled' AND slot_id = date::text || '-1000Z')
    ORDER BY date
  `);
  const row = await first(db, `
    INSERT INTO inspection_quotes VALUES ($1, $2, now() + interval '20 minutes', 500000, $3)
    RETURNING *
  `, [randomUUID(), id, rows.map(({slot}) => slot)]);
  return { id: row.id, price: money(row.amount_tiyn), availableSlotIds: row.slot_ids, expiresAt: row.expires_at.toISOString() };
}

export async function book(db, actor, body, id) {
  const order = await job(db, id);
  party(order, actor, 'customer');
  state(order, 'handover');
  version(order, body.jobVersion);
  const offer = await first(db, `
    SELECT * FROM inspection_quotes WHERE id = $1 AND job_id = $2 AND expires_at > now()
  `, [body.quoteId, id]);
  check(offer?.slot_ids.includes(body.slotId), 409, 'An active quote and valid slot are required');
  const estimate = await currentEstimate(db, id);
  const row = await first(db, `
    INSERT INTO inspections (id, job_id, quote_id, estimate_id, slot_id, invoice_id)
    VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT DO NOTHING RETURNING *
  `, [randomUUID(), id, offer.id, estimate.id, body.slotId, randomUUID()]);
  check(row, 409, 'Inspection or slot already booked');
  return inspectionView(row);
}

async function findInspection(db, id) {
  const row = await first(db, 'SELECT * FROM inspections WHERE id = $1', [id]);
  check(row, 404, 'Inspection not found');
  return row;
}

export async function readInspection(db, actor, id) {
  const order = await job(db, id);
  party(order, actor);
  const row = await first(db, "SELECT * FROM inspections WHERE job_id = $1 AND status <> 'cancelled'", [id]);
  if (!row) {
    const settled = await first(db, `
      SELECT r.*, i.invoice_id FROM inspection_refunds r JOIN inspections i ON i.id = r.inspection_id
      WHERE i.job_id = $1 AND r.status = 'confirmed' ORDER BY r.confirmed_at DESC LIMIT 1
    `, [id]);
    return settled ? { lastRefund: inspectionRefundView(settled, settled) } : {};
  }
  const report = await first(db, `
    SELECT inspection_reports.*, order_photos.id AS photo_id FROM inspection_reports
    LEFT JOIN order_photos ON order_photos.report_id = inspection_reports.id
    WHERE inspection_id = $1
  `, [row.id]);
  const refund = await first(db, 'SELECT * FROM inspection_refunds WHERE inspection_id = $1', [row.id]);
  return {
    ...inspectionView(row),
    ...(report && { report: {
      ...reportView(report),
      summary: report.contents.summary,
      checklist: report.contents.checklist ?? [],
      photoId: report.photo_id,
    } }),
    ...(refund && { refund: inspectionRefundView(refund, row) }),
  };
}

export async function rescheduleInspection(db, actor, body, id) {
  const hint = await findInspection(db, id);
  const order = await job(db, hint.job_id);
  party(order, actor, 'customer');
  state(order, 'handover');
  const row = await findInspection(db, id);
  version(row, body.version);
  check(['reserved', 'paid'].includes(row.status), 409, 'Перенос доступен до назначения проверяющего');
  const offer = await first(db, 'SELECT * FROM inspection_quotes WHERE id = $1 AND job_id = $2 AND expires_at > now()', [body.quoteId, order.id]);
  check(offer?.slot_ids.includes(body.slotId) && row.slot_id !== body.slotId, 409, 'Время нужно выбрать из действующего предложения');
  let moved;
  try {
    moved = await first(db, 'UPDATE inspections SET slot_id = $2, version = version + 1 WHERE id = $1 RETURNING *', [id, body.slotId]);
  } catch (error) {
    if (error.constraint === 'inspections_active_slot') {
      check(false, 409, 'Это время уже занято');
    }
    throw error;
  }
  await db.query('INSERT INTO inspection_schedule_events (id, inspection_id, actor_id, previous_slot, next_slot) VALUES ($1, $2, $3, $4, $5)', [
    randomUUID(), id, actor.id, row.slot_id, moved.slot_id,
  ]);
  return inspectionView(moved);
}

export async function cancelInspection(db, actor, body, id) {
  const hint = await findInspection(db, id);
  const order = await job(db, hint.job_id);
  party(order, actor, 'customer');
  const row = await findInspection(db, id);
  version(row, body.version);
  check(['reserved', 'paid'].includes(row.status), 409, 'Отмена доступна до назначения проверяющего');
  if (row.status === 'paid') {
    const paid = await first(db, 'SELECT amount_tiyn FROM inspection_payment_events WHERE inspection_id = $1', [id]);
    const refund = await first(db, `
      INSERT INTO inspection_refunds (id, inspection_id, amount_tiyn, requested_by)
      VALUES ($1, $2, $3, $4) RETURNING *
    `, [randomUUID(), id, paid.amount_tiyn, actor.id]);
    const pending = await first(db, "UPDATE inspections SET status = 'cancellation_pending', version = version + 1 WHERE id = $1 RETURNING *", [id]);
    return { ...inspectionView(pending), refund: inspectionRefundView(refund, pending) };
  }
  const cancelled = await first(db, "UPDATE inspections SET status = 'cancelled', version = version + 1 WHERE id = $1 RETURNING *", [id]);
  await db.query('INSERT INTO inspection_schedule_events (id, inspection_id, actor_id, previous_slot) VALUES ($1, $2, $3, $4)', [
    randomUUID(), id, actor.id, row.slot_id,
  ]);
  return inspectionView(cancelled);
}

function inspectionRefundView(refund, visit) {
  return { id: refund.id, status: refund.status, amount: money(refund.amount_tiyn), invoiceId: visit.invoice_id };
}

async function lockInspectionRefund(db, id) {
  const hint = await first(db, `
    SELECT i.job_id, i.id FROM inspection_refunds r JOIN inspections i ON i.id = r.inspection_id WHERE r.id = $1
  `, [id]);
  check(hint, 404, 'Возврат за выезд не найден');
  await job(db, hint.job_id);
  return {
    visit: await findInspection(db, hint.id),
    refund: await first(db, 'SELECT * FROM inspection_refunds WHERE id = $1', [id]),
  };
}

export async function registerInspectionRefund(db, actor, body, id) {
  role(actor, 'finance_sender');
  const { visit, refund } = await lockInspectionRefund(db, id);
  check(visit.status === 'cancellation_pending' && refund.status === 'requested' &&
    body.invoiceId === visit.invoice_id && BigInt(body.amount.amountTiyn) === BigInt(refund.amount_tiyn),
  409, 'Укажите исходный счёт выезда и точную сумму возврата');
  const registered = await first(db, `
    UPDATE inspection_refunds SET status = 'return_pending', registered_by = $2 WHERE id = $1 RETURNING *
  `, [id, actor.id]);
  return inspectionRefundView(registered, visit);
}

export async function reconcileInspectionRefund(db, actor, body, id) {
  role(actor, 'finance_reviewer');
  const { visit, refund } = await lockInspectionRefund(db, id);
  check(refund.registered_by && refund.registered_by !== actor.id && body.invoiceId === visit.invoice_id &&
    BigInt(body.amount.amountTiyn) === BigInt(refund.amount_tiyn), 409, 'Выписка не совпадает с возвратом за выезд');
  if (refund.status === 'confirmed') {
    check(refund.event_id === body.eventId, 409, 'Возврат уже сверен по другому событию');
    return inspectionRefundView(refund, visit);
  }
  check(visit.status === 'cancellation_pending' && refund.status === 'return_pending', 409, 'Возврат ещё не зарегистрирован');
  await reserveBankEvent(db, body.eventId, 'inspection_refund');
  const confirmed = await first(db, `
    UPDATE inspection_refunds SET status = 'confirmed', confirmed_by = $2, event_id = $3, confirmed_at = now()
    WHERE id = $1 RETURNING *
  `, [id, actor.id, body.eventId]);
  await db.query("UPDATE inspections SET status = 'cancelled', version = version + 1 WHERE id = $1", [visit.id]);
  await db.query('INSERT INTO inspection_schedule_events (id, inspection_id, actor_id, previous_slot) VALUES ($1, $2, $3, $4)', [
    randomUUID(), visit.id, actor.id, visit.slot_id,
  ]);
  return inspectionRefundView(confirmed, visit);
}

export async function confirmInspectionPayment(db, actor, body, id) {
  role(actor, 'finance_reviewer');
  const hint = await findInspection(db, id);
  await job(db, hint.job_id);
  const row = await findInspection(db, id);
  const offer = await first(db, 'SELECT amount_tiyn FROM inspection_quotes WHERE id = $1', [row.quote_id]);
  check(row.invoice_id === body.invoiceId && Number(offer.amount_tiyn) === body.amount.amountTiyn, 409, 'Inspection invoice and amount must match');
  const previous = await first(db, 'SELECT id FROM inspection_payment_events WHERE inspection_id = $1', [id]);
  if (previous) {
    check(previous.id === body.eventId, 409, 'Inspection payment already confirmed');
    return inspectionView(row);
  }
  check(row.status === 'reserved', 409, 'Счёт выезда недоступен для подтверждения. Проверьте поступление вручную');
  await reserveBankEvent(db, body.eventId, 'inspection_payment');
  const event = await first(db, `
    INSERT INTO inspection_payment_events (id, inspection_id, amount_tiyn) VALUES ($1, $2, $3)
    ON CONFLICT DO NOTHING RETURNING id
  `, [body.eventId, id, offer.amount_tiyn]);
  check(event, 409, 'Duplicate inspection payment event');
  return inspectionView(await first(db, "UPDATE inspections SET status = 'paid', version = version + 1 WHERE id = $1 RETURNING *", [id]));
}

export async function assignInspection(db, actor, body, id) {
  role(actor, 'inspector');
  const hint = await findInspection(db, id);
  await job(db, hint.job_id);
  const row = await findInspection(db, id);
  version(row, body.version);
  check(row.status === 'paid', 409, 'Paid inspection required');
  return inspectionView(await first(db, `
    UPDATE inspections SET status = 'assigned', inspector_id = $2, version = version + 1 WHERE id = $1 RETURNING *
  `, [id, actor.id]));
}

export async function submitReport(db, actor, body, id) {
  role(actor, 'inspector');
  const hint = await findInspection(db, id);
  const order = await job(db, hint.job_id);
  state(order, 'handover');
  const row = await findInspection(db, id);
  check(row.inspector_id === actor.id && row.status === 'assigned', 403, 'Assigned inspector required');
  version(row, body.inspectionVersion);
  check(body.summary?.trim() && body.checklist.length > 0 && !body.evidenceIds.length, 400, 'Checklist and summary required');
  const result = body.checklist.some((item) => item.result === 'fail') ? 'nonconformance_act' : 'report';
  const report = await first(db, `
    INSERT INTO inspection_reports (id, inspection_id, submitted_by, result, contents)
    VALUES ($1, $2, $3, $4, $5) RETURNING *
  `, [randomUUID(), id, actor.id, result, JSON.stringify(body)]);
  await db.query("UPDATE inspections SET status = 'completed', version = version + 1 WHERE id = $1", [id]);
  if (result === 'nonconformance_act' && !order.dispute_open) {
    await db.query('INSERT INTO disputes (id, job_id, reason) VALUES ($1, $2, $3)', [randomUUID(), order.id, body.summary.trim()]);
    await db.query('UPDATE jobs SET dispute_open = true, version = version + 1 WHERE id = $1', [order.id]);
  }
  return reportView(report);
}

export async function readReport(db, actor, id) {
  const report = await first(db, `
    SELECT inspection_reports.*, inspections.job_id FROM inspection_reports
    JOIN inspections ON inspections.id = inspection_reports.inspection_id WHERE inspection_reports.id = $1
  `, [id]);
  check(report, 404, 'Report not found');
  const order = await job(db, report.job_id);
  if (report.submitted_by !== actor.id) party(order, actor);
  return reportView(report);
}
