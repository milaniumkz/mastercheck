import 'reflect-metadata';
import { randomInt, randomUUID } from 'node:crypto';
import { Controller, Get, HttpCode, Module, Patch, Post, Req } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import Ajv from 'ajv';
import addFormats from 'ajv-formats';
import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { pool, profile } from './db.mjs';
import { providerAuth } from './provider-auth.mjs';
import { whatsappSender } from './whatsapp.mjs';
import { checkWhatsApp } from './whatsapp-preflight.mjs';
import { groups } from './catalog.mjs';
import * as identity from './identity.mjs';
import * as jobs from './jobs.mjs';
import { deskSummary } from './desk.mjs';
import * as inspections from './inspections.mjs';
import * as evidence from './evidence.mjs';
import * as orderPhotos from './order-photos.mjs';
import * as disputes from './disputes.mjs';
import * as refunds from './refunds.mjs';
import * as finance from './finance.mjs';
import { authenticated, requireCondition as check } from './support.mjs';

const { components } = JSON.parse(readFileSync(new URL('../../../contracts/openapi.json', import.meta.url), 'utf8'));
const ajv = new Ajv({ strict: false, coerceTypes: false });
addFormats(ajv);
ajv.addSchema({ $id: 'https://mastercheck.invalid/contract', components });
const ref = (name) => ({ $ref: 'https://mastercheck.invalid/contract#/components/schemas/' + name });
const object = (properties) => ({ type: 'object', properties, required: Object.keys(properties), additionalProperties: false });
const uuid = { type: 'string', format: 'uuid' };
const validateUuid = ajv.compile(uuid);
const version = { type: 'integer', minimum: 1, maximum: 2147483647 };
const syntheticBankId = { type: 'string', pattern: '^DEMO-[A-Z0-9-]{4,60}$' };
const bankReference = { type: 'string', pattern: '^DEMO-[A-Z0-9-]{4,32}$' };

const isProviderAuth = profile === 'provider-auth';
const providerEnabled = isProviderAuth && process.env.MASTERCHECK_AUTH_ENABLED !== 'false';
const trialEnabled = isProviderAuth && !providerEnabled && process.env.MASTERCHECK_PUBLIC_TRIAL === 'true';
const adminPhone = process.env.MASTERCHECK_ADMIN_PHONE;
const realAuth = providerEnabled ? providerAuth({
  send: whatsappSender(process.env),
  secret: process.env.MASTERCHECK_OTP_SECRET,
  adminPhone,
  dailyLimit: Number(process.env.MASTERCHECK_OTP_DAILY_LIMIT ?? 1000),
}) : null;

// A trial challenge never creates an account, stores a phone, or issues a bearer token.
const trialChallenges = new Map();
class ApiController {
  trialStart(request) {
    check(/^\+7[67]\d{9}$/.test(request.body?.phone ?? ''), 400, 'Введите номер в формате +7XXXXXXXXXX');
    const now = Date.now();
    for (const [id, challenge] of trialChallenges) {
      if (challenge.expires <= now) trialChallenges.delete(id);
    }
    check(trialChallenges.size < 500, 429, 'Попробуйте запросить код через несколько минут');
    const challengeId = randomUUID();
    const screenCode = String(randomInt(1_000_000)).padStart(6, '0');
    trialChallenges.set(challengeId, { screenCode, expires: now + 300_000, attempts: 0 });
    return { challengeId, screenCode };
  }

  trialVerify(request) {
    const { challengeId, code } = request.body ?? {};
    const challenge = trialChallenges.get(challengeId);
    check(challenge && challenge.expires > Date.now() && challenge.attempts < 5, 401, 'Запросите новый код');
    challenge.attempts += 1;
    check(code === challenge.screenCode, 401, 'Неверный код');
    trialChallenges.delete(challengeId);
    return { trial: true };
  }

  async health() {
    await pool.query('SELECT 1 FROM payouts LIMIT 1');
    return { status: 'ready', stage: profile };
  }

  providerChallenge(request) {
    return realAuth.challenge(request.body, request.headers['idempotency-key']);
  }

  providerVerify(request) {
    return realAuth.verify(request.body);
  }

