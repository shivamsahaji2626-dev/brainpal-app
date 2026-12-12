package com.brainpal.app.brainpal

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** All BrainPal notifications go through here. */
object Notifier {
    const val CH_LIMITS = "brainpal_limits"
    const val CH_REMINDERS = "brainpal_reminders"
    const val CH_BATTLE = "brainpal_battle"
    const val CH_SETUP = "brainpal_setup"
    const val CH_BACKUP = "brainpal_backup_counter"
    /** Push notifications from the server (friend reactions, friend joined). */
    const val CH_FRIENDS = "brainpal_friends"

    // Notification ids
    const val ID_COUNTING_STOPPED = 4201
    const val ID_RESTARTED = 4202
    const val ID_MORNING = 4203
    const val ID_STREAK = 4204
    const val ID_WRAP = 4205
    const val ID_WEEKLY = 4206
    const val ID_PEAK = 4207
    const val ID_BATTLE_RESULT = 4208
    const val ID_REACTION = 4300
    const val ID_HAPPY_NIGHTS = 4210
    const val ID_BACKUP_COUNTER = 4211
    const val ID_GIVE_GET = 4212
    const val ID_PUSH = 4400
    const val ID_TRIAL_ENDING = 4213
    const val ID_WIN = 4220
    const val ID_WIDGET_TIP = 4221

    /** A notification button: a broadcast [action] for BrainPalAlarmReceiver, or [activity] to open a screen. */
    class Action(val label: String, val action: String, val activity: PendingIntent? = null)

    /** Opens BrainPal's page on the Play Store (used by "Rate BrainPal"). */
    fun playStoreIntent(context: Context, requestCode: Int): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse("market://details?id=${context.packageName}")).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        return PendingIntent.getActivity(context, requestCode, intent, immutableFlags())
    }

    private fun ensureChannels(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val list = listOf(
            Triple(CH_LIMITS, "Reel limit alerts", NotificationManager.IMPORTANCE_DEFAULT),
            Triple(CH_REMINDERS, "Daily summaries & reminders", NotificationManager.IMPORTANCE_DEFAULT),
            Triple(CH_BATTLE, "Battle & friends", NotificationManager.IMPORTANCE_DEFAULT),
            Triple(CH_SETUP, "Setup alerts", NotificationManager.IMPORTANCE_HIGH),
            Triple(CH_BACKUP, "Backup counter", NotificationManager.IMPORTANCE_LOW),
            Triple(CH_FRIENDS, "Friend messages", NotificationManager.IMPORTANCE_HIGH)
        )
        for ((id, name, importance) in list) {
            if (nm.getNotificationChannel(id) == null) {
                nm.createNotificationChannel(NotificationChannel(id, name, importance))
            }
        }
    }

    /** Creates all channels (called at app start so push messages find theirs). */
    fun ensureAll(context: Context) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            ensureChannels(nm)
        } catch (_: Exception) {
        }
    }

    private fun immutableFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        else PendingIntent.FLAG_UPDATE_CURRENT

    fun openAppIntent(context: Context, requestCode: Int, route: String? = null): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (route != null) putExtra(MainActivity.EXTRA_ROUTE, route)
        }
        return PendingIntent.getActivity(context, requestCode, intent, immutableFlags())
    }

    fun openAccessibilityIntent(context: Context, requestCode: Int): PendingIntent {
        val intent = Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        return PendingIntent.getActivity(context, requestCode, intent, immutableFlags())
    }

    fun builder(context: Context, channel: String): Notification.Builder {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureChannels(nm)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
    }

    fun show(
        context: Context,
        id: Int,
        channel: String,
        title: String,
        body: String,
        route: String? = null,
        contentIntent: PendingIntent? = null,
        actions: List<Action> = emptyList()
    ) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !nm.areNotificationsEnabled()) return
            val b = builder(context, channel)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(contentIntent ?: openAppIntent(context, id, route))
            for ((i, a) in actions.withIndex()) {
                val pi = a.activity ?: PendingIntent.getBroadcast(
                    context, id * 10 + i,
                    Intent(context, BrainPalAlarmReceiver::class.java).apply {
                        action = a.action
                        putExtra("notification_id", id)
                    },
                    immutableFlags()
                )
                @Suppress("DEPRECATION")
                b.addAction(Notification.Action.Builder(0, a.label, pi).build())
            }
            nm.notify(id, b.build())
        } catch (_: SecurityException) {
        } catch (_: Exception) {
        }
    }

    fun cancel(context: Context, id: Int) {
        try {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)?.cancel(id)
        } catch (_: Exception) {
        }
    }
}
