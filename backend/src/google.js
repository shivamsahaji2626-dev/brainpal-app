'use strict';

/**
 * Talks to Google with a service account (no extra npm packages):
 *  - Google Play: check a Pro subscription purchase is real and when it ends
 *  - Firebase Cloud Messaging: send push notifications
 *
 * Set GOOGLE_SERVICE_ACCOUNT_JSON (the whole JSON key, one line) on the server.
 * See DEPLOY.md, sections 7 and 8.
 */

const crypto = require('crypto');

const SCOPE_PLAY = 'https://www.googleapis.com/auth/androidpublisher';
const SCOPE_FCM = 'https://www.googleapis.com/auth/firebase.messaging';
const SCOPE_INTEGRITY = 'https://www.googleapis.com/auth/playintegrity';

function parseServiceAccount(raw) {
  if (!raw) return null;
  try {
    const sa = typeof raw === 'string' ? JSON.parse(raw) : raw;
    if (!sa.client_email || !sa.private_key) return null;
    return sa;
  } catch {
    return null;
  }
}

function createGoogle({ serviceAccountJson, packageName, firebaseProjectId, fetchImpl } = {}) {
  const sa = parseServiceAccount(serviceAccountJson);
  const doFetch = fetchImpl || fetch;
  const tokens = new Map(); // scope -> { token, exp }

  const b64url = (buf) => Buffer.from(buf).toString('base64url');

  /** OAuth access token for one scope (cached until 1 minute before it expires). */
  async function accessToken(scope) {
    if (!sa) throw Object.assign(new Error('google_not_configured'), { status: 503 });
    const cached = tokens.get(scope);
    if (cached && cached.exp - 60_000 > Date.now()) return cached.token;
    const now = Math.floor(Date.now() / 1000);
    const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const claims = b64url(
      JSON.stringify({
        iss: sa.client_email,
        scope,
        aud: 'https://oauth2.googleapis.com/token',
        iat: now,
        exp: now + 3600,
      })
    );
    const signature = crypto.createSign('RSA-SHA256').update(`${header}.${claims}`).sign(sa.private_key);
    const jwt = `${header}.${claims}.${b64url(signature)}`;
    const r = await doFetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: `grant_type=${encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer')}&assertion=${jwt}`,
    });
    if (!r.ok) throw Object.assign(new Error('google_auth_failed'), { status: 502 });
    const data = await r.json();
    tokens.set(scope, { token: data.access_token, exp: Date.now() + (data.expires_in || 3600) * 1000 });
    return data.access_token;
  }

  /**
   * Checks a Play subscription. Returns { active, expiryMs, productId }.
   * Also acknowledges new purchases (Google refunds unacknowledged ones after 3 days).
   */
  async function verifySubscription(productId, purchaseToken) {
    const token = await accessToken(SCOPE_PLAY);
    const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}`;
    const r = await doFetch(`${base}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`, {
      headers: { authorization: `Bearer ${token}` },
    });
    if (r.status === 404 || r.status === 400) return { active: false, expiryMs: 0, productId };
    if (!r.ok) throw Object.assign(new Error('play_check_failed'), { status: 502 });
    const sub = await r.json();
    const items = Array.isArray(sub.lineItems) ? sub.lineItems : [];
    const item = items.find((i) => i.productId === productId) || items[0] || {};
    const expiryMs = item.expiryTime ? Date.parse(item.expiryTime) : 0;
    const state = String(sub.subscriptionState || '');
    const active =
      ['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED'].includes(state) &&
      expiryMs > Date.now();
    if (active && sub.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING') {
      await doFetch(
        `${base}/purchases/subscriptions/${encodeURIComponent(item.productId || productId)}/tokens/${encodeURIComponent(
          purchaseToken
        )}:acknowledge`,
        { method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' }, body: '{}' }
      ).catch(() => {});
    }
    return { active, expiryMs, productId: item.productId || productId };
  }

  /**
   * Checks a one-time product purchase (the "Pay once" pass).
   * Returns { valid, orderId }. The app consumes it, which also acknowledges it.
   */
  async function verifyProduct(productId, purchaseToken) {
    const token = await accessToken(SCOPE_PLAY);
    const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}`;
    const r = await doFetch(
      `${base}/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}`,
      { headers: { authorization: `Bearer ${token}` } }
    );
    if (r.status === 404 || r.status === 400) return { valid: false, orderId: '' };
    if (!r.ok) throw Object.assign(new Error('play_check_failed'), { status: 502 });
    const p = await r.json();
    return { valid: Number(p.purchaseState) === 0, orderId: p.orderId || '' };
  }

  /**
   * Play Integrity: Google decodes the token the app got and says whether this is our real
   * app from Play, on a real phone, installed by a Play user. Returns the token payload.
   */
  async function decodeIntegrity(integrityToken) {
    const token = await accessToken(SCOPE_INTEGRITY);
    const r = await doFetch(
      `https://playintegrity.googleapis.com/v1/${encodeURIComponent(packageName)}:decodeIntegrityToken`,
      {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ integrity_token: integrityToken }),
      }
    );
    if (r.status === 400) return null;
    if (!r.ok) throw Object.assign(new Error('integrity_check_failed'), { status: 502 });
    const data = await r.json();
    return data.tokenPayloadExternal || null;
  }

  const projectId = firebaseProjectId || (sa && sa.project_id) || '';

  /**
   * Sends one push. Returns 'sent', 'invalid_token' (remove it) or 'failed'.
   */
  async function sendPush(deviceToken, { title, body, data = {} }) {
    if (!sa || !projectId) return 'failed';
    try {
      const token = await accessToken(SCOPE_FCM);
      const r = await doFetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/messages:send`, {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({
          message: {
            token: deviceToken,
            notification: { title, body },
            data: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)])),
            android: { priority: 'high', notification: { channel_id: 'brainpal_friends' } },
          },
        }),
      });
      if (r.ok) return 'sent';
      if (r.status === 404 || r.status === 400) return 'invalid_token';
      return 'failed';
    } catch {
      return 'failed';
    }
  }

  // ── Subscription prices (Play Console → Monetize → Subscriptions), used by /admin ──
  const appBase = () =>
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}`;

  async function getSubscriptionProduct(productId) {
    const token = await accessToken(SCOPE_PLAY);
    const r = await doFetch(`${appBase()}/subscriptions/${encodeURIComponent(productId)}`, {
      headers: { authorization: `Bearer ${token}` },
    });
    if (r.status === 404) return null;
    if (!r.ok) {
      const text = await r.text().catch(() => '');
      throw Object.assign(new Error('play_price_read_failed'), { status: 502, detail: text.slice(0, 300) });
    }
    return r.json();
  }

  const money = (m) => (m ? Number(m.units || 0) + Number(m.nanos || 0) / 1e9 : 0);

  /**
   * Prices of the Pro plans in one region (default India).
   * Returns [{ productId, basePlanId, state, period, currency, price, found }]
   */
  async function listPrices(productIds, regionCode = 'IN') {
    const out = [];
    for (const productId of productIds) {
      const sub = await getSubscriptionProduct(productId);
      if (!sub) {
        out.push({ productId, basePlanId: '', state: 'NOT_FOUND', period: '', currency: '', price: 0, found: false });
        continue;
      }
      for (const bp of sub.basePlans || []) {
        const rc = (bp.regionalConfigs || []).find((c) => c.regionCode === regionCode);
        const period =
          (bp.autoRenewingBasePlanType && bp.autoRenewingBasePlanType.billingPeriodDuration) ||
          (bp.prepaidBasePlanType && bp.prepaidBasePlanType.billingPeriodDuration) ||
          '';
        out.push({
          productId,
          basePlanId: bp.basePlanId,
          state: bp.state || '',
          period,
          currency: rc && rc.price ? rc.price.currencyCode : '',
          price: rc ? money(rc.price) : 0,
          found: !!rc,
        });
      }
    }
    return out;
  }

  /**
   * Changes the price of one base plan in one region (e.g. India ₹199).
   * People who already pay keep their old price; new buyers get the new one (Google's rule).
   */
  async function setPrice(productId, basePlanId, regionCode, amount) {
    const value = Number(amount);
    if (!(value > 0) || value > 100000) throw Object.assign(new Error('bad_price'), { status: 400 });
    const sub = await getSubscriptionProduct(productId);
    if (!sub) throw Object.assign(new Error('product_not_found'), { status: 404 });
    const bp = (sub.basePlans || []).find((b) => b.basePlanId === basePlanId);
    if (!bp) throw Object.assign(new Error('base_plan_not_found'), { status: 404 });
    const rc = (bp.regionalConfigs || []).find((c) => c.regionCode === regionCode);
    if (!rc) throw Object.assign(new Error('region_not_found'), { status: 404 });
    const units = Math.floor(value);
    const nanos = Math.round((value - units) * 1e9);
    rc.price = { currencyCode: rc.price ? rc.price.currencyCode : 'INR', units: String(units), nanos };
    const token = await accessToken(SCOPE_PLAY);
    const r = await doFetch(
      `${appBase()}/subscriptions/${encodeURIComponent(productId)}?updateMask=basePlans&regionsVersion.version=2022%2F02`,
      {
        method: 'PATCH',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify(sub),
      }
    );
    if (!r.ok) {
      const text = await r.text().catch(() => '');
      throw Object.assign(new Error('play_price_update_failed'), { status: 502, detail: text.slice(0, 300) });
    }
    return { productId, basePlanId, regionCode, price: value, currency: rc.price.currencyCode };
  }

  /**
   * User Choice Billing (India): every purchase paid outside Google Play (our Razorpay UPI)
   * must be reported to Google with the externalTransactionToken the app got from the
   * choice screen. amountPaise includes 18% GST.
   * https://developers.google.com/android-publisher/api-ref/rest/v3/externaltransactions
   */
  async function reportExternalTransaction({ id, amountPaise, externalTransactionToken, timeMs }) {
    const token = await accessToken(SCOPE_PLAY);
    const total = Math.round(Number(amountPaise) * 10000); // paise -> micros
    const preTax = Math.round(total / 1.18);
    const body = {
      originalPreTaxAmount: { priceMicros: String(preTax), currency: 'INR' },
      originalTaxAmount: { priceMicros: String(total - preTax), currency: 'INR' },
      transactionTime: new Date(timeMs || Date.now()).toISOString(),
      oneTimeTransaction: { externalTransactionToken },
      userTaxAddress: { regionCode: 'IN' },
    };
    const r = await doFetch(
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(
        packageName
      )}/externalTransactions?externalTransactionId=${encodeURIComponent(id)}`,
      {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify(body),
      }
    );
    if (!r.ok && r.status !== 409) {
      const text = await r.text().catch(() => '');
      throw Object.assign(new Error('play_report_failed'), { status: 502, detail: text.slice(0, 300) });
    }
    return true;
  }

  return {
    configured: !!sa,
    reportExternalTransaction,
    pushConfigured: !!sa && !!projectId,
    verifySubscription,
    verifyProduct,
    decodeIntegrity,
    packageName,
    sendPush,
    listPrices,
    setPrice,
  };
}

module.exports = { createGoogle, parseServiceAccount };
