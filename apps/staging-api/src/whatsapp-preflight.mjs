import { whatsappSender } from './whatsapp.mjs';

/** Read-only Graph checks, without requesting OTP delivery. */
export async function checkWhatsApp(env, transport = fetch) {
  // Validate the exact settings the sender will use before making a request.
  whatsappSender(env, transport);
  const {
    MASTERCHECK_META_API_VERSION: version,
    MASTERCHECK_META_PHONE_ID: phoneId,
    MASTERCHECK_META_WABA_ID: accountId,
    MASTERCHECK_META_TOKEN: token,
    MASTERCHECK_META_OTP_TEMPLATE: template,
    MASTERCHECK_META_OTP_LOCALE: locale,
  } = env;
  if (!/^\d{5,30}$/.test(accountId ?? '')) {
    throw new Error('Set the WhatsApp Business Account ID for verification');
  }

  async function get(path, params) {
    const url = new URL(`https://graph.facebook.com/${version}/${path}`);
    url.search = new URLSearchParams(params);
    const response = await transport(url, {
      headers: { Authorization: 'Bearer ' + token },
      redirect: 'error',
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error('Meta declined access to the business asset');
    return response.json();
  }

  const [numbers, templates] = await Promise.all([
    get(accountId + '/phone_numbers', { fields: 'id,code_verification_status', limit: '100' }),
    get(accountId + '/message_templates', { name: template, fields: 'name,language,category,status,components', limit: '100' }),
  ]);
  const approved = Array.isArray(templates.data) && templates.data.some((item) =>
    item.name === template && item.language === locale &&
    item.category === 'AUTHENTICATION' && item.status === 'APPROVED' &&
    Array.isArray(item.components) && item.components.some((component) =>
      component.type === 'BUTTONS' && Array.isArray(component.buttons) &&
      component.buttons.some((button) => button.type === 'OTP' && button.otp_type === 'COPY_CODE')));
  return {
    phoneVerified: Array.isArray(numbers.data) && numbers.data.some((item) =>
      item.id === phoneId && item.code_verification_status === 'VERIFIED'),
    templateApproved: approved,
  };
}
