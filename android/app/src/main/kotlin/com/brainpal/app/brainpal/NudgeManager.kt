package com.brainpal.app.brainpal

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.util.ArrayDeque
import java.util.Calendar
import java.util.Locale

/**
 * Small cards shown on top of reels (BrainPal "nudges" and milestone popups):
 *  - every 25 reels a milestone, every 50 reels a roast
 *  - limit near / limit hit, streak at risk, a friend is ahead
 *  - skimming (10 reels in 30 s), 20 minutes non-stop
 *  - late night, "Back already?" (relapse), switched app, same time as yesterday
 * Also logs reel sessions (for Weekly Wrapped).
 */
class NudgeManager(
    private val context: Context,
    private val windowManager: () -> WindowManager?,
    private val overlayType: () -> Int,
    private val onLockStarted: () -> Unit,
    private val exitReels: () -> Unit,
    /** Screen Y (px) just below the floating bubble; the card opens there. -1 = unknown. */
    private val anchorBelowBubble: () -> Int = { -1 }
) {
    private val main = Handler(Looper.getMainLooper())
    private var cardView: View? = null
    private var hideRunnable: Runnable? = null
    private var lastShownMs = 0L
    private var mediaAnimators: List<android.animation.ObjectAnimator> = emptyList()

    // Session state
    private var sessionStartMs = 0L
    private var sessionApp: String? = null
    private var sessionReels = 0
    private var longSittingShown = false
    private var lastSessionEndMs = 0L
    private var lastSessionApp: String? = null
    private var lastSessionReels = 0
    private val recentReelTimes = ArrayDeque<Long>()
    private var lastSkimNudgeMs = 0L

    private fun dp(v: Int): Int = (v * context.resources.displayMetrics.density).toInt()
    private fun hi(): Boolean = BrainPalStore.language(context) == "hi"
    private fun t(en: String, hi: String): String = if (hi()) hi else en
    private fun nudgesOn(): Boolean = BrainPalStore.getBool(BrainPalStore.prefs(context), "flutter.nudges_enabled", true)

    // ── Session tracking ─────────────────────────────────────────────────────
    fun onSessionStart(appKey: String) {
        if (sessionStartMs > 0L) return
        val now = System.currentTimeMillis()
        sessionStartMs = now
        sessionApp = appKey
        sessionReels = 0
        longSittingShown = false
        if (nudgesOn()) main.postDelayed({ checkSessionStartNudges(appKey, now) }, 1500L)
    }

    fun onSessionEnd() {
        if (sessionStartMs == 0L) return
        val now = System.currentTimeMillis()
        if (sessionReels > 0 || now - sessionStartMs > 10_000L) {
            logSession(sessionStartMs, now, sessionReels, sessionApp ?: "instagram")
        }
        lastSessionEndMs = now
        lastSessionApp = sessionApp
        lastSessionReels = sessionReels
        sessionStartMs = 0L
        sessionApp = null
        sessionReels = 0
        dismiss()
    }

    private fun logSession(start: Long, end: Long, reels: Int, app: String) {
        try {
            val p = BrainPalStore.prefs(context)
            val key = "flutter.sessions_${BrainPalStore.today()}"
            val arr = try { JSONArray(BrainPalStore.getString(p, key, "[]")) } catch (_: Exception) { JSONArray() }
            arr.put(JSONObject().apply {
                put("s", start)
                put("e", end)
                put("r", reels)
                put("a", app)
            })
            val trimmed = if (arr.length() > 300) {
                val t = JSONArray()
                for (i in arr.length() - 300 until arr.length()) t.put(arr.get(i))
                t
            } else arr
            p.edit().putString(key, trimmed.toString()).apply()
        } catch (_: Exception) {
        }
    }

    private fun checkSessionStartNudges(appKey: String, startedAt: Long) {
        if (sessionStartMs != startedAt) return
        val now = System.currentTimeMillis()
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        val p = BrainPalStore.prefs(context)

        // Late night (not needed if night lock is on: the lock screen shows instead)
        if ((hour >= 23 || hour < 4) && !BrainPalStore.getBool(p, "flutter.night_lock_enabled", false)) {
            val nightKey = if (hour < 4) BrainPalStore.dateOffset(-1) else BrainPalStore.today()
            if (BrainPalStore.firstTimeToday(context, "late_night", nightKey)) {
                show(
                    "🌙", t("It's late.", "बहुत रात हो गई है।"),
                    t("You'll be tired tomorrow.", "कल थकान होगी।"),
                    t("Lock till 7 am", "सुबह 7 तक लॉक") to { lockUntil(LockManager.nextHour(7)) },
                    t("Keep scrolling", "चलने दो") to {},
                    isLock = true
                )
                return
            }
        }

        // Relapse: came back within 5 minutes after a real session
        if (lastSessionEndMs > 0 && now - lastSessionEndMs < 5 * 60_000L && lastSessionReels >= 5) {
            if (lastSessionApp != null && lastSessionApp != appKey) {
                show(
                    "🔁", t("Switched to ${BrainPalStore.appLabel(appKey)}?", "${BrainPalStore.appLabel(appKey)} पे आ गए?"),
                    t("Same scroll, new app.", "वही स्क्रॉल, नया ऐप।"),
                    t("Lock reels 1 hour", "1 घंटा लॉक") to { lockUntil(now + 3_600_000L) },
                    t("Keep scrolling", "चलने दो") to {},
                    isLock = true
                )
            } else {
                show(
                    "👀", t("Back already?", "फिर से आ गए?"),
                    t("Your dream is waiting.", "तुम्हारा सपना इंतज़ार कर रहा है।"),
                    t("Lock reels 1 hour", "1 घंटा लॉक") to { lockUntil(now + 3_600_000L) },
                    t("Keep scrolling", "चलने दो") to {},
                    isLock = true
                )
            }
            return
        }

        // Same time as yesterday
        if (scrolledAroundThisTimeYesterday(now) && BrainPalStore.firstTimeToday(context, "same_time")) {
            val time = String.format(Locale.US, "%d:%02d", if (hour % 12 == 0) 12 else hour % 12,
                Calendar.getInstance().get(Calendar.MINUTE))
            show(
                "⏰", t("$time again.", "फिर $time बजे।"),
                t("You were scrolling at this time yesterday too.", "कल भी इसी वक़्त रील्स देख रहे थे।"),
                t("Stop here", "यहीं रुको") to { exitReels() },
                t("Keep scrolling", "चलने दो") to {}
            )
        }
    }

    private fun scrolledAroundThisTimeYesterday(now: Long): Boolean {
        return try {
            val raw = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.sessions_${BrainPalStore.dateOffset(-1)}", "[]")
            val arr = JSONArray(raw)
            val dayMs = 86_400_000L
            for (i in 0 until arr.length()) {
                val s = arr.getJSONObject(i).optLong("s")
                if (Math.abs((s + dayMs) - now) < 10 * 60_000L && arr.getJSONObject(i).optInt("r") >= 5) return true
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    // ── After each counted reel ──────────────────────────────────────────────
    fun onReelCounted(appKey: String, todayCount: Int) {
        val now = System.currentTimeMillis()
        if (sessionStartMs == 0L) onSessionStart(appKey)
        sessionReels++
        recentReelTimes.addLast(now)
        while (recentReelTimes.size > 10) recentReelTimes.removeFirst()
        if (!nudgesOn()) return

        val p = BrainPalStore.prefs(context)
        val blocker = BrainPalStore.getBool(p, "flutter.blocker_active", true)
        val limit = BrainPalStore.dailyLimit(context)
        val left = LockManager.reelsLeftBeforeLock(context, todayCount)

        // 1. Roast every 50, milestone every 25
        if (todayCount > 0 && todayCount % 50 == 0 && BrainPalStore.getBool(p, "flutter.roasts_enabled", true)) {
            val (emoji, line) = Roasts.pick(BrainPalStore.language(context))
            show(
                emoji, line, t("$todayCount reels. Lock reels for today?", "$todayCount रील्स। आज के लिए लॉक करें?"),
                t("Lock reels", "रील्स लॉक करो") to { lockUntil(LockManager.nextMidnightMs()) },
                t("Keep scrolling", "चलने दो") to {},
                force = true, durationMs = 12_000L, big = true, roastMedia = true, isLock = true
            )
            return
        }
        if (todayCount > 0 && todayCount % 25 == 0) {
            // Same words as the real app's milestone card.
            show(
                "🧠", t("You hit $todayCount today.", "आज $todayCount पूरी हो गईं।"),
                t("Lock reels for today?", "आज के लिए रील्स लॉक करें?"),
                t("Lock reels", "रील्स लॉक करो") to { lockUntil(LockManager.nextMidnightMs()) },
                t("Keep scrolling", "चलने दो") to {},
                force = true, isLock = true
            )
            return
        }

        // 2. Limit near / hit
        if (blocker && left == 5 && BrainPalStore.firstTimeToday(context, "limit_near")) {
            show(
                "✋", t("Your limit is $limit.", "आपकी लिमिट $limit है।"),
                t("You're at $todayCount. 5 left.", "आप $todayCount पे हैं। 5 बाकी।"),
                t("Stop here", "यहीं रुको") to { exitReels() },
                t("Keep scrolling", "चलने दो") to {},
                force = true
            )
            return
        }
        if (!blocker && todayCount == limit && BrainPalStore.firstTimeToday(context, "limit_hit")) {
            show(
                "🎯", t("You hit $limit today.", "आज $limit पूरी हो गईं।"),
                t("Lock reels for today?", "आज के लिए रील्स लॉक करें?"),
                t("Lock reels", "रील्स लॉक करो") to { lockUntil(LockManager.nextMidnightMs()) },
                t("Keep scrolling", "चलने दो") to {},
                force = true, isLock = true
            )
            return
        }

        // 3. Streak at risk
        val streak = BrainPalStore.streak(context)
        if (blocker && streak > 0 && left == 3 && BrainPalStore.firstTimeToday(context, "streak_risk")) {
            show(
                "🔥", t("Your $streak-day streak", "आपकी $streak दिन की स्ट्रीक"),
                t("ends at $limit. Only 3 left.", "$limit पे टूट जाएगी। सिर्फ़ 3 बाकी।"),
                t("Stop here", "यहीं रुको") to { exitReels() },
                t("Keep scrolling", "चलने दो") to {},
                force = true
            )
            return
        }

        // 4. A friend is ahead (you just passed their count)
        friendJustPassed(todayCount)?.let { (id, name, count) ->
            if (BrainPalStore.firstTimeToday(context, "pace_$id")) {
                val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
                show(
                    "⚔️", t("$name is on $count.", "$name $count पे है।"),
                    if (hour >= 22) t("Put it down for the night?", "आज रात के लिए बस?") else t("Take a break?", "थोड़ा ब्रेक लें?"),
                    t("Stop here", "यहीं रुको") to { exitReels() },
                    t("Keep scrolling", "चलने दो") to {}
                )
                return
            }
        }

        // 5. Skimming: 10 reels in 30 seconds
        if (recentReelTimes.size == 10 && now - recentReelTimes.first() <= 30_000L && now - lastSkimNudgeMs > 3_600_000L) {
            lastSkimNudgeMs = now
            val secs = ((now - recentReelTimes.first()) / 1000).coerceAtLeast(1)
            show(
                "⚡", t("10 reels in $secs seconds.", "$secs सेकंड में 10 रील्स।"),
                t("You're not even watching.", "आप देख भी नहीं रहे।"),
                t("Stop here", "यहीं रुको") to { exitReels() },
                t("Keep scrolling", "चलने दो") to {}
            )
            return
        }

        // 6. Long sitting: 20 minutes non-stop
        if (!longSittingShown && sessionStartMs > 0 && now - sessionStartMs >= 20 * 60_000L) {
            longSittingShown = true
            show(
                "🪑", t("20 minutes non-stop.", "20 मिनट से लगातार।"),
                t("Take a break?", "थोड़ा ब्रेक लें?"),
                t("Lock reels 1 hour", "1 घंटा लॉक") to { lockUntil(now + 3_600_000L) },
                t("Keep scrolling", "चलने दो") to {},
                isLock = true
            )
        }
    }

    /** (id, name, count) of a friend whose count you just passed, from the cached battle board. */
    private fun friendJustPassed(todayCount: Int): Triple<String, String, Int>? {
        return try {
            val raw = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.battle_board_today")
            if (raw.isBlank()) return null
            val obj = JSONObject(raw)
            if (obj.optString("date") != BrainPalStore.today()) return null
            val arr = obj.optJSONArray("board") ?: return null
            for (i in 0 until arr.length()) {
                val e = arr.getJSONObject(i)
                if (e.optBoolean("is_me")) continue
                val c = e.optInt("count", 0)
                if (c > 0 && todayCount == c + 1) {
                    return Triple(e.optString("br_user_id"), e.optString("display_name", "Your friend"), c)
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun lockUntil(untilMs: Long) {
        LockManager.setManualLock(context, untilMs)
        onLockStarted()
    }

    /** Locks are a Pro feature only when the admin setting says so (saved by the Flutter app). */
    private fun lockNeedsPro(): Boolean {
        val p = BrainPalStore.prefs(context)
        if (!BrainPalStore.getBool(p, "flutter.locks_need_pro", false)) return false
        val pro = BrainPalStore.getBool(p, "flutter.has_pro_subscription", false) ||
            BrainPalStore.getLong(p, "flutter.pro_until", 0L) > System.currentTimeMillis()
        return !pro
    }

    /** Opens BrainPal on a screen (e.g. "paywall"). */
    private fun openApp(route: String) {
        try {
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                it.flags = android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP
                it.putExtra(MainActivity.EXTRA_ROUTE, route)
                context.startActivity(it)
            }
        } catch (_: Exception) {
        }
    }

    // ── Card UI ──────────────────────────────────────────────────────────────
    /**
     * Card in the style of the real BrainPal app: a dark rounded card right under the
     * floating bubble, white first line, orange question, one big orange button
     * ("Lock reels", with a "Pro" chip when locks need Pro) and a grey "Keep scrolling".
     * [emoji] is not drawn any more (the real card has none); kept for the callers.
     */
    private fun show(
        @Suppress("UNUSED_PARAMETER") emoji: String,
        line1: String,
        line2: String,
        primary: Pair<String, () -> Unit>?,
        secondary: Pair<String, () -> Unit>?,
        force: Boolean = false,
        durationMs: Long = 8_000L,
        big: Boolean = false,
        roastMedia: Boolean = false,
        isLock: Boolean = false
    ) {
        val now = System.currentTimeMillis()
        if (!force && now - lastShownMs < 2 * 60_000L) return
        lastShownMs = now
        main.post {
            try {
                dismissNow()
                val wm = windowManager() ?: return@post
                val screenW = context.resources.displayMetrics.widthPixels

                val card = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dp(18), dp(22), dp(18), dp(14))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(28).toFloat()
                        setColor(Color.parseColor("#F2161412"))
                    }
                    elevation = dp(10).toFloat()
                }

                // Roast: a funny GIF on top (Tenor), or our wobbling mascot without one
                if (roastMedia) {
                    val media = FrameLayout(context)
                    val mascot = MascotView(context).apply { setMood(MascotArt.PANIC) }
                    media.addView(mascot, FrameLayout.LayoutParams(dp(110), dp(94), Gravity.CENTER))
                    mediaAnimators = RoastGif.animateMascot(mascot)
                    card.addView(media, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(130)).apply {
                        bottomMargin = dp(12)
                    })
                    RoastGif.load(context) { gif ->
                        if (gif != null && cardView === card) {
                            mediaAnimators.forEach { it.cancel() }
                            mediaAnimators = emptyList()
                            media.removeAllViews()
                            media.addView(ImageView(context).apply {
                                setImageDrawable(gif)
                                scaleType = ImageView.ScaleType.FIT_CENTER
                                clipToOutline = true
                            }, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                        }
                    }
                }

                // Line 1: white statement. Line 2: orange question.
                card.addView(TextView(context).apply {
                    text = line1
                    textSize = if (big) 18f else 20f
                    gravity = Gravity.CENTER
                    typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                    setTextColor(Color.parseColor("#FFFFFF"))
                    setLineSpacing(0f, 1.05f)
                })
                card.addView(TextView(context).apply {
                    text = line2
                    textSize = 20f
                    gravity = Gravity.CENTER
                    typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                    setTextColor(Color.parseColor("#FFB36B"))
                    setPadding(0, dp(2), 0, 0)
                })

                // Big orange pill button
                primary?.let { (label, action) ->
                    val needsPro = isLock && lockNeedsPro()
                    val btn = LinearLayout(context).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER
                        background = GradientDrawable(
                            GradientDrawable.Orientation.TOP_BOTTOM,
                            intArrayOf(Color.parseColor("#FFE6C2"), Color.parseColor("#FFB36B"))
                        ).apply { cornerRadius = dp(40).toFloat() }
                        isClickable = true
                        setOnClickListener {
                            dismissNow()
                            if (needsPro) openApp("paywall") else action()
                        }
                    }
                    btn.addView(TextView(context).apply {
                        text = label
                        textSize = 18f
                        typeface = Typeface.DEFAULT_BOLD
                        setTextColor(Color.parseColor("#5A2E0A"))
                    })
                    if (needsPro) {
                        btn.addView(TextView(context).apply {
                            text = "Pro"
                            textSize = 13f
                            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                            setTextColor(Color.parseColor("#5A2E0A"))
                            setPadding(dp(10), dp(3), dp(10), dp(3))
                            background = GradientDrawable().apply {
                                cornerRadius = dp(20).toFloat()
                                setColor(Color.parseColor("#33A0652B"))
                            }
                        }, LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT
                        ).apply { marginStart = dp(12) })
                    }
                    card.addView(btn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(56)).apply {
                        topMargin = dp(18)
                    })
                }

                // Grey text button
                secondary?.let { (label, action) ->
                    card.addView(TextView(context).apply {
                        text = label
                        textSize = 17f
                        gravity = Gravity.CENTER
                        typeface = Typeface.DEFAULT_BOLD
                        setTextColor(Color.parseColor("#8C8780"))
                        setPadding(dp(16), dp(12), dp(16), dp(4))
                        isClickable = true
                        setOnClickListener { dismissNow(); action() }
                    }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        topMargin = dp(4)
                    })
                }

                // Right under the bubble, centred, ~3/4 of the screen wide.
                val anchor = anchorBelowBubble()
                val params = WindowManager.LayoutParams(
                    (screenW * 0.78f).toInt(),
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    overlayType(),
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                    PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                    y = if (anchor > 0) anchor + dp(14) else dp(150)
                }
                card.alpha = 0f
                card.translationY = -dp(12).toFloat()
                wm.addView(card, params)
                cardView = card
                card.animate().alpha(1f).translationY(0f).setDuration(220).start()

                val r = Runnable { dismissNow() }
                hideRunnable = r
                main.postDelayed(r, durationMs)
            } catch (_: Throwable) {
                cardView = null
            }
        }
    }

    fun dismiss() {
        main.post { dismissNow() }
    }

    private fun dismissNow() {
        mediaAnimators.forEach { it.cancel() }
        mediaAnimators = emptyList()
        hideRunnable?.let { main.removeCallbacks(it) }
        hideRunnable = null
        cardView?.let {
            try {
                windowManager()?.removeViewImmediate(it)
            } catch (_: Exception) {
            }
        }
        cardView = null
    }
}
