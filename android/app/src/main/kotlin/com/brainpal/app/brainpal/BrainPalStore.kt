package com.brainpal.app.brainpal

import android.content.Context
import android.content.SharedPreferences
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Shared helpers for reading/writing the same SharedPreferences file that
 * Flutter's `shared_preferences` plugin uses ("FlutterSharedPreferences",
 * every key prefixed with "flutter."). Flutter stores ints as Long.
 */
object BrainPalStore {
    const val PREFS_NAME = "FlutterSharedPreferences"

    // App keys used for per-app counts (must match Dart side)
    const val APP_INSTAGRAM = "instagram"
    const val APP_YOUTUBE = "youtube"
    const val APP_FACEBOOK = "facebook"
    const val APP_SNAPCHAT = "snapchat"
    const val APP_TIKTOK = "tiktok"

    /**
     * "Day starts at" (Settings): 0 = midnight, 3 = a new day starts at 3 AM, so reels
     * watched at 1 AM still count for the day before. Read from flutter.day_start_hour.
     */
    @Volatile
    var dayStartHour: Int = 0
        private set

    fun prefs(context: Context): SharedPreferences {
        val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        dayStartHour = try {
            p.getLong("flutter.day_start_hour", 0L).toInt().coerceIn(0, 6)
        } catch (_: Exception) {
            0
        }
        return p
    }

    /** "Now" moved back by the day start hour: use it for which-day questions. */
    fun dayNowMs(): Long = System.currentTimeMillis() - dayStartHour * 3_600_000L

    fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(dayNowMs()))

    fun getInt(prefs: SharedPreferences, key: String, defaultVal: Int = 0): Int {
        return try {
            prefs.getLong(key, defaultVal.toLong()).toInt()
        } catch (_: Exception) {
            try {
                prefs.getInt(key, defaultVal)
            } catch (_: Exception) {
                defaultVal
            }
        }
    }

    fun getLong(prefs: SharedPreferences, key: String, defaultVal: Long = 0L): Long {
        return try {
            prefs.getLong(key, defaultVal)
        } catch (_: Exception) {
            try {
                prefs.getInt(key, defaultVal.toInt()).toLong()
            } catch (_: Exception) {
                defaultVal
            }
        }
    }

    fun getBool(prefs: SharedPreferences, key: String, defaultVal: Boolean): Boolean {
        return try {
            prefs.getBoolean(key, defaultVal)
        } catch (_: Exception) {
            defaultVal
        }
    }

    fun getString(prefs: SharedPreferences, key: String, defaultVal: String = ""): String {
        return try {
            prefs.getString(key, defaultVal) ?: defaultVal
        } catch (_: Exception) {
            defaultVal
        }
    }

    /** Today's total reel count as stored on disk. */
    fun todayCount(context: Context): Int {
        val p = prefs(context)
        if (getString(p, "flutter.last_reel_date") != today()) return 0
        return maxOf(getInt(p, "flutter.reels_count_today"), getInt(p, "flutter.today_reels"))
    }

    /**
     * Daily limit. A RAISED limit only starts the next day (so it can't be used to cheat):
     * Flutter saves it as flutter.pending_limit + flutter.pending_limit_from (yyyy-MM-dd).
     */
    fun dailyLimit(context: Context): Int {
        val p = prefs(context)
        val pending = getInt(p, "flutter.pending_limit", 0)
        val from = getString(p, "flutter.pending_limit_from")
        if (pending > 0 && from.isNotEmpty() && today() >= from) return pending
        return getInt(p, "flutter.daily_reels_limit", 50).coerceAtLeast(1)
    }

    /** App language chosen in Flutter (en, hi, te, ta, kn, ml, bn, mr, id, tr, ar, ne, pt). */
    fun language(context: Context): String = getString(prefs(context), "flutter.app_language", "en").ifEmpty { "en" }

    fun dateOffset(days: Int): String {
        val c = java.util.Calendar.getInstance()
        c.timeInMillis = dayNowMs()
        c.add(java.util.Calendar.DAY_OF_YEAR, days)
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(c.time)
    }

    fun countForDate(context: Context, date: String): Int {
        if (date == today()) return todayCount(context)
        return getInt(prefs(context), "flutter.reels_daily_$date", 0)
    }

    /** Current streak (computed by Flutter, used by native nudges / widgets). */
    fun streak(context: Context): Int = getInt(prefs(context), "flutter.current_streak", 0)

    /** "Remind me" style events (morning summary, streak push...) can be turned off in Settings. */
    fun eventNotificationsOn(context: Context): Boolean =
        getBool(prefs(context), "flutter.event_notifications", true)

    /** Returns true only the first time it is called for [key] on [date] (per-day caps). */
    fun firstTimeToday(context: Context, key: String, date: String = today()): Boolean {
        val p = prefs(context)
        val k = "flutter.once_$key"
        if (getString(p, k) == date) return false
        p.edit().putString(k, date).apply()
        return true
    }

    /**
     * Records one reel without the accessibility service (backup counter).
     * The accessibility service uses its own cached version of the same logic.
     */
    @Synchronized
    fun recordReel(context: Context, appKey: String): Int {
        val p = prefs(context)
        val date = today()
        val current = if (getString(p, "flutter.last_reel_date") == date) {
            maxOf(getInt(p, "flutter.reels_count_today"), getInt(p, "flutter.today_reels"))
        } else 0
        val newCount = current + 1
        val hour = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
        val hourKey = "flutter.reels_hour_${date}_$hour"
        val appKeyName = "flutter.reels_app_${date}_$appKey"
        val edit = p.edit()
            .putLong("flutter.reels_count_today", newCount.toLong())
            .putLong("flutter.today_reels", newCount.toLong())
            .putString("flutter.last_reel_date", date)
            .putLong(hourKey, (getInt(p, hourKey) + 1).toLong())
            .putLong(appKeyName, (getInt(p, appKeyName) + 1).toLong())
            .putLong("flutter.reels_daily_$date", newCount.toLong())
        if (getString(p, "flutter.last_reel_date") != date) edit.putLong("flutter.reels_seconds_today", 0L)
        edit.commit()
        return newCount
    }

    fun packageForAppKey(appKey: String): String = when (appKey) {
        APP_YOUTUBE -> "com.google.android.youtube"
        APP_FACEBOOK -> "com.facebook.katana"
        APP_SNAPCHAT -> "com.snapchat.android"
        APP_TIKTOK -> "com.zhiliaoapp.musically"
        else -> "com.instagram.android"
    }

    fun appLabel(appKey: String): String = when (appKey) {
        APP_YOUTUBE -> "YouTube Shorts"
        APP_FACEBOOK -> "Facebook Reels"
        APP_SNAPCHAT -> "Snapchat Spotlight"
        APP_TIKTOK -> "TikTok"
        else -> "Instagram Reels"
    }

    fun appKeyForPackage(pkg: String?): String? = when (pkg) {
        "com.instagram.android" -> APP_INSTAGRAM
        "com.google.android.youtube" -> APP_YOUTUBE
        "com.facebook.katana", "com.facebook.lite" -> APP_FACEBOOK
        "com.snapchat.android" -> APP_SNAPCHAT
        "com.zhiliaoapp.musically", "com.ss.android.ugc.trill" -> APP_TIKTOK
        else -> null
    }

    /** Is counting enabled for this app? (toggled from Flutter settings) */
    fun isAppEnabled(context: Context, appKey: String): Boolean =
        getBool(prefs(context), "flutter.track_app_$appKey", true)
}
