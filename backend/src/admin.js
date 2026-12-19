'use strict';

/**
 * Admin dashboard: https://<server>/admin
 * Login: any username, password = ADMIN_PASSWORD (browser asks once).
 *
 * Shows users, Pro buyers, feedback; lets you give Pro by hand, change app settings
 * (read by the app from /app/config) and change Pro prices on Google Play.
 */

const crypto = require('crypto');

const DAY = 24 * 60 * 60 * 1000;
const IST_OFFSET = 330 * 60 * 1000; // days start at midnight India time

/** Settings the app reads from /app/config. Empty value = app default. */
const SETTING_KEYS = {
  // Master switch for everything about paying: Pro screen, offers, gift box, UPI.
  // off = the app shows no payment anywhere (no new APK needed to switch).
  payments: ['off', 'on'],
  // While payments are off: 'free' = everyone gets the Pro features, 'locked' = Pro features
  // stay locked and show "Pro is coming soon".
  pro_when_payments_off: ['free', 'locked'],
  require_pro_for_locks: ['default', 'on', 'off'],
  best_plan: ['yearly', 'monthly'],
  show_monthly: ['true', 'false'],
  paywall_title: null,
  paywall_subtitle: null,
  home_notice: null,
  integrity_mode: ['off', 'log', 'block'],
  // Real user reviews for the Pro screen, one per line: "Name | 5 | text". Empty = no reviews shown.
  paywall_reviews: null,
  // Past days / weeks hour-by-hour chart only for Pro (like the real app). Turn on when Pro is live.
  past_stats_need_pro: ['off', 'on'],
  // Razorpay UPI: off | choice (Google choice screen, after Google approves) | test (testing only)
  upi_payments: ['off', 'choice', 'test'],
  rzp_price_year: null, // rupees, e.g. 999 ("Pay once for 1 year")
  rzp_price_pass: null, // rupees, e.g. 149 (30 days)
};

/** Settings that must be a whole number (or empty). */
const NUMERIC = new Set(['rzp_price_year', 'rzp_price_pass']);

/** Longer limit for multi-line settings. */
const MAX_LEN = { paywall_reviews: 3000 };

const DEFAULTS = {
  payments: 'off',
  pro_when_payments_off: 'free',
  require_pro_for_locks: 'default',
  best_plan: 'yearly',
  show_monthly: 'true',
  paywall_title: '',
  paywall_subtitle: '',
  home_notice: '',
  integrity_mode: 'log',
  paywall_reviews: '',
  past_stats_need_pro: 'off',
  upi_payments: 'off',
  rzp_price_year: '',
  rzp_price_pass: '',
};

async function readSettings(db) {
  const out = { ...DEFAULTS };
  try {
    const { rows } = await db.query('SELECT key, value FROM app_settings');
    for (const r of rows) if (r.key in SETTING_KEYS) out[r.key] = r.value;
  } catch {
    // table missing on a very old database: defaults
  }
  return out;
}

const sha = (s) => crypto.createHash('sha256').update(String(s)).digest();

function dayStart(ms) {
  return Math.floor((ms + IST_OFFSET) / DAY) * DAY - IST_OFFSET;
}

function dayLabel(ms) {
  return new Date(ms + IST_OFFSET).toISOString().slice(0, 10);
}

