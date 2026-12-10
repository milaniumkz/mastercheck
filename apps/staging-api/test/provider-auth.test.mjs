import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { test } from 'node:test';
import pg from 'pg';

test('provider login sends codes only through the approved transport and rejects replay', async (t) => {
  const original = process.env.DATABASE_URL;
  const bootstrap = new pg.Client({ connectionString: original });
  await bootstrap.connect();
  const schema = 'provider_' + randomBytes(8).toString('hex');
  await bootstrap.query('CREATE SCHEMA ' + schema);
  t.after(async () => {
    await bootstrap.query('DROP SCHEMA ' + schema + ' CASCADE');
    await bootstrap.end();
  });
  const database = new URL(original);
  database.searchParams.set('options', '-c search_path=' + schema);
  Object.assign(process.env, {
    DATABASE_URL: database.href,
    MASTERCHECK_STAGE: 'provider-auth',
    MASTERCHECK_META_API_VERSION: 'v25.0',
    MASTERCHECK_META_PHONE_ID: '123456789',
    MASTERCHECK_META_WABA_ID: '987654321',
    MASTERCHECK_META_TOKEN: 'test-only-token',
    MASTERCHECK_META_OTP_TEMPLATE: 'mastercheck_auth',
    MASTERCHECK_META_OTP_LOCALE: 'ru',
    MASTERCHECK_ADMIN_PHONE: '+77000000010',
    MASTERCHECK_OTP_SECRET: randomBytes(32).toString('hex'),
  });
  const direct = globalThis.fetch;
  const sent = [];
  globalThis.fetch = async (url, options) => {
    if (url instanceof URL) {
      assert.equal(url.origin, 'https://graph.facebook.com');
      assert.equal(options.method, undefined);
      if (url.pathname === '/v25.0/987654321/phone_numbers') {
        return Response.json({ data: [{ id: '123456789', code_verification_status: 'VERIFIED' }] });
      }
      assert.equal(url.pathname, '/v25.0/987654321/message_templates');
      assert.equal(url.searchParams.get('name'), 'mastercheck_auth');
      return Response.json({ data: [{
        name: 'mastercheck_auth', language: 'ru', status: 'APPROVED', category: 'AUTHENTICATION',
        components: [{ type: 'BUTTONS', buttons: [{ type: 'OTP', otp_type: 'COPY_CODE' }] }],
      }] });
    }
    assert.equal(url, 'https://graph.facebook.com/v25.0/123456789/messages');
    const body = JSON.parse(options.body);
    assert.equal(body.messaging_product, 'whatsapp');
    assert.equal(body.template.name, 'mastercheck_auth');
    assert.equal(body.template.language.code, 'ru');
    const code = body.template.components[0].parameters[0].text;
    assert.equal(body.template.components[1].parameters[0].text, code);
    assert.match(code, /^\d{6}$/);
    sent.push({ to: body.to, code });
    if (['77000000012', '77000000013'].includes(body.to)) return new Response(null, { status: 503 });
    return Response.json({ messages: [{ id: 'stub-message' }] });
  };
  t.after(() => { globalThis.fetch = direct; });

  const { migrate } = await import('../src/migrations.mjs');
  const { pool } = await import('../src/db.mjs');
  const { createApp } = await import('../src/app.mjs');
  await migrate();
  const app = await createApp({ serveFrontends: true });
  await app.listen(0, '127.0.0.1');
  t.after(async () => { await app.close(); await pool.end(); });
  const base = await app.getUrl();

  async function request(path, status, { method = 'GET', key = randomUUID(), body, accessToken } = {}) {
    const response = await direct(base + path, {
      method,
      headers: {
        'content-type': 'application/json',
        'idempotency-key': key,
        ...(accessToken && { authorization: 'Bearer ' + accessToken }),
      },
      body: body && JSON.stringify(body),
    });
    assert.equal(response.status, status);
    return response.json();
  }

  assert.equal((await direct(base + '/console/?mode=staging')).status, 404);
  assert.equal((await direct(base + '/console/staging.mjs')).status, 404);
  const staffPage = await direct(base + '/console/provider-auth.html');
  assert.equal(staffPage.status, 200);
  assert.doesNotMatch(await staffPage.text(), /246810|Учебный код/);

  const path = '/auth/provider/otp/challenges';
  const verifyPath = '/auth/provider/otp/verify';
  const requestBody = { phone: '+77000000010', channel: 'whatsapp', locale: 'ru', consentVersion: 'test' };
  await request('/auth/otp/verify', 404, { method: 'POST', body: { challengeId: randomUUID(), code: '246810' } });
  await request('/jobs', 404, { method: 'POST', body: {} });
  await request(path, 400, { method: 'POST', body: { ...requestBody, phone: '+70000000001' } });
  const key = randomUUID();
  const issued = await request(path, 201, { method: 'POST', body: requestBody, key });
  const firstCode = sent[0].code;
  assert.deepEqual(Object.keys(issued).sort(), ['challengeId', 'expiresAt', 'retryAfterSeconds']);
  assert.deepEqual(await request(path, 201, { method: 'POST', body: requestBody, key }), issued);
  assert.equal(sent.length, 1);
  const { rows: [stored] } = await pool.query('SELECT code_mac FROM provider_otp_challenges WHERE id = $1', [issued.challengeId]);
  assert.match(stored.code_mac, /^[a-f0-9]{64}$/);
  await request(path, 429, { method: 'POST', body: requestBody });
  await request(verifyPath, 401, { method: 'POST', body: { challengeId: issued.challengeId, code: firstCode === '000000' ? '000001' : '000000' } });
  const verified = await request(verifyPath, 200, { method: 'POST', body: { challengeId: issued.challengeId, code: firstCode } });
  assert.deepEqual(await request('/auth/provider/session', 200, { accessToken: verified.accessToken }), { role: 'moderator' });
  await request(verifyPath, 401, { method: 'POST', body: { challengeId: issued.challengeId, code: firstCode } });

  await request('/auth/provider/whatsapp/check', 401);
  assert.deepEqual(await request('/auth/provider/whatsapp/check', 200, { accessToken: verified.accessToken }), {
    status: 'checked', phoneVerified: true, templateApproved: true,
  });
  assert.equal(sent.length, 1);

  const customer = await request(path, 201, { method: 'POST', body: { ...requestBody, phone: '+77000000011' } });
  const customerCode = sent[1].code;
  for (let attempt = 0; attempt < 5; attempt++) {
    await request(verifyPath, 401, { method: 'POST', body: {
      challengeId: customer.challengeId, code: customerCode === '000000' ? '000001' : '000000',
    } });
  }
  await request(verifyPath, 401, { method: 'POST', body: { challengeId: customer.challengeId, code: customerCode } });
  await request(path, 503, { method: 'POST', body: { ...requestBody, phone: '+77000000012' } });
  const { rows: [failed] } = await pool.query("SELECT delivery FROM provider_otp_challenges WHERE phone = '+77000000012'");
  assert.equal(failed.delivery, 'failed');
  await request(path, 503, { method: 'POST', body: { ...requestBody, phone: '+77000000013' } });
  const incidentPath = '/auth/provider/whatsapp/incidents';
  await request(incidentPath, 401);
  const pendingIncidents = await request(incidentPath, 200, { accessToken: verified.accessToken });
  assert.equal(pendingIncidents.incidents.length, 1);
  assert.equal(pendingIncidents.incidents[0].failures, 2);
  assert.equal(pendingIncidents.incidents[0].resolvedAt, null);
  await pool.query("UPDATE whatsapp_delivery_incidents SET last_failed_at = now() - interval '1 second'");
  const visitorChallenge = await request(path, 201, { method: 'POST', body: { ...requestBody, phone: '+77000000014' } });
  const settledIncidents = await request(incidentPath, 200, { accessToken: verified.accessToken });
  assert.ok(settledIncidents.incidents[0].resolvedAt);

  const worker = await direct(base + '/console/firebase-messaging-sw.js');
  assert.equal(worker.status, 200);
  assert.match(worker.headers.get('content-type'), /javascript/);
  assert.match(await worker.text(), /addEventListener/);
  const visitor = await request(verifyPath, 200, { method: 'POST', body: {
    challengeId: visitorChallenge.challengeId, code: sent.at(-1).code,
  } });
  const pushPath = '/auth/provider/push/devices';
  const device = { token: 'synthetic-firebase-token-example', platform: 'web' };
  await request(pushPath, 401, { method: 'POST', body: device });
  await request(pushPath, 403, { method: 'POST', body: device, accessToken: visitor.accessToken });
  await request(pushPath, 201, { method: 'POST', body: device, accessToken: verified.accessToken });
  await request(pushPath, 201, { method: 'POST', body: device, accessToken: verified.accessToken });
  const rotated = { ...device, token: device.token + '-rotated' };
  await request(pushPath, 201, { method: 'POST', body: rotated, accessToken: verified.accessToken });
  const { rows: [staff] } = await pool.query("SELECT id FROM accounts WHERE phone = '+77000000010'");
  const { validatePushForAccount } = await import('../src/push.mjs');
  const deliveries = [];
  const simulate = async (token, eventId) => deliveries.push({ token, eventId });
  const event = { accountId: staff.id, eventId: 'synthetic-001', role: 'moderator', platform: 'web' };
  assert.equal(await validatePushForAccount(pool, simulate, { ...event, role: null }), 0);
  assert.equal(await validatePushForAccount(pool, simulate, event), 1);
  assert.deepEqual(deliveries, [{ token: rotated.token, eventId: event.eventId }]);
  await request('/auth/provider/session/logout', 201, { method: 'POST', accessToken: verified.accessToken });
  assert.equal(await validatePushForAccount(pool, simulate, event), 0);
  await request('/auth/provider/session', 401, { accessToken: verified.accessToken });

});
