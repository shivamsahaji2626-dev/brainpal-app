package com.brainpal.app.brainpal

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Phone restarted / app updated: re-schedule the hourly checks and remind the user
 * if counting is off (some phones turn Accessibility off after a restart).
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != "android.intent.action.QUICKBOOT_POWERON") return

        val app = context.applicationContext
        BrainPalAlarmReceiver.schedule(app)
        ReelsWidgetProvider.refresh(app)

        if (!BrainPalAccessibilityService.isAccessibilityEnabled(app) &&
            BrainPalStore.getBool(BrainPalStore.prefs(app), "flutter.onboarding_completed", false)) {
            val hi = BrainPalStore.language(app) == "hi"
            Notifier.show(
                app, Notifier.ID_RESTARTED, Notifier.CH_SETUP,
                NativeTr.s(app, "Your phone restarted"),
                NativeTr.s(app, "Tap once so ReelBreak counts again."),
                contentIntent = Notifier.openAccessibilityIntent(app, Notifier.ID_RESTARTED)
            )
            FallbackCounterService.startIfNeeded(app)
        }
    }
}
