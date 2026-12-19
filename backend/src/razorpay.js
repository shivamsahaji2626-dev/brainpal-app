'use strict';

const crypto = require('crypto');

/**
 * Razorpay (UPI) for BrainPal Pro: UPI QR code, payment link ("Ask Parent to Scan & Pay"),
 * status check and webhook signature check.
 *
 * Env: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, RAZORPAY_WEBHOOK_SECRET.
 * Docs: https://razorpay.com/docs/api/qr-codes/ and https://razorpay.com/docs/api/payments/payment-links/
 */
function createRazorpay({ keyId, keySecret, webhookSecret, fetchImpl } = {}) {
  const doFetch = fetchImpl || fetch;
  const configured = !!(keyId && keySecret);
  const base = 'https://api.razorpay.com/v1';
  const authHeader = configured ? 'Basic ' + Buffer.from(`${keyId}:${keySecret}`).toString('base64') : '';

  async function call(method, path, body) {
    const r = await doFetch(base + path, {
      method,
      headers: { authorization: authHeader, 'content-type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await r.text();
    let data = {};
    try {
      data = JSON.parse(text);
    } catch {
      data = {};
    }
    if (!r.ok) {
      const msg = data?.error?.description || `razorpay_${r.status}`;
      throw Object.assign(new Error('razorpay_failed'), { status: 502, detail: String(msg).slice(0, 200) });
    }
    return data;
  }

  /** Single-use UPI QR for a fixed amount (paise). closeBy = unix seconds. */
  async function createQr({ amount, description, closeBy, notes }) {
    const q = await call('POST', '/payments/qr_codes', {
      type: 'upi_qr',
      name: 'ReelBreak Pro',
      usage: 'single_use',
      fixed_amount: true,
      payment_amount: amount,
      description,
      close_by: closeBy,
      notes,
    });
    return { id: q.id, imageUrl: q.image_url || '' };
  }

  /** true when the QR got the full amount. */
  async function qrPaid(id) {
    const q = await call('GET', `/payments/qr_codes/${encodeURIComponent(id)}`);
    return Number(q.payments_amount_received || 0) >= Number(q.payment_amount || 1);
  }

  /** Payment link (opens Razorpay's page with all UPI apps, cards ...). expireBy = unix seconds. */
  async function createLink({ amount, description, expireBy, notes }) {
    const l = await call('POST', '/payment_links', {
      amount,
      currency: 'INR',
      accept_partial: false,
      description,
      expire_by: expireBy,
      reminder_enable: false,
      notes,
    });
    return { id: l.id, shortUrl: l.short_url || '' };
  }

  async function linkPaid(id) {
    const l = await call('GET', `/payment_links/${encodeURIComponent(id)}`);
    return l.status === 'paid';
  }

  /** X-Razorpay-Signature = HMAC-SHA256(raw body, webhook secret), hex. */
  function verifyWebhook(rawBody, signature) {
    if (!webhookSecret || !rawBody || !signature) return false;
    const expected = crypto.createHmac('sha256', webhookSecret).update(rawBody).digest('hex');
    const a = Buffer.from(expected);
    const b = Buffer.from(String(signature));
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  }

  return { configured, keyId: keyId || '', createQr, qrPaid, createLink, linkPaid, verifyWebhook };
}

module.exports = { createRazorpay };
