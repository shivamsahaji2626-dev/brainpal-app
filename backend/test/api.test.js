'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { newDb } = require('pg-mem');
const { createApp, rotScore } = require('../src/app');
const { createDb } = require('../src/db');

async function setup(extra = {}) {
  const mem = newDb();
  const { Pool } = mem.adapters.createPg();
  const db = createDb(new Pool());
  await db.migrate();
  const app = createApp(db, {
    publicUrl: 'https://bp.example.com',
    latestVersionCode: '7',
    // Fake Google verifier for tests: "good:<sub>:<name>" is valid
    verifyGoogleToken: async (t) => {
      const [ok, sub, name] = t.split(':');
      if (ok !== 'good') throw Object.assign(new Error('invalid_google_token'), { status: 401 });
      return { sub, email: `${sub}@gmail.com`, name };
    },
    ...extra,
  });
  const server = app.listen(0);
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, path, { token, body } = {}) => {
    const res = await fetch(base + path, {
      method,
      headers: {
        'content-type': 'application/json',
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    let json;
    try {
      json = JSON.parse(text);
    } catch {
      json = text;
    }
    return { status: res.status, body: json };
  };
  return { server, call };
}

test('full battle flow: register, invite, accept, sync, leaderboard, reactions, remove', async () => {
  const { server, call } = await setup();
  try {
    // register two phones
    const a = await call('POST', '/auth/register', { body: { display_name: 'Aman', android_device_id: 'devA' } });
    const b = await call('POST', '/auth/register', { body: { display_name: 'Riya', android_device_id: 'devB' } });
    assert.equal(a.status, 201);
    assert.match(a.body.br_user_id, /^[A-Z0-9]{8}$/);
    assert.ok(a.body.token.length > 20);
    const A = a.body, B = b.body;

    // auth required
    assert.equal((await call('GET', '/invite/friends')).status, 401);
    assert.equal((await call('GET', '/invite/friends', { token: 'nope' })).status, 401);

    // invite link
    const link = await call('POST', '/invite/create_link', { token: A.token });
    assert.equal(link.body.short_link, `https://bp.example.com/i/${A.br_user_id}`);

    // details + accept (lowercase / BP- prefix accepted)
    const det = await call('GET', `/invite/get_invite_details?invited_by_br_user_id=bp-${A.br_user_id.toLowerCase()}`, { token: B.token });
    assert.equal(det.status, 200);
    assert.equal(det.body.display_name, 'Aman');
    assert.equal(det.body.already_friends, false);

    assert.equal((await call('POST', `/invite/accept?invited_by_br_user_id=${B.br_user_id}`, { token: B.token })).status, 400);
    assert.equal((await call('POST', `/invite/accept?invited_by_br_user_id=ZZZZZZZZ`, { token: B.token })).status, 404);
    const acc = await call('POST', `/invite/accept?invited_by_br_user_id=${A.br_user_id}`, { token: B.token });
    assert.equal(acc.status, 200);
    // accepting twice is fine
    assert.equal((await call('POST', `/invite/accept?invited_by_br_user_id=${A.br_user_id}`, { token: B.token })).status, 200);

    const fa = await call('GET', '/invite/friends', { token: A.token });
    assert.equal(fa.body.friends.length, 1);
    assert.equal(fa.body.friends[0].display_name, 'Riya');
    assert.equal(fa.body.friends[0].is_uninstalled, false);

    // sync scroll stats
    const day = '2026-12-09';
    const up = await call('POST', '/stats/api/v1/user/scroll/update', {
      token: A.token,
      body: {
        android_device_id: 'devA',
        stats_date: day,
        daily_limit: 40,
        splits: [
          { app_package: 'com.instagram.android', display_name: 'Instagram', reel_count: 30, view_duration_ms: 600000 },
          { app_package: 'com.google.android.youtube', display_name: 'YouTube', reel_count: 12, view_duration_ms: 200000 },
        ],
      },
    });
    assert.equal(up.status, 200);
    assert.equal(up.body.status, 'ok');
    // second sync replaces (not adds)
    await call('POST', '/stats/api/v1/user/scroll/update', {
      token: A.token,
      body: { android_device_id: 'devA', stats_date: day, splits: [{ app_package: 'com.instagram.android', reel_count: 33 }] },
    });
    await call('POST', '/stats/api/v1/user/scroll/update', {
      token: B.token,
      body: { android_device_id: 'devB', stats_date: day, splits: [{ app_package: 'com.instagram.android', reel_count: 9 }] },
    });

    // leaderboard: fewest reels first
    const lb = await call('GET', `/stats/api/v1/duel/friends?stats_date=${day}`, { token: A.token });
    assert.equal(lb.status, 200);
    assert.deepEqual(lb.body.map((e) => [e.display_name, e.count]), [['Riya', 9], ['Aman', 45]]);
    assert.equal(lb.body[1].is_me, true);
    assert.equal(lb.body[1].daily_limit, 40);
    assert.equal(lb.body[1].rot_score, rotScore(45));

    // single duel + not-friend protection
    const c = await call('POST', '/auth/register', { body: { display_name: 'Stranger' } });
    const duel = await call('GET', `/stats/api/v1/duel/count?friend_br_user_id=${B.br_user_id}&stats_date=${day}`, { token: A.token });
    assert.equal(duel.body.count, 9);
    assert.equal(
      (await call('GET', `/stats/api/v1/duel/count?friend_br_user_id=${c.body.br_user_id}&stats_date=${day}`, { token: A.token })).status,
      403
    );

    // history: 7 days x 2 users
    const hist = await call('GET', `/stats/api/v1/duel/friends_history?stats_date=${day}`, { token: A.token });
    assert.equal(hist.body.length, 14);
    assert.equal(hist.body.find((e) => e.display_name === 'Aman' && e.stats_date === day).count, 45);

    // reactions
    const r = await call('POST', '/stats/api/v1/friend/reaction', {
      token: B.token,
      body: { to_br_user_id: A.br_user_id, kind: 'tomato', stats_date: day, friend_reels: 45 },
    });
    assert.equal(r.status, 200);
    assert.equal(
      (await call('POST', '/stats/api/v1/friend/reaction', {
        token: c.body.token,
        body: { to_br_user_id: A.br_user_id, kind: 'egg', stats_date: day },
      })).status,
      403
    );
    assert.equal(
      (await call('POST', '/stats/api/v1/friend/reaction', {
        token: B.token,
        body: { to_br_user_id: A.br_user_id, kind: 'bomb', stats_date: day },
      })).status,
      400
    );
    const inbox = await call('GET', '/stats/api/v1/friend/reactions?since_ms=0', { token: A.token });
    assert.equal(inbox.body.reactions.length, 1);
    assert.equal(inbox.body.reactions[0].kind, 'tomato');
    assert.equal(inbox.body.reactions[0].from_display_name, 'Riya');

    // profile update
    const prof = await call('POST', '/auth/profile', { token: A.token, body: { display_name: '  Aman <b>K</b> ' } });
    assert.equal(prof.body.display_name, 'Aman bK/b');

    // landing page
    const page = await call('GET', `/i/${A.br_user_id}`);
    assert.equal(page.status, 200);
    assert.ok(page.body.includes('intent://invite/' + A.br_user_id));
    assert.ok(!page.body.includes('<b>'));

    // remove friend (both directions)
    await call('POST', `/invite/remove_friend?friend_br_user_id=${B.br_user_id}`, { token: A.token });
    assert.equal((await call('GET', '/invite/friends', { token: B.token })).body.friends.length, 0);

    // bad input
    assert.equal((await call('POST', '/stats/api/v1/user/scroll/update', { token: A.token, body: { stats_date: 'x' } })).status, 400);
  } finally {
    server.close();
  }
});

test('rot score buckets', () => {
  assert.deepEqual([0, 10, 50, 100, 500].map(rotScore), [0, 1, 2, 3, 4]);
});

test('google login, backup, feedback, votes, give&get, delete account', async () => {
  const { server, call } = await setup();
  try {
    // Phone account, then link Google
    const a = (await call('POST', '/auth/register', { body: { display_name: '' } })).body;
    assert.equal((await call('POST', '/auth/google', { token: a.token, body: { id_token: 'bad' } })).status, 401);
    const link = await call('POST', '/auth/google', { token: a.token, body: { id_token: 'good:g1:Aman Kumar' } });
    assert.equal(link.status, 200);
    assert.equal(link.body.br_user_id, a.br_user_id);
    assert.equal(link.body.restored, false);
    assert.equal(link.body.display_name, 'Aman Kumar');
    const me = (await call('GET', '/auth/me', { token: a.token })).body;
    assert.equal(me.google_linked, true);

    // Backup
    await call('POST', '/backup/upload', { token: a.token, body: { data: { prefs: { daily_reels_limit: 30 } } } });

    // New phone: Google login restores the same account; old token still works
    const again = await call('POST', '/auth/google', { body: { id_token: 'good:g1:Aman Kumar' } });
    assert.equal(again.body.br_user_id, a.br_user_id);
    assert.equal(again.body.restored, true);
    const dl = await call('GET', '/backup/download', { token: again.body.token });
    assert.equal(dl.body.data.prefs.daily_reels_limit, 30);
    assert.equal((await call('GET', '/auth/me', { token: a.token })).status, 200);

    // Brand new Google user
    const g2 = await call('POST', '/auth/google', { body: { id_token: 'good:g2:Neha' } });
    assert.notEqual(g2.body.br_user_id, a.br_user_id);

    // Logout kills only that token
    await call('POST', '/auth/logout', { token: again.body.token });
    assert.equal((await call('GET', '/auth/me', { token: again.body.token })).status, 401);
    assert.equal((await call('GET', '/auth/me', { token: a.token })).status, 200);

    // Feedback (with and without account)
    assert.equal((await call('POST', '/feedback', { body: { kind: 'idea', message: 'Add dark mode' } })).status, 200);
    assert.equal((await call('POST', '/feedback', { token: a.token, body: { kind: 'issue', message: '' } })).status, 400);

    // Give & Get: B joins through A's invite and uses the app 3 days
    const b = (await call('POST', '/auth/register', { body: { display_name: 'Riya' } })).body;
    await call('POST', `/invite/accept?invited_by_br_user_id=${a.br_user_id}`, { token: b.token });
    for (const d of ['2026-12-01', '2026-12-02']) {
      const r = await call('POST', '/stats/api/v1/user/scroll/update', {
        token: b.token,
        body: { stats_date: d, splits: [{ app_package: 'com.instagram.android', reel_count: 5 }] },
      });
      assert.equal(r.body.give_get_rewarded, false);
    }
    const third = await call('POST', '/stats/api/v1/user/scroll/update', {
      token: b.token,
      body: { stats_date: '2026-12-03', splits: [{ app_package: 'com.instagram.android', reel_count: 5 }] },
    });
    assert.equal(third.body.give_get_rewarded, true);
    assert.ok((await call('GET', '/auth/me', { token: a.token })).body.pro_until > Date.now());
    assert.ok((await call('GET', '/auth/me', { token: b.token })).body.pro_until > Date.now());

    // Votes: B guesses which app A scrolls
    assert.equal(
      (await call('POST', '/vote/cast', { token: b.token, body: { target_br_user_id: a.br_user_id, app_key: 'youtube' } })).status,
      200
    );
    await call('POST', '/vote/cast', { token: b.token, body: { target_br_user_id: a.br_user_id, app_key: 'instagram' } });
    const votes = (await call('GET', '/invite/get_vote_summary', { token: a.token })).body;
    assert.deepEqual(votes, { total: 1, votes: { instagram: 1 } });
    assert.equal(
      (await call('POST', '/vote/cast', { token: g2.body.token, body: { target_br_user_id: a.br_user_id, app_key: 'youtube' } })).status,
      403
    );

    // App config
    assert.equal((await call('GET', '/app/config')).body.latest_version_code, 7);

    // Delete account removes everything
    assert.equal((await call('POST', '/account/delete', { token: a.token })).status, 200);
    assert.equal((await call('GET', '/auth/me', { token: a.token })).status, 401);
    assert.equal((await call('GET', '/invite/friends', { token: b.token })).body.friends.length, 0);
  } finally {
    server.close();
  }
});

test('pro purchase check and push notifications', async () => {
  const pushes = [];
  const fakeGoogle = {
    configured: true,
    pushConfigured: true,
    // "good-<n>" tokens are active subscriptions ending in 30 days
    verifySubscription: async (productId, token) =>
      token.startsWith('good-')
        ? { active: true, expiryMs: Date.now() + 30 * 86400000, productId }
        : { active: false, expiryMs: 0, productId },
    sendPush: async (deviceToken, msg) => {
      pushes.push({ deviceToken, ...msg });
      return deviceToken.startsWith('dead') ? 'invalid_token' : 'sent';
    },
  };
  const { server, call } = await setup({ google: fakeGoogle });
  try {
    const a = (await call('POST', '/auth/register', { body: { display_name: 'Aman', android_device_id: 'devA' } })).body;
    const b = (await call('POST', '/auth/register', { body: { display_name: 'Riya', android_device_id: 'devB' } })).body;

    // config tells the app billing + push are on
    const cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.billing_verified, true);
    assert.deepEqual(cfg.pro_product_ids, ['reelbreak_pro_monthly', 'reelbreak_pro_yearly']);

    // purchase checks
    assert.equal((await call('POST', '/billing/verify', { body: { product_id: 'reelbreak_pro_monthly', purchase_token: 'good-1234567' } })).status, 401);
    assert.equal(
      (await call('POST', '/billing/verify', { token: a.token, body: { product_id: 'other', purchase_token: 'good-1234567' } })).status,
      400
    );
    const bad = await call('POST', '/billing/verify', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_monthly', purchase_token: 'refunded-1234567' },
    });
    assert.equal(bad.body.active, false);
    assert.equal(bad.body.pro_until, 0);
    const ok = await call('POST', '/billing/verify', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_yearly', purchase_token: 'good-1234567' },
    });
    assert.equal(ok.status, 200);
    assert.equal(ok.body.active, true);
    assert.ok(ok.body.pro_until > Date.now());
    assert.equal((await call('GET', '/auth/me', { token: a.token })).body.pro_until, ok.body.pro_until);

    // push tokens
    assert.equal((await call('POST', '/push/token', { token: a.token, body: { token: 'short' } })).status, 400);
    assert.equal((await call('POST', '/push/token', { token: a.token, body: { token: 'tokenA-xxxxxxxxxxxxxxxxxxxx' } })).status, 200);
    assert.equal((await call('POST', '/push/token', { token: a.token, body: { token: 'dead-token-xxxxxxxxxxxxxxxxx' } })).status, 200);

    // B joins A -> A gets a push on both phones; the dead token is removed
    await call('POST', `/invite/accept?invited_by_br_user_id=${a.br_user_id}`, { token: b.token });
    await new Promise((r) => setTimeout(r, 50));
    assert.equal(pushes.filter((p) => p.data.type === 'friend_joined').length, 2);
    assert.match(pushes[0].title, /Riya joined/);

    // reaction -> push to A (only the live token is left)
    pushes.length = 0;
    const today = new Date().toISOString().slice(0, 10);
    await call('POST', '/stats/api/v1/friend/reaction', {
      token: b.token,
      body: { to_br_user_id: a.br_user_id, kind: 'high_five', stats_date: today },
    });
    await new Promise((r) => setTimeout(r, 50));
    assert.equal(pushes.length, 1);
    assert.equal(pushes[0].deviceToken, 'tokenA-xxxxxxxxxxxxxxxxxxxx');
    assert.equal(pushes[0].data.kind, 'high_five');
  } finally {
    server.close();
  }
});

