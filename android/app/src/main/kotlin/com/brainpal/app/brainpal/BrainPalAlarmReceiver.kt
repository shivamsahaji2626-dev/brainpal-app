package com.brainpal.app.brainpal

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * Runs about once an hour (inexact alarm) and handles:
 *  - "counting stopped" alert when Accessibility got turned off (+ starts the backup counter)
 *  - morning summary, evening streak reminder, daily wrap, Sunday Weekly Wrapped
 *  - peak-hour nudge (with a "Lock 1 hour" button), battle result, happy nights
 *  - background sync with the battle server (reactions become notifications)
 * Also handles the notification action buttons (ACTION_LOCK_1H ...).
 */
class BrainPalAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_TICK = "com.brainpal.app.ALARM_TICK"
        const val ACTION_LOCK_1H = "com.brainpal.app.LOCK_1H"
        const val ACTION_LOCK_TONIGHT = "com.brainpal.app.LOCK_TONIGHT"

        fun schedule(context: Context) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(context, BrainPalAlarmReceiver::class.java).apply { action = ACTION_TICK }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                else PendingIntent.FLAG_UPDATE_CURRENT
                val pi = PendingIntent.getBroadcast(context, 9001, intent, flags)
                val first = System.currentTimeMillis() + 5 * 60_000L
                am.setInexactRepeating(AlarmManager.RTC_WAKEUP, first, AlarmManager.INTERVAL_HOUR, pi)
            } catch (_: Exception) {
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (intent.action) {
            ACTION_LOCK_1H -> {
                LockManager.setManualLock(app, System.currentTimeMillis() + 3_600_000L)
                BrainPalAccessibilityService.onSettingsChanged()
                ReelsWidgetProvider.refresh(app)
                Notifier.cancel(app, intent.getIntExtra("notification_id", 0))
            }
            ACTION_LOCK_TONIGHT -> {
                LockManager.setManualLock(app, LockManager.nextHour(7))
                BrainPalAccessibilityService.onSettingsChanged()
                ReelsWidgetProvider.refresh(app)
                Notifier.cancel(app, intent.getIntExtra("notification_id", 0))
            }
            else -> {
                val pending = goAsync()
                Thread {
                    try {
                        tick(app)
                    } catch (_: Throwable) {
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
        }
    }

    private fun tick(context: Context) {
        val now = Calendar.getInstance()
        val hour = now.get(Calendar.HOUR_OF_DAY)
        val today = BrainPalStore.today()
        val hi = BrainPalStore.language(context) == "hi"
        fun t(en: String, h: String) = if (hi) h else en

        // 1. Accessibility turned off -> alert + backup counter
        if (!BrainPalAccessibilityService.isAccessibilityEnabled(context)) {
            val p = BrainPalStore.prefs(context)
            val last = BrainPalStore.getLong(p, "flutter.counting_stopped_notified_ms", 0L)
            if (System.currentTimeMillis() - last > 6 * 3_600_000L &&
                BrainPalStore.getBool(p, "flutter.onboarding_completed", false)) {
                p.edit().putLong("flutter.counting_stopped_notified_ms", System.currentTimeMillis()).apply()
                Notifier.show(
                    context, Notifier.ID_COUNTING_STOPPED, Notifier.CH_SETUP,
                    t("Your reel count is paused", "आपकी रील गिनती रुक गई है"),
                    t("Reels you watch now are not counted. Tap to turn counting back on.",
                        "अभी देखी गई रील्स गिनी नहीं जा रहीं। फिर से चालू करने के लिए टैप करें।"),
                    contentIntent = Notifier.openAccessibilityIntent(context, Notifier.ID_COUNTING_STOPPED)
                )
            }
            FallbackCounterService.startIfNeeded(context)
        }

        // 2. Sync with the battle server (also turns new reactions into notifications)
        BackendSync.maybeSync(context, force = true)
        ReelsWidgetProvider.refresh(context)

        // Free trial ends within a day -> remind (like the reference app's trial reminder).
        // Shown even when event notifications are off: it is about money.
        run {
            val p = BrainPalStore.prefs(context)
            val trialEnd = BrainPalStore.getLong(p, "flutter.trial_end_ms", 0L)
            val nowMs = System.currentTimeMillis()
            if (trialEnd > nowMs && trialEnd - nowMs <= 26 * 3_600_000L &&
                !BrainPalStore.getBool(p, "flutter.trial_reminded", false)) {
                p.edit().putBoolean("flutter.trial_reminded", true).apply()
                Notifier.show(
                    context, Notifier.ID_TRIAL_ENDING, Notifier.CH_REMINDERS,
                    t("Your free trial ends tomorrow", "आपका फ्री ट्रायल कल खत्म होगा"),
                    t("After that, Pro renews on Google Play. Want to keep it? Do nothing. Tap to manage or cancel.",
                        "उसके बाद Pro, Google Play पर रिन्यू होगा। रखना है तो कुछ न करें। बदलने या रद्द करने के लिए टैप करें।"),
                    route = "manage_subscription"
                )
            }
        }

        // "Remind me later" after a payment that did not finish (set on the Pro screen)
        run {
            val p = BrainPalStore.prefs(context)
            val at = BrainPalStore.getLong(p, "flutter.checkout_remind_at_ms", 0L)
            if (at > 0 && System.currentTimeMillis() >= at) {
                p.edit().remove("flutter.checkout_remind_at_ms").apply()
                if (!isPro(context)) {
                    Notifier.show(
                        context, Notifier.ID_TRIAL_ENDING + 1, Notifier.CH_REMINDERS,
                        t("Your BrainPal Pro is one tap away", "आपका BrainPal Pro बस एक टैप दूर है"),
                        t("Payment didn't finish? Pick up where you left off.", "पेमेंट पूरा नहीं हुआ? जहाँ छोड़ा था, वहीं से शुरू करें।"),
                        route = "paywall"
                    )
                }
            }
        }

        // Pro renews / ends soon (like the real app's "BrainPal Pro payment soon").
        // Subscription: tell the price + date and how to cancel. Pay-once pass: offer to buy again.
        run {
            val p = BrainPalStore.prefs(context)
            val until = BrainPalStore.getLong(p, "flutter.pro_until", 0L)
            val nowMs = System.currentTimeMillis()
            val trialEnd = BrainPalStore.getLong(p, "flutter.trial_end_ms", 0L)
            val isTrialEnd = trialEnd > 0 && Math.abs(trialEnd - until) < 3 * 86_400_000L
            if (until > nowMs && until - nowMs <= 26 * 3_600_000L && !isTrialEnd &&
                BrainPalStore.getLong(p, "flutter.renew_reminded_for", 0L) != until) {
                p.edit().putLong("flutter.renew_reminded_for", until).apply()
                val date = java.text.SimpleDateFormat("d MMM", java.util.Locale.getDefault()).format(java.util.Date(until))
                if (BrainPalStore.getBool(p, "flutter.has_pro_subscription", false)) {
                    val price = BrainPalStore.getString(p, "flutter.pro_price", "")
                    Notifier.show(
                        context, Notifier.ID_TRIAL_ENDING + 2, Notifier.CH_REMINDERS,
                        t("BrainPal Pro payment soon", "BrainPal Pro का पेमेंट जल्द"),
                        if (price.isNotBlank()) t("$price on $date. Cancel anytime in Google Play.", "$date को $price। Google Play में कभी भी कैंसल करें।")
                        else t("Pro renews on $date. Cancel anytime in Google Play.", "Pro $date को रिन्यू होगा। Google Play में कभी भी कैंसल करें।"),
                        route = "manage_subscription"
                    )
                } else {
                    Notifier.show(
                        context, Notifier.ID_TRIAL_ENDING + 2, Notifier.CH_REMINDERS,
                        t("Your Pro pass ends tomorrow", "आपका Pro पास कल खत्म होगा"),
                        t("Buy it again to keep your locks and battles.", "लॉक और बैटल चालू रखने के लिए फिर से लें।"),
                        route = "paywall"
                    )
                }
            }
        }

        if (!BrainPalStore.eventNotificationsOn(context)) return
        val limit = BrainPalStore.dailyLimit(context)
        val todayCount = BrainPalStore.todayCount(context)
        val yesterday = BrainPalStore.dateOffset(-1)
        val yCount = BrainPalStore.countForDate(context, yesterday)

        // 3. Morning summary (7–10)
        if (hour in 7..10 && BrainPalStore.firstTimeToday(context, "morning")) {
            val (title, body) = when {
                yCount == 0 -> Pair(
                    t("Zero reels yesterday 🎉", "कल ज़ीरो रील्स 🎉"),
                    t("Your brain thanks you.", "आपका दिमाग़ शुक्रिया कह रहा है।")
                )
                else -> {
                    val state = brainState(yCount)
                    Pair(
                        t("You scrolled $yCount reels yesterday", "कल आपने $yCount रील्स देखीं"),
                        state
                    )
                }
            }
            Notifier.show(context, Notifier.ID_MORNING, Notifier.CH_REMINDERS, title, body, route = "stats")
            checkHappyNights(context, hi)
        }

        // 4. Battle result (8–11)
        if (hour in 8..11) battleResult(context, yesterday, hi)

        // 5. Peak hour nudge
        val peak = peakHour(context)
        if (peak != null && hour == peak && todayCount < limit &&
            BrainPalStore.firstTimeToday(context, "peak_hour")) {
            val night = hour >= 21
            Notifier.show(
                context, Notifier.ID_PEAK, Notifier.CH_REMINDERS,
                t("Your reels hour starts now", "आपका रील्स वाला समय शुरू हो गया"),
                if (night) t("Lock reels for tonight?", "आज रात के लिए रील्स लॉक करें?")
                else t("Lock reels for 1 hour?", "1 घंटे के लिए रील्स लॉक करें?"),
                actions = listOf(
                    if (night) Notifier.Action(t("Lock till 7 am", "सुबह 7 तक लॉक"), ACTION_LOCK_TONIGHT)
                    else Notifier.Action(t("Lock 1 hour", "1 घंटा लॉक"), ACTION_LOCK_1H)
                )
            )
        }

        // 6. Evening streak reminder (19–21)
        if (hour in 19..21 && BrainPalStore.firstTimeToday(context, "streak_push")) {
            val streak = BrainPalStore.streak(context)
            if (todayCount <= limit) {
                if (streak > 0) {
                    Notifier.show(
                        context, Notifier.ID_STREAK, Notifier.CH_REMINDERS,
                        t("🔥 $streak days under $limit", "🔥 $streak दिन $limit से कम"),
                        t("You're at $todayCount. Stay under $limit tonight to keep it.",
                            "आप $todayCount पे हैं। स्ट्रीक बचाने के लिए आज $limit से कम रहें।"),
                        route = "home"
                    )
                } else {
                    Notifier.show(
                        context, Notifier.ID_STREAK, Notifier.CH_REMINDERS,
                        t("New streak starts today", "नई स्ट्रीक आज से शुरू"),
                        t("Stay under $limit.", "$limit से कम रहें।"), route = "home"
                    )
                }
            }
        }

        // 6b. Good day (real app's "win" nudge): stayed under the limit by 8–9 pm.
        //     Buttons: Lock reels till morning / Rate BrainPal (rate only until rated once).
        if (hour in 20..21 && limit > 0 && todayCount in 1..limit &&
            !LockManager.currentState(context, todayCount).locked &&
            BrainPalStore.firstTimeToday(context, "win_nudge")) {
            val p = BrainPalStore.prefs(context)
            val canRate = !BrainPalStore.getBool(p, "flutter.rating_prompt_shown", false)
            val actions = mutableListOf(Notifier.Action(t("Lock reels till morning", "सुबह तक लॉक"), ACTION_LOCK_TONIGHT))
            if (canRate) {
                actions.add(Notifier.Action(t("Rate BrainPal", "BrainPal को रेट करें"), "", Notifier.playStoreIntent(context, Notifier.ID_WIN * 10 + 5)))
                p.edit().putBoolean("flutter.rating_prompt_shown", true).apply()
            }
            Notifier.show(
                context, Notifier.ID_WIN, Notifier.CH_REMINDERS,
                t("You stayed under $limit today 🎉", "आज आप $limit से कम रहे 🎉"),
                t("$todayCount reels. Lock reels till morning so it stays that way?",
                    "$todayCount रील्स। सुबह तक लॉक करें ताकि ऐसा ही रहे?"),
                route = "home", actions = actions
            )
        }

        // 6c. Second "add the widget" reminder (real app: "See my reels at a glance"),
        //     once, 3+ days after install, only if no widget is on the home screen.
        run {
            val p = BrainPalStore.prefs(context)
            val first = BrainPalStore.getString(p, "flutter.first_use_date", "")
            if (hour in 12..19 && first.isNotEmpty() && first <= BrainPalStore.dateOffset(-3) &&
                !BrainPalStore.getBool(p, "flutter.widget_tip2_shown", false) && !hasAnyWidget(context)) {
                p.edit().putBoolean("flutter.widget_tip2_shown", true).apply()
                Notifier.show(
                    context, Notifier.ID_WIDGET_TIP, Notifier.CH_REMINDERS,
                    t("See my reels at a glance", "अपनी रील्स एक नज़र में देखें"),
                    t("Add the BrainPal widget to your home screen.", "होम स्क्रीन पर BrainPal विजेट लगाएं।"),
                    route = "add_widget"
                )
            }
        }

        // 7. Daily wrap (21–22)
        if (hour in 21..22 && BrainPalStore.firstTimeToday(context, "daily_wrap")) {
            val minutes = BrainPalStore.getInt(BrainPalStore.prefs(context), "flutter.reels_seconds_$today", 0) / 60
            val diff = todayCount - yCount
            val cmp = when {
                diff < 0 -> t("${-diff} fewer than yesterday 💪", "कल से ${-diff} कम 💪")
                diff > 0 -> t("$diff more than yesterday", "कल से $diff ज़्यादा")
                else -> t("Same as yesterday", "कल जितनी ही")
            }
            Notifier.show(
                context, Notifier.ID_WRAP, Notifier.CH_REMINDERS,
                t("Today: $todayCount reels · ${minutes}m", "आज: $todayCount रील्स · ${minutes} मिनट"),
                cmp, route = "stats"
            )
        }

        // 8. Sunday evening: Weekly Wrapped
        if (now.get(Calendar.DAY_OF_WEEK) == Calendar.SUNDAY && hour in 18..21 &&
            BrainPalStore.firstTimeToday(context, "weekly_wrapped")) {
            Notifier.show(
                context, Notifier.ID_WEEKLY, Notifier.CH_REMINDERS,
                t("Your Reels Wrapped is ready 🎁", "आपका Reels Wrapped तैयार है 🎁"),
                t("See how your week went.", "देखिए आपका हफ़्ता कैसा रहा।"), route = "wrapped"
            )
        }
    }

    private fun hasAnyWidget(context: Context): Boolean = try {
        val mgr = android.appwidget.AppWidgetManager.getInstance(context)
        listOf(ReelsWidgetProvider::class.java, ReelsWideWidgetProvider::class.java,
            BuddyWidgetProvider::class.java, BattleWidgetProvider::class.java)
            .any { mgr.getAppWidgetIds(android.content.ComponentName(context, it)).isNotEmpty() }
    } catch (_: Exception) {
        true // can't tell -> don't nag
    }

    private fun isPro(context: Context): Boolean {
        val p = BrainPalStore.prefs(context)
        return BrainPalStore.getBool(p, "flutter.has_pro_subscription", false) ||
            BrainPalStore.getLong(p, "flutter.pro_until", 0L) > System.currentTimeMillis()
    }

    private fun brainState(count: Int): String = when {
        count < 30 -> "Your brain stayed Fresh yesterday. Keep it that way."
        count < 80 -> "Your brain was under Strain yesterday. Pull it back today."
        count < 150 -> "Your brain was Drained yesterday. Reset before it stacks."
        count < 250 -> "Your brain was Very Tired yesterday. Give it a break."
        else -> "Your brain was officially rotten. Unrot today."
    }

    /** Hour of day with the most reels over the last 7 days (needs some data). */
    private fun peakHour(context: Context): Int? {
        val p = BrainPalStore.prefs(context)
        val totals = IntArray(24)
        for (d in 1..7) {
            val date = BrainPalStore.dateOffset(-d)
            for (h in 0 until 24) totals[h] += BrainPalStore.getInt(p, "flutter.reels_hour_${date}_$h", 0)
        }
        var best = -1
        var bestVal = 0
        for (h in 0 until 24) if (totals[h] > bestVal) { bestVal = totals[h]; best = h }
        return if (bestVal >= 20) best else null
    }

    private fun battleResult(context: Context, yesterday: String, hi: Boolean) {
        try {
            val raw = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.battle_board_yesterday")
            if (raw.isBlank()) return
            val obj = JSONObject(raw)
            if (obj.optString("date") != yesterday) return
            val arr: JSONArray = obj.optJSONArray("board") ?: return
            if (arr.length() < 2) return
            if (!BrainPalStore.firstTimeToday(context, "battle_result")) return
            var myRank = -1
            for (i in 0 until arr.length()) if (arr.getJSONObject(i).optBoolean("is_me")) myRank = i + 1
            if (myRank < 0) return
            val title: String
            val body: String
            if (arr.length() == 2) {
                val other = arr.getJSONObject(if (myRank == 1) 1 else 0).optString("display_name", "your friend")
                if (myRank == 1) {
                    title = if (hi) "आपने कल $other को हराया 🏆" else "You beat $other yesterday 🏆"
                    body = if (hi) "उनसे कम रील्स। ऐसे ही रहो।" else "Fewer reels than them. Keep it up."
                } else {
                    title = if (hi) "$other ने कल आपको हराया" else "$other beat you yesterday"
                    body = if (hi) "आज वापस जीतें?" else "Win it back today?"
                }
            } else if (myRank == 1) {
                title = if (hi) "आप कल जीते 👑" else "You won yesterday 👑"
                body = if (hi) "सबसे कम रील्स। ताज बचाए रखो।" else "Fewest reels of everyone. Keep the crown."
            } else {
                val suffix = when (myRank) { 2 -> "nd"; 3 -> "rd"; else -> "th" }
                title = if (hi) "कल आप ${arr.length()} में से $myRank वें थे" else "You came $myRank$suffix of ${arr.length()} yesterday"
                body = if (hi) "आज एक पायदान ऊपर?" else "Climb a spot today?"
            }
            Notifier.show(context, Notifier.ID_BATTLE_RESULT, Notifier.CH_BATTLE, title, body, route = "battle")
        } catch (_: Exception) {
        }
    }

    /** "Slept with reels closed" after 3 nights in a row with zero reels in the night window. */
    private fun checkHappyNights(context: Context, hi: Boolean) {
        val p = BrainPalStore.prefs(context)
        if (!BrainPalStore.getBool(p, "flutter.night_lock_enabled", false)) return
        val start = BrainPalStore.getInt(p, "flutter.night_start_min", 23 * 60) / 60
        val end = BrainPalStore.getInt(p, "flutter.night_end_min", 7 * 60) / 60
        fun nightReels(eveningOffset: Int): Int {
            val evening = BrainPalStore.dateOffset(eveningOffset)
            val morning = BrainPalStore.dateOffset(eveningOffset + 1)
            var sum = 0
            if (start > end) {
                for (h in start until 24) sum += BrainPalStore.getInt(p, "flutter.reels_hour_${evening}_$h", 0)
                for (h in 0 until end) sum += BrainPalStore.getInt(p, "flutter.reels_hour_${morning}_$h", 0)
            } else {
                for (h in start until end) sum += BrainPalStore.getInt(p, "flutter.reels_hour_${morning}_$h", 0)
            }
            return sum
        }
        val clean = (1..3).all { nightReels(-it) == 0 }
        val run = BrainPalStore.getInt(p, "flutter.happy_nights_run", 0)
        if (clean) {
            p.edit().putLong("flutter.happy_nights_run", (run + 1).toLong()).apply()
            if (run == 0) {
                Notifier.show(
                    context, Notifier.ID_HAPPY_NIGHTS, Notifier.CH_REMINDERS,
                    if (hi) "रील्स बंद करके सोए 🌙" else "Slept with reels closed 🌙",
                    if (hi) "लगातार 3 रातें। ज़ीरो रील्स।" else "3 nights in a row. Zero reels.",
                    route = "rate"
                )
            }
        } else if (run != 0) {
            p.edit().putLong("flutter.happy_nights_run", 0L).apply()
        }
    }
}
