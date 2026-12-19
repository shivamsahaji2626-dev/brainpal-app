package com.brainpal.app.brainpal

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** "5 reels left" and "Limit reached" notifications (max once per day each). */
object LimitNotifier {
    private const val CHANNEL_ID = "brainpal_limits"
    private const val ID_NEAR = 4101
    private const val ID_LIMIT = 4102

    fun onReelCounted(context: Context, count: Int) {
        try {
            val p = BrainPalStore.prefs(context)
            if (!BrainPalStore.getBool(p, "flutter.blocker_active", true)) return
            if (!BrainPalStore.getBool(p, "flutter.limit_notifications", true)) return
            val limit = BrainPalStore.dailyLimit(context)
            val today = BrainPalStore.today()

            if (limit > 10 && count >= limit - 5 && count < limit &&
                BrainPalStore.getString(p, "flutter.notified_near_date") != today) {
                p.edit().putString("flutter.notified_near_date", today).apply()
                show(
                    context, ID_NEAR,
                    NativeTr.s(context, "Only {0} reels left today", limit - count),
                    NativeTr.s(context, "You've watched {0} of your {1} reels. Maybe stop here? 🧠", count, limit)
                )
            }

            if (count >= limit && BrainPalStore.getString(p, "flutter.notified_limit_date") != today) {
                p.edit().putString("flutter.notified_limit_date", today).apply()
                show(
                    context, ID_LIMIT,
                    NativeTr.s(context, "Daily limit reached 🔒"),
                    NativeTr.s(context, "You watched {0} reels today. Reels stay locked till midnight.", limit)
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun show(context: Context, id: Int, title: String, body: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !nm.areNotificationsEnabled()) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Reel limit alerts", NotificationManager.IMPORTANCE_DEFAULT)
                )
            }
        }

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launch.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        else PendingIntent.FLAG_UPDATE_CURRENT
        val pi = PendingIntent.getActivity(context, id, launch, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        try {
            nm.notify(id, notification)
        } catch (_: SecurityException) {
        }
    }
}
