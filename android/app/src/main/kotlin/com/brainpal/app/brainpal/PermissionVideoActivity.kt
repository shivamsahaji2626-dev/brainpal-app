package com.brainpal.app.brainpal

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Rational
import android.view.Gravity
import android.widget.FrameLayout
import android.widget.VideoView

/**
 * Small floating tutorial video shown over the Settings screen while the user
 * grants a permission (picture-in-picture). The videos are our own animations
 * in res/raw. Closes itself after a few loops.
 */
class PermissionVideoActivity : Activity() {

    companion object {
        const val EXTRA_KIND = "kind"
        const val KIND_ACCESSIBILITY = "accessibility"
        const val KIND_USAGE = "usage"
        const val KIND_OVERLAY = "overlay"
        const val KIND_BATTERY = "battery"
        private const val EXTRA_SETTINGS = "settings"
        private const val MAX_LOOPS = 3

        fun canFloat(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O

        /**
         * Opens [settings] with the tutorial video floating on top of it.
         * The video screen opens first (we are in the foreground, so Android allows it),
         * shrinks itself to a floating window, and then opens Settings behind it.
         * Falls back to opening only Settings on phones without picture-in-picture.
         */
        fun openWithVideo(context: Context, kind: String, settings: Intent) {
            settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (!canFloat()) {
                context.startActivity(settings)
                return
            }
            try {
                val i = Intent(context, PermissionVideoActivity::class.java)
                i.putExtra(EXTRA_KIND, kind)
                i.putExtra(EXTRA_SETTINGS, settings)
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
                context.startActivity(i)
            } catch (_: Exception) {
                context.startActivity(settings)
            }
        }
    }

    private var video: VideoView? = null
    private var loops = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val kind = intent?.getStringExtra(EXTRA_KIND) ?: KIND_ACCESSIBILITY
        val maker = Build.MANUFACTURER.lowercase()
        val xiaomi = maker.contains("xiaomi") || maker.contains("redmi") || maker.contains("poco")
        val res = when (kind) {
            KIND_USAGE -> R.raw.tutorial_usage
            KIND_OVERLAY -> R.raw.tutorial_overlay
            KIND_BATTERY -> R.raw.tutorial_battery
            else -> if (xiaomi) R.raw.tutorial_accessibility_xiaomi else R.raw.tutorial_accessibility
        }

        val root = FrameLayout(this)
        root.setBackgroundColor(Color.parseColor("#100F0D"))
        val v = VideoView(this)
        root.addView(v, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        ))
        setContentView(root)
        video = v

        v.setVideoURI(Uri.parse("android.resource://$packageName/$res"))
        v.setOnPreparedListener { mp ->
            mp.setVolume(0f, 0f)
            v.start()
        }
        v.setOnCompletionListener {
            loops++
            if (loops >= MAX_LOOPS) finishAndRemoveTask() else v.start()
        }
        v.setOnErrorListener { _, _, _ ->
            finishAndRemoveTask()
            true
        }
        if (goFloating()) openSettings()
    }

    private fun openSettings(now: Boolean = false) {
        val settings: Intent? = if (Build.VERSION.SDK_INT >= 33) {
            intent?.getParcelableExtra(EXTRA_SETTINGS, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_SETTINGS)
        }
        if (settings == null) return
        if (now) {
            try { startActivity(settings) } catch (_: Exception) {}
            return
        }
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                startActivity(settings)
            } catch (_: Exception) {
                finishAndRemoveTask()
            }
        }, 250)
    }

    private fun goFloating(): Boolean {
        if (!canFloat()) return false
        return try {
            val params = PictureInPictureParams.Builder()
                .setAspectRatio(Rational(9, 16))
                .build()
            val ok = enterPictureInPictureMode(params)
            if (!ok) fallBack()
            ok
        } catch (_: Exception) {
            fallBack()
            false
        }
    }

    /** PiP switched off for this app/phone: open Settings anyway and close the video. */
    private fun fallBack() {
        openSettings(now = true)
        finishAndRemoveTask()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        // User expanded the floating window and came back: keep it as a floating video.
        if (!isInPictureInPictureMode && !isFinishing) {
            finishAndRemoveTask()
        }
    }

    override fun onStop() {
        super.onStop()
        // Closed with the X on the floating window.
        if (!isChangingConfigurations) finishAndRemoveTask()
    }

    override fun onDestroy() {
        video?.stopPlayback()
        video = null
        super.onDestroy()
    }
}
