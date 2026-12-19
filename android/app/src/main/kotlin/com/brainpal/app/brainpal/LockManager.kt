package com.brainpal.app.brainpal

import android.content.Context
import java.util.Calendar

/**
 * Decides whether reels/shorts should be locked right now.
 *
 * Three kinds of lock (all settings written from Flutter):
 *  - "limit"    : daily limit reached  -> locked till midnight
 *                 (flutter.blocker_active, flutter.daily_reels_limit)
 *  - "cooldown" : every N reels, lock for M minutes
 *                 (flutter.cooldown_enabled, flutter.reels_per_unlock, flutter.cooldown_minutes)
 *  - "night"    : locked between sleep and wake time
 *                 (flutter.night_lock_enabled, flutter.night_start_min, flutter.night_end_min)
 *
 * "Strict mode" (flutter.strict_mode) hides the unlock-challenge button.
 * A finished challenge grants a few bonus reels (or ends the cooldown).
 */
object LockManager {

    const val KIND_NONE = "none"
    const val KIND_LIMIT = "limit"
    const val KIND_COOLDOWN = "cooldown"
    const val KIND_NIGHT = "night"
    const val KIND_MANUAL = "manual"      // "Lock reels for 1 hour / 3 hours / till 7 am"
    const val KIND_SCHEDULE = "schedule"  // user schedules: days + start/end time

    const val CHALLENGE_BONUS_REELS = 5

