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
    private val exitReels: () -> Unit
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
                    t("Keep scrolling", "चलने दो") to {}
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
                    t("Keep scrolling", "चलने दो") to {}
                )
            } else {
                show(
                    "👀", t("Back already?", "फिर से आ गए?"),
                    t("Your dream is waiting.", "तुम्हारा सपना इंतज़ार कर रहा है।"),
                    t("Lock reels 1 hour", "1 घंटा लॉक") to { lockUntil(now + 3_600_000L) },
                    t("Keep scrolling", "चलने दो") to {}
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
                emoji, line, t("$todayCount reels today.", "आज $todayCount रील्स।"),
                t("Lock reels 1 hour", "1 घंटा लॉक") to { lockUntil(now + 3_600_000L) },
                t("Continue scrolling", "चलने दो") to {},
                force = true, durationMs = 12_000L, big = true, roastMedia = true
            )
            return
        }
        if (todayCount > 0 && todayCount % 25 == 0) {
            show(
                "🧠", t("You've watched $todayCount reels today.", "आज आपने $todayCount रील्स देख लीं।"),
                if (blocker) t("Want a stricter limit? Lock reels for an hour.", "थोड़ा ब्रेक लें? 1 घंटे के लिए लॉक करें।")
                else t("$todayCount reels are bad for your brain. Lock them?", "$todayCount रील्स दिमाग़ के लिए ठीक नहीं। लॉक करें?"),
                t("Yes, lock reels", "हाँ, लॉक करो") to { lockUntil(now + 3_600_000L) },
                t("Continue scrolling", "चलने दो") to {},
                force = true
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
                t("Lock reels", "लॉक करो") to { lockUntil(LockManager.nextMidnightMs()) },
                t("Keep scrolling", "चलने दो") to {},
                force = true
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
                t("Keep scrolling", "चलने दो") to {}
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

    // ── Card UI ──────────────────────────────────────────────────────────────
    private fun show(
        emoji: String,
        line1: String,
        line2: String,
        primary: Pair<String, () -> Unit>?,
        secondary: Pair<String, () -> Unit>?,
        force: Boolean = false,
        durationMs: Long = 8_000L,
        big: Boolean = false,
        roastMedia: Boolean = false
    ) {
        val now = System.currentTimeMillis()
        if (!force && now - lastShownMs < 2 * 60_000L) return
        lastShownMs = now
        main.post {
            try {
                dismissNow()
                val wm = windowManager() ?: return@post

                val card = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(dp(18), dp(16), dp(18), dp(14))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(22).toFloat()
                        setColor(Color.parseColor("#F518181B"))
                        setStroke(dp(2), Color.parseColor("#FFB367"))
                    }
                    elevation = dp(10).toFloat()
                }

                // Roast: a funny GIF on top (Tenor), or our wobbling mascot without one
                if (roastMedia) {
                    val media = FrameLayout(context)
                    val mascot = MascotView(context).apply { setMood(MascotArt.PANIC) }
                    media.addView(mascot, FrameLayout.LayoutParams(dp(130), dp(110), Gravity.CENTER))
                    mediaAnimators = RoastGif.animateMascot(mascot)
                    card.addView(media, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(160)).apply {
                        bottomMargin = dp(10)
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

                val top = LinearLayout(context).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                }
                top.addView(TextView(context).apply {
                    text = emoji
                    textSize = if (big) 42f else 30f
                    setPadding(0, 0, dp(12), 0)
                })
                val texts = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
                texts.addView(TextView(context).apply {
                    text = line1
                    textSize = if (big) 17f else 16f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.parseColor("#FCFFFA"))
                })
                texts.addView(TextView(context).apply {
                    text = line2
                    textSize = 14f
                    setTextColor(Color.parseColor("#A8A69E"))
                    setPadding(0, dp(2), 0, 0)
                })
                top.addView(texts, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
                card.addView(top)

                if (primary != null || secondary != null) {
                    val buttons = LinearLayout(context).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.END
                        setPadding(0, dp(12), 0, 0)
                    }
                    secondary?.let { (label, action) ->
                        buttons.addView(button(label, false) { dismissNow(); action() })
                    }
                    primary?.let { (label, action) ->
                        buttons.addView(button(label, true) { dismissNow(); action() },
                            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
                                .apply { marginStart = dp(8) })
                    }
                    card.addView(buttons)
                }

                val params = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    overlayType(),
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                    PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.BOTTOM
                    y = dp(110)
                    horizontalMargin = 0.04f
                }
                wm.addView(card, params)
                cardView = card

                val r = Runnable { dismissNow() }
                hideRunnable = r
                main.postDelayed(r, durationMs)
            } catch (_: Throwable) {
                cardView = null
            }
        }
    }

    private fun button(label: String, filled: Boolean, onClick: () -> Unit): TextView =
        TextView(context).apply {
            text = label
            textSize = 14f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(14), dp(9), dp(14), dp(9))
            setTextColor(Color.parseColor(if (filled) "#2B1600" else "#FFB367"))
            background = GradientDrawable().apply {
                cornerRadius = dp(20).toFloat()
                if (filled) setColor(Color.parseColor("#FFB367"))
                else {
                    setColor(Color.TRANSPARENT)
                    setStroke(dp(1), Color.parseColor("#FFB367"))
                }
            }
            isClickable = true
            setOnClickListener { onClick() }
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
