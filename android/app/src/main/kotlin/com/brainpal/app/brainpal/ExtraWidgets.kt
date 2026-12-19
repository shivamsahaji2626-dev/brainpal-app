package com.brainpal.app.brainpal

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Calendar

/** Buddy widget: a brain face that reacts to your day. */
class BuddyWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, build(context))
    }

    companion object {
        fun refresh(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context) ?: return
                val ids = mgr.getAppWidgetIds(ComponentName(context, BuddyWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val v = build(context)
                for (id in ids) mgr.updateAppWidget(id, v)
            } catch (_: Exception) {
            }
        }

        private fun build(context: Context): RemoteViews {
            val count = BrainPalStore.todayCount(context)
            val limit = BrainPalStore.dailyLimit(context)
            val yesterday = BrainPalStore.countForDate(context, BrainPalStore.dateOffset(-1))
            val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
            val counting = BrainPalAccessibilityService.isAccessibilityEnabled(context) ||
                BrainPalStore.getBool(BrainPalStore.prefs(context), "flutter.fallback_active", false)
            val lastDate = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.last_reel_date")

            val (face, headline) = when {
                !counting -> MascotArt.TIRED to NativeTr.s(context, "Tap to fix!")
                hour >= 23 || hour < 5 -> (if (count > 0) (MascotArt.TIRED to NativeTr.s(context, "Put it down?")) else (MascotArt.OKAY to NativeTr.s(context, "Sleep well!")))
                count == 0 && lastDate.isEmpty() -> MascotArt.HAPPY to NativeTr.s(context, "I'm counting!")
                count == 0 -> MascotArt.HAPPY to NativeTr.s(context, "Fresh brain!")
                count > limit -> MascotArt.PANIC to NativeTr.s(context, "Take a break?")
                count >= limit * 0.8 -> MascotArt.TIRED to NativeTr.s(context, "Pause here?")
                yesterday > 0 && count < yesterday && hour >= 18 -> MascotArt.HAPPY to NativeTr.s(context, "You scrolled less!")
                else -> MascotArt.moodFor(count, limit) to NativeTr.s(context, "Keep it up!")
            }
            val sub = when {
                !counting -> NativeTr.s(context, "counting is off")
                yesterday > 0 -> NativeTr.s(context, "vs {0} yesterday", yesterday)
                else -> NativeTr.s(context, "limit {0}", limit)
            }
            val fraction = if (limit > 0) count.toFloat() / limit else 0f
            val bg = when {
                !counting -> R.drawable.widget_bg_locked
                fraction >= 1f -> R.drawable.widget_bg_over
                fraction >= 0.7f -> R.drawable.widget_bg_tired
                fraction >= 0.4f -> R.drawable.widget_bg_okay
                else -> R.drawable.widget_bg_happy
            }
            val faceBitmap = MascotArt.bitmap(320, face)
            fun views(layout: Int): RemoteViews = RemoteViews(context.packageName, layout).apply {
                setInt(R.id.buddy_root, "setBackgroundResource", bg)
                setImageViewBitmap(R.id.buddy_face, faceBitmap)
                setOnClickPendingIntent(R.id.buddy_root, Notifier.openAppIntent(context, 71))
                if (layout == R.layout.widget_buddy_small) {
                    setTextViewText(R.id.buddy_count, "$count")
                } else {
                    setTextViewText(R.id.buddy_headline, headline)
                    setTextViewText(R.id.buddy_count, NativeTr.s(context, "{0} reels today", count))
                    setTextViewText(R.id.buddy_sub, sub)
                }
            }
            // Android 12+: the launcher picks the layout that fits the widget's size
            // (1 x 1 face, 2 x 2 card, 4 x 2 wide), like the reference app's buddy layouts.
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                return RemoteViews(
                    mapOf(
                        android.util.SizeF(40f, 40f) to views(R.layout.widget_buddy_small),
                        android.util.SizeF(110f, 110f) to views(R.layout.widget_buddy),
                        android.util.SizeF(230f, 100f) to views(R.layout.widget_buddy_wide),
                    )
                )
            }
            return views(R.layout.widget_buddy)
        }
    }
}

/** Battle widget: today's top 3 (cached from the battle server). */
class BattleWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, build(context))
    }

    companion object {
        fun refresh(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context) ?: return
                val ids = mgr.getAppWidgetIds(ComponentName(context, BattleWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val v = build(context)
                for (id in ids) mgr.updateAppWidget(id, v)
            } catch (_: Exception) {
            }
        }

        private fun build(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_battle)
            val rows = listOf(R.id.battle_row1, R.id.battle_row2, R.id.battle_row3)
            for (r in rows) views.setTextViewText(r, "")
            views.setTextViewText(R.id.battle_title, NativeTr.s(context, "⚔️ Scroll Battle"))
            views.setTextViewText(R.id.battle_row1, NativeTr.s(context, "Invite a friend to battle"))
            views.setTextViewText(R.id.battle_status, "")
            val myToday = BrainPalStore.todayCount(context)
            views.setImageViewBitmap(
                R.id.battle_mascot,
                MascotArt.bitmap(240, MascotArt.moodFor(myToday, BrainPalStore.dailyLimit(context)))
            )
            try {
                val raw = BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.battle_board_today")
                if (raw.isNotBlank()) {
                    val obj = JSONObject(raw)
                    val arr = obj.optJSONArray("board")
                    if (obj.optString("date") == BrainPalStore.today() && arr != null && arr.length() > 1) {
                        val myCount = BrainPalStore.todayCount(context)
                        val medals = listOf("🥇", "🥈", "🥉")
                        var myRank = 0
                        for (i in 0 until arr.length()) {
                            val e = arr.getJSONObject(i)
                            val me = e.optBoolean("is_me")
                            if (me) myRank = i + 1
                            if (i < 3) {
                                val name = if (me) NativeTr.s(context, "You") else e.optString("display_name", NativeTr.s(context, "Friend"))
                                val c = if (me) maxOf(myCount, e.optInt("count")) else e.optInt("count")
                                views.setTextViewText(rows[i], "${medals[i]} $name · $c")
                            }
                        }
                        val suffix = when (myRank) { 1 -> "st"; 2 -> "nd"; 3 -> "rd"; else -> "th" }
                        views.setTextViewText(
                            R.id.battle_status,
                            if (myRank <= 0) ""
                            else if (NativeTr.isEnglish(context)) "You're $myRank$suffix of ${arr.length()}"
                            else NativeTr.s(context, "You're #{0} of {1}", myRank, arr.length())
                        )
                    }
                }
            } catch (_: Exception) {
            }
            views.setOnClickPendingIntent(R.id.battle_root, Notifier.openAppIntent(context, 72, "battle"))
            return views
        }
    }
}