test('billing is refused politely when Google is not set up', async () => {
  const { server, call } = await setup();
  try {
    const a = (await call('POST', '/auth/register', { body: { display_name: 'X', android_device_id: 'd' } })).body;
    const r = await call('POST', '/billing/verify', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_monthly', purchase_token: 'good-1234567' },
    });
    assert.equal(r.status, 503);
    assert.equal((await call('GET', '/app/config')).body.billing_verified, false);
  } finally {
    server.close();
  }
});

test('admin dashboard: password, overview, pro list, give pro, settings in /app/config', async () => {
  const { server, call } = await setup({ adminPassword: 'secret-pass' });
  const base = `http://127.0.0.1:${server.address().port}`;
  const admin = (path, { pass = 'secret-pass', body } = {}) =>
    fetch(base + path, {
      method: body ? 'POST' : 'GET',
      headers: {
        authorization: 'Basic ' + Buffer.from('admin:' + pass).toString('base64'),
        ...(body ? { 'content-type': 'application/json' } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
  try {
    assert.equal((await fetch(base + '/admin')).status, 401);
    assert.equal((await admin('/admin', { pass: 'wrong' })).status, 401);
    const page = await admin('/admin');
    assert.equal(page.status, 200);
    assert.match(await page.text(), /ReelBreak Admin/);

    const a = (await call('POST', '/auth/register', { body: { display_name: 'Aman', android_device_id: 'd1' } })).body;
    await call('POST', '/auth/register', { body: { display_name: 'Riya', android_device_id: 'd2' } });

    const ov = await (await admin('/admin/api/overview')).json();
    assert.equal(ov.users.total, 2);
    assert.equal(ov.users.new_today, 2);

    // give Pro by hand -> shows in Pro list and in the app's /auth/me
    const g = await (await admin('/admin/api/give-pro', { body: { user_id: a.br_user_id, days: 30 } })).json();
    assert.ok(g.pro_until > Date.now());
    const pro = await (await admin('/admin/api/pro')).json();
    assert.equal(pro.list.length, 1);
    assert.equal(pro.list[0].name, 'Aman');
    assert.equal((await call('GET', '/auth/me', { token: a.token })).body.pro_until, g.pro_until);
    assert.equal((await admin('/admin/api/give-pro', { body: { user_id: 'NOPE1234', days: 3 } })).status, 404);

    // users search
    const users = await (await admin('/admin/api/users?q=riya')).json();
    assert.equal(users.list.length, 1);

    // settings reach the app
    assert.equal((await call('GET', '/app/config')).body.settings.best_plan, 'yearly');
    const s = await admin('/admin/api/settings', { body: { best_plan: 'monthly', home_notice: 'Diwali offer!' } });
    assert.equal(s.status, 200);
    const cfg = (await call('GET', '/app/config')).body.settings;
    assert.equal(cfg.best_plan, 'monthly');
    assert.equal(cfg.home_notice, 'Diwali offer!');
    assert.equal((await admin('/admin/api/settings', { body: { best_plan: 'weekly' } })).status, 400);

    // prices need Google Play
    assert.equal((await admin('/admin/api/prices')).status, 503);
  } finally {
    server.close();
  }
});

test('admin is off without ADMIN_PASSWORD', async () => {
  const { server } = await setup();
  try {
    const r = await fetch(`http://127.0.0.1:${server.address().port}/admin`);
    assert.equal(r.status, 503);
  } finally {
    server.close();
  }
});

test('pay once pass adds 30 days once per purchase; trial offer is saved', async () => {
  const fakeGoogle = {
    configured: true,
    pushConfigured: false,
    verifySubscription: async (productId) => ({ active: true, expiryMs: Date.now() + 3 * 86400000, productId }),
    verifyProduct: async (productId, token) => ({ valid: token.startsWith('paid-'), orderId: 'GPA.1' }),
    sendPush: async () => 'sent',
  };
  const { server, call } = await setup({ google: fakeGoogle, adminPassword: 'pw' });
  try {
    const a = (await call('POST', '/auth/register', { body: { display_name: 'Aman', android_device_id: 'd1' } })).body;
    const day = 86400000;
    const r1 = await call('POST', '/billing/verify_pass', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_pass', purchase_token: 'paid-1234567' },
    });
    assert.equal(r1.status, 200);
    assert.equal(r1.body.added, true);
    assert.ok(Math.abs(r1.body.pro_until - (Date.now() + 30 * day)) < 60000);
    // same purchase again: no extra days
    const r2 = await call('POST', '/billing/verify_pass', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_pass', purchase_token: 'paid-1234567' },
    });
    assert.equal(r2.body.added, false);
    assert.equal(r2.body.pro_until, r1.body.pro_until);
    // a second pass stacks on top
    const r3 = await call('POST', '/billing/verify_pass', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_pass', purchase_token: 'paid-7654321' },
    });
    assert.ok(Math.abs(r3.body.pro_until - (r1.body.pro_until + 30 * day)) < 60000);
    // not paid / wrong product
    assert.equal((await call('POST', '/billing/verify_pass', { token: a.token, body: { product_id: 'reelbreak_pro_pass', purchase_token: 'nope-1234567' } })).status, 402);
    assert.equal((await call('POST', '/billing/verify_pass', { token: a.token, body: { product_id: 'x', purchase_token: 'paid-1234567' } })).status, 400);

    // trial purchase keeps its offer for the admin list
    await call('POST', '/billing/verify', {
      token: a.token,
      body: { product_id: 'reelbreak_pro_yearly', purchase_token: 'trial-1234567', offer: 'trial' },
    });
    const base = `http://127.0.0.1:${server.address().port}`;
    const pro = await (await fetch(base + '/admin/api/pro', { headers: { authorization: 'Basic ' + Buffer.from('a:pw').toString('base64') } })).json();
    assert.ok(pro.list.some((x) => x.offer === 'trial' && x.plan === 'reelbreak_pro_yearly'));
    assert.equal(pro.list.filter((x) => x.plan === 'reelbreak_pro_pass').length, 2);
  } finally {
    server.close();
  }
});

test('play integrity: log by default, block copies not from Play when the admin says so', async () => {
  let payload;
  const fakeGoogle = {
    configured: true,
    pushConfigured: false,
    packageName: 'com.lhkmedia.reelbreak',
    decodeIntegrity: async () => payload,
    sendPush: async () => 'sent',
  };
  const { server, call } = await setup({ google: fakeGoogle, adminPassword: 'pw' });
  const base = `http://127.0.0.1:${server.address().port}`;
  const admin = (path, body) =>
    fetch(base + path, {
      method: body ? 'POST' : 'GET',
      headers: { authorization: 'Basic ' + Buffer.from('a:pw').toString('base64'), 'content-type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
  try {
    const a = (await call('POST', '/auth/register', { body: { display_name: 'Aman', android_device_id: 'd1' } })).body;
    const nonce = 'abcdefghijklmnopqrstuvwx';
    const make = (app, lic) => ({
      requestDetails: { nonce, requestPackageName: 'com.lhkmedia.reelbreak', timestampMillis: String(Date.now()) },
      appIntegrity: { appRecognitionVerdict: app },
      deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      accountDetails: { appLicensingVerdict: lic },
    });
    const body = { token: 'x'.repeat(40), nonce };

    payload = make('UNRECOGNIZED_VERSION', 'UNLICENSED');
    let r = await call('POST', '/integrity/check', { token: a.token, body });
    assert.equal(r.body.checked, true);
    assert.equal(r.body.action, 'none'); // default mode = log
    assert.equal((await (await admin('/admin/api/overview')).json()).integrity_flagged, 1);

    await admin('/admin/api/settings', { integrity_mode: 'block' });
    r = await call('POST', '/integrity/check', { token: a.token, body });
    assert.equal(r.body.action, 'block');

    payload = make('PLAY_RECOGNIZED', 'LICENSED');
    r = await call('POST', '/integrity/check', { token: a.token, body });
    assert.equal(r.body.action, 'none');

    // wrong nonce = refused
    r = await call('POST', '/integrity/check', { token: a.token, body: { ...body, nonce: 'zzzzzzzzzzzzzzzzzzzzzzzz' } });
    assert.equal(r.status, 400);

    await admin('/admin/api/settings', { integrity_mode: 'off' });
    r = await call('POST', '/integrity/check', { token: a.token, body });
    assert.equal(r.body.checked, false);
  } finally {
    server.close();
  }
});

test('you vs everyone: percent of people who scrolled more', async () => {
  const { server, call } = await setup();
  try {
    const day = new Date().toISOString().slice(0, 10);
    const tokens = [];
    for (let i = 0; i < 6; i++) {
      const r = await call('POST', '/auth/register', { body: { display_name: 'U' + i, android_device_id: 'dev' + i } });
      tokens.push(r.body.token);
    }
    // nobody synced yet -> not enough people
    let c = await call('GET', `/stats/compare?from=${day}&to=${day}`, { token: tokens[0] });
    assert.equal(c.status, 200);
    assert.equal(c.body.enough, false);
    // me: 20 reels; others: 10, 30, 40, 50, 60
    const counts = [20, 10, 30, 40, 50, 60];
    for (let i = 0; i < 6; i++) {
      await call('POST', '/stats/api/v1/user/scroll/update', {
        token: tokens[i],
        body: { android_device_id: 'dev' + i, stats_date: day, splits: [{ app_package: 'com.instagram.android', reel_count: counts[i] }] },
      });
    }
    c = await call('GET', `/stats/compare?from=${day}&to=${day}`, { token: tokens[0] });
    assert.equal(c.body.enough, true);
    assert.equal(c.body.users, 5);
    assert.equal(c.body.my_per_day, 20);
    assert.equal(c.body.everyone_per_day, 38);
    assert.equal(c.body.less_than_pct, 80);
    assert.equal((await call('GET', '/stats/compare?from=x&to=y', { token: tokens[0] })).status, 400);
    assert.equal((await call('GET', `/stats/compare?from=${day}&to=${day}`)).status, 401);
  } finally {
    server.close();
  }
});

test('razorpay upi: plans in config, qr + link, status poll, webhook, google report', async () => {
  const crypto = require('crypto');
  const paidIds = new Set();
  const reported = [];
  let n = 0;
  const razorpay = {
    configured: true,
    keyId: 'rzp_test_x',
    createQr: async ({ amount }) => ({ id: 'qr_' + ++n, imageUrl: 'https://rzp.io/qr/' + amount }),
    qrPaid: async (id) => paidIds.has(id),
    createLink: async () => ({ id: 'plink_' + ++n, shortUrl: 'https://rzp.io/l/abc' }),
    linkPaid: async (id) => paidIds.has(id),
    verifyWebhook: (raw, sig) => sig === crypto.createHmac('sha256', 'whsec').update(raw).digest('hex'),
  };
  const google = {
    configured: true,
    reportExternalTransaction: async (t) => { reported.push(t); return true; },
  };
  const { server, call } = await setup({ razorpay, google, adminPassword: 'pw' });
  try {
    const admin = { authorization: 'Basic ' + Buffer.from('admin:pw').toString('base64') };
    const u = (await call('POST', '/auth/register', { body: { display_name: 'Pay', android_device_id: 'devP' } })).body;
    // off by default
    let cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.upi.enabled, false);
    assert.equal((await call('POST', '/pay/upi/start', { token: u.token, body: { plan: 'year' } })).status, 503);
    // admin turns it on with prices
    const base = `http://127.0.0.1:${server.address().port}`;
    const bad = await fetch(base + '/admin/api/settings', { method: 'POST', headers: { ...admin, 'content-type': 'application/json' }, body: JSON.stringify({ rzp_price_year: 'abc' }) });
    assert.equal(bad.status, 400);
    const ok = await fetch(base + '/admin/api/settings', { method: 'POST', headers: { ...admin, 'content-type': 'application/json' },
      body: JSON.stringify({ upi_payments: 'choice', rzp_price_year: '999', rzp_price_pass: '149' }) });
    assert.equal(ok.status, 200);
    // Master "Payments" switch is still Off -> no UPI, and the app is told payments are off
    cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.upi.enabled, false);
    assert.equal(cfg.settings.payments, 'off');
    assert.equal(cfg.settings.pro_when_payments_off, 'free');
    const on = await fetch(base + '/admin/api/settings', { method: 'POST', headers: { ...admin, 'content-type': 'application/json' },
      body: JSON.stringify({ payments: 'on' }) });
    assert.equal(on.status, 200);
    cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.settings.payments, 'on');
    assert.equal(cfg.upi.enabled, true);
    assert.deepEqual(cfg.upi.plans.map((p) => p.id), ['year', 'pass']);

    // QR for 1 year, paid -> status poll gives Pro for 365 days + Google report
    const qr = (await call('POST', '/pay/upi/start', { token: u.token, body: { plan: 'year', method: 'qr', external_transaction_token: 'ext123' } })).body;
    assert.equal(qr.method, 'qr');
    assert.equal(qr.url, 'https://rzp.io/qr/99900');
    let st = (await call('GET', `/pay/upi/status?ref=${qr.ref}`, { token: u.token })).body;
    assert.equal(st.paid, false);
    paidIds.add(qr.ref);
    st = (await call('GET', `/pay/upi/status?ref=${qr.ref}`, { token: u.token })).body;
    assert.equal(st.paid, true);
    const days = (st.pro_until - Date.now()) / 86400000;
    assert.ok(days > 364 && days < 366);
    assert.equal(reported.length, 1);
    assert.equal(reported[0].externalTransactionToken, 'ext123');
    assert.equal(reported[0].amountPaise, 99900);
    // polling again does not add days twice
    const st2 = (await call('GET', `/pay/upi/status?ref=${qr.ref}`, { token: u.token })).body;
    assert.equal(st2.pro_until, st.pro_until);

    // payment link (pass) paid through the webhook
    const link = (await call('POST', '/pay/upi/start', { token: u.token, body: { plan: 'pass', method: 'link' } })).body;
    assert.equal(link.url, 'https://rzp.io/l/abc');
    const payload = JSON.stringify({ event: 'payment_link.paid', payload: { payment_link: { entity: { id: link.ref } } } });
    const badHook = await fetch(base + '/pay/razorpay/webhook', { method: 'POST', headers: { 'content-type': 'application/json', 'x-razorpay-signature': 'nope' }, body: payload });
    assert.equal(badHook.status, 400);
    const sig = crypto.createHmac('sha256', 'whsec').update(payload).digest('hex');
    const hook = await fetch(base + '/pay/razorpay/webhook', { method: 'POST', headers: { 'content-type': 'application/json', 'x-razorpay-signature': sig }, body: payload });
    assert.equal(hook.status, 200);
    const st3 = (await call('GET', `/pay/upi/status?ref=${link.ref}`, { token: u.token })).body;
    assert.equal(st3.paid, true);
    const added = (st3.pro_until - st.pro_until) / 86400000;
    assert.ok(added > 29.9 && added < 30.1);
    assert.equal(reported.length, 1); // no token -> not reported
    // someone else's ref
    const other = (await call('POST', '/auth/register', { body: { display_name: 'X', android_device_id: 'devX' } })).body;
    assert.equal((await call('GET', `/pay/upi/status?ref=${qr.ref}`, { token: other.token })).status, 404);
  } finally {
    server.close();
  }
});

test('my history: day-by-day counts come back after reinstall, sync never lowers a count', async () => {
  const { server, call } = await setup();
  try {
    const u = (await call('POST', '/auth/register', { body: { display_name: 'H', android_device_id: 'devH' } })).body;
    const up = (date, count, app = 'com.instagram.android') =>
      call('POST', '/stats/api/v1/user/scroll/update', {
        token: u.token,
        body: { android_device_id: 'devH', stats_date: date, splits: [{ app_package: app, reel_count: count, view_duration_ms: count * 20000 }] },
      });
    await up('2026-12-10', 80);
    await up('2026-12-11', 120);
    await up('2026-12-11', 30, 'com.google.android.youtube');
    // reinstall: the new app starts at 5 today -> server keeps 120
    await up('2026-12-11', 5);
    const h = (await call('GET', '/stats/my_history', { token: u.token })).body;
    assert.equal(h.days.length, 2);
    assert.equal(h.days[0].date, '2026-12-10');
    assert.equal(h.days[1].apps['com.instagram.android'], 120);
    assert.equal(h.days[1].apps['com.google.android.youtube'], 30);
    assert.equal(h.days[1].seconds, 3000);
    assert.equal((await call('GET', '/stats/my_history')).status, 401);
  } finally {
    server.close();
  }
});

test('full backup: big backups fit, uploads merge so a fresh phone never wipes saved data', async () => {
  const { server, call } = await setup();
  try {
    const u = (await call('POST', '/auth/register', { body: { display_name: 'B', android_device_id: 'devB2' } })).body;
    // old phone: lots of history (well over the old 64 KB limit)
    const big = {};
    for (let d = 1; d <= 28; d++) {
      const day = `2026-11-${String(d).padStart(2, '0')}`;
      big[`reels_daily_${day}`] = 100 + d;
      for (let h = 0; h < 24; h++) big[`reels_hour_${day}_${h}`] = h;
      big[`sessions_${day}`] = JSON.stringify(Array.from({ length: 40 }, (_, i) => ({ s: i, e: i + 1, r: 3, a: 'instagram' })));
    }
    big.lock_schedules = '[{"id":"a"}]';
    big.best_streak = 9;
    let r = await call('POST', '/backup/upload', { token: u.token, body: { data: big } });
    assert.equal(r.status, 200);
    // reinstalled phone uploads almost nothing, with smaller counts
    r = await call('POST', '/backup/upload', {
      token: u.token,
      body: { data: { 'reels_daily_2026-11-05': 2, best_streak: 1, 'sessions_2026-11-05': '[]', app_language: 'hi' } },
    });
    assert.equal(r.status, 200);
    const back = (await call('GET', '/backup/download', { token: u.token })).body.data;
    assert.equal(back['reels_daily_2026-11-05'], 105);
    assert.equal(back.best_streak, 9);
    assert.equal(back['reels_hour_2026-11-28_23'], 23);
    assert.ok(back['sessions_2026-11-05'].length > 100);
    assert.equal(back.lock_schedules, '[{"id":"a"}]');
    assert.equal(back.app_language, 'hi');
  } finally {
    server.close();
  }
});

test('legal pages for Google Play: privacy, terms, delete account', async () => {
  const { server } = await setup();
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    for (const [path, text] of [
      ['/privacy', 'ReelBreak Privacy Policy'],
      ['/privacy-policy', 'Accessibility service'],
      ['/terms', 'ReelBreak Terms of Use'],
      ['/delete-account', 'Delete your ReelBreak account'],
    ]) {
      const r = await fetch(base + path);
      assert.equal(r.status, 200, path);
      assert.match(r.headers.get('content-type'), /text\/html/);
      assert.ok((await r.text()).includes(text), path);
    }
  } finally {
    server.close();
  }
});
