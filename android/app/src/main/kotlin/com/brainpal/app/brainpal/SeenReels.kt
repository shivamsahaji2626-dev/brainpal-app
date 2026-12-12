package com.brainpal.app.brainpal

import android.content.Context

/**
 * Remembers the reels / shorts already counted today, so a reel is counted only ONCE.
 *
 * Why: scrolling back up (swipe top -> bottom) to an older reel, or coming back down to
 * one you already saw, used to count it again. The real BrainPal app identifies every
 * reel by a key (creator / video id) + caption and does not count a known one again.
 *
 * - One list per app (Instagram, YouTube, ...), holding the last [MAX_PER_APP] reels.
 * - The list is cleared when a new day starts (uses the app's day reset time).
 * - Saved to SharedPreferences, so it survives the app / service restarting.
 */
object SeenReels {
    private const val MAX_PER_APP = 300
    private const val KEY_DAY = "brainpal_seen_reels_day"
    private const val KEY_PREFIX = "brainpal_seen_reels_"
    private const val SEP = "\u001F"

    private val lists = HashMap<String, LinkedHashSet<String>>()
    private var loadedDay = ""

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences("brainpal_seen_reels", Context.MODE_PRIVATE)

    /** Loads (or clears on a new day) the list for this app. Call under synchronized(this). */
    private fun listFor(context: Context, appKey: String): LinkedHashSet<String> {
        val today = BrainPalStore.today()
        val p = prefs(context)
        if (loadedDay != today) {
            lists.clear()
            loadedDay = today
            if (p.getString(KEY_DAY, "") != today) {
                // New day: forget yesterday's reels.
                p.edit().clear().putString(KEY_DAY, today).apply()
            }
        }
        return lists.getOrPut(appKey) {
            val saved = p.getString(KEY_PREFIX + appKey, "") ?: ""
            LinkedHashSet(saved.split(SEP).filter { it.isNotBlank() })
        }
    }

    /** true = this reel was already counted today. Empty keys are never "seen". */
    fun isSeen(context: Context, appKey: String, reelKey: String): Boolean {
        if (reelKey.isBlank()) return false
        return synchronized(this) { listFor(context, appKey).contains(reelKey) }
    }

    /** Remember a reel that was just counted. */
    fun markSeen(context: Context, appKey: String, reelKey: String) {
        if (reelKey.isBlank()) return
        synchronized(this) {
            val list = listFor(context, appKey)
            list.remove(reelKey) // move to the end (newest)
            list.add(reelKey)
            while (list.size > MAX_PER_APP) {
                val oldest = list.iterator()
                oldest.next()
                oldest.remove()
            }
            prefs(context).edit().putString(KEY_PREFIX + appKey, list.joinToString(SEP)).apply()
        }
    }
}
