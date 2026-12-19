package com.brainpal.app.brainpal

import android.app.AppOpsManager
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process
import android.util.Log

/**
 * Backup counter (like BrainPal's FallbackReelsCounterService):
 * when Accessibility is OFF, estimate reels from how long a short-video app is in front,
 * using Usage Access. ~20 seconds in a reels app = 1 reel.
 * Stops itself as soon as Accessibility is back on.
 */
class FallbackCounterService : Service() {

    companion object {
        private const val TAG = "BrainPalFallback"
        private const val SECONDS_PER_REEL = 20
        private const val POLL_MS = 10_000L

        fun hasUsageAccess(context: Context): Boolean {
            return try {
                val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
                } else {
                    @Suppress("DEPRECATION")
                    appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
                }
                mode == AppOpsManager.MODE_ALLOWED
            } catch (_: Exception) {
                false
            }
        }

        fun startIfNeeded(context: Context) {
            if (BrainPalAccessibilityService.isAccessibilityEnabled(context)) return
            if (!BrainPalStore.getBool(BrainPalStore.prefs(context), "flutter.fallback_enabled", true)) return
            if (!hasUsageAccess(context)) return
            try {
                val intent = Intent(context, FallbackCounterService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (t: Throwable) {
                // Android may block starting a foreground service from the background
                Log.w(TAG, "cannot start backup counter: ${t.message}")
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, FallbackCounterService::class.java))
            } catch (_: Exception) {
            }
            BrainPalStore.prefs(context).edit().putBoolean("flutter.fallback_active", false).apply()
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var foregroundPkg: String? = null
    private var lastQueryEnd = 0L
    private val secondsByApp = mutableMapOf<String, Int>()

    private val poll = object : Runnable {
        override fun run() {
            try {
                if (BrainPalAccessibilityService.isAccessibilityEnabled(this@FallbackCounterService)) {
                    stopSelf()
                    return
                }
                tick()
            } catch (t: Throwable) {
                Log.w(TAG, "tick failed: ${t.message}")
            }
            handler.postDelayed(this, POLL_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val notification = Notifier.builder(this, Notifier.CH_BACKUP)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(NativeTr.s(this@FallbackCounterService, "Backup counting is on"))
            .setContentText(NativeTr.s(this@FallbackCounterService, "Estimating your reels while Accessibility is off"))
            .setContentIntent(Notifier.openAccessibilityIntent(this, Notifier.ID_BACKUP_COUNTER))
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(Notifier.ID_BACKUP_COUNTER, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(Notifier.ID_BACKUP_COUNTER, notification)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "startForeground failed: ${t.message}")
            stopSelf()
            return
        }
        BrainPalStore.prefs(this).edit().putBoolean("flutter.fallback_active", true).apply()
        lastQueryEnd = System.currentTimeMillis() - POLL_MS
        handler.post(poll)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        handler.removeCallbacks(poll)
        BrainPalStore.prefs(this).edit().putBoolean("flutter.fallback_active", false).apply()
        super.onDestroy()
    }

    private fun tick() {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager ?: return
        val now = System.currentTimeMillis()
        val events = usm.queryEvents(lastQueryEnd, now)
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val resumed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                e.eventType == UsageEvents.Event.ACTIVITY_RESUMED
            else
                @Suppress("DEPRECATION") (e.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND)
            if (resumed) foregroundPkg = e.packageName
        }
        val elapsedSec = ((now - lastQueryEnd) / 1000).toInt()
        lastQueryEnd = now

        val pm = getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
        if (!pm.isInteractive) return

        val appKey = BrainPalStore.appKeyForPackage(foregroundPkg) ?: return
        if (!BrainPalStore.isAppEnabled(this, appKey)) return
        if (LockManager.currentState(this).locked) return

        val total = (secondsByApp[appKey] ?: 0) + elapsedSec
        val reels = total / SECONDS_PER_REEL
        secondsByApp[appKey] = total % SECONDS_PER_REEL
        repeat(reels) {
            val newCount = BrainPalStore.recordReel(this, appKey)
            LockManager.onReelCounted(this, newCount)
            LimitNotifier.onReelCounted(this, newCount)
        }
        if (reels > 0) {
            val p = BrainPalStore.prefs(this)
            val key = "flutter.reels_seconds_${BrainPalStore.today()}"
            p.edit()
                .putLong(key, (BrainPalStore.getInt(p, key, 0) + elapsedSec).toLong())
                .putLong("flutter.reels_seconds_today", (BrainPalStore.getInt(p, key, 0) + elapsedSec).toLong())
                .apply()
            ReelsWidgetProvider.refresh(this)
            BackendSync.maybeSync(this)
        }
    }
}
