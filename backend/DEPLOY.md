# BrainPal Backend: Deploy Guide (free)

Server: **Node.js + Express**, database: **PostgreSQL**.
Free setup: **Neon** (database) + **Render** (server). About 15 minutes.

---

## 1. Database banao (Neon)

1. https://neon.tech pe jaao, Google se sign up karo.
2. **Create project** karo: naam `brainpal`, region **AWS Asia Pacific (Singapore)** (India ke paas).
3. Dashboard pe **Connection string** copy karo. Ye kuch aisa dikhega:
   ```
   postgresql://neondb_owner:xxxx@ep-xxx.ap-southeast-1.aws.neon.tech/neondb?sslmode=require
   ```
   Isko sambhal ke rakho, ye password jaisa hai. Kisi ko mat dikhana.

## 2. Code GitHub pe daalo

Render GitHub se code uthata hai.

1. https://github.com pe ek **private** repository banao, naam `brainpal-backend`.
2. Is `backend` folder ki saari files (`node_modules` ko chhod ke) us repo mein upload karo.
   Website pe "Add file → Upload files" se drag and drop kar sakte ho.

## 3. Server chalao (Render)

1. https://render.com pe GitHub se sign up karo.
2. **New + → Web Service** pe jaao aur apni `brainpal-backend` repo chuno.
3. Ye settings bharo:
   - **Runtime:** Node
   - **Build Command:** `npm install`
   - **Start Command:** `npm start`
   - **Instance Type:** Free
4. **Environment Variables** mein ye add karo:

   | Key | Value |
   |---|---|
   | `DATABASE_URL` | Neon wali connection string |
   | `PUBLIC_URL` | `https://<tumhari-service>.onrender.com` (deploy ke baad jo URL mile) |
   | `PLAY_STORE_URL` | `https://play.google.com/store/apps/details?id=com.brainpal.app.brainpal` |

5. **Create Web Service** dabao. 2–3 minute baad URL milega, jaise `https://brainpal-backend.onrender.com`.
6. Check karo: browser mein `https://<tumhara-url>/health` kholo. Jawab `{"ok":true,...}` aana chahiye.
7. Agar `PUBLIC_URL` pehle nahi daala tha, to ab daal ke **Manual Deploy** kar do.

Database ki tables server khud bana leta hai, alag se kuch nahi karna.

### Extra Environment Variables (optional)

| Key | Kaam |
|---|---|
| `GOOGLE_CLIENT_IDS` | Google login ke liye **Web client ID** (neeche section 6 dekho) |
| `LATEST_VERSION_CODE` | Nayi app version ka code (pubspec mein `version: 1.0.0+5` ka `5`). Isse bada ho to app "Update available" dikhayegi. |
| `MIN_VERSION_CODE` | Isse purani app ko update karna zaroori hoga |
| `UPDATE_MESSAGE` | Update popup ka text |

## 4. App ko server se jodo

`lib/config.dart` kholo aur URL daalo:

```dart
const String kBackendUrl = 'https://brainpal-backend.onrender.com';
```

Phir chalao:

```
flutter pub get
flutter run
```

## 5. Test karo (2 phones)

1. **Phone A:** Battle tab kholo, naam daalo, "Start battling" dabao, phir "WhatsApp" se invite bhejo.
2. **Phone B:** WhatsApp mein link pe tap karo, "Open in BrainPal" dabao, phir "Join battle".
   (Ya Battle → "Join with code" mein code daal do.)
3. Dono phones pe kuch reels dekho. 1–2 minute mein dono ke leaderboard mein dono ke counts dikh jaayenge.

---

## 6. Google login setup (optional, ~10 minute)

1. https://console.cloud.google.com pe jaao, aur **naya project** banao (ya Firebase wala project chuno).
2. **APIs & Services → OAuth consent screen**: "External" chuno, app ka naam "BrainPal" aur apna email daalo, phir Save.
3. **APIs & Services → Credentials → Create credentials → OAuth client ID**:
   - **Android** type banao: package `com.brainpal.app.brainpal`, aur SHA-1 daalo
     (`cd android` karke `./gradlew signingReport` chalao, `SHA1:` wali line copy karo).
     Release/Play Store build ke liye uski SHA-1 bhi alag se add karni hogi.
   - Ek **Web application** type bhi banao. Iska **Client ID** copy karo (`...apps.googleusercontent.com`).
4. Web Client ID ko do jagah daalo:
   - Render → Environment → `GOOGLE_CLIENT_IDS` = wahi ID
   - App mein `lib/config.dart` → `kGoogleServerClientId = '...'`
5. `flutter run` karo. Settings → Account → "Continue with Google".
   Phone badalne ya reinstall karne pe isi Google se login karo, to battle account aur backup wapas aa jaayenge.

