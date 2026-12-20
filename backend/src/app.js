'use strict';

/**
 * BrainPal backend.
 * Endpoint names and JSON fields follow the original BrainPal app
 * (br_user_id, short_link, stats_date, splits, rot_score, ...).
 */

const crypto = require('crypto');
const express = require('express');
const { createGoogle } = require('./google');
const { createRazorpay } = require('./razorpay');
const { mountAdmin, readSettings } = require('./admin');
const { mountLegal } = require('./legal');

const ID_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O/1/I/L
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const ID_RE = /^[A-Z0-9]{6,12}$/;
const REACTION_KINDS = new Set(['high_five', 'tomato', 'egg']);
const UNINSTALLED_AFTER_MS = 3 * 24 * 60 * 60 * 1000;
const MAX_FRIENDS = 50;

function newId(len = 8) {
  const bytes = crypto.randomBytes(len);
  let out = '';
  for (let i = 0; i < len; i++) out += ID_ALPHABET[bytes[i] % ID_ALPHABET.length];
  return out;
}

const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');

/** 0 Fresh, 1 Strain, 2 Drained, 3 Very tired, 4 Rotten (same 5 states as BrainPal). */
function rotScore(count) {
  if (count <= 0) return 0;
  if (count < 30) return 1;
  if (count < 80) return 2;
  if (count < 150) return 3;
  return 4;
}

function cleanName(v) {
  return String(v ?? '')
    .replace(/[\u0000-\u001f<>]/g, '')
    .trim()
    .slice(0, 30);
}

