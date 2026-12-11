/// BrainPal app configuration.
///
/// After you deploy the backend (see backend/DEPLOY.md), put its URL here,
/// without a trailing slash. Example: 'https://brainpal-backend.onrender.com'
///
/// While this is empty, Battle shows a "server not set up" message and
/// nothing is sent anywhere.
const String kBackendUrl = 'https://brainpal-api-6br9.onrender.com';

/// Google login: the **Web client ID** from Google Cloud Console
/// (APIs & Services → Credentials). Example: '1234-abcd.apps.googleusercontent.com'.
/// See backend/DEPLOY.md → "Google login". While empty, the Google button is hidden.
const String kGoogleServerClientId = '514174791310-dai7fm3kdg62bel7embke618kqkmb46l.apps.googleusercontent.com';

/// Support email used by the Feedback screen when the server is not set up.
const String kSupportEmail = 'support@brainpal.app';

// ── Pro subscription (Google Play Billing) ─────────────────────────────────
/// Subscription IDs. Create these in Play Console → Monetize → Subscriptions
/// with exactly these IDs (each with one base plan). See backend/DEPLOY.md §7.
const String kProMonthlyId = 'brainpal_pro_monthly';
const String kProYearlyId = 'brainpal_pro_yearly';

/// "Pay once" (no AutoPay, UPI works): a one-time in-app product in Play Console
/// (Monetize → In-app products) with exactly this ID. Each purchase adds [kProPassDays] days of Pro.
const String kProPassId = 'brainpal_pro_pass';
const int kProPassDays = 30;

/// Play Console offer tag for the discount shown on the special offer screen.
/// (Subscription → base plan → Add offer → tag it "discount".)
const String kDiscountOfferTag = 'discount';

/// true = Blocks (locks, schedules, strict lock) need Pro, like the reference app.
/// Keep false while testing or before the subscriptions exist in Play Console.
const bool kRequireProForLocks = false;

// ── Roast GIFs ──────────────────────────────────────────────────────────────
/// Free Tenor API key (Google Cloud Console → enable "Tenor API" → Credentials).
/// While empty, roasts show our animated mascot instead of a GIF.
const String kTenorApiKey = '';

// ── Play Integrity (anti-piracy) ────────────────────────────────────────────
/// Google Cloud project NUMBER linked in Play Console → App integrity (0 = let Play pick it).
/// Turn the check on/off in the admin dashboard → App settings.
const int kCloudProjectNumber = 514174791310;
