package com.brainpal.app.brainpal

import android.annotation.SuppressLint
import android.content.Context
import android.provider.Settings
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Uploads today's reel counts to the BrainPal backend so friends see them in Battle,
 * even when the BrainPal app itself is closed (same idea as BrainPal's ReelsSyncWorker,
 * endpoint POST /stats/api/v1/user/scroll/update).
 *
 * Server URL and token are saved by Flutter in SharedPreferences
 * ("flutter.backend_url", "flutter.backend_token").
 */
object BackendSync {
    private const val TAG = "BrainPalSync"
    private const val MIN_INTERVAL_MS = 60_000L
    private const val MIN_FORCED_INTERVAL_MS = 10_000L

    private val executor = Executors.newSingleThreadExecutor()
    @Volatile private var lastSyncMs = 0L
    @Volatile private var inFlight = false

    private val APPS = listOf(
        Triple(BrainPalStore.APP_INSTAGRAM, "com.instagram.android", "Instagram"),
        Triple(BrainPalStore.APP_YOUTUBE, "com.google.android.youtube", "YouTube Shorts"),
        Triple(BrainPalStore.APP_FACEBOOK, "com.facebook.katana", "Facebook"),
        Triple(BrainPalStore.APP_SNAPCHAT, "com.snapchat.android", "Snapchat"),
        Triple(BrainPalStore.APP_TIKTOK, "com.zhiliaoapp.musically", "TikTok")
    )

    /** Called after every counted reel (throttled to once a minute) and when leaving reels (force). */
    fun maybeSync(context: Context, force: Boolean = false) {
        val now = System.currentTimeMillis()
        val minGap = if (force) MIN_FORCED_INTERVAL_MS else MIN_INTERVAL_MS
        if (inFlight || now - lastSyncMs < minGap) return

        val p = BrainPalStore.prefs(context)
        val baseUrl = BrainPalStore.getString(p, "flutter.backend_url").trim().trimEnd('/')
        val token = BrainPalStore.getString(p, "flutter.backend_token").trim()
        if (baseUrl.isEmpty() || token.isEmpty()) return

        inFlight = true
        lastSyncMs = now
        val appContext = context.applicationContext
        executor.execute {
            try {
                syncDay(appContext, baseUrl, token, BrainPalStore.today())
                fetchExtras(appContext, baseUrl, token)

                // Make sure yesterday's final number reached the server once
                val yesterday = BrainPalStore.dateOffset(-1)
                val doneKey = "flutter.synced_final_date"
                if (BrainPalStore.getString(BrainPalStore.prefs(appContext), doneKey) != yesterday) {
                    if (syncDay(appContext, baseUrl, token, yesterday)) {
                        BrainPalStore.prefs(appContext).edit().putString(doneKey, yesterday).apply()
                    }
                }
            } catch (t: Throwable) {
                Log.w(TAG, "sync failed: ${t.message}")
            } finally {
                inFlight = false
            }
        }
    }