function mountAdmin(app, db, { google, proProducts, password, wrap }) {
  const fails = new Map(); // ip -> { n, until }

  const guard = (req, res, next) => {
    if (!password) {
      return res
        .status(503)
        .type('text/plain')
        .send('Admin is off. Set ADMIN_PASSWORD on the server (Render -> Environment) and redeploy.');
    }
    const ip = req.ip || 'x';
    const f = fails.get(ip);
    if (f && f.n >= 10 && f.until > Date.now()) {
      return res.status(429).type('text/plain').send('Too many wrong passwords. Try again in 15 minutes.');
    }
    const header = req.get('authorization') || '';
    let given = '';
    if (header.startsWith('Basic ')) {
      const decoded = Buffer.from(header.slice(6), 'base64').toString('utf8');
      given = decoded.slice(decoded.indexOf(':') + 1);
    }
    if (given && crypto.timingSafeEqual(sha(given), sha(password))) {
      fails.delete(ip);
      return next();
    }
    if (given) {
      const cur = fails.get(ip) || { n: 0, until: 0 };
      fails.set(ip, { n: cur.n + 1, until: Date.now() + 15 * 60 * 1000 });
    }
    res.set('WWW-Authenticate', 'Basic realm="ReelBreak Admin", charset="UTF-8"');
    return res.status(401).type('text/plain').send('Password needed.');
  };

  const noStore = (req, res, next) => {
    res.set('Cache-Control', 'no-store');
    res.set('X-Robots-Tag', 'noindex');
    next();
  };

  app.use('/admin', noStore, guard);

  app.get('/admin', (req, res) => res.type('html').send(PAGE));

  const num = (v) => Number(v) || 0;

  app.get(
    '/admin/api/overview',
    wrap(async (req, res) => {
      const now = Date.now();
      const today = dayStart(now);
      const from14 = today - 13 * DAY;
      const from30 = today - 29 * DAY;

      const users = await db.query(
        'SELECT created_ms, last_seen_ms, last_sync_ms, google_sub, pro_until FROM users'
      );
      let total = 0;
      let newToday = 0;
      let activeToday = 0;
      let active7 = 0;
      let googleUsers = 0;
      let pro = 0;
      const signups = {};
      for (let d = from14; d <= today; d += DAY) signups[dayLabel(d)] = 0;
      for (const u of users.rows) {
        total++;
        const created = num(u.created_ms);
        const seen = Math.max(num(u.last_seen_ms), num(u.last_sync_ms));
        if (created >= today) newToday++;
        if (seen >= today) activeToday++;
        if (seen >= today - 6 * DAY) active7++;
        if (u.google_sub) googleUsers++;
        if (num(u.pro_until) > now) pro++;
        if (created >= from14) signups[dayLabel(created)] = (signups[dayLabel(created)] || 0) + 1;
      }

      const purchases = await db.query('SELECT product_id, created_ms, updated_ms, expiry_ms FROM purchases');
      const buys = {};
      for (let d = from30; d <= today; d += DAY) buys[dayLabel(d)] = 0;
      const byPlan = {};
      let buysToday = 0;
      let activeSubs = 0;
      for (const p of purchases.rows) {
        const at = num(p.created_ms) || num(p.updated_ms);
        if (at >= from30) buys[dayLabel(at)] = (buys[dayLabel(at)] || 0) + 1;
        if (at >= today) buysToday++;
        if (num(p.expiry_ms) > now) {
          activeSubs++;
          byPlan[p.product_id] = (byPlan[p.product_id] || 0) + 1;
        }
      }

      const friends = await db.query('SELECT COUNT(*) AS n FROM friendships');
      const reels = await db.query('SELECT COALESCE(SUM(reel_count), 0) AS n FROM daily_splits WHERE stats_date = $1', [
        dayLabel(now),
      ]);
      const feedback = await db.query('SELECT COUNT(*) AS n FROM feedback WHERE created_ms >= $1', [today - 6 * DAY]);
      const flagged = await db.query(
        `SELECT COUNT(*) AS n FROM integrity_checks
          WHERE app_verdict = 'UNRECOGNIZED_VERSION' OR licensed = 'UNLICENSED' OR device_ok = FALSE`
      );

      res.json({
        users: { total, new_today: newToday, active_today: activeToday, active_7d: active7, google: googleUsers },
        pro: { users_with_pro: pro, active_subscriptions: activeSubs, by_plan: byPlan, bought_today: buysToday },
        battles: { friend_pairs: Math.floor(num(friends.rows[0].n) / 2) },
        reels_today: num(reels.rows[0].n),
        feedback_7d: num(feedback.rows[0].n),
        integrity_flagged: num(flagged.rows[0].n),
        signups_by_day: signups,
        purchases_by_day: buys,
        billing_connected: !!google.configured,
      });
    })
  );

  app.get(
    '/admin/api/pro',
    wrap(async (req, res) => {
      const { rows } = await db.query(
        `SELECT p.user_id, p.product_id, p.expiry_ms, p.created_ms, p.updated_ms, p.offer,
                u.display_name, u.email, u.pro_until
           FROM purchases p LEFT JOIN users u ON u.id = p.user_id
          ORDER BY p.updated_ms DESC LIMIT 500`
      );
      const now = Date.now();
      const list = rows.map((r) => ({
        user_id: r.user_id,
        name: r.display_name || '',
        email: r.email || '',
        plan: r.product_id,
        offer: r.offer || '',
        bought_ms: num(r.created_ms) || num(r.updated_ms),
        expiry_ms: num(r.expiry_ms),
        active: num(r.expiry_ms) > now,
        source: 'play',
      }));
      // Pro given by hand / Give & Get (no Play purchase)
      const manual = await db.query(
        'SELECT id, display_name, email, pro_until FROM users WHERE pro_until > $1 ORDER BY pro_until DESC LIMIT 500',
        [now]
      );
      const paid = new Set(list.filter((x) => x.active).map((x) => x.user_id));
      for (const u of manual.rows) {
        if (paid.has(u.id)) continue;
        list.push({
          user_id: u.id,
          name: u.display_name || '',
          email: u.email || '',
          plan: 'free_pro_days',
          bought_ms: 0,
          expiry_ms: num(u.pro_until),
          active: true,
          source: 'gift',
        });
      }
      res.json({ list });
    })
  );

  app.get(
    '/admin/api/users',
    wrap(async (req, res) => {
      const q = String(req.query.q || '').trim().toLowerCase().slice(0, 80);
      const { rows } = await db.query(
        `SELECT id, display_name, email, created_ms, last_seen_ms, last_sync_ms, pro_until, daily_limit,
                google_sub, found_via, creator_code
           FROM users ORDER BY created_ms DESC LIMIT 2000`
      );
      const today = dayLabel(Date.now());
      const reels = await db.query(
        'SELECT user_id, SUM(reel_count) AS n FROM daily_splits WHERE stats_date = $1 GROUP BY user_id',
        [today]
      );
      const reelsBy = new Map(reels.rows.map((r) => [r.user_id, num(r.n)]));
      const list = rows
        .filter(
          (u) =>
            !q ||
            String(u.display_name || '').toLowerCase().includes(q) ||
            String(u.email || '').toLowerCase().includes(q) ||
            String(u.id).toLowerCase().includes(q)
        )
        .slice(0, 200)
        .map((u) => ({
          id: u.id,
          name: u.display_name || '',
          email: u.email || '',
          created_ms: num(u.created_ms),
          last_seen_ms: Math.max(num(u.last_seen_ms), num(u.last_sync_ms)),
          pro_until: num(u.pro_until),
          limit: num(u.daily_limit),
          google: !!u.google_sub,
          found_via: u.found_via || '',
          creator_code: u.creator_code || '',
          reels_today: reelsBy.get(u.id) || 0,
        }));
      res.json({ list });
    })
  );

  app.get(
    '/admin/api/feedback',
    wrap(async (req, res) => {
      const { rows } = await db.query(
        `SELECT f.id, f.kind, f.category, f.message, f.app_version, f.created_ms, f.user_id, u.display_name, u.email
           FROM feedback f LEFT JOIN users u ON u.id = f.user_id
          ORDER BY f.created_ms DESC LIMIT 200`
      );
      res.json({
        list: rows.map((r) => ({
          id: r.id,
          kind: r.kind,
          category: r.category,
          message: r.message,
          version: r.app_version,
          created_ms: num(r.created_ms),
          user_id: r.user_id || '',
          name: r.display_name || '',
          email: r.email || '',
        })),
      });
    })
  );

  /** Give Pro by hand (support, friends, testing). days = 0 removes it. */
  app.post(
    '/admin/api/give-pro',
    wrap(async (req, res) => {
      const userId = String(req.body?.user_id || '').trim().toUpperCase();
      const days = Math.max(0, Math.min(3650, parseInt(req.body?.days, 10) || 0));
      const { rows } = await db.query('SELECT pro_until FROM users WHERE id = $1', [userId]);
      if (!rows.length) return res.status(404).json({ error: 'user_not_found' });
      const now = Date.now();
      const until = days === 0 ? 0 : Math.max(now, num(rows[0].pro_until)) + days * DAY;
      await db.query('UPDATE users SET pro_until = $1 WHERE id = $2', [until, userId]);
      res.json({ ok: true, pro_until: until });
    })
  );

  app.get(
    '/admin/api/settings',
    wrap(async (req, res) => res.json({ settings: await readSettings(db) }))
  );

  app.post(
    '/admin/api/settings',
    wrap(async (req, res) => {
      const body = req.body || {};
      const now = Date.now();
      for (const [key, allowed] of Object.entries(SETTING_KEYS)) {
        if (!(key in body)) continue;
        const value = String(body[key] ?? '').trim().slice(0, MAX_LEN[key] || 300);
        if (allowed && !allowed.includes(value)) return res.status(400).json({ error: `bad_${key}` });
        if (NUMERIC.has(key) && value !== '' && !/^\d{1,6}$/.test(value)) return res.status(400).json({ error: `bad_${key}` });
        await db.query(
          `INSERT INTO app_settings (key, value, updated_ms) VALUES ($1, $2, $3)
           ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_ms = EXCLUDED.updated_ms`,
          [key, value, now]
        );
      }
      res.json({ ok: true, settings: await readSettings(db) });
    })
  );

  const googleError = (res, e) =>
    res.status(e.status || 502).json({ error: e.message || 'google_error', detail: e.detail || '' });

  app.get(
    '/admin/api/prices',
    wrap(async (req, res) => {
      if (!google.configured || !google.listPrices) {
        return res.status(503).json({ error: 'google_not_configured' });
      }
      const region = String(req.query.region || 'IN').toUpperCase().slice(0, 2);
      try {
        res.json({ region, list: await google.listPrices(proProducts, region) });
      } catch (e) {
        googleError(res, e);
      }
    })
  );

  app.post(
    '/admin/api/prices',
    wrap(async (req, res) => {
      if (!google.configured || !google.setPrice) return res.status(503).json({ error: 'google_not_configured' });
      const productId = String(req.body?.product_id || '');
      const basePlanId = String(req.body?.base_plan_id || '');
      const region = String(req.body?.region || 'IN').toUpperCase().slice(0, 2);
      if (!proProducts.includes(productId) || !basePlanId) return res.status(400).json({ error: 'bad_request' });
      try {
        res.json({ ok: true, ...(await google.setPrice(productId, basePlanId, region, req.body?.price)) });
      } catch (e) {
        googleError(res, e);
      }
    })
  );
}