function normalizeId(v) {
  return String(v ?? '').trim().toUpperCase().replace(/^BP-/, '');
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

/** Tiny in-memory rate limiter (per key, fixed window). */
function rateLimiter({ windowMs, max }) {
  const hits = new Map();
  return (key) => {
    const now = Date.now();
    const entry = hits.get(key);
    if (!entry || now - entry.start > windowMs) {
      hits.set(key, { start: now, count: 1 });
      if (hits.size > 10000) {
        for (const [k, e] of hits) if (now - e.start > windowMs) hits.delete(k);
      }
      return true;
    }
    entry.count++;
    return entry.count <= max;
  };
}

function createApp(db, options = {}) {
  const app = express();
  app.set('trust proxy', true);
  // Keep the raw body too: the Razorpay webhook signature is checked on the exact bytes.
  // 3 MB: full cloud backups (every count, hour-by-hour, sessions, settings) grow with use.
  app.use(express.json({ limit: '3mb', verify: (req, res, buf) => { req.rawBody = buf; } }));

  // The app's Play Store ID (applicationId in android/app/build.gradle.kts).
  const androidPackage = options.androidPackage || 'com.lhkmedia.reelbreak';
  const playStoreUrl =
    options.playStoreUrl || `https://play.google.com/store/apps/details?id=${androidPackage}`;
  const publicUrl = (req) =>
    (options.publicUrl || `${req.protocol}://${req.get('host')}`).replace(/\/+$/, '');

  const registerLimit = rateLimiter({ windowMs: 60 * 60 * 1000, max: 20 });
  const reactionLimit = rateLimiter({ windowMs: 24 * 60 * 60 * 1000, max: 30 });

  const wrap = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

  // Google Play (Pro purchases) + Firebase push. Tests pass options.google.
  const google =
    options.google ||
    createGoogle({
      serviceAccountJson: options.googleServiceAccountJson,
      packageName: androidPackage,
      firebaseProjectId: options.firebaseProjectId,
    });
  // Razorpay UPI (QR / payment link). Tests pass options.razorpay.
  const rzp =
    options.razorpay ||
    createRazorpay({
      keyId: options.razorpayKeyId,
      keySecret: options.razorpayKeySecret,
      webhookSecret: options.razorpayWebhookSecret,
    });

  const proProducts = String(options.proProductIds || 'reelbreak_pro_monthly,reelbreak_pro_yearly')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  const passProduct = String(options.proPassId || 'reelbreak_pro_pass');
  const passDays = parseInt(options.proPassDays, 10) || 30;

  /** Push to every phone of a user. Never throws, never slows the request. */
  const pushTo = (userId, message) => {
    if (!google.pushConfigured) return;
    (async () => {
      const { rows } = await db.query('SELECT token FROM push_tokens WHERE user_id = $1', [userId]);
      for (const r of rows) {
        const result = await google.sendPush(r.token, message);
        if (result === 'invalid_token') await db.query('DELETE FROM push_tokens WHERE token = $1', [r.token]);
      }
    })().catch(() => {});
  };

  // ── Auth ────────────────────────────────────────────────────────────────
  const auth = wrap(async (req, res, next) => {
    const header = req.get('authorization') || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (!token) return res.status(401).json({ error: 'missing_token' });
    const { rows } = await db.query(
      'SELECT u.* FROM auth_tokens t JOIN users u ON u.id = t.user_id WHERE t.token_hash = $1',
      [sha256(token)]
    );
    if (!rows.length) return res.status(401).json({ error: 'invalid_token' });
    req.user = rows[0];
    req.tokenHash = sha256(token);
    const now = Date.now();
    if (now - Number(req.user.last_seen_ms) > 60 * 1000) {
      await db.query('UPDATE users SET last_seen_ms = $1 WHERE id = $2', [now, req.user.id]);
    }
    next();
  });

  const isFriend = async (userId, otherId) => {
    const { rows } = await db.query(
      'SELECT 1 FROM friendships WHERE user_id = $1 AND friend_id = $2',
      [userId, otherId]
    );
    return rows.length > 0;
  };

  const publicUser = (u) => ({
    br_user_id: u.id,
    display_name: u.display_name || 'Your Friend',
    display_photo_url: u.display_photo_url || '',
  });

  const isUninstalled = (u) => Date.now() - Number(u.last_seen_ms) > UNINSTALLED_AFTER_MS;

  /** Creates a user (unique id) and returns its id. */
  const createUser = async ({ deviceId = '', name = '', googleSub = null, email = '' }) => {
    const now = Date.now();
    let id = newId();
    for (let i = 0; i < 5; i++) {
      const { rows } = await db.query('SELECT 1 FROM users WHERE id = $1', [id]);
      if (!rows.length) break;
      id = newId();
    }
    await db.query(
      `INSERT INTO users (id, android_device_id, display_name, created_ms, last_seen_ms, google_sub, email)
       VALUES ($1, $2, $3, $4, $4, $5, $6)`,
      [id, deviceId, name, now, googleSub, email]
    );
    return id;
  };

  /** New secret token for a user (one per phone). */
  const issueToken = async (userId) => {
    const token = crypto.randomBytes(32).toString('base64url');
    await db.query('INSERT INTO auth_tokens (token_hash, user_id, created_ms) VALUES ($1, $2, $3)', [
      sha256(token),
      userId,
      Date.now(),
    ]);
    return token;
  };

  const optionalAuth = wrap(async (req, res, next) => {
    const header = req.get('authorization') || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (token) {
      const { rows } = await db.query(
        'SELECT u.* FROM auth_tokens t JOIN users u ON u.id = t.user_id WHERE t.token_hash = $1',
        [sha256(token)]
      );
      if (rows.length) req.user = rows[0];
    }
    next();
  });

  /** Verifies a Google ID token. Tests can pass options.verifyGoogleToken. */
  const verifyGoogleToken =
    options.verifyGoogleToken ||
    (async (idToken) => {
      const allowed = (options.googleClientIds || '')
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);
      if (!allowed.length) throw Object.assign(new Error('google_not_configured'), { status: 503 });
      const r = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`);
      if (!r.ok) throw Object.assign(new Error('invalid_google_token'), { status: 401 });
      const info = await r.json();
      if (!allowed.includes(info.aud)) throw Object.assign(new Error('invalid_google_token'), { status: 401 });
      if (!['accounts.google.com', 'https://accounts.google.com'].includes(info.iss)) {
        throw Object.assign(new Error('invalid_google_token'), { status: 401 });
      }
      if (Number(info.exp) * 1000 < Date.now()) throw Object.assign(new Error('invalid_google_token'), { status: 401 });
      return { sub: info.sub, email: info.email || '', name: info.name || '' };
    });

  app.get('/health', (req, res) => res.json({ ok: true, server_time_ms: Date.now() }));

  /** Version info for the "update available" prompt. */
  app.get('/app/config', wrap(async (req, res) => {
    const settings = await readSettings(db);
    res.json({
      settings,
      latest_version_code: parseInt(options.latestVersionCode, 10) || 0,
      min_version_code: parseInt(options.minVersionCode, 10) || 0,
      play_store_url: playStoreUrl,
      update_message: options.updateMessage || 'A new version of ReelBreak is ready.',
      billing_verified: !!google.configured,
      pro_product_ids: proProducts,
      push_enabled: !!google.pushConfigured,
      upi: upiInfo(settings),
    });
  }));

  // ── Razorpay UPI (User Choice Billing, India) ──────────────────────────────
  /**
   * Plans paid once with UPI: "year" (365 days, "Pay once for 1 year. No renewal.")
   * and "pass" (PRO_PASS_DAYS days). Prices in rupees come from the admin dashboard.
   * mode: off | choice (Google's choice screen, needs Google's approval) | test (button on
   * the Pro screen, ONLY for testing before approval).
   */
  function upiInfo(settings) {
    // Payments switched off in the admin dashboard = no UPI either.
    const mode = rzp.configured && settings.payments === 'on' ? settings.upi_payments || 'off' : 'off';
    const plans = [];
    const year = parseInt(settings.rzp_price_year, 10);
    const pass = parseInt(settings.rzp_price_pass, 10);
    if (year > 0) plans.push({ id: 'year', rupees: year, days: 365 });
    if (pass > 0) plans.push({ id: 'pass', rupees: pass, days: passDays });
    return { enabled: mode !== 'off' && plans.length > 0, mode, plans };
  }

  /** Marks a Razorpay payment paid (once), adds the Pro days and reports it to Google. */
  async function grantUpi(row) {
    const now = Date.now();
    const upd = await db.query(
      `UPDATE rzp_payments SET status = 'paid', paid_ms = $1 WHERE id = $2 AND status <> 'paid' RETURNING *`,
      [now, row.id]
    );
    if (!upd.rows.length) return false; // already done
    const r = upd.rows[0];
    const u = await db.query('SELECT pro_until FROM users WHERE id = $1', [r.user_id]);
    const current = Number(u.rows[0]?.pro_until) || 0;
    const until = Math.max(now, current) + Number(r.days) * 24 * 60 * 60 * 1000;
    await db.query('UPDATE users SET pro_until = $1 WHERE id = $2', [until, r.user_id]);
    await db.query(
      `INSERT INTO purchases (token_hash, user_id, product_id, expiry_ms, offer, created_ms, updated_ms)
       VALUES ($1, $2, $3, $4, 'upi', $5, $5) ON CONFLICT (token_hash) DO NOTHING`,
      [sha256('rzp:' + r.id), r.user_id, 'upi_' + r.plan, until, now]
    );
    if (r.ext_token && google.configured && google.reportExternalTransaction) {
      try {
        await google.reportExternalTransaction({
          id: r.id.replace(/[^A-Za-z0-9_-]/g, '_'),
          amountPaise: r.amount_paise,
          externalTransactionToken: r.ext_token,
          timeMs: now,
        });
        await db.query('UPDATE rzp_payments SET reported = TRUE WHERE id = $1', [r.id]);
      } catch (e) {
        console.error('Google external transaction report failed', r.id, e.detail || e.message);
      }
    }
    return true;
  }

  /** Starts a UPI payment: method "qr" (QR code to scan) or "link" (UPI apps / share with a parent). */
  app.post(
    '/pay/upi/start',
    auth,
    wrap(async (req, res) => {
      const settings = await readSettings(db);
      const info = upiInfo(settings);
      if (!info.enabled) return res.status(503).json({ error: 'upi_not_enabled' });
      const plan = info.plans.find((p) => p.id === String(req.body?.plan || ''));
      if (!plan) return res.status(400).json({ error: 'bad_plan' });
      const method = req.body?.method === 'link' ? 'link' : 'qr';
      const extToken = String(req.body?.external_transaction_token || '').slice(0, 500);
      const amount = plan.rupees * 100;
      const nowS = Math.floor(Date.now() / 1000);
      const notes = { user_id: req.user.id, plan: plan.id };
      const description = plan.id === 'year' ? 'ReelBreak Pro · 1 year' : `ReelBreak Pro · ${plan.days} days`;
      let id, url, expiresS;
      if (method === 'qr') {
        expiresS = nowS + 15 * 60;
        const q = await rzp.createQr({ amount, description, closeBy: expiresS, notes });
        id = q.id;
        url = q.imageUrl;
      } else {
        expiresS = nowS + 24 * 60 * 60;
        const l = await rzp.createLink({ amount, description, expireBy: expiresS, notes });
        id = l.id;
        url = l.shortUrl;
      }
      await db.query(
        `INSERT INTO rzp_payments (id, user_id, plan, kind, amount_paise, days, ext_token, url, created_ms)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
        [id, req.user.id, plan.id, method, amount, plan.days, extToken, url, Date.now()]
      );
      res.json({ ref: id, method, url, rupees: plan.rupees, days: plan.days, expires_ms: expiresS * 1000 });
    })
  );

  /** The app asks every few seconds: has this UPI payment come in? */
  app.get(
    '/pay/upi/status',
    auth,
    wrap(async (req, res) => {
      const ref = String(req.query.ref || '');
      const { rows } = await db.query('SELECT * FROM rzp_payments WHERE id = $1 AND user_id = $2', [ref, req.user.id]);
      if (!rows.length) return res.status(404).json({ error: 'not_found' });
      let row = rows[0];
      if (row.status !== 'paid') {
        let paid = false;
        try {
          paid = row.kind === 'qr' ? await rzp.qrPaid(row.id) : await rzp.linkPaid(row.id);
        } catch (_) {
          paid = false;
        }
        if (paid) await grantUpi(row);
      }
      const r2 = await db.query('SELECT status FROM rzp_payments WHERE id = $1', [ref]);
      const u = await db.query('SELECT pro_until FROM users WHERE id = $1', [req.user.id]);
      res.json({ paid: r2.rows[0]?.status === 'paid', pro_until: Number(u.rows[0]?.pro_until) || 0 });
    })
  );

  /**
   * Razorpay webhook (Dashboard → Webhooks → URL: <server>/pay/razorpay/webhook,
   * events qr_code.credited + payment_link.paid, secret = RAZORPAY_WEBHOOK_SECRET).
   * Makes Pro turn on even if the app was closed during payment.
   */
  app.post(
    '/pay/razorpay/webhook',
    wrap(async (req, res) => {
      if (!rzp.verifyWebhook(req.rawBody, req.get('x-razorpay-signature'))) {
        return res.status(400).json({ error: 'bad_signature' });
      }
      const ev = String(req.body?.event || '');
      const p = req.body?.payload || {};
      let id = '';
      if (ev === 'qr_code.credited') id = p.qr_code?.entity?.id || '';
      if (ev === 'payment_link.paid') id = p.payment_link?.entity?.id || '';
      if (id) {
        const { rows } = await db.query('SELECT * FROM rzp_payments WHERE id = $1', [id]);
        if (rows.length) await grantUpi(rows[0]);
      }
      res.json({ ok: true });
    })
  );

  /** First launch: creates an account for this phone. Returns a secret token (store it!). */
  app.post(
    '/auth/register',
    wrap(async (req, res) => {
      if (!registerLimit(req.ip || 'x')) return res.status(429).json({ error: 'too_many_requests' });
      const deviceId = String(req.body?.android_device_id ?? '').slice(0, 64);
      const name = cleanName(req.body?.display_name);
      const id = await createUser({ deviceId, name });
      const token = await issueToken(id);
      res.status(201).json({ br_user_id: id, token, display_name: name });
    })
  );

  /**
   * Google login. With a token: links Google to this account (or switches to the
   * account that already has this Google login, e.g. after reinstall). Without: logs in / creates.
   */
  app.post(
    '/auth/google',
    optionalAuth,
    wrap(async (req, res) => {
      const idToken = String(req.body?.id_token ?? '');
      if (!idToken) return res.status(400).json({ error: 'missing_id_token' });
      let g;
      try {
        g = await verifyGoogleToken(idToken);
      } catch (e) {
        return res.status(e.status || 401).json({ error: e.message || 'invalid_google_token' });
      }
      const existing = await db.query('SELECT * FROM users WHERE google_sub = $1', [g.sub]);
      let userId;
      let restored = false;
      if (existing.rows.length) {
        userId = existing.rows[0].id;
        restored = !req.user || req.user.id !== userId;
      } else if (req.user) {
        userId = req.user.id;
        await db.query(
          `UPDATE users SET google_sub = $1, email = $2,
             display_name = CASE WHEN display_name = '' THEN $3 ELSE display_name END WHERE id = $4`,
          [g.sub, String(g.email).slice(0, 200), cleanName(g.name), userId]
        );
      } else {
        const deviceId = String(req.body?.android_device_id ?? '').slice(0, 64);
        userId = await createUser({ deviceId, name: cleanName(g.name), googleSub: g.sub, email: String(g.email).slice(0, 200) });
      }
      const token = await issueToken(userId);
      const { rows } = await db.query('SELECT * FROM users WHERE id = $1', [userId]);
      res.json({ ...publicUser(rows[0]), token, email: rows[0].email, restored });
    })
  );

  app.post(
    '/auth/logout',
    auth,
    wrap(async (req, res) => {
      await db.query('DELETE FROM auth_tokens WHERE token_hash = $1', [req.tokenHash]);
      res.json({ ok: true });
    })
  );

  app.get(
    '/auth/me',
    auth,
    wrap(async (req, res) => {
      const u = req.user;
      res.json({
        ...publicUser(u),
        daily_limit: u.daily_limit,
        email: u.email,
        google_linked: !!u.google_sub,
        pro_until: Number(u.pro_until),
        invited_by: u.invited_by,
        give_get_granted: !!u.give_get_granted,
        server_time_ms: Date.now(),
      });
    })
  );

  /**
   * "You vs everyone on BrainPal" for Weekly Wrapped.
   * ?from=YYYY-MM-DD&to=YYYY-MM-DD. Compares this user's reels per day with every
   * user who synced in that range. less_than_pct = % of people who scrolled MORE.
   * Returns enough=false when fewer than 5 people have data (the number would mean nothing).
   */
  app.get(
    '/stats/compare',
    auth,
    wrap(async (req, res) => {
      const re = /^\d{4}-\d{2}-\d{2}$/;
      const from = String(req.query.from || '');
      const to = String(req.query.to || '');
      if (!re.test(from) || !re.test(to) || from > to) return res.status(400).json({ error: 'bad_range' });
      const days = Math.max(1, Math.round((Date.parse(to) - Date.parse(from)) / 86400000) + 1);
      const { rows } = await db.query(
        `SELECT user_id, SUM(reel_count) AS total FROM daily_splits
         WHERE stats_date >= $1 AND stats_date <= $2 GROUP BY user_id`,
        [from, to]
      );
      const perDay = rows.map((r) => ({ id: r.user_id, v: Number(r.total) / days }));
      const mine = perDay.find((r) => r.id === req.user.id);
      const others = perDay.filter((r) => r.id !== req.user.id);
      const myPerDay = mine ? mine.v : 0;
      if (others.length < 5) return res.json({ enough: false, users: others.length });
      const more = others.filter((r) => r.v > myPerDay).length;
      const avg = others.reduce((a, r) => a + r.v, 0) / others.length;
      res.json({
        enough: true,
        users: others.length,
        my_per_day: Math.round(myPerDay),
        everyone_per_day: Math.round(avg),
        less_than_pct: Math.round((more / others.length) * 100),
      });
    })
  );

  /**
   * This user's day-by-day counts kept on the server (from the battle sync), so a
   * reinstall / new phone gets the full history back after Google sign-in.
   * Per day and app the highest count of any of the user's phones is used.
   */
  app.get(
    '/stats/my_history',
    auth,
    wrap(async (req, res) => {
      const { rows } = await db.query(
        `SELECT stats_date, app_package, MAX(reel_count) AS reels, MAX(view_duration_ms) AS ms
         FROM daily_splits WHERE user_id = $1 GROUP BY stats_date, app_package ORDER BY stats_date`,
        [req.user.id]
      );
      const days = new Map();
      for (const r of rows) {
        const d = days.get(r.stats_date) || { date: r.stats_date, apps: {}, seconds: 0 };
        d.apps[r.app_package] = Number(r.reels) || 0;
        d.seconds += Math.round((Number(r.ms) || 0) / 1000);
        days.set(r.stats_date, d);
      }
      res.json({ days: [...days.values()].slice(-400) });
    })
  );

  /** Deletes the account and all its data from the server. */
  app.post(
    '/account/delete',
    auth,
    wrap(async (req, res) => {
      const id = req.user.id;
      await db.query('DELETE FROM friendships WHERE user_id = $1 OR friend_id = $1', [id]);
      await db.query('DELETE FROM daily_splits WHERE user_id = $1', [id]);
      await db.query('DELETE FROM reactions WHERE from_user = $1 OR to_user = $1', [id]);
      await db.query('DELETE FROM votes WHERE voter_id = $1 OR target_id = $1', [id]);
      await db.query('UPDATE feedback SET user_id = NULL WHERE user_id = $1', [id]);
      await db.query('DELETE FROM auth_tokens WHERE user_id = $1', [id]);
      await db.query('DELETE FROM push_tokens WHERE user_id = $1', [id]);
      await db.query('DELETE FROM integrity_checks WHERE user_id = $1', [id]);
      await db.query('DELETE FROM users WHERE id = $1', [id]);
      res.json({ ok: true });
    })
  );

  // ── Cloud backup (settings + history) ───────────────────────────────────
  app.post(
    '/backup/upload',
    auth,
    wrap(async (req, res) => {
      const data = req.body?.data;
      if (data == null || typeof data !== 'object' || Array.isArray(data)) return res.status(400).json({ error: 'invalid_backup' });
      // Merge with the backup already on the server, so a phone that has less (e.g. just
      // reinstalled, not restored yet) can never wipe saved history:
      // keys missing now are kept, counts keep the bigger number, session logs the longer one.
      const old = await db.query('SELECT backup_json FROM users WHERE id = $1', [req.user.id]);
      let merged = data;
      try {
        const prev = old.rows[0]?.backup_json ? JSON.parse(old.rows[0].backup_json) : null;
        if (prev && typeof prev === 'object') {
          merged = { ...prev, ...data };
          const countKey = /^(reels_daily_|reels_app_|reels_hour_|reels_seconds_|best_streak)/;
          for (const [k, v] of Object.entries(prev)) {
            if (!(k in data)) continue;
            if (countKey.test(k) && typeof v === 'number' && typeof data[k] === 'number') merged[k] = Math.max(v, data[k]);
            if (k.startsWith('sessions_') && typeof v === 'string' && typeof data[k] === 'string' && v.length > data[k].length) merged[k] = v;
          }
        }
      } catch (_) {
        merged = data;
      }
      const json = JSON.stringify(merged);
      if (json.length > 2.5 * 1024 * 1024) return res.status(413).json({ error: 'backup_too_large' });
      const now = Date.now();
      await db.query('UPDATE users SET backup_json = $1, backup_ms = $2 WHERE id = $3', [json, now, req.user.id]);
      res.json({ ok: true, backup_ms: now });
    })
  );

  app.get(
    '/backup/download',
    auth,
    wrap(async (req, res) => {
      const { rows } = await db.query('SELECT backup_json, backup_ms FROM users WHERE id = $1', [req.user.id]);
      const r = rows[0];
      res.json({ data: r?.backup_json ? JSON.parse(r.backup_json) : null, backup_ms: Number(r?.backup_ms || 0) });
    })
  );

  // ── Feedback ────────────────────────────────────────────────────────────
  app.post(
    '/feedback',
    optionalAuth,
    wrap(async (req, res) => {
      const kind = String(req.body?.kind ?? '');
      if (!['issue', 'idea', 'review', 'uninstall'].includes(kind)) return res.status(400).json({ error: 'invalid_kind' });
      const message = String(req.body?.message ?? '').trim().slice(0, 2000);
      if (!message) return res.status(400).json({ error: 'empty_message' });
      if (!registerLimit(`fb|${req.ip}`)) return res.status(429).json({ error: 'too_many_requests' });
      await db.query(
        `INSERT INTO feedback (user_id, kind, category, message, app_version, created_ms) VALUES ($1, $2, $3, $4, $5, $6)`,
        [
          req.user?.id ?? null,
          kind,
          String(req.body?.category ?? '').slice(0, 60),
          message,
          String(req.body?.app_version ?? '').slice(0, 30),
          Date.now(),
        ]
      );
      res.json({ ok: true });
    })
  );

  // ── "Ask friends which app I scroll" ────────────────────────────────────
  app.post(
    '/vote/cast',
    auth,
    wrap(async (req, res) => {
      const target = normalizeId(req.body?.target_br_user_id);
      const appKey = String(req.body?.app_key ?? '');
      if (!ID_RE.test(target) || !['instagram', 'youtube', 'facebook', 'snapchat', 'tiktok'].includes(appKey)) {
        return res.status(400).json({ error: 'bad_request' });
      }
      if (!(await isFriend(req.user.id, target))) return res.status(403).json({ error: 'not_friends' });
      await db.query(
        `INSERT INTO votes (voter_id, target_id, app_key, created_ms) VALUES ($1, $2, $3, $4)
         ON CONFLICT (voter_id, target_id) DO UPDATE SET app_key = EXCLUDED.app_key, created_ms = EXCLUDED.created_ms`,
        [req.user.id, target, appKey, Date.now()]
      );
      res.json({ ok: true });
    })
  );

  app.get(
    '/invite/get_vote_summary',
    auth,
    wrap(async (req, res) => {
      const { rows } = await db.query(
        'SELECT app_key, COUNT(*)::int AS n FROM votes WHERE target_id = $1 GROUP BY app_key',
        [req.user.id]
      );
      const votes = {};
      let total = 0;
      for (const r of rows) {
        votes[r.app_key] = Number(r.n);
        total += Number(r.n);
      }
      res.json({ total, votes });
    })
  );

  app.post(
    '/auth/profile',
    auth,
    wrap(async (req, res) => {
      const u = req.user;
      const name = req.body?.display_name !== undefined ? cleanName(req.body.display_name) : u.display_name;
      let photo = u.display_photo_url;
      if (req.body?.display_photo_url !== undefined) {
        const p = String(req.body.display_photo_url).slice(0, 500);
        photo = p === '' || /^https:\/\//.test(p) ? p : u.display_photo_url;
      }
      let limit = u.daily_limit;
      if (req.body?.daily_limit !== undefined) {
        const l = parseInt(req.body.daily_limit, 10);
        if (Number.isFinite(l) && l >= 1 && l <= 10000) limit = l;
      }
      const foundVia = req.body?.found_via !== undefined ? String(req.body.found_via).slice(0, 40) : u.found_via;
      const creator = req.body?.creator_code !== undefined ? cleanName(req.body.creator_code) : u.creator_code;
      await db.query(
        `UPDATE users SET display_name = $1, display_photo_url = $2, daily_limit = $3,
           found_via = $4, creator_code = $5 WHERE id = $6`,
        [name, photo, limit, foundVia, creator, u.id]
      );
      res.json({ ok: true, display_name: name, display_photo_url: photo, daily_limit: limit });
    })
  );

  // ── Invite ──────────────────────────────────────────────────────────────
  app.post(
    '/invite/create_link',
    auth,
    wrap(async (req, res) => {
      res.json({
        br_user_id: req.user.id,
        invite_code: req.user.id,
        short_link: `${publicUrl(req)}/i/${req.user.id}`,
      });
    })
  );

  app.get(
    '/invite/get_invite_details',
    auth,
    wrap(async (req, res) => {
      const inviterId = normalizeId(req.query.invited_by_br_user_id);
      if (!ID_RE.test(inviterId)) return res.status(400).json({ error: 'invalid_code' });
      const { rows } = await db.query('SELECT * FROM users WHERE id = $1', [inviterId]);
      if (!rows.length) return res.status(404).json({ error: 'user_not_found' });
      res.json({
        ...publicUser(rows[0]),
        give_get: true,
        already_friends: await isFriend(req.user.id, inviterId),
        is_self: inviterId === req.user.id,
      });
    })
  );

  app.post(
    '/invite/accept',
    auth,
    wrap(async (req, res) => {
      const inviterId = normalizeId(req.query.invited_by_br_user_id ?? req.body?.invited_by_br_user_id);
      if (!ID_RE.test(inviterId)) return res.status(400).json({ error: 'invalid_code' });
      if (inviterId === req.user.id) return res.status(400).json({ error: 'cannot_invite_self' });
      const { rows } = await db.query('SELECT * FROM users WHERE id = $1', [inviterId]);
      if (!rows.length) return res.status(404).json({ error: 'user_not_found' });

      if (!(await isFriend(req.user.id, inviterId))) {
        for (const uid of [req.user.id, inviterId]) {
          const c = await db.query('SELECT COUNT(*)::int AS n FROM friendships WHERE user_id = $1', [uid]);
          if (Number(c.rows[0].n) >= MAX_FRIENDS) return res.status(409).json({ error: 'friend_limit_reached' });
        }
        const now = Date.now();
        await db.query(
          `INSERT INTO friendships (user_id, friend_id, since_ms) VALUES ($1, $2, $3)
           ON CONFLICT (user_id, friend_id) DO NOTHING`,
          [req.user.id, inviterId, now]
        );
        await db.query(
          `INSERT INTO friendships (user_id, friend_id, since_ms) VALUES ($1, $2, $3)
           ON CONFLICT (user_id, friend_id) DO NOTHING`,
          [inviterId, req.user.id, now]
        );
        // Give & Get: a NEW user (account < 3 days old) who joins through an invite
        if (!req.user.invited_by && now - Number(req.user.created_ms) < 3 * 86400000) {
          await db.query('UPDATE users SET invited_by = $1 WHERE id = $2 AND invited_by IS NULL', [inviterId, req.user.id]);
        }
      }
      pushTo(inviterId, {
        title: `${req.user.display_name || 'A friend'} joined your Scroll Battle ⚔️`,
        body: 'Fewest reels today wins. Good luck!',
        data: { type: 'friend_joined', route: 'battle' },
      });
      res.json({ message: 'accepted', friend: publicUser(rows[0]) });
    })
  );

  app.get(
    '/invite/friends',
    auth,
    wrap(async (req, res) => {
      const { rows } = await db.query(
        `SELECT u.*, f.since_ms FROM friendships f JOIN users u ON u.id = f.friend_id
         WHERE f.user_id = $1 ORDER BY f.since_ms ASC`,
        [req.user.id]
      );
      res.json({
        friends: rows.map((u) => ({
          ...publicUser(u),
          friend_since_ms: Number(u.since_ms),
          is_uninstalled: isUninstalled(u),
        })),
      });
    })
  );

  app.post(
    '/invite/remove_friend',
    auth,
    wrap(async (req, res) => {
      const friendId = normalizeId(req.query.friend_br_user_id ?? req.body?.friend_br_user_id);
      if (!ID_RE.test(friendId)) return res.status(400).json({ error: 'invalid_id' });
      await db.query(
        'DELETE FROM friendships WHERE (user_id = $1 AND friend_id = $2) OR (user_id = $2 AND friend_id = $1)',
        [req.user.id, friendId]
      );
      res.json({ message: 'removed' });
    })
  );

  // ── Scroll stats ────────────────────────────────────────────────────────
  app.post(
    '/stats/api/v1/user/scroll/update',
    auth,
    wrap(async (req, res) => {
      const body = req.body || {};
      const statsDate = String(body.stats_date ?? '');
      if (!DATE_RE.test(statsDate)) return res.status(400).json({ error: 'invalid_stats_date' });
      const deviceId = String(body.android_device_id ?? 'default').slice(0, 64) || 'default';
      const splits = Array.isArray(body.splits) ? body.splits.slice(0, 20) : [];
      const now = Date.now();

      for (const s of splits) {
        const pkg = String(s?.app_package ?? '').slice(0, 100);
        if (!pkg) continue;
        const count = Math.max(0, Math.min(100000, parseInt(s.reel_count, 10) || 0));
        const dur = Math.max(0, Math.min(86400000, parseInt(s.view_duration_ms, 10) || 0));
        await db.query(
          `INSERT INTO daily_splits
             (user_id, stats_date, android_device_id, app_package, display_name, reel_count, view_duration_ms, updated_ms)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
           ON CONFLICT (user_id, stats_date, android_device_id, app_package)
           DO UPDATE SET display_name = EXCLUDED.display_name,
                         reel_count = GREATEST(daily_splits.reel_count, EXCLUDED.reel_count),
                         view_duration_ms = GREATEST(daily_splits.view_duration_ms, EXCLUDED.view_duration_ms),
                         updated_ms = EXCLUDED.updated_ms`,
          [req.user.id, statsDate, deviceId, pkg, cleanName(s.display_name), count, dur, now]
        );
      }

      const limit = parseInt(body.daily_limit, 10);
      if (Number.isFinite(limit) && limit >= 1 && limit <= 10000) {
        await db.query('UPDATE users SET daily_limit = $1, last_sync_ms = $2 WHERE id = $3', [limit, now, req.user.id]);
      } else {
        await db.query('UPDATE users SET last_sync_ms = $1 WHERE id = $2', [now, req.user.id]);
      }

      // Give & Get: invitee used BrainPal on 3 different days -> both get 7 days of Pro
      let giveGetRewarded = false;
      if (req.user.invited_by && !req.user.give_get_granted) {
        const d = await db.query(
          'SELECT COUNT(DISTINCT stats_date)::int AS n FROM daily_splits WHERE user_id = $1',
          [req.user.id]
        );
        if (Number(d.rows[0].n) >= 3) {
          const week = 7 * 86400000;
          for (const uid of [req.user.id, req.user.invited_by]) {
            await db.query(
              `UPDATE users SET pro_until = (CASE WHEN pro_until > $1 THEN pro_until ELSE $1 END) + $2 WHERE id = $3`,
              [now, week, uid]
            );
          }
          await db.query('UPDATE users SET give_get_granted = TRUE WHERE id = $1', [req.user.id]);
          giveGetRewarded = true;
        }
      }

      res.json({ status: 'ok', server_time_ms: now, other_device_splits: {}, give_get_rewarded: giveGetRewarded });
    })
  );

  /** Total reels per user for one day, for the given user ids. */
  const countsFor = async (userIds, statsDate) => {
    if (!userIds.length) return new Map();
    const { rows } = await db.query(
      `SELECT user_id, SUM(reel_count)::int AS total FROM daily_splits
       WHERE stats_date = $1 AND user_id = ANY($2) GROUP BY user_id`,
      [statsDate, userIds]
    );
    return new Map(rows.map((r) => [r.user_id, Number(r.total)]));
  };

  const duelEntry = (u, count, statsDate, me) => ({
    ...publicUser(u),
    count,
    rot_score: rotScore(count),
    stats_date: statsDate,
    is_pinned: u.id === me,
    is_me: u.id === me,
    is_uninstalled: isUninstalled(u),
    daily_limit: u.daily_limit,
    last_sync_ms: Number(u.last_sync_ms),
  });

  const meAndFriends = async (userId) => {
    const { rows } = await db.query(
      `SELECT u.* FROM users u WHERE u.id = $1
       UNION ALL
       SELECT u.* FROM friendships f JOIN users u ON u.id = f.friend_id WHERE f.user_id = $1`,
      [userId]
    );
    return rows;
  };

  /** Leaderboard: me + all friends for one day, fewest reels first. */
  app.get(
    '/stats/api/v1/duel/friends',
    auth,
    wrap(async (req, res) => {
      const statsDate = String(req.query.stats_date ?? '');
      if (!DATE_RE.test(statsDate)) return res.status(400).json({ error: 'invalid_stats_date' });
      const users = await meAndFriends(req.user.id);
      const counts = await countsFor(users.map((u) => u.id), statsDate);
      const list = users.map((u) => duelEntry(u, counts.get(u.id) ?? 0, statsDate, req.user.id));
      list.sort((a, b) => a.count - b.count || (a.is_me ? -1 : b.is_me ? 1 : 0));
      res.json(list);
    })
  );

  app.get(
    '/stats/api/v1/duel/count',
    auth,
    wrap(async (req, res) => {
      const statsDate = String(req.query.stats_date ?? '');
      const friendId = normalizeId(req.query.friend_br_user_id);
      if (!DATE_RE.test(statsDate) || !ID_RE.test(friendId)) return res.status(400).json({ error: 'bad_request' });
      if (friendId !== req.user.id && !(await isFriend(req.user.id, friendId))) {
        return res.status(403).json({ error: 'not_friends' });
      }
      const { rows } = await db.query('SELECT * FROM users WHERE id = $1', [friendId]);
      if (!rows.length) return res.status(404).json({ error: 'user_not_found' });
      const counts = await countsFor([friendId], statsDate);
      res.json(duelEntry(rows[0], counts.get(friendId) ?? 0, statsDate, req.user.id));
    })
  );

  /** Last 7 days (ending stats_date) for me + friends. */
  app.get(
    '/stats/api/v1/duel/friends_history',
    auth,
    wrap(async (req, res) => {
      const statsDate = String(req.query.stats_date ?? '');
      if (!DATE_RE.test(statsDate)) return res.status(400).json({ error: 'invalid_stats_date' });
      const end = new Date(`${statsDate}T00:00:00Z`);
      const dates = [];
      for (let i = 6; i >= 0; i--) {
        const d = new Date(end.getTime() - i * 86400000);
        dates.push(d.toISOString().slice(0, 10));
      }
      const users = await meAndFriends(req.user.id);
      const ids = users.map((u) => u.id);
      const { rows } = await db.query(
        `SELECT user_id, stats_date, SUM(reel_count)::int AS total FROM daily_splits
         WHERE user_id = ANY($1) AND stats_date = ANY($2) GROUP BY user_id, stats_date`,
        [ids, dates]
      );
      const byKey = new Map(rows.map((r) => [`${r.user_id}|${r.stats_date}`, Number(r.total)]));
      const out = [];
      for (const u of users) {
        for (const d of dates) {
          out.push(duelEntry(u, byKey.get(`${u.id}|${d}`) ?? 0, d, req.user.id));
        }
      }
      res.json(out);
    })
  );

  // ── Reactions (high-five / rotten tomato / rotten egg) ──────────────────
  app.post(
    '/stats/api/v1/friend/reaction',
    auth,
    wrap(async (req, res) => {
      const body = req.body || {};
      const toId = normalizeId(body.to_br_user_id);
      const kind = String(body.kind ?? '');
      const statsDate = String(body.stats_date ?? '');
      if (!ID_RE.test(toId) || !REACTION_KINDS.has(kind) || !DATE_RE.test(statsDate)) {
        return res.status(400).json({ error: 'bad_request' });
      }
      if (!(await isFriend(req.user.id, toId))) return res.status(403).json({ error: 'not_friends' });
      if (!reactionLimit(`${req.user.id}|${toId}`)) return res.status(429).json({ error: 'too_many_reactions' });
      const reels = body.friend_reels == null ? null : Math.max(0, parseInt(body.friend_reels, 10) || 0);
      await db.query(
        `INSERT INTO reactions (from_user, to_user, kind, stats_date, friend_reels, created_ms)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [req.user.id, toId, kind, statsDate, reels, Date.now()]
      );
      const emoji = { high_five: '🙌', tomato: '🍅', egg: '🥚' }[kind] || '👋';
      pushTo(toId, {
        title: `${req.user.display_name || 'A friend'} sent you ${emoji}`,
        body: kind === 'high_five' ? 'Nice job keeping your reels low!' : 'Your friend saw your reel count today 👀',
        data: { type: 'reaction', kind, route: 'battle' },
      });
      res.json({ ok: true });
    })
  );

  /** Reactions I received since `since_ms` (the app polls this). */
  app.get(
    '/stats/api/v1/friend/reactions',
    auth,
    wrap(async (req, res) => {
      const since = Math.max(0, parseInt(req.query.since_ms, 10) || 0);
      const { rows } = await db.query(
        `SELECT r.*, u.display_name AS from_name FROM reactions r JOIN users u ON u.id = r.from_user
         WHERE r.to_user = $1 AND r.created_ms > $2 ORDER BY r.created_ms ASC LIMIT 50`,
        [req.user.id, since]
      );
      res.json({
        server_time_ms: Date.now(),
        reactions: rows.map((r) => ({
          id: r.id,
          from_br_user_id: r.from_user,
          from_display_name: r.from_name || 'Your Friend',
          kind: r.kind,
          stats_date: r.stats_date,
          friend_reels: r.friend_reels,
          created_ms: Number(r.created_ms),
        })),
      });
    })
  );

  // ── Invite landing page: https://<server>/i/<CODE> ─────────────────────
  // ── Push notifications: the app sends its Firebase token here ─────────
  app.post(
    '/push/token',
    auth,
    wrap(async (req, res) => {
      const token = String(req.body?.token ?? '').trim();
      if (token.length < 20 || token.length > 4096) return res.status(400).json({ error: 'bad_token' });
      await db.query(
        `INSERT INTO push_tokens (token, user_id, updated_ms) VALUES ($1, $2, $3)
         ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, updated_ms = EXCLUDED.updated_ms`,
        [token, req.user.id, Date.now()]
      );
      res.json({ ok: true, push_enabled: !!google.pushConfigured });
    })
  );

  // ── Pro subscription (Google Play Billing) ──────────────────────────────
  /**
   * The app sends the Play purchase token after a purchase / restore.
   * The server asks Google if it is real, then saves pro_until on the account.
   */
  app.post(
    '/billing/verify',
    auth,
    wrap(async (req, res) => {
      const productId = String(req.body?.product_id ?? '').trim();
      const purchaseToken = String(req.body?.purchase_token ?? '').trim();
      const offer = ['trial', 'discount'].includes(req.body?.offer) ? req.body.offer : '';
      if (!proProducts.includes(productId) || purchaseToken.length < 10) {
        return res.status(400).json({ error: 'bad_request' });
      }
      if (!google.configured) return res.status(503).json({ error: 'billing_not_configured' });
      const tokenHash = sha256(purchaseToken);
      const owner = await db.query('SELECT user_id FROM purchases WHERE token_hash = $1', [tokenHash]);
      if (owner.rows.length && owner.rows[0].user_id !== req.user.id) {
        // the same purchase moves to this account (e.g. after reinstall / new account)
        await db.query('UPDATE purchases SET user_id = $1 WHERE token_hash = $2', [req.user.id, tokenHash]);
      }
      const result = await google.verifySubscription(productId, purchaseToken);
      const now = Date.now();
      await db.query(
        `INSERT INTO purchases (token_hash, user_id, product_id, expiry_ms, offer, created_ms, updated_ms)
         VALUES ($1, $2, $3, $4, $6, $5, $5)
         ON CONFLICT (token_hash) DO UPDATE SET user_id = EXCLUDED.user_id, product_id = EXCLUDED.product_id,
           expiry_ms = EXCLUDED.expiry_ms, updated_ms = EXCLUDED.updated_ms`,
        [tokenHash, req.user.id, result.productId || productId, result.expiryMs || 0, now, offer]
      );
      let proUntil = Number(req.user.pro_until) || 0;
      if (result.active && result.expiryMs > proUntil) {
        proUntil = result.expiryMs;
        await db.query('UPDATE users SET pro_until = $1 WHERE id = $2', [proUntil, req.user.id]);
      }
      res.json({ active: !!result.active, expiry_ms: result.expiryMs || 0, pro_until: proUntil });
    })
  );

  /**
   * Play Integrity check (anti-piracy). The app sends the token it got from Google + its nonce.
   * Admin setting integrity_mode: off | log (just count) | block (tell the app to stop).
   */
  app.post(
    '/integrity/check',
    auth,
    wrap(async (req, res) => {
      const settings = await readSettings(db);
      const mode = settings.integrity_mode || 'log';
      const token = String(req.body?.token ?? '');
      const nonce = String(req.body?.nonce ?? '');
      if (mode === 'off' || !google.configured || !google.decodeIntegrity) {
        return res.json({ checked: false, action: 'none' });
      }
      if (token.length < 20 || nonce.length < 16) return res.status(400).json({ error: 'bad_request' });
      const payload = await google.decodeIntegrity(token);
      const rd = (payload && payload.requestDetails) || {};
      const fresh = Math.abs(Date.now() - Number(rd.timestampMillis || 0)) < 10 * 60 * 1000;
      if (!payload || rd.nonce !== nonce || rd.requestPackageName !== google.packageName || !fresh) {
        return res.status(400).json({ error: 'integrity_token_invalid' });
      }
      const appVerdict = String((payload.appIntegrity || {}).appRecognitionVerdict || 'UNEVALUATED');
      const licensed = String((payload.accountDetails || {}).appLicensingVerdict || 'UNEVALUATED');
      const deviceList = (payload.deviceIntegrity || {}).deviceRecognitionVerdict || [];
      const deviceOk = Array.isArray(deviceList) && deviceList.includes('MEETS_DEVICE_INTEGRITY');
      await db.query(
        `INSERT INTO integrity_checks (user_id, app_verdict, licensed, device_ok, checked_ms) VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (user_id) DO UPDATE SET app_verdict = EXCLUDED.app_verdict, licensed = EXCLUDED.licensed,
           device_ok = EXCLUDED.device_ok, checked_ms = EXCLUDED.checked_ms`,
        [req.user.id, appVerdict, licensed, deviceOk, Date.now()]
      );
      const pirated = appVerdict === 'UNRECOGNIZED_VERSION' || licensed === 'UNLICENSED';
      res.json({
        checked: true,
        app: appVerdict,
        licensed,
        device_ok: deviceOk,
        action: mode === 'block' && pirated ? 'block' : 'none',
      });
    })
  );

  /** "Pay once" pass: one-time product, adds passDays of Pro once per purchase. */
  app.post(
    '/billing/verify_pass',
    auth,
    wrap(async (req, res) => {
      const productId = String(req.body?.product_id ?? '').trim();
      const purchaseToken = String(req.body?.purchase_token ?? '').trim();
      if (productId !== passProduct || purchaseToken.length < 10) return res.status(400).json({ error: 'bad_request' });
      if (!google.configured || !google.verifyProduct) return res.status(503).json({ error: 'billing_not_configured' });
      const tokenHash = sha256(purchaseToken);
      const seen = await db.query('SELECT 1 FROM purchases WHERE token_hash = $1', [tokenHash]);
      const current = Number(req.user.pro_until) || 0;
      if (seen.rows.length) return res.json({ added: false, pro_until: current });
      const result = await google.verifyProduct(productId, purchaseToken);
      if (!result.valid) return res.status(402).json({ error: 'purchase_not_valid' });
      const now = Date.now();
      const until = Math.max(now, current) + passDays * 24 * 60 * 60 * 1000;
      await db.query(
        `INSERT INTO purchases (token_hash, user_id, product_id, expiry_ms, offer, created_ms, updated_ms)
         VALUES ($1, $2, $3, $4, 'pass', $5, $5)`,
        [tokenHash, req.user.id, productId, until, now]
      );
      await db.query('UPDATE users SET pro_until = $1 WHERE id = $2', [until, req.user.id]);
      res.json({ added: true, pro_until: until });
    })
  );

  app.get(
    '/i/:code',
    wrap(async (req, res) => {
      const code = normalizeId(req.params.code);
      let name = 'Your friend';
      if (ID_RE.test(code)) {
        const { rows } = await db.query('SELECT display_name FROM users WHERE id = $1', [code]);
        if (rows.length && rows[0].display_name) name = rows[0].display_name;
      }
      const safeCode = ID_RE.test(code) ? code : '';
      const intentUrl =
        `intent://invite/${safeCode}#Intent;scheme=reelbreak;package=${androidPackage};` +
        `S.browser_fallback_url=${encodeURIComponent(playStoreUrl)};end`;
      res.set('Content-Type', 'text/html; charset=utf-8');
      res.send(`<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(name)} challenged you on ReelBreak</title>
<meta property="og:title" content="${escapeHtml(name)} challenged you on ReelBreak 🧠">
<meta property="og:description" content="Who scrolls fewer reels today? Join the battle.">
<style>
  body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0A0907;color:#FCFFFA;font-family:system-ui,-apple-system,Roboto,sans-serif;text-align:center}
  .card{max-width:360px;padding:32px 24px}
  .emoji{font-size:64px}
  h1{font-size:24px;margin:16px 0 8px}
  p{color:#A8A69E;line-height:1.5}
  .code{display:inline-block;margin:12px 0 24px;padding:10px 18px;border:1px dashed #FFB367;border-radius:12px;font:700 22px monospace;letter-spacing:3px;color:#FFB367}
  a.btn{display:block;margin:10px 0;padding:16px;border-radius:28px;font-weight:800;text-decoration:none}
  .primary{background:#FFB367;color:#2B1600}
  .secondary{border:2px solid #FFB367;color:#FFB367}
</style></head>
<body><div class="card">
  <div class="emoji">🧠⚔️</div>
  <h1>${escapeHtml(name)} challenged you!</h1>
  <p>Join the ReelBreak battle and find out who scrolls fewer reels today.</p>
  ${safeCode ? `<div class="code">${safeCode}</div>` : ''}
  <a class="btn primary" href="${escapeHtml(intentUrl)}">Open in ReelBreak</a>
  <a class="btn secondary" href="${escapeHtml(playStoreUrl)}">Get ReelBreak</a>
  <p style="font-size:13px">Already have the app? Open Battle → "Join with code" and type the code above.</p>
</div></body></html>`);
    })
  );

  // Public legal pages for Google Play: /privacy, /terms, /delete-account
  mountLegal(app);

  // Admin dashboard: /admin (password = ADMIN_PASSWORD)
  mountAdmin(app, db, { google, proProducts, password: options.adminPassword, wrap });

  // ── Errors ──────────────────────────────────────────────────────────────
  app.use((req, res) => res.status(404).json({ error: 'not_found' }));
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    if (err && err.type === 'entity.parse.failed') return res.status(400).json({ error: 'invalid_json' });
    console.error(err);
    res.status(500).json({ error: 'server_error' });
  });

  return app;
}

module.exports = { createApp, rotScore, newId };