## 7. Pro subscription (Google Play Billing)

1. Play Console → app → **Monetize → Products → Subscriptions** → do subscription banao:
   - `brainpal_pro_monthly` (monthly)
   - `brainpal_pro_yearly` (yearly)
   Har ek me ek base plan add karo, price set karo aur **Activate** karo.
2. App ko kam se kam **Internal testing** track pe upload karo (billing sirf Play se install hui app me chalti hai). Apne Gmail ko **License testing** me daalo taaki test payment free ho.
3. Server pe payment verify karne ke liye (recommended):
   - Google Cloud Console → **Service account** banao → JSON key download karo.
   - Play Console → **Users and permissions** → us service account ka email invite karo → "View financial data" + "Manage orders and subscriptions" do.
   - Render pe env daalo: `GOOGLE_SERVICE_ACCOUNT_JSON` = poori JSON file ka text, `ANDROID_PACKAGE` = `com.brainpal.app.brainpal`, `PRO_PRODUCT_IDS` = `brainpal_pro_monthly,brainpal_pro_yearly`.
   - Ye na ho to app Play ke result pe bharosa karke Pro de deti hai (kaam chalega, par kam safe).
4. **Free trial (optional):** subscription → base plan → **Add offer** → "Free trial" (jaise 3 din). App khud "Start 3-day free trial" dikhayegi, aur trial khatam hone se 1 din pehle notification aayega.
5. **Discount offer (optional):** base plan → **Add offer** → discounted price, aur offer pe tag `discount` lagao. Special offer screen wahi asli discount dikhayegi aur usi price pe bechegi.
6. **Pay once (UPI, bina AutoPay):** Monetize → **In-app products** → product ID `brainpal_pro_pass` (one-time). Har purchase pe 30 din Pro milta hai. Server pe dobara gin-ne se bachne ke liye ye bhi service account se check hota hai.
7. Abhi `lib/config.dart` me `kRequireProForLocks = false` hai — matlab lock free hai. Jab Pro lock ke liye zaroori karna ho tab `true` karo.

## 8. Firebase (push notifications, analytics, crash reports)

1. https://console.firebase.google.com → **Add project** → Android app add karo, package `com.brainpal.app.brainpal`.
2. `google-services.json` download karke `android/app/` me rakho. (File na ho to app bina Firebase ke chalti hai — push/analytics/crash bas band rehte hain.)
3. Firebase → **Crashlytics** aur **Analytics** enable karo.
4. Server se push bhejne ke liye: Render env me `FIREBASE_PROJECT_ID` = project id. Wahi service account (section 7) use hota hai — Google Cloud me use **Firebase Cloud Messaging API Admin** role do.
   Push kab jaata hai: dost ne reaction bheja, dost ne invite accept kiya.

## 9. Roast GIFs (optional)

Har 50 reels pe roast popup aata hai. Bina key ke hamara apna hilta hua mascot dikhta hai. GIF chahiye to https://developers.google.com/tenor se free API key lo aur `lib/config.dart` me `kTenorApiKey` me daalo (safe search high hai).

## 10. Admin dashboard (kaun Pro le raha hai, users, feedback, price)

**Abhi PC pe try karo (sample data ke saath, koi setup nahi):**
```
cd backend
npm install
npm run demo
```
Browser me kholo: http://localhost:8080/admin → username kuch bhi, password `admin123`. Band karna: Ctrl+C.

**Asli server pe:**
1. Render → Environment → `ADMIN_PASSWORD` = koi lamba password (sirf aapko pata ho) → Save.
2. Kholo: `https://<aapka-server>.onrender.com/admin`
3. Tabs:
   - **Overview** – total/naye/active users, Pro users, aaj kitne bike, graph.
   - **Pro buyers** – naam, email, plan, kab kharida, kab tak Pro.
   - **Users** – search; kisi ko haath se Pro dena (din daal ke).
   - **Feedback** – users ne jo bheja.
   - **Prices** – India me monthly/yearly ka price badlo (Google Play pe asli price badalta hai). Iske liye service account ko Play Console me **Manage store presence** permission bhi do.
   - **App settings** – Blocks Pro-only ho ya free, kaunsa plan "Best value", monthly dikhe ya nahi, Pro screen ka title, Today screen pe notice (offer). App agli baar khulte hi le leti hai, naya APK nahi chahiye.

## 11. Play Integrity (anti-piracy, optional)

1. Play Console → **App integrity** → Play Integrity API → apna Google Cloud project link karo.
2. Google Cloud me **Play Integrity API** enable karo, aur service account (section 7 wala) ko is project me rakho.
3. Admin dashboard → **App settings → Play Integrity**:
   - **Off** – kuch check nahi.
   - **Only count** (default) – Overview me "Not from Play / rooted" ginti dikhegi, user ko kuch nahi hota.
   - **Block** – jo copy Play Store se nahi aayi, usme "Get BrainPal from Play Store" box aayega.
   USB se test karte waqt "Block" mat lagana, warna aapki apni test copy bhi rukegi.

