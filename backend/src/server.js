'use strict';

const { createApp } = require('./app');
const { createDb, createPgPool } = require('./db');

async function main() {
  const url = process.env.DATABASE_URL;
  if (!url) {
    console.error('DATABASE_URL is not set. See .env.example');
    process.exit(1);
  }
  const db = createDb(createPgPool(url));
  await db.migrate();

  const app = createApp(db, {
    publicUrl: process.env.PUBLIC_URL,
    playStoreUrl: process.env.PLAY_STORE_URL,
    googleClientIds: process.env.GOOGLE_CLIENT_IDS,
    latestVersionCode: process.env.LATEST_VERSION_CODE,
    minVersionCode: process.env.MIN_VERSION_CODE,
    updateMessage: process.env.UPDATE_MESSAGE,
    googleServiceAccountJson: process.env.GOOGLE_SERVICE_ACCOUNT_JSON,
    androidPackage: process.env.ANDROID_PACKAGE,
    firebaseProjectId: process.env.FIREBASE_PROJECT_ID,
    proProductIds: process.env.PRO_PRODUCT_IDS,
    proPassId: process.env.PRO_PASS_ID,
    proPassDays: process.env.PRO_PASS_DAYS,
    adminPassword: process.env.ADMIN_PASSWORD,
    razorpayKeyId: process.env.RAZORPAY_KEY_ID,
    razorpayKeySecret: process.env.RAZORPAY_KEY_SECRET,
    razorpayWebhookSecret: process.env.RAZORPAY_WEBHOOK_SECRET,
  });
  const port = parseInt(process.env.PORT, 10) || 8080;
  app.listen(port, () => console.log(`ReelBreak backend listening on :${port}`));
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
