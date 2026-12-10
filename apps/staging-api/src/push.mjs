import { GoogleAuth } from 'google-auth-library';

const project = 'milanium-mastercheck';
const endpoint = `https://fcm.googleapis.com/v1/projects/${project}/messages:send`;

export function firebasePushValidator() {
  if (!process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new Error('Firebase ADC must be configured on the server');
  }
  const auth = new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/firebase.messaging'] });
  return async (token, eventId) => {
    const client = await auth.getClient();
    await client.request({
      url: endpoint,
      method: 'POST',
      data: {
        validate_only: true,
        message: { token, data: { eventId } },
      },
    });
  };
}

export async function validatePushForAccount(db, validate, { accountId, eventId, role, platform }) {
  if (!/^[a-z0-9-]{1,80}$/i.test(eventId)) throw new Error('Invalid push event ID');
  const { rows } = await db.query(`
    SELECT push_devices.token
    FROM push_devices
    INNER JOIN sessions ON sessions.token_hash = push_devices.session_hash
    INNER JOIN accounts ON accounts.id = sessions.account_id
    WHERE accounts.id = $1 AND accounts.operator_role IS NOT DISTINCT FROM $2
      AND push_devices.platform = $3 AND sessions.expires_at > now()
  `, [accountId, role, platform]);
  for (const { token } of rows) await validate(token, eventId);
  return rows.length;
}
