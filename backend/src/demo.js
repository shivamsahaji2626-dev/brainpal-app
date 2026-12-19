'use strict';

/**
 * Try the server + admin dashboard on your own PC, without any database setup.
 *
 *   cd backend
 *   npm install
 *   npm run demo
 *
 * Then open http://localhost:8080/admin  (password: admin123)
 * Everything is in memory with sample users and purchases; it is gone when you stop it (Ctrl+C).
 */

const { newDb } = require('pg-mem');
const { createApp, newId } = require('./app');
const { createDb } = require('./db');

const DAY = 24 * 60 * 60 * 1000;

/** Fake Google Play: keeps prices in memory so the Prices tab works in the demo. */
function fakeGoogle() {
  const prices = {
    reelbreak_pro_monthly: [{ basePlanId: 'monthly', period: 'P1M', price: 149 }],
    reelbreak_pro_yearly: [{ basePlanId: 'yearly', period: 'P1Y', price: 799 }],
  };
  return {
    configured: true,
    pushConfigured: false,
    async verifySubscription(productId) {
      return { active: true, expiryMs: Date.now() + 30 * DAY, productId };
    },
    async sendPush() {
      return 'sent';
    },
    async listPrices(productIds) {
      return productIds.flatMap((id) =>
        (prices[id] || []).map((p) => ({
          productId: id,
          basePlanId: p.basePlanId,
          state: 'BASE_PLAN_STATE_ACTIVE',
          period: p.period,
          currency: 'INR',
          price: p.price,
          found: true,
        }))
      );
    },
    async setPrice(productId, basePlanId, regionCode, amount) {
      const p = (prices[productId] || []).find((x) => x.basePlanId === basePlanId);
      if (!p) throw Object.assign(new Error('base_plan_not_found'), { status: 404 });
      p.price = Number(amount);
      return { productId, basePlanId, regionCode, price: p.price, currency: 'INR' };
    },
  };
}

const NAMES = ['Aarav', 'Priya', 'Rohan', 'Ananya', 'Vikram', 'Sneha', 'Kabir', 'Isha', 'Arjun', 'Meera', 'Dev', 'Kavya',
  'Rahul', 'Pooja', 'Aditya', 'Neha', 'Karan', 'Riya', 'Sahil', 'Tanvi', 'Yash', 'Diya', 'Manav', 'Simran'];

async function seed(db) {
  const now = Date.now();
  const ids = [];
  for (let i = 0; i < NAMES.length; i++) {
    const id = newId();
    ids.push(id);
    const created = now - Math.floor(Math.random() * 13 * DAY);
    const seen = Math.max(created, now - Math.floor(Math.random() * 4 * DAY));
    const google = i % 3 !== 0;
    await db.query(
      `INSERT INTO users (id, android_device_id, display_name, created_ms, last_seen_ms, last_sync_ms, google_sub, email,
                          daily_limit, found_via)
       VALUES ($1, $2, $3, $4, $5, $5, $6, $7, $8, $9)`,
      [id, 'demo' + i, NAMES[i], created, seen, google ? 'g' + i : null,
        google ? NAMES[i].toLowerCase() + '@gmail.com' : '', [30, 50, 80][i % 3],
        ['instagram', 'friend', 'youtube', 'playstore'][i % 4]]
    );
    const today = new Date(now + 330 * 60 * 1000).toISOString().slice(0, 10);
    await db.query(
      `INSERT INTO daily_splits (user_id, stats_date, android_device_id, app_package, reel_count, updated_ms)
       VALUES ($1, $2, $3, 'com.instagram.android', $4, $5)`,
      [id, today, 'demo' + i, Math.floor(Math.random() * 120), now]
    );
  }
  // 7 Pro buyers
  for (let i = 0; i < 7; i++) {
    const yearly = i % 3 === 0;
    const bought = i === 6 ? now - 40 * DAY : now - Math.floor(Math.random() * 25 * DAY);
    const expiry = i === 6 ? now - 2 * DAY : bought + (yearly ? 365 : 30) * DAY;
    await db.query(
      `INSERT INTO purchases (token_hash, user_id, product_id, expiry_ms, created_ms, updated_ms)
       VALUES ($1, $2, $3, $4, $5, $5)`,
      ['demo-token-' + i, ids[i + 1], yearly ? 'reelbreak_pro_yearly' : 'reelbreak_pro_monthly', expiry, bought]
    );
    if (expiry > now) await db.query('UPDATE users SET pro_until = $1 WHERE id = $2', [expiry, ids[i + 1]]);
  }
  // battles + feedback
  for (let i = 0; i < 6; i++) {
    for (const [a, b] of [[ids[i], ids[i + 8]], [ids[i + 8], ids[i]]]) {
      await db.query('INSERT INTO friendships (user_id, friend_id, since_ms) VALUES ($1, $2, $3)', [a, b, now - i * DAY]);
    }
  }
  const msgs = [
    ['issue', 'counting', 'YouTube shorts count was a bit slow today.'],
    ['idea', '', 'Please add a dark blue theme!'],
    ['issue', 'lock', 'Lock did not open after the timer on my Redmi phone.'],
    ['love', '', 'This app actually made me stop scrolling at night ❤️'],
  ];
  for (let i = 0; i < msgs.length; i++) {
    await db.query(
      'INSERT INTO feedback (user_id, kind, category, message, app_version, created_ms) VALUES ($1, $2, $3, $4, $5, $6)',
      [ids[i * 3], msgs[i][0], msgs[i][1], msgs[i][2], '1.0.0', now - i * 7 * 60 * 60 * 1000]
    );
  }
}

async function main() {
  const mem = newDb();
  const { Pool } = mem.adapters.createPg();
  const db = createDb(new Pool());
  await db.migrate();
  await seed(db);
  const password = process.env.ADMIN_PASSWORD || 'admin123';
  const app = createApp(db, { google: fakeGoogle(), adminPassword: password });
  const port = parseInt(process.env.PORT, 10) || 8080;
  app.listen(port, () => {
    console.log('');
    console.log('  ReelBreak DEMO server is running (sample data, nothing is saved)');
    console.log(`  Admin dashboard:  http://localhost:${port}/admin`);
    console.log(`  Password:         ${password}   (username: anything)`);
    console.log('  Stop: Ctrl+C');
    console.log('');
  });
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