  challenge(request) {
    return identity.challenge(request.body, request.headers['idempotency-key']);
  }

  verify(request) {
    return identity.verify(request.body);
  }
}

Controller()(ApiController);
Object.defineProperty(ApiController.prototype, 'availability', { value: () => ({ login: providerEnabled, trial: trialEnabled }) });
Get('/availability')(ApiController.prototype, 'availability', Object.getOwnPropertyDescriptor(ApiController.prototype, 'availability'));
Get('/health')(ApiController.prototype, 'health', Object.getOwnPropertyDescriptor(ApiController.prototype, 'health'));

function bind(name, method, path, schema, handler, { idempotent = false, status, publicRoute = false, useQuery = false } = {}) {
  if (isProviderAuth && !name.startsWith('provider') && !name.startsWith('trial') && name !== 'catalog') return;
  if (!providerEnabled && name.startsWith('provider')) return;
  const validate = schema && ajv.compile(typeof schema === 'string' ? ref(schema) : schema);
  Object.defineProperty(ApiController.prototype, name, {
    value(request) {
      const { body, params } = request;
      if (validate) check(validate(body), 400, 'Request body violates the API schema');
      if (params.id) check(validateUuid(params.id), 400, 'Invalid identifier');
      if (publicRoute) return handler.call(this, request);
      const id = params.id ?? (name === 'inspectionQuote' ? request.query.jobId : undefined);
      if (name === 'inspectionQuote') check(validateUuid(id), 400, 'Invalid job identifier');
      return authenticated(request, (db, actor) => handler(db, actor, useQuery ? request.query : method === Get ? id : body, params.id ?? params.step), { idempotent });
    },
  });
  const descriptor = Object.getOwnPropertyDescriptor(ApiController.prototype, name);
  method(path)(ApiController.prototype, name, descriptor);
  Req()(ApiController.prototype, name, 0);
  if (status) HttpCode(status)(ApiController.prototype, name, descriptor);
}

if (trialEnabled) {
  bind('trialStart', Post, '/trial/otp/challenges', null, ApiController.prototype.trialStart, { publicRoute: true });
  bind('trialVerify', Post, '/trial/otp/verify', null, ApiController.prototype.trialVerify, { publicRoute: true });
}