const PAGE = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex">
<title>ReelBreak Admin</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;background:#100F0D;color:#F2EEE6;font:15px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
  header{display:flex;align-items:center;gap:12px;padding:16px 20px;border-bottom:1px solid #2A2720;position:sticky;top:0;background:#100F0D;z-index:2}
  header h1{font-size:19px;margin:0}
  header .dot{width:30px;height:30px;border-radius:50%;background:#FFB774}
  nav{display:flex;gap:6px;padding:12px 20px;overflow-x:auto;border-bottom:1px solid #1E1C18}
  nav button{background:#1A1915;color:#C9C4B8;border:1px solid #2A2720;border-radius:20px;padding:8px 14px;font-weight:600;cursor:pointer;white-space:nowrap}
  nav button.on{background:#FFB774;color:#2B1600;border-color:#FFB774}
  main{padding:20px;max-width:1150px;margin:0 auto}
  .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:12px}
  .card{background:#1A1915;border:1px solid #26231C;border-radius:16px;padding:16px}
  .k{color:#9E998D;font-size:13px}
  .v{font-size:28px;font-weight:800;margin-top:4px}
  .v small{font-size:13px;color:#9E998D;font-weight:500}
  h2{font-size:17px;margin:26px 0 10px}
  table{width:100%;border-collapse:collapse;font-size:14px}
  th,td{text-align:left;padding:9px 8px;border-bottom:1px solid #26231C;vertical-align:top}
  th{color:#9E998D;font-weight:600;font-size:12.5px;text-transform:uppercase;letter-spacing:.03em}
  .wrap{overflow-x:auto;background:#1A1915;border:1px solid #26231C;border-radius:16px;padding:4px 8px}
  .pill{display:inline-block;padding:2px 9px;border-radius:12px;font-size:12px;font-weight:700}
  .ok{background:#183322;color:#7BE0A0}.no{background:#331818;color:#FF8A80}.gift{background:#2E2410;color:#FFCF7A}
  input,select,textarea{background:#100F0D;color:#F2EEE6;border:1px solid #3A362E;border-radius:10px;padding:9px 11px;font:inherit}
  input:focus,select:focus,textarea:focus{outline:2px solid #FFB774;border-color:transparent}
  .btn{background:#FFB774;color:#2B1600;border:0;border-radius:10px;padding:9px 14px;font-weight:800;cursor:pointer}
  .btn.ghost{background:transparent;color:#FFB774;border:1px solid #FFB774}
  .row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
  .bars{display:flex;align-items:flex-end;gap:4px;height:120px;padding-top:8px}
  .bar{flex:1;background:#FFB774;border-radius:4px 4px 0 0;min-height:2px;position:relative}
  .bar span{position:absolute;top:-17px;left:0;right:0;text-align:center;font-size:11px;color:#C9C4B8}
  .axis{display:flex;gap:4px;font-size:10.5px;color:#9E998D;margin-top:4px}
  .axis div{flex:1;text-align:center;overflow:hidden;white-space:nowrap}
  .note{color:#9E998D;font-size:13.5px}
  .warn{background:#2E2410;border:1px solid #5A4720;color:#FFDFA8;border-radius:12px;padding:12px 14px;margin:10px 0}
  .err{background:#2E1414;border:1px solid #5A2626;color:#FFB4AC;border-radius:12px;padding:12px 14px;margin:10px 0}
  label.f{display:block;margin:14px 0 6px;color:#C9C4B8;font-weight:600}
  .muted{color:#9E998D}
  #toast{position:fixed;bottom:20px;left:50%;transform:translateX(-50%);background:#F2EEE6;color:#100F0D;padding:10px 16px;border-radius:12px;font-weight:700;display:none}
</style></head>
<body>
<header><div class="dot"></div><h1>ReelBreak Admin</h1><span class="muted" id="stamp"></span></header>
<nav id="tabs"></nav>
<main id="view"><p class="muted">Loading…</p></main>
<div id="toast"></div>
<script>
const $ = (s) => document.querySelector(s);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt = (ms) => ms ? new Date(ms).toLocaleString('en-IN', {day:'numeric', month:'short', year:'numeric', hour:'2-digit', minute:'2-digit'}) : '—';
const fmtDay = (ms) => ms ? new Date(ms).toLocaleDateString('en-IN', {day:'numeric', month:'short', year:'numeric'}) : '—';
const planName = (p) => ({reelbreak_pro_monthly:'Monthly', reelbreak_pro_yearly:'Yearly', reelbreak_pro_pass:'Pay once (30 days)', brainpal_pro_monthly:'Monthly', brainpal_pro_yearly:'Yearly', brainpal_pro_pass:'Pay once (30 days)', free_pro_days:'Free days'}[p] || p);
function toast(t){const e=$('#toast');e.textContent=t;e.style.display='block';clearTimeout(e._t);e._t=setTimeout(()=>e.style.display='none',2600);}
async function api(path, body){
  const r = await fetch('/admin/api/' + path, body ? {method:'POST', headers:{'content-type':'application/json'}, body: JSON.stringify(body)} : {});
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw Object.assign(new Error(data.error || ('HTTP ' + r.status)), {data});
  return data;
}
function bars(obj){
  const keys = Object.keys(obj); const vals = keys.map(k => obj[k]); const max = Math.max(1, ...vals);
  return '<div class="bars">' + vals.map(v => '<div class="bar" style="height:' + (v/max*100) + '%"><span>' + (v||'') + '</span></div>').join('') +
    '</div><div class="axis">' + keys.map((k,i) => '<div>' + (i % 3 === 0 || i === keys.length-1 ? esc(k.slice(5)) : '') + '</div>').join('') + '</div>';
}
const TABS = [['overview','Overview'],['pro','Pro buyers'],['users','Users'],['feedback','Feedback'],['prices','Prices'],['settings','App settings']];
let current = 'overview';
function drawTabs(){ $('#tabs').innerHTML = TABS.map(([k,l]) => '<button class="' + (k===current?'on':'') + '" data-k="' + k + '">' + l + '</button>').join('');
  document.querySelectorAll('#tabs button').forEach(b => b.onclick = () => go(b.dataset.k)); }
async function go(k){ current = k; drawTabs(); $('#view').innerHTML = '<p class="muted">Loading…</p>';
  try { await VIEWS[k](); } catch(e){ $('#view').innerHTML = '<div class="err">Could not load: ' + esc(e.message) + '</div>'; }
  $('#stamp').textContent = 'updated ' + new Date().toLocaleTimeString('en-IN'); }

const VIEWS = {
  async overview(){
    const d = await api('overview');
    const card = (k, v, sub) => '<div class="card"><div class="k">' + k + '</div><div class="v">' + v + (sub ? ' <small>' + sub + '</small>' : '') + '</div></div>';
    const plans = Object.entries(d.pro.by_plan).map(([p,n]) => planName(p) + ': ' + n).join(' · ') || 'none yet';
    $('#view').innerHTML =
      (d.billing_connected ? '' : '<div class="warn">Google Play is not connected yet (GOOGLE_SERVICE_ACCOUNT_JSON). Purchases still show here when the app reports them, but prices can\\'t be changed from here.</div>') +
      '<div class="grid">' +
        card('Total users', d.users.total) + card('New today', d.users.new_today) +
        card('Active today', d.users.active_today) + card('Active 7 days', d.users.active_7d) +
        card('Google login', d.users.google) + card('Pro right now', d.pro.users_with_pro) +
        card('Paid subscriptions', d.pro.active_subscriptions, esc(plans)) + card('Bought today', d.pro.bought_today) +
        card('Reels counted today', d.reels_today) + card('Battle pairs', d.battles.friend_pairs) +
        card('Feedback (7 days)', d.feedback_7d) + card('Not from Play / rooted', d.integrity_flagged) +
      '</div>' +
      '<h2>New users per day (14 days)</h2><div class="card">' + bars(d.signups_by_day) + '</div>' +
      '<h2>Pro purchases per day (30 days)</h2><div class="card">' + bars(d.purchases_by_day) + '</div>' +
      '<p class="note">Money (exact amounts, refunds, payouts) is in Play Console → Order management and Financial reports.</p>';
  },
  async pro(){
    const d = await api('pro');
    const active = d.list.filter(x => x.active).length;
    $('#view').innerHTML = '<h2>Pro buyers <span class="muted">(' + active + ' active, ' + d.list.length + ' total)</span></h2>' +
      (d.list.length ? '<div class="wrap"><table><tr><th>Name</th><th>Email</th><th>Plan</th><th>Bought</th><th>Pro till</th><th>Status</th><th>User ID</th></tr>' +
      d.list.map(x => '<tr><td>' + esc(x.name || '—') + '</td><td>' + esc(x.email || 'no Google login') + '</td><td>' + esc(planName(x.plan)) + (x.offer && x.offer !== 'pass' ? ' <span class="pill gift">' + esc(x.offer) + '</span>' : '') +
        '</td><td>' + fmtDay(x.bought_ms) + '</td><td>' + fmtDay(x.expiry_ms) + '</td><td>' +
        (x.source === 'gift' ? '<span class="pill gift">Given</span>' : x.active ? '<span class="pill ok">Active</span>' : '<span class="pill no">Ended</span>') +
        '</td><td><code>' + esc(x.user_id) + '</code></td></tr>').join('') + '</table></div>'
      : '<div class="card muted">No purchases yet. When someone buys Pro in the app, they show up here.</div>');
  },
  async users(){
    $('#view').innerHTML = '<div class="row"><input id="q" placeholder="Search name, email or user ID" style="flex:1;min-width:220px"><button class="btn" id="qs">Search</button></div><div id="ul"></div>' +
      '<h2>Give Pro by hand</h2><div class="card"><div class="row"><input id="gid" placeholder="User ID (e.g. AB12CD34)"><input id="gdays" type="number" min="0" value="30" style="width:110px"><span class="muted">days</span><button class="btn" id="give">Give Pro</button></div>' +
      '<p class="note">For support, friends or testing. 0 days removes free Pro. The app picks it up on next open.</p></div>';
    const load = async () => {
      const d = await api('users?q=' + encodeURIComponent($('#q').value));
      $('#ul').innerHTML = '<p class="muted">' + d.list.length + ' shown (newest first)</p>' +
        '<div class="wrap"><table><tr><th>Name</th><th>Email</th><th>Joined</th><th>Last seen</th><th>Reels today</th><th>Limit</th><th>Pro till</th><th>Found via</th><th>User ID</th></tr>' +
        d.list.map(u => '<tr><td>' + esc(u.name || '—') + '</td><td>' + esc(u.email || '—') + '</td><td>' + fmtDay(u.created_ms) + '</td><td>' + fmt(u.last_seen_ms) +
          '</td><td>' + u.reels_today + '</td><td>' + u.limit + '</td><td>' + (u.pro_until > Date.now() ? fmtDay(u.pro_until) : '—') +
          '</td><td>' + esc(u.found_via + (u.creator_code ? ' (' + u.creator_code + ')' : '')) + '</td><td><code>' + esc(u.id) + '</code></td></tr>').join('') + '</table></div>';
    };
    $('#qs').onclick = load; $('#q').onkeydown = (e) => { if (e.key === 'Enter') load(); };
    $('#give').onclick = async () => {
      try { const r = await api('give-pro', {user_id: $('#gid').value, days: $('#gdays').value});
        toast(r.pro_until ? 'Pro till ' + fmtDay(r.pro_until) : 'Free Pro removed'); load(); }
      catch(e){ toast(e.message === 'user_not_found' ? 'No user with this ID' : 'Error: ' + e.message); }
    };
    await load();
  },
  async feedback(){
    const d = await api('feedback');
    $('#view').innerHTML = '<h2>Feedback</h2>' + (d.list.length ? d.list.map(f =>
      '<div class="card" style="margin-bottom:10px"><div class="row"><span class="pill ' + (f.kind === 'issue' ? 'no' : 'ok') + '">' + esc(f.kind) + '</span>' +
      (f.category ? '<span class="muted">' + esc(f.category) + '</span>' : '') + '<span class="muted" style="margin-left:auto">' + fmt(f.created_ms) + '</span></div>' +
      '<p style="white-space:pre-wrap;margin:10px 0">' + esc(f.message) + '</p><div class="muted" style="font-size:13px">' +
      esc(f.name || 'Unknown') + (f.email ? ' · ' + esc(f.email) : '') + (f.version ? ' · app ' + esc(f.version) : '') + '</div></div>').join('')
      : '<div class="card muted">No feedback yet.</div>');
  },
  async prices(){
    let d;
    try { d = await api('prices?region=IN'); }
    catch(e){
      $('#view').innerHTML = '<h2>Pro prices</h2>' + (e.message === 'google_not_configured'
        ? '<div class="warn">Connect Google Play first: put GOOGLE_SERVICE_ACCOUNT_JSON on the server, and in Play Console → Users and permissions give that service account access to this app (Manage store presence + View financial data). See DEPLOY.md §7.</div>'
        : '<div class="err">Google said: ' + esc(e.message) + ' ' + esc((e.data && e.data.detail) || '') + '</div>');
      return;
    }
    $('#view').innerHTML = '<h2>Pro prices in India (₹)</h2>' +
      '<div class="warn">This changes the real price on Google Play for new buyers. People who already pay keep their old price (Google\\'s rule). The app shows the new price within a few minutes.</div>' +
      '<div class="wrap"><table><tr><th>Plan</th><th>Base plan</th><th>Status</th><th>Now</th><th>New price</th><th></th></tr>' +
      d.list.map((p, i) => '<tr><td>' + esc(planName(p.productId)) + '</td><td><code>' + esc(p.basePlanId || '—') + '</code> <span class="muted">' + esc(p.period) + '</span></td><td>' +
        esc(p.state.replace('BASE_PLAN_STATE_','') || '—') + '</td><td>' + (p.found ? esc(p.currency) + ' ' + p.price : (p.state === 'NOT_FOUND' ? 'Not created in Play Console' : 'No India price')) +
        '</td><td>' + (p.found ? '<input type="number" min="1" step="1" id="np' + i + '" value="' + p.price + '" style="width:110px">' : '') +
        '</td><td>' + (p.found ? '<button class="btn" data-i="' + i + '">Save</button>' : '') + '</td></tr>').join('') + '</table></div>' +
      '<p class="note">Other countries: Play Console → Monetize → Subscriptions → plan → Edit prices.</p>';
    document.querySelectorAll('button[data-i]').forEach(b => b.onclick = async () => {
      const p = d.list[+b.dataset.i]; const price = Number($('#np' + b.dataset.i).value);
      if (!(price > 0)) return toast('Enter a price');
      if (!confirm('Change ' + planName(p.productId) + ' price in India to ₹' + price + ' for new buyers?')) return;
      b.disabled = true; b.textContent = 'Saving…';
      try { await api('prices', {product_id: p.productId, base_plan_id: p.basePlanId, region: 'IN', price}); toast('Price updated on Google Play'); go('prices'); }
      catch(e){ toast('Google said: ' + e.message); b.disabled = false; b.textContent = 'Save'; }
    });
  },
  async settings(){
    const {settings: s} = await api('settings');
    const opt = (v, cur, label) => '<option value="' + v + '"' + (v === cur ? ' selected' : '') + '>' + label + '</option>';
    $('#view').innerHTML = '<h2>App settings</h2><div class="card">' +
      '<p class="note">The app reads these every time it opens. No new APK needed.</p>' +
      '<p class="muted">Locks, charts of past days and Weekly Wrapped are Pro features. To test, give yourself Pro in Users.</p>' +
      '<h3 style="margin-top:8px">Payments</h3>' +
      '<label class="f">Payments in the app <span class="muted">(Off = no Pro screen, offers, gift box or UPI anywhere in the app)</span></label><select id="s_pay">' + opt('off', s.payments, 'Off – app shows no payment') + opt('on', s.payments, 'On – Pro screen and payments are live') + '</select>' +
      '<label class="f">While payments are Off, Pro features are</label><select id="s_free">' + opt('free', s.pro_when_payments_off, 'Free for everyone') + opt('locked', s.pro_when_payments_off, 'Locked – shows "Pro is coming soon"') + '</select>' +
      '<p class="muted">Turn On only after the yearly and monthly products are active in Play Console. People who already bought Pro keep it either way.</p>' +
      '<h3 style="margin-top:22px">Pro screen</h3>' +
      '<label class="f">Plan marked "Best value"</label><select id="s_best">' + opt('yearly', s.best_plan, 'Yearly') + opt('monthly', s.best_plan, 'Monthly') + '</select>' +
      '<label class="f">Show monthly plan</label><select id="s_month">' + opt('true', s.show_monthly, 'Yes') + opt('false', s.show_monthly, 'No – only yearly') + '</select>' +
      '<label class="f">Pro screen title <span class="muted">(empty = default)</span></label><input id="s_title" style="width:100%" maxlength="60" value="' + esc(s.paywall_title) + '">' +
      '<label class="f">Pro screen subtitle <span class="muted">(empty = default)</span></label><input id="s_sub" style="width:100%" maxlength="120" value="' + esc(s.paywall_subtitle) + '">' +
      '<label class="f">Play Integrity (anti-piracy)</label><select id="s_int">' + opt('off', s.integrity_mode, 'Off') + opt('log', s.integrity_mode, 'Only count (show in Overview)') + opt('block', s.integrity_mode, 'Block copies not from Play Store') + '</select>' +
      '<label class="f">Notice on Today screen <span class="muted">(empty = none, e.g. "Diwali offer: 50% off Pro!")</span></label><input id="s_notice" style="width:100%" maxlength="140" value="' + esc(s.home_notice) + '">' +
      '<h3 style="margin-top:22px">UPI payments (Razorpay)</h3>' +
      '<label class="f">UPI payments <span class="muted">(needs RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET on the server)</span></label><select id="s_upi">' + opt('off', s.upi_payments, 'Off') + opt('choice', s.upi_payments, 'On – Google choice screen (after Google approves User Choice Billing)') + opt('test', s.upi_payments, 'TEST only – UPI button on Pro screen (do not use in public release)') + '</select>' +
      '<label class="f">UPI price: 1 year, pay once (₹) <span class="muted">(empty = not offered)</span></label><input id="s_rzy" inputmode="numeric" maxlength="6" value="' + esc(s.rzp_price_year) + '">' +
      '<label class="f">UPI price: 30-day pass (₹) <span class="muted">(empty = not offered)</span></label><input id="s_rzp" inputmode="numeric" maxlength="6" value="' + esc(s.rzp_price_pass) + '">' +
      '<label class="f">Reviews on the Pro screen <span class="muted">(real reviews only, e.g. from Play Store. One per line: Name | 5 | review text. Empty = hidden)</span></label><textarea id="s_reviews" rows="6" style="width:100%" maxlength="3000">' + esc(s.paywall_reviews) + '</textarea>' +
      '<div style="margin-top:18px"><button class="btn" id="save">Save settings</button></div></div>';
    $('#save').onclick = async () => {
      try { await api('settings', {payments: $('#s_pay').value, pro_when_payments_off: $('#s_free').value, best_plan: $('#s_best').value, show_monthly: $('#s_month').value,
        paywall_title: $('#s_title').value, paywall_subtitle: $('#s_sub').value, home_notice: $('#s_notice').value, integrity_mode: $('#s_int').value, paywall_reviews: $('#s_reviews').value,
        upi_payments: $('#s_upi').value, rzp_price_year: $('#s_rzy').value, rzp_price_pass: $('#s_rzp').value}); toast('Saved. Users get it next time they open the app.'); }
      catch(e){ toast('Error: ' + e.message); }
    };
  },
};
go('overview');
</script>
</body></html>`;

module.exports = { mountAdmin, readSettings, SETTING_KEYS };
