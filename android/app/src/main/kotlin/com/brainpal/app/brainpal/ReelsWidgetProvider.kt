package com.brainpal.app.brainpal

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews

/** Home screen widget: today's reels / limit, streak and lock status. */
class ReelsWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    companion object {
        /** Refreshes ALL BrainPal widgets (counter, buddy, battle). */
        fun refresh(context: Context) {
            BuddyWidgetProvider.refresh(context)
            BattleWidgetProvider.refresh(context)
            ReelsWideWidgetProvider.refresh(context)
            try {
                val mgr = AppWidgetManager.getInstance(context) ?: return
                val ids = mgr.getAppWidgetIds(ComponentName(context, ReelsWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val views = buildViews(context)
                for (id in ids) mgr.updateAppWidget(id, views)
            } catch (_: Exception) {
            }
        }

        internal fun launchIntent(context: Context, code: Int): PendingIntent {
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            launch.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            else PendingIntent.FLAG_UPDATE_CURRENT
            return PendingIntent.getActivity(context, code, launch, flags)
        }

        /**
         * Streak line like the real app's widget:
         * "Day 1. Stay under 50 today." / "🔥 4-day streak at risk" / "Streak paused. Open to repair." /
         * "Streak starts tonight" / "Back tomorrow" / "Try again tomorrow".
         */
        fun streakNote(context: Context, count: Int, limit: Int, streak: Int, locked: Boolean): String {
            val p = BrainPalStore.prefs(context)
            val left = limit - count
            val firstUse = BrainPalStore.getString(p, "flutter.first_use_date", "")
            return when {
                locked && limit in 1..count -> NativeTr.s(context, "Back tomorrow")
                streak == 0 && BrainPalStore.getBool(p, "flutter.streak_repairable", false) -> NativeTr.s(context, "Streak paused. Open to repair.")
                firstUse.isNotEmpty() && firstUse == BrainPalStore.today() && left >= 0 -> NativeTr.s(context, "Day 1. Stay under {0} today.", limit)
                left < 0 -> NativeTr.s(context, "Try again tomorrow")
                streak > 0 && left in 0..5 -> NativeTr.s(context, "🔥 {0}-day streak at risk", streak)
                streak > 0 -> NativeTr.s(context, "🔥 {0}-day streak", streak)
                else -> NativeTr.s(context, "Streak starts tonight")
            }
        }

        private fun buildViews(context: Context): RemoteViews {
            val p = BrainPalStore.prefs(context)
            val count = BrainPalStore.todayCount(context)
            val limit = BrainPalStore.dailyLimit(context)
            val streak = BrainPalStore.getInt(p, "flutter.current_streak", 0)
            val lock = LockManager.currentState(context, count)

            val fraction = if (limit > 0) count.toFloat() / limit else 0f
            val status = when {
                lock.locked && lock.kind == LockManager.KIND_NIGHT -> NativeTr.s(context, "Night lock on 🌙")
                lock.locked && lock.kind == LockManager.KIND_COOLDOWN -> NativeTr.s(context, "Short break ⏳")
                lock.locked -> NativeTr.s(context, "Reels locked 🔒")
                count == 0 -> NativeTr.s(context, "Fresh brain! ✨")
                fraction < 0.4f -> NativeTr.s(context, "Looking good 💪")
                fraction < 0.7f -> NativeTr.s(context, "Halfway there 👀")
                count < limit -> NativeTr.s(context, "Pause here? ✋")
                else -> NativeTr.s(context, "Take a break? 😵")
            }
            val left = limit - count
            // Top line (under "80 / 200"): how many are left, or the lock
            val topLine = when {
                lock.locked -> status
                left > 0 -> NativeTr.s(context, "{0} left today", left)
                left == 0 -> NativeTr.s(context, "Limit reached")
                else -> NativeTr.s(context, "{0} over today", -left)
            }
            // Bottom-left note: mood line + streak
            val note = streakNote(context, count, limit, streak, lock.locked)
            val streakText = if (lock.locked) note else "$status\n$note"
            // Background colour follows the day: violet → amber → coral → red, navy when locked.
            val bg = when {
                lock.locked -> R.drawable.widget_bg_locked
                fraction >= 1f -> R.drawable.widget_bg_over
                fraction >= 0.7f -> R.drawable.widget_bg_tired
                fraction >= 0.4f -> R.drawable.widget_bg_okay
                else -> R.drawable.widget_bg_happy
            }
            val mood = when {
                lock.locked && lock.kind == LockManager.KIND_NIGHT -> MascotArt.TIRED
                else -> MascotArt.moodFor(count, limit)
            }

            val views = RemoteViews(context.packageName, R.layout.widget_reels)
            views.setInt(R.id.widget_root, "setBackgroundResource", bg)
            views.setTextViewText(R.id.widget_count, "$count / $limit")
            views.setTextViewText(R.id.widget_status, topLine)
            views.setTextViewText(R.id.widget_streak, streakText)
            views.setImageViewBitmap(R.id.widget_mascot, MascotArt.bitmap(320, mood))

            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            launch.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            else PendingIntent.FLAG_UPDATE_CURRENT
            views.setOnClickPendingIntent(R.id.widget_root, PendingIntent.getActivity(context, 7, launch, flags))
            return views
        }
    }
}

/** "Reels · expanded" 4 x 2 widget: count, progress bar, today's apps, streak and mascot. */
class ReelsWideWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, build(context))
    }

    companion object {
        private val APP_LABELS = listOf(
            BrainPalStore.APP_INSTAGRAM to "Instagram",
            BrainPalStore.APP_YOUTUBE to "YouTube",
            BrainPalStore.APP_FACEBOOK to "Facebook",
            BrainPalStore.APP_SNAPCHAT to "Snapchat",
            BrainPalStore.APP_TIKTOK to "TikTok",
        )

        fun refresh(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context) ?: return
                val ids = mgr.getAppWidgetIds(ComponentName(context, ReelsWideWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val v = build(context)
                for (id in ids) mgr.updateAppWidget(id, v)
            } catch (_: Exception) {
            }
        }

        private fun build(context: Context): RemoteViews {
            val p = BrainPalStore.prefs(context)
            val count = BrainPalStore.todayCount(context)
            val limit = BrainPalStore.dailyLimit(context)
            val streak = BrainPalStore.getInt(p, "flutter.current_streak", 0)
            val lock = LockManager.currentState(context, count)
            val fraction = if (limit > 0) count.toFloat() / limit else 0f
            val left = limit - count
            val status = when {
                lock.locked && lock.kind == LockManager.KIND_NIGHT -> NativeTr.s(context, "Night lock on 🌙")
                lock.locked -> NativeTr.s(context, "Reels locked 🔒")
                left > 0 -> NativeTr.s(context, "{0} left today", left)
                left == 0 -> NativeTr.s(context, "Limit reached")
                else -> NativeTr.s(context, "{0} over today", -left)
            }
            val today = BrainPalStore.today()
            val apps = APP_LABELS
                .map { (key, label) -> label to BrainPalStore.getInt(p, "flutter.reels_app_${today}_$key", 0) }
                .filter { it.second > 0 }
                .sortedByDescending { it.second }
                .take(3)
                .joinToString("  ·  ") { "${it.first} ${it.second}" }
            val bg = when {
                lock.locked -> R.drawable.widget_bg_locked
                fraction >= 1f -> R.drawable.widget_bg_over
                fraction >= 0.7f -> R.drawable.widget_bg_tired
                fraction >= 0.4f -> R.drawable.widget_bg_okay
                else -> R.drawable.widget_bg_happy
            }
            val mood = if (lock.locked && lock.kind == LockManager.KIND_NIGHT) MascotArt.TIRED
            else MascotArt.moodFor(count, limit)
            return RemoteViews(context.packageName, R.layout.widget_reels_wide).apply {
                setInt(R.id.wide_root, "setBackgroundResource", bg)
                setTextViewText(R.id.wide_title, NativeTr.s(context, "Reels today"))
                setTextViewText(R.id.wide_count, "$count / $limit")
                setProgressBar(R.id.wide_progress, 100, (fraction * 100).toInt().coerceIn(0, 100), false)
                setTextViewText(R.id.wide_status, status)
                setTextViewText(R.id.wide_apps, if (apps.isEmpty()) NativeTr.s(context, "No reels yet today") else apps)
                setTextViewText(R.id.wide_streak, ReelsWidgetProvider.streakNote(context, count, limit, streak, lock.locked))
                setImageViewBitmap(R.id.wide_mascot, MascotArt.bitmap(320, mood))
                setOnClickPendingIntent(R.id.wide_root, ReelsWidgetProvider.launchIntent(context, 8))
            }
        }
    }
}