const command = { idempotent: true };
bind('providerStartOtp', Post, '/auth/provider/otp/challenges', 'OtpStart', ApiController.prototype.providerChallenge, { publicRoute: true });
bind('providerVerifyOtp', Post, '/auth/provider/otp/verify', object({
  challengeId: uuid, code: { type: 'string', pattern: '^\\d{6}$' },
}), ApiController.prototype.providerVerify, { publicRoute: true, status: 200 });
bind('providerSession', Get, '/auth/provider/session', null, (_db, actor) => ({
  role: actor.phone === adminPhone && actor.operator_role === 'moderator' ? 'moderator' : 'customer',
}));
bind('providerRegisterPush', Post, '/auth/provider/push/devices', object({
  token: { type: 'string', minLength: 20, maxLength: 4096 },
  platform: { type: 'string', enum: ['web', 'android', 'ios'] },
}), async (db, actor, { token, platform }) => {
  check(platform === 'web'
    ? actor.phone === adminPhone && actor.operator_role === 'moderator'
    : !actor.operator_role || actor.phone === adminPhone && actor.operator_role === 'moderator',
  403, 'Эта роль не может подключить уведомления на платформе');
  const { rowCount } = await db.query(
    'SELECT 1 FROM sessions WHERE token_hash = $1 AND expires_at > now() FOR UPDATE', [actor.session_hash],
  );
  check(rowCount === 1, 401, 'Session expired');
  await db.query('DELETE FROM push_devices WHERE session_hash = $1 AND platform = $2 AND token <> $3',
    [actor.session_hash, platform, token]);
  await db.query(`
    INSERT INTO push_devices (token, session_hash, platform) VALUES ($1, $2, $3)
    ON CONFLICT (token) DO UPDATE SET session_hash = EXCLUDED.session_hash,
      platform = EXCLUDED.platform, updated_at = now()
  `, [token, actor.session_hash, platform]);
  return { status: 'registered' };
});
bind('providerLogout', Post, '/auth/provider/session/logout', null, async (db, actor) => {
  await db.query('DELETE FROM sessions WHERE token_hash = $1', [actor.session_hash]);
  return { status: 'signed_out' };
});
bind('providerConnectionCheck', Get, '/auth/provider/whatsapp/check', null, async (_db, actor) => {
  check(actor.phone === adminPhone && actor.operator_role === 'moderator', 403, 'Проверка доступна администратору');
  if (!process.env.MASTERCHECK_META_WABA_ID) return { status: 'missing_account_id' };
  try {
    const result = await checkWhatsApp(process.env);
    return { status: 'checked', ...result };
  } catch {
    check(false, 503, 'Meta не подтвердила доступ. Проверьте токен, идентификаторы и разрешения.');
  }
});
bind('providerDeliveryIncidents', Get, '/auth/provider/whatsapp/incidents', null, async (db, actor) => {
  check(actor.phone === adminPhone && actor.operator_role === 'moderator', 403, 'Инциденты доступны администратору');
  const { rows } = await db.query(`
    SELECT id, failures, opened_at, last_failed_at, resolved_at
    FROM whatsapp_delivery_incidents ORDER BY opened_at DESC LIMIT 20
  `);
  return { incidents: rows.map((row) => ({
    id: row.id, failures: row.failures, openedAt: row.opened_at, lastFailedAt: row.last_failed_at, resolvedAt: row.resolved_at,
  })) };
});
bind('startOtp', Post, '/auth/otp/challenges', 'OtpStart', ApiController.prototype.challenge, { publicRoute: true });
bind('verifyOtp', Post, '/auth/otp/verify', object({ challengeId: uuid, code: { type: 'string', pattern: '^\\d{6}$' } }), ApiController.prototype.verify, { publicRoute: true, status: 200 });
bind('catalog', Get, '/catalog/services', null, () => ({ groups }), { publicRoute: true });
bind('roles', Get, '/me/roles', null, identity.roles);
bind('application', Get, '/me/specialist-application', null, identity.application);
bind('identity', Post, '/me/specialist-application/identity-checks', 'IdentityStart', identity.identity, command);
bind('editApplication', Patch, '/me/specialist-application/steps/:step', 'ApplicationStep', identity.editApplication);
bind('submitApplication', Post, '/me/specialist-application/submissions', 'VersionGuard', identity.submit, command);
bind('reviewApplication', Get, '/staging/applications/:id', null, identity.reviewApplication);
bind('reopenApplication', Post, '/staging/application/expansion', 'VersionGuard', identity.reopen, command);
bind('requestApplicationChanges', Post, '/staging/applications/:id/changes', object({
  version, reason: { type: 'string', minLength: 1, maxLength: 2500 },
}), identity.requestChanges, command);
bind('approveApplication', Post, '/staging/applications/:id/approval', object({ version, categoryId: { type: 'string', minLength: 1, maxLength: 96 } }), identity.approve, command);
bind('createJob', Post, '/jobs', 'NewJob', jobs.createJob, command);
bind('listOrders', Get, '/staging/orders', null, jobs.listOrders, { useQuery: true });
bind('readJob', Get, '/jobs/:id', null, jobs.readJob);
bind('deskSummary', Get, '/staging/desk-summary', null, deskSummary);
bind('readChat', Get, '/staging/jobs/:id/chat', null, jobs.readChat, { useQuery: true });
bind('readAssignedSpecialist', Get, '/staging/jobs/:id/specialist', null, jobs.readAssignedSpecialist);
bind('sendChat', Post, '/staging/jobs/:id/chat', object({
  text: { type: 'string', minLength: 1, maxLength: 2000 },
}), jobs.sendChat, command);