    data class LockState(
        val locked: Boolean,
        val kind: String,
        val untilMs: Long,
        val allowChallenge: Boolean
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "locked" to locked,
            "kind" to kind,
            "untilMs" to untilMs,
            "allowChallenge" to allowChallenge
        )
    }

    private val UNLOCKED = LockState(false, KIND_NONE, 0L, false)

    private fun minuteOfDay(now: Long): Int {
        val c = Calendar.getInstance().apply { timeInMillis = now }
        return c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
    }

    private fun isInWindow(minute: Int, start: Int, end: Int): Boolean {
        if (start == end) return false
        return if (start < end) minute in start until end else (minute >= start || minute < end)
    }

    /** Next time (ms) the clock reaches [minuteOfDay]. */
    private fun nextTimeAt(now: Long, minuteOfDay: Int): Long {
        val c = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
            set(Calendar.MINUTE, minuteOfDay % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (c.timeInMillis <= now) c.add(Calendar.DAY_OF_YEAR, 1)
        return c.timeInMillis
    }

    private fun nextMidnight(now: Long): Long = nextTimeAt(now, 0)

    private fun bonusLeft(context: Context): Int {
        val p = BrainPalStore.prefs(context)
        if (BrainPalStore.getString(p, "flutter.bonus_date") != BrainPalStore.today()) return 0
        return BrainPalStore.getInt(p, "flutter.bonus_reels_left", 0)
    }

    fun isNightNow(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        val p = BrainPalStore.prefs(context)
        if (!BrainPalStore.getBool(p, "flutter.night_lock_enabled", false)) return false
        val start = BrainPalStore.getInt(p, "flutter.night_start_min", 23 * 60)
        val end = BrainPalStore.getInt(p, "flutter.night_end_min", 7 * 60)
        return isInWindow(minuteOfDay(now), start, end)
    }

    /** Pro = bought (subscription, pass, UPI) or given by the admin. */
    fun isPro(context: Context): Boolean {
        val p = BrainPalStore.prefs(context)
        return BrainPalStore.getBool(p, "flutter.has_pro_subscription", false) ||
            BrainPalStore.getLong(p, "flutter.pro_until", 0L) > System.currentTimeMillis() ||
            // Admin switched payments Off with "Pro features free for everyone"
            BrainPalStore.getBool(p, "flutter.free_pro", false)
    }

    fun currentState(context: Context, todayCount: Int = BrainPalStore.todayCount(context)): LockState {
        val p = BrainPalStore.prefs(context)
        val now = System.currentTimeMillis()

        // All locks (limit, night, schedules, cooldown, quick lock) are Pro only.
        // Free users: reels are counted, nothing is locked.
        if (!isPro(context)) return UNLOCKED

        // "Turn off blocking for a while" (not available in strict mode)
        val pausedUntil = BrainPalStore.getLong(p, "flutter.blocking_paused_until", 0L)
        if (pausedUntil > now) return UNLOCKED

        val strict = BrainPalStore.getBool(p, "flutter.strict_mode", false)
        val bonus = bonusLeft(context)

        // 0a. Quick lock started by the user ("Lock reels for 1 hour")
        val manualUntil = BrainPalStore.getLong(p, "flutter.manual_lock_until", 0L)
        if (manualUntil > now) {
            return LockState(true, KIND_MANUAL, manualUntil, !strict)
        }

        // 0b. Lock schedules (e.g. Mon–Fri 9:00–18:00)
        if (bonus <= 0) {
            activeScheduleEnd(context, now)?.let { end ->
                return LockState(true, KIND_SCHEDULE, end, !strict)
            }
        }

        // 1. Cooldown
        if (BrainPalStore.getBool(p, "flutter.cooldown_enabled", false)) {
            val until = BrainPalStore.getLong(p, "flutter.cooldown_until", 0L)
            if (until > now) {
                return LockState(true, KIND_COOLDOWN, until, !strict)
            }
        }

        // 2. Night lock
        if (bonus <= 0 && isNightNow(context, now)) {
            val end = BrainPalStore.getInt(p, "flutter.night_end_min", 7 * 60)
            return LockState(true, KIND_NIGHT, nextTimeAt(now, end), !strict)
        }

        // 3. Daily limit
        if (BrainPalStore.getBool(p, "flutter.blocker_active", true)) {
            val limit = BrainPalStore.dailyLimit(context)
            if (bonus <= 0 && todayCount >= limit) {
                return LockState(true, KIND_LIMIT, nextMidnight(now), !strict)
            }
        }

        return UNLOCKED
    }

    /** Starts a quick lock until [untilMs]. */
    fun setManualLock(context: Context, untilMs: Long) {
        BrainPalStore.prefs(context).edit().putLong("flutter.manual_lock_until", untilMs).apply()
    }

    /** Next time it will be [hour]:00 (e.g. 7 am tomorrow). */
    fun nextHour(hour: Int): Long = nextTimeAt(System.currentTimeMillis(), hour * 60)

    fun nextMidnightMs(): Long = nextMidnight(System.currentTimeMillis())

    /**
     * flutter.lock_schedules = JSON list: [{"days":[1..7 (Mon=1)],"start":540,"end":1080,"enabled":true}]
     * Returns when the active schedule ends, or null if none is active now.
     */
    private fun activeScheduleEnd(context: Context, now: Long): Long? {
        val raw = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.lock_schedules")
        if (raw.isBlank()) return null
        return try {
            val arr = org.json.JSONArray(raw)
            val cal = Calendar.getInstance().apply { timeInMillis = now }
            // Calendar: SUNDAY=1..SATURDAY=7  ->  Mon=1..Sun=7
            val today = ((cal.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
            val yesterday = if (today == 1) 7 else today - 1
            val minute = minuteOfDay(now)
            var best: Long? = null
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                if (!o.optBoolean("enabled", true)) continue
                val start = o.optInt("start", -1)
                val end = o.optInt("end", -1)
                if (start < 0 || end < 0 || start == end) continue
                val days = o.optJSONArray("days")
                val dayList = mutableSetOf<Int>()
                if (days != null) for (j in 0 until days.length()) dayList.add(days.optInt(j))
                val active = if (start < end) {
                    today in dayList && minute in start until end
                } else {
                    // overnight schedule (e.g. 22:00–06:00) belongs to the day it starts
                    (today in dayList && minute >= start) || (yesterday in dayList && minute < end)
                }
                if (active) {
                    val endMs = nextTimeAt(now, end)
                    if (best == null || endMs > best) best = endMs
                }
            }
            best
        } catch (_: Exception) {
            null
        }
    }

    /** Call after every counted reel. Updates bonus + cooldown session. */
    fun onReelCounted(context: Context, newTodayCount: Int) {
        val p = BrainPalStore.prefs(context)
        val now = System.currentTimeMillis()
        val edit = p.edit()

        // Spend a bonus reel only when a lock would otherwise apply
        val bonus = bonusLeft(context)
        if (bonus > 0) {
            val limitHit = BrainPalStore.getBool(p, "flutter.blocker_active", true) &&
                newTodayCount > BrainPalStore.dailyLimit(context)
            if (limitHit || isNightNow(context, now) || activeScheduleEnd(context, now) != null) {
                edit.putLong("flutter.bonus_reels_left", (bonus - 1).toLong())
            }
        }

        // Cooldown: every N reels -> lock for M minutes
        if (BrainPalStore.getBool(p, "flutter.cooldown_enabled", false)) {
            val perUnlock = BrainPalStore.getInt(p, "flutter.reels_per_unlock", 10).coerceAtLeast(1)
            val minutes = BrainPalStore.getInt(p, "flutter.cooldown_minutes", 15).coerceAtLeast(1)
            val session = BrainPalStore.getInt(p, "flutter.cooldown_session_count", 0) + 1
            if (session >= perUnlock) {
                edit.putLong("flutter.cooldown_until", now + minutes * 60_000L)
                edit.putLong("flutter.cooldown_session_count", 0L)
            } else {
                edit.putLong("flutter.cooldown_session_count", session.toLong())
            }
        }
        edit.apply()
    }

    /** Reels the user may still watch before the next lock (-1 = no limit applies). */
    fun reelsLeftBeforeLock(context: Context, todayCount: Int): Int {
        val p = BrainPalStore.prefs(context)
        var left = Int.MAX_VALUE
        if (BrainPalStore.getBool(p, "flutter.blocker_active", true)) {
            left = minOf(left, BrainPalStore.dailyLimit(context) + bonusLeft(context) - todayCount)
        }
        if (BrainPalStore.getBool(p, "flutter.cooldown_enabled", false)) {
            val perUnlock = BrainPalStore.getInt(p, "flutter.reels_per_unlock", 10).coerceAtLeast(1)
            val session = BrainPalStore.getInt(p, "flutter.cooldown_session_count", 0)
            left = minOf(left, perUnlock - session)
        }
        return if (left == Int.MAX_VALUE) -1 else left.coerceAtLeast(0)
    }

    /** A challenge was completed in the app. */
    fun grantChallengeUnlock(context: Context, reels: Int = CHALLENGE_BONUS_REELS) {
        val p = BrainPalStore.prefs(context)
        if (BrainPalStore.getBool(p, "flutter.strict_mode", false)) return
        val now = System.currentTimeMillis()
        val edit = p.edit()
        val cooldownUntil = BrainPalStore.getLong(p, "flutter.cooldown_until", 0L)
        val manualUntil = BrainPalStore.getLong(p, "flutter.manual_lock_until", 0L)
        if (manualUntil > now) {
            // Finishing a challenge ends a quick lock
            edit.putLong("flutter.manual_lock_until", 0L)
        } else if (cooldownUntil > now) {
            edit.putLong("flutter.cooldown_until", 0L)
            edit.putLong("flutter.cooldown_session_count", 0L)
        } else {
            val current = bonusLeft(context)
            edit.putString("flutter.bonus_date", BrainPalStore.today())
            edit.putLong("flutter.bonus_reels_left", (current + reels).toLong())
        }
        edit.apply()
    }
}
