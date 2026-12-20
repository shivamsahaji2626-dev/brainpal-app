'use strict';

/**
 * Public legal pages for Google Play:
 *   /privacy         Privacy Policy (link this in Play Console → App content → Privacy policy)
 *   /terms           Terms of Use
 *   /delete-account  How to delete your account and data (Play Console → Data safety → Delete account URL)
 */

const APP = 'ReelBreak';
const COMPANY = 'LHK Media';
const ADDRESS = 'Palwal, Haryana, India';
const EMAIL = 'shivam@lhkmedia.in';
const UPDATED = '19 December 2026';

function page(title, body) {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title} · ${APP}</title>
<style>
  body { margin: 0; background: #fbfaf8; color: #1f1d1a; font: 16px/1.65 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
  main { max-width: 760px; margin: 0 auto; padding: 32px 20px 64px; }
  h1 { font-size: 30px; line-height: 1.2; margin: 0 0 6px; }
  h2 { font-size: 20px; margin: 32px 0 8px; }
  .muted { color: #6b665f; font-size: 14px; }
  ul { padding-left: 22px; }
  li { margin: 4px 0; }
  a { color: #b4541a; }
  nav { margin-top: 40px; padding-top: 16px; border-top: 1px solid #e6e1da; font-size: 14px; }
  nav a { margin-right: 16px; }
</style>
</head>
<body><main>
${body}
<nav><a href="/privacy">Privacy Policy</a><a href="/terms">Terms of Use</a><a href="/delete-account">Delete your account</a></nav>
</main></body>
</html>`;
}

const PRIVACY = page(
  'Privacy Policy',
  `<h1>${APP} Privacy Policy</h1>
<p class="muted">Last updated: ${UPDATED}</p>
<p>${APP} ("the app") is made by ${COMPANY}, ${ADDRESS} ("we", "us"). ${APP} helps you see and limit how many short videos
(reels, shorts) you watch. This policy explains what data the app uses, why, who it is shared with, and how you can delete it.</p>

<h2>1. Accessibility service (how reels are counted)</h2>
<p>${APP} uses Android's Accessibility Service API only to count the reels and short videos you scroll in Instagram,
YouTube, Facebook, Snapchat and TikTok, and to show you a live counter and the limits you set.</p>
<ul>
  <li>The service looks at which app is open and at the reel on screen (for example the creator name and caption shown with it),
      only so it can tell one reel from the next and not count the same reel twice.</li>
  <li>This screen information is processed <strong>only on your phone</strong>. It is never uploaded, stored on our servers, sold or shared.
      Only the resulting numbers (how many reels per app per day, and viewing time) are saved.</li>
  <li>The service does <strong>not</strong> read your messages, what you type, passwords, photos, or banking and payment apps.</li>
  <li>You can turn the service off at any time in your phone's Settings → Accessibility.</li>
</ul>

<h2>2. Other phone permissions</h2>
<ul>
  <li><strong>Display over other apps</strong>: to show the small reel counter and the lock screen on top of reel apps.</li>
  <li><strong>Usage access</strong> (optional): a backup way to see which reel app is open when the accessibility service is off. It stays on your phone.</li>
  <li><strong>Notifications</strong>: daily limit alerts, reminders and messages from friends you battle.</li>
  <li><strong>NFC</strong> (optional): only for the "tap a card" challenge. The app only notices that a card was tapped; it does not read or store any card number or data.</li>
  <li><strong>Motion sensor</strong> (optional): only for movement challenges such as walking or jumping.</li>
</ul>

<h2>3. Data we collect</h2>
<p>Most features work without an account. If you sign in with Google or use online features, we store:</p>
<ul>
  <li><strong>Account</strong>: your Google account ID, name, email address and profile photo link.</li>
  <li><strong>App activity</strong>: daily reel counts and viewing time per app, your daily limit, and (if you use cloud backup) a backup of your app settings and history.</li>
  <li><strong>Friends &amp; battles</strong>: your display name, photo, invite code, friends list, reactions and "guess the app" votes. Your daily reel count is shown to friends you battle with.</li>
  <li><strong>Device</strong>: an Android device identifier (to keep counts from different phones apart), a push-notification token, and app version.</li>
  <li><strong>Referral</strong> (optional): where you heard about the app and any creator code you enter.</li>
  <li><strong>Feedback</strong>: messages you choose to send us.</li>
  <li><strong>Purchases</strong> (only if payments are offered): Google Play purchase tokens or Razorpay payment IDs, plan and dates. We never see or store your card, bank or UPI details.</li>
  <li><strong>App security</strong>: a Google Play Integrity result, used to check that the app is a genuine copy from Google Play.</li>
  <li><strong>Diagnostics</strong>: crash reports, performance data and anonymous usage events through Google Firebase (Crashlytics, Performance Monitoring and Analytics).</li>
</ul>

<h2>4. How we use data</h2>
<ul>
  <li>To count your reels, show your stats, limits, streaks and widgets.</li>
  <li>To run friend battles, invites, reactions and leaderboards.</li>
  <li>To keep your progress and Pro access when you change phones.</li>
  <li>To send notifications you can turn off in the app or in phone settings.</li>
  <li>To fix crashes, prevent abuse and improve the app.</li>
</ul>
<p>We do not sell your data and we do not use it for advertising.</p>

<h2>5. Who we share data with</h2>
<p>We only share data with service providers that run the app for us:</p>
<ul>
  <li>Google (Sign-In, Firebase, Google Play billing, Play Integrity, Tenor for fun GIFs)</li>
  <li>Render (app server hosting) and Neon (database hosting)</li>
  <li>Razorpay (UPI payments, only if you pay through it)</li>
</ul>
<p>We may also disclose data if the law requires it.</p>

<h2>6. Security</h2>
<p>All data sent between the app and our server is encrypted in transit (HTTPS). Access to our database is limited and password-protected.</p>

<h2>7. Keeping and deleting your data</h2>
<p>We keep your data while your account exists. You can delete your account and all its data at any time:</p>
<ul>
  <li>In the app: <strong>Settings → Delete all data</strong>.</li>
  <li>Or email <a href="mailto:${EMAIL}?subject=Delete%20my%20${APP}%20account">${EMAIL}</a> from the email of your account.</li>
</ul>
<p>Deleting removes your account, reel history, backups, friends, reactions and votes from our server. Payment records may be kept
as long as tax and accounting laws require. Feedback you sent is kept without your name.
See <a href="/delete-account">Delete your account</a> for details.</p>

<h2>8. Children</h2>
<p>${APP} is not meant for children under 13, and we do not knowingly collect data from them. If you believe a child has given us data, email us and we will delete it.</p>

<h2>9. Changes</h2>
<p>If we change this policy we will update the date above and, for important changes, tell you in the app.</p>

<h2>10. Contact</h2>
<p>${COMPANY}, ${ADDRESS}<br>Email: <a href="mailto:${EMAIL}">${EMAIL}</a></p>`
);

const TERMS = page(
  'Terms of Use',
  `<h1>${APP} Terms of Use</h1>
<p class="muted">Last updated: ${UPDATED}</p>
<p>By using ${APP}, made by ${COMPANY}, you agree to these terms.</p>
<h2>1. The app</h2>
<p>${APP} counts the reels and short videos you watch and helps you set limits. Counts are estimates and may sometimes be wrong
(for example after app updates by Instagram, YouTube or others). ${APP} is not a medical or mental-health service.</p>
<h2>2. Your account</h2>
<p>Keep your Google account secure. Do not misuse the app, try to break it, or cheat in battles. We may suspend accounts that abuse the service.</p>
<h2>3. Pro and payments</h2>
<p>If paid features are offered, prices and periods are shown before you pay. Subscriptions bought on Google Play renew until you cancel them
in Google Play → Payments &amp; subscriptions. Refunds follow Google Play's refund policy, or for UPI payments, contact us.</p>
<h2>4. Other apps</h2>
<p>Instagram, YouTube, Facebook, Snapchat and TikTok are trademarks of their owners. ${APP} is not made by, endorsed by or connected with them.</p>
<h2>5. No warranty</h2>
<p>The app is provided "as is". To the extent the law allows, we are not liable for indirect losses from using it.</p>
<h2>6. Changes and contact</h2>
<p>We may update these terms; the date above will change. Questions: <a href="mailto:${EMAIL}">${EMAIL}</a>.</p>
<p>Privacy: see our <a href="/privacy">Privacy Policy</a>.</p>`
);

const DELETE = page(
  'Delete your account',
  `<h1>Delete your ${APP} account</h1>
<p class="muted">${APP} by ${COMPANY}</p>
<h2>Delete in the app (fastest)</h2>
<ol>
  <li>Open ${APP}.</li>
  <li>Go to <strong>Settings</strong>.</li>
  <li>Tap <strong>Delete all data</strong> and confirm.</li>
</ol>
<p>Your account and data are removed from our server right away, and the data on your phone is cleared.</p>
<h2>Delete without the app</h2>
<p>Email <a href="mailto:${EMAIL}?subject=Delete%20my%20${APP}%20account">${EMAIL}</a> from the Google email you used in ${APP},
with the subject "Delete my ${APP} account". We will delete it within 7 days and reply to confirm.</p>
<h2>What is deleted</h2>
<ul>
  <li>Your account (Google ID, name, email, photo)</li>
  <li>Reel counts, viewing time, cloud backup</li>
  <li>Friends, battles, reactions, votes, invite data</li>
  <li>Push-notification tokens and app security checks</li>
</ul>
<h2>What may be kept</h2>
<ul>
  <li>Payment records, only as long as tax and accounting laws require.</li>
  <li>Feedback messages, kept without your name or account.</li>
</ul>
<p>To stop a Google Play subscription, also cancel it in Google Play → Payments &amp; subscriptions.</p>`
);

function mountLegal(app) {
  const send = (html) => (req, res) => {
    res.set('Cache-Control', 'public, max-age=3600');
    res.type('html').send(html);
  };
  app.get(['/privacy', '/privacy-policy'], send(PRIVACY));
  app.get('/terms', send(TERMS));
  app.get(['/delete-account', '/account-deletion'], send(DELETE));
}

module.exports = { mountLegal };