    @SuppressLint("HardwareIds")
    private fun deviceId(context: Context): String = try {
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID) ?: "default"
    } catch (_: Exception) {
        "default"
    }

    private fun syncDay(context: Context, baseUrl: String, token: String, date: String): Boolean {
        val p = BrainPalStore.prefs(context)
        val splits = JSONArray()
        var perAppTotal = 0
        for ((key, pkg, label) in APPS) {
            val count = BrainPalStore.getInt(p, "flutter.reels_app_${date}_$key", 0)
            if (count > 0) {
                perAppTotal += count
                splits.put(JSONObject().apply {
                    put("app_package", pkg)
                    put("display_name", label)
                    put("reel_count", count)
                    put("view_duration_ms", 0)
                })
            }
        }
        // Days recorded before per-app counting existed
        if (perAppTotal == 0) {
            val total = BrainPalStore.getInt(p, "flutter.reels_daily_$date", 0)
            if (total > 0) {
                splits.put(JSONObject().apply {
                    put("app_package", "com.instagram.android")
                    put("display_name", "Instagram")
                    put("reel_count", total)
                    put("view_duration_ms", 0)
                })
            }
        }

        val body = JSONObject().apply {
            put("android_device_id", deviceId(context))
            put("stats_date", date)
            put("daily_limit", BrainPalStore.dailyLimit(context))
            put("splits", splits)
        }
        return post("$baseUrl/stats/api/v1/user/scroll/update", token, body.toString())
    }

    /**
     * After uploading: cache today's (and once a day yesterday's) battle board for the
     * battle widget, nudges and the morning "battle result" notification, and turn new
     * reactions into notifications.
     */
    private fun fetchExtras(context: Context, baseUrl: String, token: String) {
        val p = BrainPalStore.prefs(context)
        val today = BrainPalStore.today()
        get("$baseUrl/stats/api/v1/duel/friends?stats_date=$today", token)?.let { body ->
            val board = JSONObject().put("date", today).put("board", JSONArray(body))
            p.edit().putString("flutter.battle_board_today", board.toString()).apply()
        }
        val yesterday = BrainPalStore.dateOffset(-1)
        val cachedY = BrainPalStore.getString(p, "flutter.battle_board_yesterday")
        if (!cachedY.contains("\"date\":\"$yesterday\"")) {
            get("$baseUrl/stats/api/v1/duel/friends?stats_date=$yesterday", token)?.let { body ->
                val board = JSONObject().put("date", yesterday).put("board", JSONArray(body))
                p.edit().putString("flutter.battle_board_yesterday", board.toString()).apply()
            }
        }
        BattleWidgetProvider.refresh(context)

        // Reactions -> notifications
        val since = BrainPalStore.getLong(p, "flutter.native_reaction_since", 0L)
        get("$baseUrl/stats/api/v1/friend/reactions?since_ms=$since", token)?.let { body ->
            val obj = JSONObject(body)
            val list = obj.optJSONArray("reactions") ?: JSONArray()
            var newest = since
            val hi = BrainPalStore.language(context) == "hi"
            for (i in 0 until list.length()) {
                val r = list.getJSONObject(i)
                newest = maxOf(newest, r.optLong("created_ms"))
                if (since == 0L) continue // first run: don't flood old reactions
                val name = r.optString("from_display_name", "Your friend")
                val (title, text) = when (r.optString("kind")) {
                    "high_five" -> Pair(
                        if (hi) "$name ने आपको हाई-फ़ाइव भेजा 👏" else "$name sent you a high-five 👏",
                        if (hi) "आप अपनी लिमिट में रहे।" else "You stayed under your limit."
                    )
                    "tomato" -> Pair(
                        if (hi) "$name ने आप पर सड़ा टमाटर फेंका 🍅" else "$name threw a rotten tomato at you 🍅",
                        if (hi) "आज आप लिमिट से ऊपर गए।" else "You went over your limit today."
                    )
                    else -> Pair(
                        if (hi) "$name ने आप पर सड़ा अंडा फेंका 🥚" else "$name threw a rotten egg at you 🥚",
                        if (hi) "बस करो अब!" else "Time to put the phone down!"
                    )
                }
                Notifier.show(context, Notifier.ID_REACTION + i, Notifier.CH_BATTLE, title, text, route = "battle")
            }
            if (since == 0L && newest == 0L) newest = obj.optLong("server_time_ms", System.currentTimeMillis())
            p.edit().putLong("flutter.native_reaction_since", newest).apply()
        }

        // Account info (Give & Get Pro days), at most every 6 hours
        val lastMe = BrainPalStore.getLong(p, "flutter.native_me_checked_ms", 0L)
        if (System.currentTimeMillis() - lastMe > 6 * 3_600_000L) {
            get("$baseUrl/auth/me", token)?.let { body ->
                val me = JSONObject(body)
                val proUntil = me.optLong("pro_until", 0L)
                val oldPro = BrainPalStore.getLong(p, "flutter.pro_until", 0L)
                p.edit()
                    .putLong("flutter.pro_until", proUntil)
                    .putLong("flutter.native_me_checked_ms", System.currentTimeMillis())
                    .apply()
                if (proUntil > oldPro && proUntil > System.currentTimeMillis() && oldPro < System.currentTimeMillis()) {
                    Notifier.show(
                        context, Notifier.ID_GIVE_GET, Notifier.CH_BATTLE,
                        "Your friend stayed. 7 days Pro is yours 🎁",
                        "Open BrainPal to see it.", route = "home"
                    )
                }
            }
        }
    }

    private fun get(url: String, token: String): String? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 15_000
                setRequestProperty("Authorization", "Bearer $token")
            }
            if (conn.responseCode in 200..299) conn.inputStream.bufferedReader().use { it.readText() } else null
        } catch (t: Throwable) {
            Log.w(TAG, "GET failed: ${t.message}")
            null
        } finally {
            conn?.disconnect()
        }
    }

    private fun post(url: String, token: String, json: String): Boolean {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10_000
                readTimeout = 15_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Authorization", "Bearer $token")
            }
            conn.outputStream.use { it.write(json.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            if (code !in 200..299) Log.w(TAG, "sync HTTP $code")
            code in 200..299
        } catch (t: Throwable) {
            Log.w(TAG, "sync error: ${t.message}")
            false
        } finally {
            conn?.disconnect()
        }
    }
}