bind('readEstimate', Get, '/staging/jobs/:id/estimate', null, jobs.readEstimate);
bind('assign', Post, '/staging/jobs/:id/assignment', object({ version, specialistId: uuid }), jobs.assign, command);
bind('estimate', Post, '/jobs/:id/estimates', 'EstimateInput', jobs.estimate, command);
bind('consent', Post, '/estimates/:id/consents', 'VersionGuard', jobs.consent, command);
bind('invoice', Post, '/jobs/:id/payment-intents', 'VersionGuard', finance.invoice, command);
bind('readPayment', Get, '/payments/:id', null, finance.readPayment);
bind('registerPaymentOperation', Post, '/staging/payments/:id/bank-operation', object({
  operationId: syntheticBankId, organizationId: syntheticBankId,
}), finance.registerPaymentOperation, command);
bind('confirmPayment', Post, '/staging/payments/:id/statement-events', object({
  eventId: uuid, amount: ref('Money'), operationId: syntheticBankId, organizationId: syntheticBankId,
  bankStatus: { enum: ['Created', 'Processed', 'Cancelled', 'Expired', 'Failed'] },
}), finance.confirmPayment, command);
bind('startWork', Post, '/staging/jobs/:id/work-start', 'VersionGuard', jobs.startWork, command);
bind('handover', Post, '/jobs/:id/handovers', 'Handover', jobs.handover, command);
bind('inspectionQuote', Get, '/inspection-quotes', null, inspections.quote);
bind('bookInspection', Post, '/jobs/:id/inspections', 'InspectionBook', inspections.book, command);
bind('readInspection', Get, '/staging/jobs/:id/inspection', null, inspections.readInspection);
bind('rescheduleInspection', Post, '/staging/inspections/:id/reschedule', object({
  version, quoteId: uuid, slotId: { type: 'string', minLength: 1, maxLength: 96 },
}), inspections.rescheduleInspection, command);
bind('cancelInspection', Post, '/staging/inspections/:id/cancellation', 'VersionGuard', inspections.cancelInspection, command);
bind('inspectionPayment', Post, '/staging/inspections/:id/statement-events', object({ invoiceId: uuid, eventId: uuid, amount: ref('Money') }), inspections.confirmInspectionPayment, command);
bind('registerInspectionRefund', Post, '/staging/inspection-refunds/:id/register', object({
  invoiceId: uuid, amount: ref('Money'),
}), inspections.registerInspectionRefund, command);
bind('reconcileInspectionRefund', Post, '/staging/inspection-refunds/:id/statement-events', object({
  invoiceId: uuid, eventId: uuid, amount: ref('Money'),
}), inspections.reconcileInspectionRefund, command);
bind('assignInspection', Post, '/staging/inspections/:id/assignment', 'VersionGuard', inspections.assignInspection, command);
bind('submitReport', Post, '/inspections/:id/reports', 'InspectionReport', inspections.submitReport, command);
bind('readReport', Get, '/reports/:id/document', null, inspections.readReport);
bind('supportQueue', Get, '/staging/support/disputes', null, disputes.supportQueue);
bind('openDispute', Post, '/jobs/:id/disputes', 'DisputeInput', disputes.openDispute, command);
const photoUpload = { type: 'string', minLength: 4, maxLength: Math.ceil(evidence.maxImageBytes / 3) * 4 };
const withPhoto = (schema) => ({
  ...schema,
  properties: { ...schema.properties, imageBase64: photoUpload },
  required: [...schema.required, 'imageBase64'],
});
bind('handoverPhoto', Post, '/staging/jobs/:id/handover-photo', withPhoto(components.schemas.Handover), orderPhotos.submitHandoverPhoto, command);
bind('reportPhoto', Post, '/staging/inspections/:id/report-photo', withPhoto(components.schemas.InspectionReport), orderPhotos.submitReportPhoto, command);
bind('readOrderPhoto', Get, '/staging/order-photos/:id', null, orderPhotos.readOrderPhoto);
bind('addEvidence', Post, '/staging/disputes/:id/evidence', object({
  imageBase64: { type: 'string', minLength: 4, maxLength: Math.ceil(evidence.maxImageBytes / 3) * 4 },
}), evidence.addEvidence, command);
bind('listEvidence', Get, '/staging/disputes/:id/evidence', null, evidence.listEvidence);
bind('readEvidence', Get, '/staging/evidence/:id', null, evidence.readEvidence);
bind('readDispute', Get, '/staging/jobs/:id/dispute', null, disputes.readDispute);
bind('proposeCorrection', Post, '/disputes/:id/proposals', 'Proposal', disputes.proposeResolution, command);
bind('declinePartial', Post, '/staging/disputes/:id/decline-partial', 'VersionGuard', disputes.declinePartial, command);
bind('referReturn', Post, '/staging/disputes/:id/return-review', object({ version, reason: { type: 'string', minLength: 1, maxLength: 2500 } }), disputes.referReturn, command);
bind('approveReturn', Post, '/staging/disputes/:id/refund-review', object({ version, reason: { type: 'string', minLength: 1, maxLength: 2500 } }), refunds.approveReturn, command);
bind('requestRefund', Post, '/admin/refunds', 'RefundRequest', refunds.requestRefund, command);
bind('confirmRefund', Post, '/staging/refunds/:id/statement-events', object({ eventId: uuid, paymentId: uuid, amount: ref('Money') }), refunds.confirmRefund, command);
bind('accept', Post, '/jobs/:id/acceptances', 'Acceptance', jobs.accept, command);
bind('reviewOrder', Post, '/staging/jobs/:id/review', object({
  rating: { type: 'integer', minimum: 1, maximum: 5 },
  comment: { type: 'string', maxLength: 1000 },
}), jobs.reviewOrder, command);
bind('requestPayout', Post, '/payout-requests', 'PayoutRequest', finance.requestPayout, command);
bind('readPayout', Get, '/payout-requests/:id', null, finance.readPayout);
bind('recordTransfer', Post, '/staging/payouts/:id/statement-entries', object({ version, bankReference }), finance.recordTransfer, command);
bind('reconcile', Post, '/admin/payout-requests/:id/confirmations', 'PayoutTrace', finance.reconcile, command);

