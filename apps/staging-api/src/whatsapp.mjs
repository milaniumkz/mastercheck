export function whatsappSender(env, transport = fetch) {
  const {
    MASTERCHECK_META_API_VERSION: version,
    MASTERCHECK_META_PHONE_ID: phoneId,
    MASTERCHECK_META_TOKEN: token,
    MASTERCHECK_META_OTP_TEMPLATE: template,
    MASTERCHECK_META_OTP_LOCALE: locale,
  } = env;
  if (!/^v\d+\.\d+$/.test(version ?? '') || !/^\d{5,30}$/.test(phoneId ?? '') ||
      !token || !/^[a-z][a-z0-9_]*$/.test(template ?? '') || !/^[a-z]{2}(_[A-Z]{2})?$/.test(locale ?? '')) {
    throw new Error('Configure the Meta WhatsApp sender and approved authentication template');
  }

  return async ({ phone, code }) => {
    const result = await transport(`https://graph.facebook.com/${version}/${phoneId}/messages`, {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      redirect: 'error',
      signal: AbortSignal.timeout(8000),
      body: JSON.stringify({
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: phone.slice(1),
        type: 'template',
        template: {
          name: template,
          language: { code: locale },
          components: [
            { type: 'body', parameters: [{ type: 'text', text: code }] },
            { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: code }] },
          ],
        },
      }),
    });
    if (!result.ok) throw new Error('WhatsApp rejected authentication template message');
    const accepted = await result.json();
    if (typeof accepted.messages?.[0]?.id !== 'string') {
      throw new Error('WhatsApp did not acknowledge authentication template message');
    }
  };
}