## Dhyan rakhne wali baatein

- **Render free plan 15 minute khaali rehne pe so jaata hai.** Uske baad pehli request mein ~30–50 second lag sakte hain. Users badhne pe Render ka **Starter plan (~$7/month)** le lena, ya Railway use karna.
- **Neon free plan:** 0.5 GB storage. Hazaron users ke liye kaafi hai.
- Server `http://` (bina "s") pe ho to Android usse block kar deta hai. Hamesha `https://` URL use karo (Render apne aap deta hai).

## Local pe chalana (optional)

```
cd backend
npm install
npm test                  # saare API tests chalenge (database ki zaroorat nahi)
DATABASE_URL=postgres://... PUBLIC_URL=http://localhost:8080 npm start
```

## API list (BrainPal jaisa)

| Method | Path | Kaam |
|---|---|---|
| POST | `/auth/register` | Naya account (har phone), secret token milta hai |
| POST | `/auth/profile` | Naam badalna |
| POST | `/invite/create_link` | Mera invite code aur link |
| GET | `/invite/get_invite_details?invited_by_br_user_id=` | Code kiska hai |
| POST | `/invite/accept?invited_by_br_user_id=` | Battle join karna (dono dost ban jaate hain) |
| GET | `/invite/friends` | Dosto ki list |
| POST | `/invite/remove_friend?friend_br_user_id=` | Dost hatana |
| POST | `/stats/api/v1/user/scroll/update` | Aaj ki reels (har app alag) |
| GET | `/stats/api/v1/duel/friends?stats_date=` | Leaderboard (kam reels wala upar) |
| GET | `/stats/api/v1/duel/count?friend_br_user_id=&stats_date=` | Ek dost ka count |
| GET | `/stats/api/v1/duel/friends_history?stats_date=` | Pichle 7 din |
| POST | `/stats/api/v1/friend/reaction` | High-five / tomato / egg bhejna |
| GET | `/stats/api/v1/friend/reactions?since_ms=` | Mujhe mile reactions |
| GET | `/i/<CODE>` | Invite link ka page (app kholta hai, ya Play Store) |
| POST | `/auth/google` | Google login / account link / restore |
| POST | `/auth/logout` | Is phone se logout |
| GET | `/auth/me` | Account info (Give & Get Pro days) |
| POST | `/backup/upload`, GET `/backup/download` | Cloud backup / restore |
| POST | `/feedback` | Issue / idea / review / uninstall reason |
| POST | `/account/delete` | Saara data delete |
| POST | `/vote/cast`, GET `/invite/get_vote_summary` | "Dost guess karein main kaunsa app scroll karta hoon" |
| GET | `/app/config` | Update check |

## 12. UPI payments with Razorpay (QR, UPI apps, "Ask Parent to Scan & Pay")

How it works: in India Google allows **User Choice Billing**. When a user buys Pro,
Google shows a choice screen: *Google Play* or *BrainPal UPI*. If they pick UPI, the app
opens our Razorpay checkout (UPI app / QR / share link). After payment the server adds
the Pro days and reports the sale to Google (Google still takes a fee, 4% lower).

1. **Razorpay keys** – Razorpay Dashboard → Account & Settings → API Keys → Generate.
   In Render → Environment add `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET` (secret: never in GitHub).
   Also turn on **QR Codes** and **Payment Links** for your Razorpay account if they are not on.
2. **Webhook** – Razorpay Dashboard → Webhooks → Add:
   URL `https://<your server>/pay/razorpay/webhook`, events `qr_code.credited` and
   `payment_link.paid`, pick a secret and put the same secret in Render as `RAZORPAY_WEBHOOK_SECRET`.
3. **Prices** – Admin → App settings → UPI price: 1 year (₹) and 30-day pass (₹).
4. **Test first** – Admin → UPI payments → *TEST only*. A "Pay with UPI · QR (test)" button
   appears on the Pro screen. Use Razorpay **test keys** (`rzp_test_...`) while testing.
   Do **not** publish the app with TEST on: Google does not allow a payment button outside its choice screen.
5. **Google approval** – Play Console → Policy → *User choice billing* (India): fill the
   declaration + enrolment form for the app. The service account (section 7) must have
   access to the app; the server uses it to report every UPI sale
   (`externalTransactions` API).
6. **Go live** – after Google approves: switch Razorpay to **live keys**, then
   Admin → UPI payments → *On – Google choice screen*. The app shows Google's choice
   screen next time it opens.
