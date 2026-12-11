import { randomBytes, randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import pg from 'pg';
import sharp from 'sharp';

test('approved specialist, correction, explicit acceptance, independently reconciled payout and original-payment refund', async (t) => {
  const administration = new pg.Client({ connectionString: process.env.DATABASE_URL });
  const schema = 'test_' + randomUUID().replaceAll('-', '');
  await administration.connect();
  t.after(async () => {
    await administration.query('DROP SCHEMA IF EXISTS ' + schema + ' CASCADE');
    await administration.end();
  });
  await administration.query('CREATE SCHEMA ' + schema);
  const url = new URL(process.env.DATABASE_URL);
  url.searchParams.set('options', '-c search_path=' + schema);
  process.env.DATABASE_URL = url.href;

  const { createApp } = await import('../src/app.mjs');
  const { pool } = await import('../src/db.mjs');
  const { migrate } = await import('../src/migrations.mjs');
  await migrate();
  await migrate();
  const app = await createApp();
  await app.listen(0, '127.0.0.1');
  t.after(async () => {
    await app.close();
    await pool.end();
  });
  const base = await app.getUrl();

  async function request(path, { body, method = body === undefined ? 'GET' : 'POST', token, status = method === 'POST' ? 201 : 200, key = randomUUID() } = {}) {
    const response = await fetch(base + path, {
      method,
      headers: {
        'idempotency-key': key,
        ...(body !== undefined && { 'content-type': 'application/json' }),
        ...(token && { authorization: 'Bearer ' + token }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const result = await response.json();
    assert.equal(response.status, status, JSON.stringify(result));
    return result;
  }

  async function signIn(phone) {
    const { challengeId } = await request('/auth/otp/challenges', {
      body: { phone, channel: 'whatsapp', locale: 'ru', consentVersion: 'stage-1' },
    });
    const path = '/auth/otp/verify';
    await request(path, { body: { challengeId, code: '000000' }, status: 401 });
    const { accessToken } = await request(path, { body: { challengeId, code: '246810' }, status: 200 });
    await request(path, { body: { challengeId, code: '246810' }, status: 401 });
    return accessToken;
  }

  const [customer, specialist, moderator, sender, reviewer, inspector, support] = await Promise.all(
    ['01', '02', '03', '04', '05', '06', '07'].map((suffix) => signIn('+700000000' + suffix)),
  );
  await request('/staging/desk-summary', { token: customer, status: 403 });
  const reviewerSummary = await request('/staging/desk-summary', { token: reviewer });
  assert.deepEqual(reviewerSummary.metrics.map(item => item.label), [
    'Счета на сверке', 'Переводы на сверке', 'Возвраты на сверке',
  ]);
  const moderatorSummary = await request('/staging/desk-summary', { token: moderator });
  assert.equal(moderatorSummary.metrics[0].label, 'Анкеты на проверке');
  assert.equal(moderatorSummary.commissionRateBps, 1200);
  const { groups } = await request('/catalog/services');
  const ids = groups.flatMap(({ services }) => services.map(({ id }) => id));
  assert.equal(new Set(ids).size, ids.length);
  for (const id of ['assembly', 'cabinet-furniture', 'upholstered-furniture', 'leaks', 'wiring', 'wall-tiles', 'brickwork']) assert.ok(ids.includes(id));
  const appPath = '/me/specialist-application';
  assert.deepEqual(await request('/me/roles', { token: specialist }), { customer: true, specialist: 'none' });
  let application = await request(appPath, { token: specialist });
  await request(appPath + '/submissions', { token: specialist, body: { version: application.version }, status: 409 });
  await request(appPath + '/identity-checks', {
    token: specialist, body: { version: application.version, documentType: 'identity_card', consentVersion: 'stage-1' },
  });
  application = await request(appPath, { token: specialist });
  application = await request(appPath + '/steps/works', {
    token: specialist, method: 'PATCH', body: { version: application.version, workIds: ['assembly', 'cabinet-furniture'] },
  });
  application = await request(appPath + '/steps/portfolio', {
    token: specialist, method: 'PATCH',
    body: { version: application.version, portfolio: [
      { title: 'Учебная сборка', description: 'Сборка шкафа', categoryId: 'assembly' },
      { title: 'Корпусная мебель', description: 'Изготовление шкафа', categoryId: 'cabinet-furniture' },
    ] },
  });
  application = await request(appPath + '/submissions', { token: specialist, body: { version: application.version } });
  const changesPath = '/staging/applications/' + application.id + '/changes';
  const feedback = { version: application.version, reason: 'Уточните опыт изготовления мебели' };
  await request(changesPath, { token: specialist, body: feedback, status: 403 });
  const changes = await request(changesPath, { token: moderator, body: feedback });
  assert.equal(changes.status, 'changes');
  assert.deepEqual(changes.requestedChanges, [feedback.reason]);
  application = await request(appPath + '/submissions', { token: specialist, body: { version: changes.version } });
  assert.deepEqual(application.requestedChanges, []);
  const approval = '/staging/applications/' + application.id + '/approval';
  const approvalBody = { version: application.version, categoryId: 'assembly' };
  await request(approval, { token: specialist, body: approvalBody, status: 403 });
  const partiallyApproved = await request(approval, { token: moderator, body: approvalBody });
  const { specialistId } = partiallyApproved;
  assert.equal(partiallyApproved.status, 'review');
  const catalogJob = await request('/jobs', { token: customer, body: {
    cityId: 'pavlodar', addressId: 'synthetic-address', categoryId: 'cabinet-furniture',
    summary: 'Изготовление шкафа', scope: 'Учебная заявка',
  } });
  const assignment = '/staging/jobs/' + catalogJob.id + '/assignment';
  const denied = await request(assignment, { token: customer, body: { version: catalogJob.version, specialistId }, status: 409 });
  assert.equal(denied.message, 'Мастер ещё не одобрен для этой услуги');
  await request(approval, { token: moderator, body: { version: partiallyApproved.version, categoryId: 'assembly' }, status: 409 });
  const approved = await request(approval, { token: moderator, body: { version: partiallyApproved.version, categoryId: 'cabinet-furniture' } });
  assert.equal(approved.status, 'approved');
  assert.deepEqual(await request('/me/roles', { token: specialist }), { customer: true, specialist: 'approved' });
  const expanded = await request('/staging/application/expansion', { token: specialist, body: { version: approved.version } });
  assert.equal(expanded.status, 'draft');
  assert.equal((await request(assignment, { token: customer, body: { version: catalogJob.version, specialistId } })).status, 'assigned');

  const details = { cityId: 'pavlodar', categoryId: 'assembly', addressId: 'synthetic-address', summary: 'Сборка шкафа', scope: 'Учебная заявка' };
  const key = randomUUID();
  const [order, duplicate] = await Promise.all([
    request('/jobs', { token: customer, body: details, key }),
    request('/jobs', { token: customer, body: details, key }),
  ]);
  assert.deepEqual(order, duplicate);
  await request('/jobs', { token: customer, body: { ...details, scope: 'Другая заявка' }, key, status: 409 });
  const jobPath = '/jobs/' + order.id;
  const stagingJob = '/staging' + jobPath;
  await request(jobPath, { token: reviewer, status: 403 });
  const assigned = await request(stagingJob + '/assignment', { token: customer, body: { version: order.version, specialistId } });
  const specialistPath = stagingJob + '/specialist';
  await request(specialistPath, { token: reviewer, status: 403 });
  const specialistProfile = await request(specialistPath, { token: customer });
  assert.deepEqual(Object.keys(specialistProfile).sort(), ['approved', 'portfolio', 'service']);
  assert.equal(specialistProfile.approved, true);
  assert.ok(specialistProfile.portfolio.every(item => item.categoryId === 'assembly'));
  const chatPath = stagingJob + '/chat';
  const chatKey = randomUUID();
  await request(chatPath, { token: reviewer, status: 403 });
  await request(chatPath, { token: reviewer, body: { text: 'Blocked' }, status: 403 });
  const sentChat = await request(chatPath, { token: customer, key: chatKey, body: { text: 'Синтетическое сообщение' } });
  assert.deepEqual(await request(chatPath, { token: customer, key: chatKey, body: { text: 'Синтетическое сообщение' } }), sentChat);
  const readChat = await request(chatPath, { token: specialist });
  assert.equal(readChat.messages.length, 1);
  assert.equal(readChat.messages[0].text, 'Синтетическое сообщение');
  assert.equal(readChat.messages[0].mine, false);
  const amount = { currency: 'KZT', amountTiyn: 4_000_000 };
  const agreed = await request(jobPath + '/estimates', {
    token: specialist, body: { jobVersion: assigned.version, works: [{ title: 'Сборка', amount, acceptanceCriteria: 'Шкаф собран' }] },
  });
  assert.equal(agreed.works[0].acceptanceCriteria, 'Шкаф собран');
  const consent = '/estimates/' + agreed.id + '/consents';
  await request(consent, { token: specialist, body: { version: agreed.version } });
  let job = await request(jobPath, { token: customer });
  assert.equal(job.status, 'assigned');
  await request(jobPath + '/payment-intents', { token: customer, body: { version: job.version }, status: 409 });
  await request(consent, { token: customer, body: { version: agreed.version } });
  job = await request(jobPath, { token: customer });
  assert.equal(job.status, 'estimate_agreed');
  const payment = await request(jobPath + '/payment-intents', { token: customer, body: { version: job.version } });
  assert.deepEqual(payment.amount, amount);
  assert.equal(payment.status, 'pending');
  await request(stagingJob + '/work-start', { token: specialist, body: { version: job.version }, status: 409 });
  const paymentPath = '/staging/payments/' + payment.id;
  const paymentEvent = paymentPath + '/statement-events';
  const operation = { operationId: 'DEMO-ORDER-001', organizationId: 'DEMO-MASTERCHECK' };
  const eventId = randomUUID();
  const statement = { ...operation, eventId, amount, bankStatus: 'Processed' };
  await request(paymentEvent, { token: reviewer, body: statement, status: 409 });
  await request(paymentPath + '/bank-operation', { token: reviewer, body: operation, status: 403 });
  await request(paymentPath + '/bank-operation', { token: sender, body: operation });
  await request(paymentEvent, { token: reviewer, body: { ...statement, amount: { ...amount, amountTiyn: 1 } }, status: 409 });
  await request(paymentEvent, { token: reviewer, body: { ...statement, bankStatus: 'Created' }, status: 409 });
  await request(paymentEvent, { token: reviewer, body: { ...statement, organizationId: 'DEMO-OTHER' }, status: 409 });
  await request(paymentEvent, { token: reviewer, body: { ...statement, operationId: 'DEMO-WRONG-001' }, status: 409 });
  const paid = await request(paymentEvent, { token: reviewer, body: statement });
  assert.equal(paid.status, 'paid');
  assert.deepEqual(await request(paymentEvent, { token: reviewer, body: statement }), paid);
  job = await request(jobPath, { token: specialist });
  job = await request(stagingJob + '/work-start', { token: specialist, body: { version: job.version } });
  job = await request(jobPath + '/handovers', { token: specialist, body: { jobVersion: job.version, note: 'Сборка завершена' } });
  await request('/payout-requests', { token: specialist, body: { jobId: order.id, jobVersion: job.version }, status: 409 });
  const quote = await request('/inspection-quotes?jobId=' + job.id, { token: customer });
  const firstVisit = await request(jobPath + '/inspections', {
    token: customer, body: { jobVersion: job.version, quoteId: quote.id, slotId: quote.availableSlotIds[0] },
  });
  const firstVisitPath = '/staging/inspections/' + firstVisit.id;
  const moved = await request(firstVisitPath + '/reschedule', {
    token: customer, body: { version: firstVisit.version, quoteId: quote.id, slotId: quote.availableSlotIds[1] },
  });
  assert.equal(moved.paymentIntentId, firstVisit.paymentIntentId);
  assert.equal(moved.slotId, quote.availableSlotIds[1]);
  await request(firstVisitPath + '/cancellation', { token: customer, body: { version: firstVisit.version }, status: 409 });
  const cancelled = await request(firstVisitPath + '/cancellation', { token: customer, body: { version: moved.version } });
  assert.equal(cancelled.status, 'cancelled');
  await request(firstVisitPath + '/statement-events', { token: reviewer, status: 409, body: {
    eventId: randomUUID(), invoiceId: firstVisit.paymentIntentId, amount: quote.price,
  } });
  const paidQuote = await request('/inspection-quotes?jobId=' + job.id, { token: customer });
  const paidVisit = await request(jobPath + '/inspections', {
    token: customer, body: { jobVersion: job.version, quoteId: paidQuote.id, slotId: paidQuote.availableSlotIds[0] },
  });
  const paidVisitPath = '/staging/inspections/' + paidVisit.id;
  const paidVisitStatement = { eventId: randomUUID(), invoiceId: paidVisit.paymentIntentId, amount: paidQuote.price };
  const paidVisitResult = await request(paidVisitPath + '/statement-events', { token: reviewer, body: paidVisitStatement });
  const cancellation = await request(paidVisitPath + '/cancellation', { token: customer, body: { version: paidVisitResult.version } });
  assert.equal(cancellation.status, 'cancellation_pending');
  await request(paidVisitPath + '/assignment', { token: inspector, status: 409, body: { version: cancellation.version } });
  const inspectionRefund = '/staging/inspection-refunds/' + cancellation.refund.id;
  const inspectionRefundBody = { invoiceId: paidVisit.paymentIntentId, amount: paidQuote.price };
  const returnStatement = { ...inspectionRefundBody, eventId: randomUUID() };
  await request(inspectionRefund + '/statement-events', { token: reviewer, body: returnStatement, status: 409 });
  await request(inspectionRefund + '/register', { token: sender, body: inspectionRefundBody });
  await request(inspectionRefund + '/statement-events', { token: reviewer, body: { ...returnStatement, eventId: paidVisitStatement.eventId }, status: 409 });
  const returnedVisit = await request(inspectionRefund + '/statement-events', { token: reviewer, body: returnStatement });
  assert.equal(returnedVisit.status, 'confirmed');
  assert.deepEqual((await request(stagingJob + '/inspection', { token: customer })).lastRefund, returnedVisit);
  const replacement = await request('/inspection-quotes?jobId=' + job.id, { token: customer });
  const visit = await request(jobPath + '/inspections', {
    token: customer, body: { jobVersion: job.version, quoteId: replacement.id, slotId: replacement.availableSlotIds[0] },
  });
  const visitPath = '/staging/inspections/' + visit.id;
  await request(visitPath + '/assignment', { token: inspector, body: { version: visit.version }, status: 409 });
  const event = { eventId: randomUUID(), invoiceId: visit.paymentIntentId, amount: quote.price };
  await request(visitPath + '/statement-events', { token: reviewer, body: { ...event, amount }, status: 409 });
  await request(visitPath + '/statement-events', { token: reviewer, body: { ...event, eventId }, status: 409 });
  const funded = await request(visitPath + '/statement-events', { token: reviewer, body: event });
  const assignedVisit = await request(visitPath + '/assignment', { token: inspector, body: { version: funded.version } });
  const report = await request('/inspections/' + visit.id + '/reports', {
    token: inspector, body: {
      inspectionVersion: assignedVisit.version, checklist: [{ lineId: 'assembly-check', result: 'pass', note: 'Проверено' }],
      evidenceIds: [], summary: 'Отдельный выезд завершён',
    },
  });
  assert.equal(report.result, 'report');
  assert.equal((await request(jobPath, { token: customer })).status, 'handover');
  assert.equal((await request('/payments/' + payment.id, { token: customer })).amount.amountTiyn, amount.amountTiyn);
  const dispute = await request(jobPath + '/disputes', {
    token: customer, body: { jobVersion: job.version, reason: 'Исправить крепление' },
  });
  const evidencePath = '/staging/disputes/' + dispute.id + '/evidence';
  const photo = await sharp(randomBytes(256 * 180 * 3), {
    raw: { width: 256, height: 180, channels: 3 },
  }).png().withMetadata().toBuffer();
  assert.ok(photo.length > 100 * 1024);
  const evidenceBody = { imageBase64: photo.toString('base64') };
  await request(evidencePath, { token: specialist, body: evidenceBody, status: 403 });
  await request(evidencePath, { token: customer, body: { imageBase64: 'bm90IGFuIGltYWdl' }, status: 400 });
  const uploaded = await request(evidencePath, { token: customer, body: evidenceBody });
  assert.equal((await request(evidencePath, { token: customer, body: evidenceBody })).id, uploaded.id);
  assert.deepEqual((await request(evidencePath, { token: support })).items.map((item) => item.id), [uploaded.id]);
  const evidenceUrl = '/staging/evidence/' + uploaded.id;
  await request(evidenceUrl, { token: moderator, status: 403 });
  await request(evidenceUrl, { token: reviewer, status: 403 });
  const downloadedEvidence = await request(evidenceUrl, { token: specialist });
  assert.equal(downloadedEvidence.contentType, 'image/jpeg');
  const decodedPhoto = await sharp(Buffer.from(downloadedEvidence.imageBase64, 'base64')).metadata();
  assert.equal(decodedPhoto.format, 'jpeg');
  assert.equal(decodedPhoto.exif, undefined);
  job = await request(jobPath, { token: customer });
  assert.equal(job.disputeOpen, true);
  await request(jobPath + '/acceptances', { token: customer, status: 409, body: {
    jobVersion: job.version, estimateId: agreed.id, estimateVersion: agreed.version, acceptedAmount: amount, confirmed: true,
  } });
  await request('/disputes/' + dispute.id + '/proposals', {
    token: specialist, body: { version: dispute.version, kind: 'repair', reason: 'Исправлю крепление' },
  });
  job = await request(jobPath, { token: specialist });
  job = await request(jobPath + '/handovers', { token: specialist, body: { jobVersion: job.version, note: 'Крепление исправлено' } });
  assert.equal(job.disputeOpen, false);
  await request(evidencePath, { token: customer, body: evidenceBody, status: 409 });
  assert.equal((await request(evidenceUrl, { token: support })).contentType, 'image/jpeg');
  const acceptance = {
    jobVersion: job.version, estimateId: agreed.id, estimateVersion: agreed.version, acceptedAmount: amount, confirmed: true,
  };
  await request(jobPath + '/acceptances', { token: specialist, body: acceptance, status: 403 });
  job = await request(jobPath + '/acceptances', { token: customer, body: acceptance });
  assert.equal(job.status, 'accepted');
  const payout = await request('/payout-requests', { token: specialist, body: { jobId: order.id, jobVersion: job.version } });
  assert.deepEqual(payout.amount, { currency: 'KZT', amountTiyn: 3_520_000 });
  await request('/payout-requests', { token: specialist, body: { jobId: order.id, jobVersion: job.version }, status: 409 });

  const bankReference = 'DEMO-48207';
  const submitted = await request('/staging/payouts/' + payout.id + '/statement-entries', {
    token: sender, body: { version: payout.version, bankReference },
  });
  const confirmation = '/admin/payout-requests/' + payout.id + '/confirmations';
  const trace = { version: submitted.version, bankReference, verificationEvidenceId: 'statement:' + bankReference };
  await request(confirmation, { token: sender, body: trace, status: 403 });
  await request(confirmation, { token: reviewer, body: { ...trace, verificationEvidenceId: 'statement:wrong' }, status: 409 });
  const reconciled = await request(confirmation, { token: reviewer, body: trace });
  assert.equal(reconciled.status, 'confirmed');
  assert.deepEqual(await request('/payout-requests/' + payout.id, { token: specialist }), reconciled);
  for (const partial of [false, true]) {
    const second = await request('/jobs', { token: customer, body: details });
    const secondPath = '/jobs/' + second.id;
    const secondStage = '/staging' + secondPath;
    const secondAssigned = await request(secondStage + '/assignment', {
      token: customer, body: { version: second.version, specialistId },
    });
    const secondEstimate = await request(secondPath + '/estimates', {
      token: specialist, body: { jobVersion: secondAssigned.version, works: [{ title: 'Сборка', amount, acceptanceCriteria: 'Шкаф собран' }] },
    });
    for (const token of [specialist, customer]) {
      await request('/estimates/' + secondEstimate.id + '/consents', { token, body: { version: secondEstimate.version } });
    }
    let returnedJob = await request(secondPath, { token: customer });
    const original = await request(secondPath + '/payment-intents', { token: customer, body: { version: returnedJob.version } });
    const originalPath = '/staging/payments/' + original.id;
    await request(originalPath + '/bank-operation', { token: sender, body: operation, status: 409 });
    const secondOperation = { ...operation, operationId: partial ? 'DEMO-ORDER-003' : 'DEMO-ORDER-002' };
    await request(originalPath + '/bank-operation', { token: sender, body: secondOperation });
    await request(originalPath + '/statement-events', { token: reviewer, body: { ...secondOperation, eventId: randomUUID(), amount, bankStatus: 'Processed' } });
    returnedJob = await request(secondPath, { token: specialist });
    returnedJob = await request(secondStage + '/work-start', { token: specialist, body: { version: returnedJob.version } });
    returnedJob = await request(secondPath + '/handovers', {
      token: specialist, body: { jobVersion: returnedJob.version, note: 'Сборка с замечаниями' },
    });
    const returnDispute = await request(secondPath + '/disputes', {
      token: customer, body: { jobVersion: returnedJob.version, reason: 'Неустранимый недостаток' },
    });
    let disputeVersion;
    const refundAmount = partial ? { currency: 'KZT', amountTiyn: 1_000_000 } : amount;
    if (partial) {
      const acceptedAmount = { currency: 'KZT', amountTiyn: 3_000_000 };
      const proposalPath = '/disputes/' + returnDispute.id + '/proposals';
      const proposal = { version: returnDispute.version, reason: 'Подтверждена часть работ', kind: 'partial_acceptance', amount: acceptedAmount };
      const firstOffer = await request(proposalPath, { token: specialist, body: proposal });
      const declined = await request('/staging/disputes/' + returnDispute.id + '/decline-partial', {
        token: customer, body: { version: firstOffer.version },
      });
      await request(proposalPath, { token: specialist, body: { ...proposal, version: declined.version } });
      const active = await request(secondStage + '/dispute', { token: customer });
      returnedJob = await request(secondPath, { token: customer });
      const acceptance = {
        jobVersion: returnedJob.version, estimateId: secondEstimate.id, estimateVersion: secondEstimate.version,
        confirmed: true, agreedPartialResolutionId: active.partialProposal.id, acceptedAmount,
      };
      await request(secondPath + '/acceptances', { token: customer, body: { ...acceptance, acceptedAmount: amount }, status: 409 });
      const waiting = await request(secondPath + '/acceptances', { token: customer, body: acceptance });
      assert.equal(waiting.status, 'handover');
      await request('/payout-requests', { token: specialist, status: 409, body: { jobId: waiting.id, jobVersion: waiting.version } });
      disputeVersion = (await request(secondStage + '/dispute', { token: customer })).version;
    } else {
      const referred = await request('/staging/disputes/' + returnDispute.id + '/return-review', {
        token: specialist, body: { version: returnDispute.version, reason: 'Исправление недоступно' },
      });
      disputeVersion = referred.version;
    }
    const refundBody = { paymentId: original.id, disputeResolutionId: returnDispute.id, amount: refundAmount, reason: 'Подтверждённый недостаток' };
    await request('/admin/refunds', { token: reviewer, body: refundBody, status: 403 });
    await request('/admin/refunds', { token: sender, body: refundBody, status: 409 });
    await request('/staging/support/disputes', { token: customer, status: 403 });
    const queue = await request('/staging/support/disputes', { token: support });
    assert.deepEqual(queue.items.find((entry) => entry.id === returnDispute.id).refundAmount, refundAmount);
    const reviewPath = '/staging/disputes/' + returnDispute.id + '/refund-review';
    const review = { version: disputeVersion, reason: 'Проверены основание и исходный платёж' };
    await request(reviewPath, { token: sender, body: review, status: 403 });
    await request(reviewPath, { token: support, body: review });
    if (partial) await request('/admin/refunds', { token: sender, body: { ...refundBody, amount }, status: 409 });
    const refund = await request('/admin/refunds', { token: sender, body: refundBody });
    assert.equal(refund.status, 'return_pending');
    const refundEvent = { eventId: randomUUID(), paymentId: original.id, amount: refundAmount };
    const refundPath = '/staging/refunds/' + refund.id + '/statement-events';
    await request(refundPath, { token: reviewer, body: { ...refundEvent, paymentId: payment.id }, status: 409 });
    await request(refundPath, { token: sender, body: refundEvent, status: 403 });
    const settledRefund = await request(refundPath, { token: reviewer, body: refundEvent });
    assert.equal(settledRefund.status, 'confirmed');
    assert.deepEqual(await request(refundPath, { token: reviewer, body: refundEvent }), settledRefund);
    returnedJob = await request(secondPath, { token: customer });
    assert.equal(returnedJob.status, partial ? 'accepted' : 'cancelled');
    assert.equal((await request('/payments/' + original.id, { token: customer })).status, partial ? 'partially_refunded' : 'refunded');
    if (partial) {
      const partialPayout = await request('/payout-requests', {
        token: specialist, body: { jobId: returnedJob.id, jobVersion: returnedJob.version },
      });
      assert.deepEqual(partialPayout.amount, { currency: 'KZT', amountTiyn: 2_640_000 });
    } else {
      await request('/payout-requests', {
        token: specialist, body: { jobId: returnedJob.id, jobVersion: returnedJob.version }, status: 409,
      });
    }
  }

});