class ApiModule {}
Module({ controllers: [ApiController] })(ApiModule);

export async function createApp({ serveFrontends = false } = {}) {
  const app = await NestFactory.create(ApiModule, { logger: ['error'], abortOnError: false });
  if (trialEnabled) {
    app.use('/trial/otp', (_request, response, next) => {
      response.setHeader('Cache-Control', 'no-store');
      next();
    });
  }
  if (!isProviderAuth) {
    app.useBodyParser('json', {
      limit: '1400kb',
      type: (request) => request.method === 'POST' &&
        /^\/staging\/(?:disputes\/[0-9a-f-]{36}\/evidence|jobs\/[0-9a-f-]{36}\/handover-photo|inspections\/[0-9a-f-]{36}\/report-photo)$/.test(request.url.split('?')[0]) &&
        Boolean(request.is('application/json')),
    });
    app.useBodyParser('json', { limit: '100kb' });
    app.use(['/staging/evidence', '/staging/order-photos'], (_request, response, next) => {
      response.setHeader('Cache-Control', 'no-store');
      next();
    });
  }
  if (serveFrontends) {
    if (isProviderAuth) {
      const files = new Set(['/provider-auth.html', '/provider-auth.mjs', '/firebase-push.mjs', '/firebase-messaging-sw.js', '/firebase-web-config.json', '/style.css', '/approved/logo.svg', '/approved/sans.woff', '/approved/bold.woff']);
      app.use('/console', (request, response, next) => {
        if (files.has(request.path)) next();
        else response.sendStatus(404);
      });
    }
    app.useStaticAssets(fileURLToPath(new URL('../../../console', import.meta.url)), { prefix: '/console/' });
    const bundled = fileURLToPath(new URL('../../mobile/build/runtime-web', import.meta.url));
    const expected = isProviderAuth ? 'provider-auth-web' : 'staging-web';
    const built = fileURLToPath(new URL(`../../mobile/build/${expected}`, import.meta.url));
    const hasBundle = existsSync(bundled);
    if (hasBundle && process.env.MASTERCHECK_BUNDLED_WEB_BUILD !== expected) {
      throw new Error('Bundled Flutter frontend does not match the runtime profile');
    }
    app.useStaticAssets(hasBundle ? bundled : built, { prefix: '/mobile/' });
  }
  return app;
}
