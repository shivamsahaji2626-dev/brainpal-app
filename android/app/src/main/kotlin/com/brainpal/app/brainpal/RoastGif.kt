package com.brainpal.app.brainpal

import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.ByteBuffer
import kotlin.concurrent.thread

/**
 * Roast GIFs for the "every 50 reels" roast card.
 *
 * With a Tenor API key (lib/config.dart -> kTenorApiKey) a random funny GIF is
 * fetched from Tenor (safe-search "high"). Without a key, or offline, the card shows
 * our own mascot doing a dizzy wobble animation instead.
 */
object RoastGif {
    private val TERMS = listOf(
        "facepalm", "stop scrolling", "go touch grass", "brain melting", "tired eyes",
        "phone addict", "seriously", "disappointed", "why are you like this", "doom scrolling"
    )
    private const val MAX_BYTES = 3 * 1024 * 1024
    private val main = Handler(Looper.getMainLooper())

    fun apiKey(context: Context): String =
        BrainPalStore.getString(BrainPalStore.prefs(context), "flutter.tenor_api_key").trim()

    /** Loads a GIF in the background; [done] runs on the main thread (null = no GIF). */
    fun load(context: Context, done: (Drawable?) -> Unit) {
        val key = apiKey(context)
        if (key.isEmpty()) {
            done(null)
            return
        }
        thread(name = "roast-gif", isDaemon = true) {
            val drawable = try {
                val q = URLEncoder.encode(TERMS.random(), "UTF-8")
                val api = "https://tenor.googleapis.com/v2/search?q=$q&key=${URLEncoder.encode(key, "UTF-8")}" +
                    "&client_key=reelbreak&limit=20&media_filter=tinygif&contentfilter=high&random=true"
                val json = JSONObject(String(get(api) ?: throw IllegalStateException()))
                val results = json.optJSONArray("results")
                if (results == null || results.length() == 0) null
                else {
                    val pick = results.getJSONObject((0 until results.length()).random())
                    val url = pick.optJSONObject("media_formats")?.optJSONObject("tinygif")?.optString("url").orEmpty()
                    val bytes = if (url.startsWith("https://")) get(url) else null
                    bytes?.let { decode(context, it) }
                }
            } catch (_: Throwable) {
                null
            }
            main.post { done(drawable) }
        }
    }

    private fun get(url: String): ByteArray? {
        val c = URL(url).openConnection() as HttpURLConnection
        return try {
            c.connectTimeout = 5000
            c.readTimeout = 7000
            if (c.responseCode != 200) return null
            c.inputStream.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buf = ByteArray(16 * 1024)
                var total = 0
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    total += n
                    if (total > MAX_BYTES) return null
                    out.write(buf, 0, n)
                }
                out.toByteArray()
            }
        } finally {
            c.disconnect()
        }
    }

    private fun decode(context: Context, bytes: ByteArray): Drawable? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val d = ImageDecoder.decodeDrawable(ImageDecoder.createSource(ByteBuffer.wrap(bytes)))
            if (d is AnimatedImageDrawable) {
                d.repeatCount = AnimatedImageDrawable.REPEAT_INFINITE
                d.start()
            }
            d
        } else {
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { BitmapDrawable(context.resources, it) }
        }
    }

    /** The no-GIF fallback: the mascot wobbles and bounces like a dizzy GIF. */
    fun animateMascot(view: View): List<ObjectAnimator> {
        val wobble = ObjectAnimator.ofFloat(view, View.ROTATION, -12f, 12f).apply {
            duration = 420
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            interpolator = AccelerateDecelerateInterpolator()
            start()
        }
        val bounce = ObjectAnimator.ofFloat(view, View.TRANSLATION_Y, 0f, -18f).apply {
            duration = 300
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            start()
        }
        return listOf(wobble, bounce)
    }
}
