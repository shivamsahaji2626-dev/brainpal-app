package com.brainpal.app.brainpal

import android.accessibilityservice.AccessibilityService
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.ArrayDeque
import java.util.Date
import java.util.Locale

class BrainPalAccessibilityService : AccessibilityService() {

    companion object {
        private const val TAG = "ReelBreak"

        var isServiceRunning = false
        var onReelCountUpdated: ((Int) -> Unit)? = null
        @Volatile var currentTodayCount: Int = 0
        var serviceInstance: BrainPalAccessibilityService? = null

        fun resetCount() {
            currentTodayCount = 0
            serviceInstance?.let { service ->
                synchronized(service.countLock) {
                    service.cachedTodayCount = 0
                    service.resetReelTrackingStateLocked()
                }
                service.main.post {
                    service.cancelPendingCount()
                    service.updatePillDisplay(0, animate = false)
                }
            }
        }

        /** Backup restored: forget the cached count and read today's count from storage again. */
        fun reloadCount() {
            serviceInstance?.let { service ->
                synchronized(service.countLock) {
                    service.cachedTodayCount = -1
                    service.lastCountDate = ""
                    service.syncCountWithStorage(forceReload = true)
                }
                service.main.post { service.updatePillDisplay(maxOf(0, service.cachedTodayCount), animate = false) }
            }
        }

        /** Flutter changed limit / lock settings: re-check the lock right away. */
        fun onSettingsChanged() {
            serviceInstance?.let { service ->
                service.main.post { service.recheckLockNow() }
            }
        }

        fun isAccessibilityEnabled(context: Context): Boolean {
            return try {
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false
                val name = "${context.packageName}/${BrainPalAccessibilityService::class.java.canonicalName}"
                enabled.contains(name) || enabled.contains("${context.packageName}/.BrainPalAccessibilityService")
            } catch (e: Exception) { false }
        }
    }

    // ── Tracked apps ──────────────────────────────────────────────────────────
    private val INSTAGRAM_PACKAGE = "com.instagram.android"
    private val TRACKED_PACKAGES = setOf(
        INSTAGRAM_PACKAGE,
        "com.google.android.youtube",
        "com.facebook.katana",
        "com.facebook.lite",
        "com.snapchat.android",
        "com.zhiliaoapp.musically",
        "com.ss.android.ugc.trill"
    )

    private fun isTrackedPackage(pkg: String?): Boolean {
        if (pkg == null || pkg !in TRACKED_PACKAGES) return false
        val key = BrainPalStore.appKeyForPackage(pkg) ?: return false
        return BrainPalStore.isAppEnabled(this, key)
    }

    // ── Floating pill state ───────────────────────────────────────────────────
    private var windowManager: WindowManager? = null
    private var overlayView: View? = null
    private var pillText: TextView? = null
    private var pillBackground: GradientDrawable? = null   // round mascot circle
    private var pillBadgeBg: GradientDrawable? = null      // count badge under the circle
    private var pillMascot: MascotView? = null
    private var overlayParams: WindowManager.LayoutParams? = null
    @Volatile private var isOverlayAttached = false
    private var savedX = 0
    private var savedY = 0

    // ── Lock screen overlay state ─────────────────────────────────────────────
    private var lockView: View? = null
    private var lockTitleText: TextView? = null
    private var lockSubtitleText: TextView? = null
    private var lockTimerText: TextView? = null
    private var lockChallengeButton: TextView? = null
    private var lockMascot: MascotView? = null
    @Volatile private var isLockAttached = false

    // ── Synchronized Counting State ──────────────────────────────────────────
    private val countLock = Any()
    private var cachedTodayCount: Int = -1
    private var lastCountDate: String = ""
    private var lastDisplayedPillCount: Int = -1
    private var reelsSessionStartTime: Long = 0L

    // ── Username + settled page + dwell tracking (Instagram) ─────────────────
    private val REEL_SETTLE_DELAY_MS = 250L  // reel must stay settled this long to count (~0.5 s after the swipe, like YouTube)
    private val SCROLL_QUIET_MS = 220L       // wait until swipe animation finishes settling
    private val REENTRY_DEDUPE_MS = 30 * 60 * 1000L

    private var currentCountedUsername: String = ""   // identity of the last counted reel
    private var currentCountedSecondary: String = ""
    private var hasCountedActiveReel: Boolean = false
    private var lastCommitTime: Long = 0L

    private var lastScrollEventTime: Long = 0L
    private var scrollGeneration: Long = 0L
    private var lastCountedScrollGen: Long = -1L
    private var lastPagerIndex: Int = -1
    private var lastCountedPagerIndex: Int = -1
    private var maxCountedPagerIndex: Int = -1   // furthest reel reached (for "went back up")
    private var didSignificantVerticalMove: Boolean = false
    private var preScrollUsernameTop: Int = -1
    private var netScrollDy: Int = 0          // signed vertical movement since last counted reel
    private var hasDeltaInfo: Boolean = false

    private var pendingTargetUsername: String = ""
    private var pendingTargetSecondary: String = ""
    private var pendingTargetScrollGen: Long = -1L
    private var pendingCountRunnable: Runnable? = null

    private data class ActiveReelInfo(
        val username: String,
        val secondaryKey: String,
        val fallbackKey: String,
        val usernameBoundsTop: Int,
        val is100PercentVisible: Boolean
    )

    /** Full reset: new day or user pressed "Reset today". */
    private fun resetReelTrackingStateLocked() {
        currentCountedUsername = ""
        currentCountedSecondary = ""
        hasCountedActiveReel = false
        lastCommitTime = 0L
        lastScrollEventTime = 0L
        lastCountedScrollGen = -1L
        lastPagerIndex = -1
        lastCountedPagerIndex = -1
        maxCountedPagerIndex = -1
        didSignificantVerticalMove = false
        preScrollUsernameTop = -1
        netScrollDy = 0
        hasDeltaInfo = false
        pendingTargetUsername = ""
        pendingTargetSecondary = ""
        pendingTargetScrollGen = -1L
    }

    /**
     * User left the reels screen (other tab, other app, comments...).
     * We REMEMBER which reel was counted last, so coming back to the same reel
     * does not count it a second time.
     */
    private fun softResetTrackingStateLocked() {
        hasCountedActiveReel = false
        lastScrollEventTime = 0L
        lastCountedScrollGen = scrollGeneration
        lastPagerIndex = -1
        lastCountedPagerIndex = -1
        maxCountedPagerIndex = -1
        didSignificantVerticalMove = false
        preScrollUsernameTop = -1
        netScrollDy = 0
        hasDeltaInfo = false
        pendingTargetUsername = ""
        pendingTargetSecondary = ""
        pendingTargetScrollGen = -1L
    }

    // ── Other short-video apps ────────────────────────────────────────────────
    private val shortsTracker = ShortsAppTracker(
        screenHeightProvider = { resources.displayMetrics.heightPixels },
        screenWidthProvider = { resources.displayMetrics.widthPixels },
        onCount = { appKey -> main.post { commitGenericReel(appKey) } },
        isSeen = { appKey, key -> SeenReels.isSeen(this, appKey, key) },
        markSeen = { appKey, key -> SeenReels.markSeen(this, appKey, key) }
    )

    // ── Nudges, milestones, roasts, session log ─────────────────────────────
    private val nudges by lazy {
        NudgeManager(
            context = this,
            windowManager = { windowManager },
            overlayType = { overlayWindowType() },
            onLockStarted = { main.post { recheckLockNow() } },
            exitReels = { exitReels() },
            anchorBelowBubble = { bubbleBottomOnScreen() }
        )
    }
    private var inReelsSession = false

    /** Called while the user is on a reels/shorts screen and nothing is locked. */
    private fun ensureReelsSession(appKey: String) {
        if (!inReelsSession) {
            inReelsSession = true
            reelsSessionStartTime = System.currentTimeMillis()
            nudges.onSessionStart(appKey)
        }
    }

    private fun endReelsSession() {
        if (reelsSessionStartTime > 0L) {
            val diffSec = ((System.currentTimeMillis() - reelsSessionStartTime) / 1000).toInt()
            reelsSessionStartTime = 0L
            if (diffSec > 0) accumulateReelsSeconds(diffSec)
        }
        if (inReelsSession) {
            inReelsSession = false
            nudges.onSessionEnd()
        }
    }

    // ── Hysteresis & Watchdog ─────────────────────────────────────────────────
    private val main = Handler(Looper.getMainLooper())
    private var isReceiverRegistered = false
    private var pendingHideRunnable: Runnable? = null
    private var consecutiveNonReelsChecks = 0

    // ── Notification shade / quick settings ──────────────────────────────────
    // FIX: the bubble is an accessibility overlay, which Android draws ABOVE the notification
    // shade and the quick-settings panel, so it stayed on top of them. Now, while a big
    // System UI window (shade, quick settings, control center, lock screen) is open,
    // the bubble and the nudge card are hidden, and they come back when it closes.
    @Volatile private var shadeOpen = false
    private var lastShadeCheckMs = 0L
    private val shadeRecheck = Runnable { checkSystemShade(force = true) }

    private fun isSystemShadeOpen(): Boolean {
        val list = try { windows } catch (_: Exception) { null } ?: return false
        val dm = resources.displayMetrics
        for (w in list) {
            if (w.type != AccessibilityWindowInfo.TYPE_SYSTEM) continue
            val r = android.graphics.Rect()
            w.getBoundsInScreen(r)
            // status bar / nav bar / volume slider are small; the shade covers most of the screen
            if (r.height() > dm.heightPixels * 0.35f && r.width() > dm.widthPixels * 0.6f) return true
        }
        return false
    }

    private fun checkSystemShade(force: Boolean = false) {
        val now = System.currentTimeMillis()
        if (!force && now - lastShadeCheckMs < 120) return
        lastShadeCheckMs = now
        val open = isSystemShadeOpen()
        main.removeCallbacks(shadeRecheck)
        if (open) main.postDelayed(shadeRecheck, 700) // closing is not always reported: check again
        if (open == shadeOpen) return
        shadeOpen = open
        main.post {
            overlayView?.visibility = if (open) View.INVISIBLE else View.VISIBLE
        }
        nudges.setHiddenBySystem(open)
    }

    private fun isTransientSystemPackage(pkg: String?): Boolean {
        if (pkg == null) return false
        return pkg == "com.android.systemui" ||
                pkg.startsWith("com.google.android.inputmethod") ||
                pkg.startsWith("com.android.inputmethod") ||
                pkg.contains("keyboard")
    }

    private fun getSafeInt(prefs: android.content.SharedPreferences, key: String, defaultVal: Int = 0): Int =
        BrainPalStore.getInt(prefs, key, defaultVal)

    private fun accumulateReelsSeconds(sec: Int) {
        if (sec <= 0) return
        try {
            val prefs = BrainPalStore.prefs(this)
            val todayStr = BrainPalStore.today()
            val currentToday = getSafeInt(prefs, "flutter.reels_seconds_today", 0) + sec
            val currentDate = getSafeInt(prefs, "flutter.reels_seconds_$todayStr", 0) + sec
            prefs.edit()
                .putLong("flutter.reels_seconds_today", currentToday.toLong())
                .putLong("flutter.reels_seconds_$todayStr", currentDate.toLong())
                .apply()
        } catch (_: Exception) {}
    }

    private val screenOffReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == Intent.ACTION_SCREEN_OFF) {
                leaveTrackedApps()
            }
        }
    }

    @Volatile private var isWatchdogRunning = false

    /**
     * Root of the app the user is really using. FIX: rootInActiveWindow can point to our
     * own pill / lock overlay after the user touches it, which made the service think the
     * user left Instagram. We look for the focused APPLICATION window instead.
     */
    private fun appRoot(): AccessibilityNodeInfo? {
        try {
            val ws = windows
            if (!ws.isNullOrEmpty()) {
                for (w in ws) {
                    if (w.type == AccessibilityWindowInfo.TYPE_APPLICATION && w.isFocused) {
                        w.root?.let { return it }
                    }
                }
                for (w in ws) {
                    if (w.type == AccessibilityWindowInfo.TYPE_APPLICATION && w.isActive) {
                        w.root?.let { return it }
                    }
                }
            }
        } catch (_: Exception) {}
        return rootInActiveWindow
    }

    private fun isReelsScreenFor(pkg: String, root: AccessibilityNodeInfo?): Boolean {
        if (root == null) return false
        if (pkg == INSTAGRAM_PACKAGE) return isInstagramReelsScreen(root)
        val key = BrainPalStore.appKeyForPackage(pkg) ?: return false
        return shortsTracker.isShortsScreen(key, root)
    }

    private fun currentLock(): LockManager.LockState {
        syncCountWithStorage(forceReload = false)
        return LockManager.currentState(this, maxOf(0, cachedTodayCount))
    }

    private fun startWatchdog() {
        if (!isWatchdogRunning) {
            isWatchdogRunning = true
            main.removeCallbacks(overlayWatchdog)
            main.post(overlayWatchdog)
        }
    }

    // Watchdog: checks the foreground screen every 120ms while a tracked app is open
    private val overlayWatchdog = object : Runnable {
        override fun run() {
            try {
                val root = appRoot()
                val activePkg = root?.packageName?.toString()

                // 1. A non-tracked app (WhatsApp, launcher, BrainPal itself) is in front -> clean up
                if (activePkg != null && !isTrackedPackage(activePkg) && !isTransientSystemPackage(activePkg)) {
                    leaveTrackedApps()
                    return
                }

                if (activePkg != null && root != null && isTrackedPackage(activePkg)) {
                    val onReels = isReelsScreenFor(activePkg, root)
                    if (onReels) {
                        consecutiveNonReelsChecks = 0
                        cancelPendingHide()
                        val lock = currentLock()
                        if (lock.locked) {
                            cancelPendingCount()
                            shortsTracker.onShortsHidden()
                            endReelsSession()
                            removePill()
                            showLockOverlay()
                        } else {
                            hideLockOverlay()
                            ensureOverlayVisible()
                            val appKey = BrainPalStore.appKeyForPackage(activePkg) ?: BrainPalStore.APP_INSTAGRAM
                            ensureReelsSession(appKey)
                            if (activePkg == INSTAGRAM_PACKAGE) {
                                evaluateActiveReel(root)
                            } else {
                                shortsTracker.onShortsVisible(appKey, root)
                            }

                            // Real time spent on reels screens (works even when the pill is hidden)
                            if (reelsSessionStartTime > 0L) {
                                val now = System.currentTimeMillis()
                                val diffSec = ((now - reelsSessionStartTime) / 1000).toInt()
                                if (diffSec >= 1) {
                                    reelsSessionStartTime = now
                                    accumulateReelsSeconds(diffSec)
                                }
                            }
                        }
                    } else {
                        hideLockOverlay()
                        cancelPendingCount()
                        if (activePkg == INSTAGRAM_PACKAGE && isExplicitNonReelsScreen(root)) {
                            // Home, Search or Profile: remove pill instantly
                            cancelPendingHide()
                            onLeftReels()
                            removePill()
                        } else {
                            consecutiveNonReelsChecks++
                            // Buffer ambiguous transition frames (~720ms) before hiding
                            if (consecutiveNonReelsChecks >= 6) {
                                if (isOverlayAttached) removePill()
                                onLeftReels()
                            }
                        }
                    }
                    val busy = onReels || isOverlayAttached || isLockAttached
                    main.postDelayed(this, if (busy) 120L else 500L)
                } else if (isOverlayAttached || isLockAttached) {
                    main.postDelayed(this, 400L)
                } else {
                    isWatchdogRunning = false
                }
            } catch (_: Exception) {
                main.postDelayed(this, 500L)
            }
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    override fun onServiceConnected() {
        try {
            super.onServiceConnected()
            serviceInstance = this
            isServiceRunning = true
            isWatchdogRunning = false
            windowManager = getSystemService(Context.WINDOW_SERVICE) as? WindowManager

            // Initialize count from SharedPreferences
            syncCountWithStorage(forceReload = true)

            val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(screenOffReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(screenOffReceiver, filter)
            }
            isReceiverRegistered = true
            ReelsWidgetProvider.refresh(this)
            BrainPalAlarmReceiver.schedule(this)
            Notifier.cancel(this, Notifier.ID_COUNTING_STOPPED)
            Notifier.cancel(this, Notifier.ID_RESTARTED)
            // Backup counter is not needed while the accessibility service runs
            FallbackCounterService.stop(this)
        } catch (t: Throwable) {
            t.printStackTrace()
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        try {
            if (event == null) return
            val type = event.eventType
            // Notifications / announcements from other apps must never hide the pill
            if (type == AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED ||
                type == AccessibilityEvent.TYPE_ANNOUNCEMENT) return

            // 0. Notification shade / quick settings / lock screen pulled over the app:
            //    hide the bubble (and the nudge card) until it goes away.
            //    (TYPE_WINDOWS_CHANGED has no package name, so this runs before that check.)
            if (type == AccessibilityEvent.TYPE_WINDOWS_CHANGED ||
                event.packageName?.toString() == "com.android.systemui") {
                checkSystemShade()
            }

            val evtPkg = event.packageName?.toString() ?: return

            // 1. Ignore events from our own app / overlays
            if (evtPkg == packageName) return

            // 2. Ignore transient system overlays (status bar, keyboard...)
            if (isTransientSystemPackage(evtPkg)) return

            val activeRoot = appRoot()
            val activePkg = activeRoot?.packageName?.toString()

            // 3. Event from a non-tracked app. FIX: earlier ANY such event (e.g. a WhatsApp
            //    popup while watching reels) removed the pill and reset counting, so the same
            //    reel was counted again. Now we only clean up if that app is really in front.
            if (!isTrackedPackage(evtPkg)) {
                if (activePkg != null && !isTrackedPackage(activePkg) && !isTransientSystemPackage(activePkg)) {
                    leaveTrackedApps()
                }
                return
            }

            startWatchdog()

            // 4. Inspect active foreground window
            val root = activeRoot ?: event.source ?: return
            val rootPkg = root.packageName?.toString() ?: evtPkg
            if (!isTrackedPackage(rootPkg)) {
                if (!isTransientSystemPackage(rootPkg)) leaveTrackedApps()
                return
            }

            if (rootPkg == INSTAGRAM_PACKAGE) {
                handleInstagramEvent(event, root)
            } else {
                BrainPalStore.appKeyForPackage(rootPkg)?.let { handleGenericEvent(it, event, root) }
            }
        } catch (t: Throwable) {
            t.printStackTrace()
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // YouTube Shorts / Facebook / Snapchat / TikTok
    // ─────────────────────────────────────────────────────────────────────────
    private fun handleGenericEvent(appKey: String, event: AccessibilityEvent, root: AccessibilityNodeInfo) {
        val onShorts = shortsTracker.isShortsScreen(appKey, root)
        if (onShorts) {
            consecutiveNonReelsChecks = 0
            cancelPendingHide()
            val lock = currentLock()
            if (lock.locked) {
                shortsTracker.onShortsHidden()
                endReelsSession()
                removePill()
                showLockOverlay()
                return
            }
            hideLockOverlay()
            ensureOverlayVisible()
            ensureReelsSession(appKey)
            shortsTracker.onShortsVisible(appKey, root)
            if (event.eventType == AccessibilityEvent.TYPE_VIEW_SCROLLED) {
                shortsTracker.onScrollEvent(appKey, event)
            }
        } else {
            hideLockOverlay()
            if (isOverlayAttached) scheduleDebouncedHide(300L)
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Instagram specific logic:
    // ─────────────────────────────────────────────────────────────────────────
    private fun handleInstagramEvent(event: AccessibilityEvent, root: AccessibilityNodeInfo) {
        val isReels = isInstagramReelsScreen(root)

        if (isReels) {
            consecutiveNonReelsChecks = 0
            cancelPendingHide()

            val lock = currentLock()
            if (lock.locked) {
                cancelPendingCount()
                endReelsSession()
                removePill()
                showLockOverlay()
                return
            }
            hideLockOverlay()
            ensureOverlayVisible()
            ensureReelsSession(BrainPalStore.APP_INSTAGRAM)

            if (event.eventType == AccessibilityEvent.TYPE_VIEW_SCROLLED && isReelsPagerScroll(event, root)) {
                handleReelsScrollEvent(event)
            } else {
                evaluateActiveReel(root)
            }
        } else {
            cancelPendingCount()
            hideLockOverlay()
            if (isExplicitNonReelsScreen(root)) {
                cancelPendingHide()
                onLeftReels()
                removePill()
            } else if (isOverlayAttached) {
                scheduleDebouncedHide(250L)
            }
        }
    }

    private fun isReelsPagerScroll(event: AccessibilityEvent, root: AccessibilityNodeInfo): Boolean {
        try {
            // Ignore scrolls while Comments / Share / bottom sheet is open
            if (isModalSheetOpen(root)) return false

            val screenHeight = resources.displayMetrics.heightPixels
            val source = event.source
            if (source != null) {
                val b = Rect()
                source.getBoundsInScreen(b)
                if (b.width() > 0 && b.height() > 0 && b.height() < (screenHeight * 0.45).toInt()) {
                    return false
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                // Ignore purely horizontal scrolls (audio marquee, carousel posts)
                if (event.scrollDeltaX != 0 && event.scrollDeltaY == 0) {
                    return false
                }
            }
            return true
        } catch (_: Exception) {
            return true
        }
    }

    private fun handleReelsScrollEvent(event: AccessibilityEvent) {
        val now = System.currentTimeMillis()
        synchronized(countLock) {
            lastScrollEventTime = now
            scrollGeneration++

            if (event.fromIndex >= 0 && (event.toIndex < 0 || event.fromIndex == event.toIndex)) {
                lastPagerIndex = event.fromIndex
            } else if (event.toIndex >= 0 && event.toIndex != lastCountedPagerIndex) {
                lastPagerIndex = event.toIndex
            }

            // FIX: track the NET vertical movement. A swipe that bounces back to the
            // same reel adds up to ~0 and is no longer counted as a new reel.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val dy = event.scrollDeltaY
                if (dy != 0) {
                    netScrollDy += dy
                    hasDeltaInfo = true
                }
            }
        }

        // Cancel any in-flight dwell timer because the reel page is moving
        cancelPendingCount()

        // Re-check once scroll settles so the dwell timer starts promptly
        main.postDelayed({
            try {
                val active = appRoot() ?: return@postDelayed
                if (active.packageName?.toString() == INSTAGRAM_PACKAGE && isInstagramReelsScreen(active)) {
                    evaluateActiveReel(active)
                }
            } catch (_: Exception) {}
        }, SCROLL_QUIET_MS + 30L)
    }

    private fun scheduleDebouncedHide(delayMs: Long) {
        if (pendingHideRunnable != null) return
        pendingHideRunnable = Runnable {
            pendingHideRunnable = null
            val root = appRoot()
            val activePkg = root?.packageName?.toString()
            if (activePkg == null || !isTrackedPackage(activePkg) || !isReelsScreenFor(activePkg, root)) {
                onLeftReels()
                removePill()
            }
        }
        main.postDelayed(pendingHideRunnable!!, delayMs)
    }

    private fun cancelPendingHide() {
        pendingHideRunnable?.let {
            main.removeCallbacks(it)
            pendingHideRunnable = null
        }
    }

    /** User is no longer looking at reels (but may still be inside the app). */
    private fun onLeftReels() {
        cancelPendingCount()
        endReelsSession()
        synchronized(countLock) {
            softResetTrackingStateLocked()
        }
        shortsTracker.onShortsHidden()
    }

    /** User left all tracked apps: remove everything and stop the watchdog. */
    private fun leaveTrackedApps() {
        isWatchdogRunning = false
        main.removeCallbacks(overlayWatchdog)
        cancelPendingHide()
        onLeftReels()
        shortsTracker.reset()
        removePill()
        hideLockOverlay()
        nudges.dismiss()
        BackendSync.maybeSync(this, force = true)
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Instant Exit Detection (Home, Search, Profile Tabs)
    // ─────────────────────────────────────────────────────────────────────────
    private fun isExplicitNonReelsScreen(root: AccessibilityNodeInfo?): Boolean {
        if (root == null) return false
        try {
            val screenMetrics = resources.displayMetrics
            val screenHeight = screenMetrics.heightPixels

            val deque = ArrayDeque<AccessibilityNodeInfo>()
            deque.add(root)
            var visited = 0
            val bounds = Rect()
            var hasClipsViewer = false

            while (deque.isNotEmpty() && visited < 140) {
                val node = deque.removeFirst()
                visited++

                val viewId = node.viewIdResourceName?.lowercase() ?: ""
                if (node.isVisibleToUser &&
                    (viewId.contains("clips_viewer") || viewId.contains("layout_clips") || viewId.contains("clips_video"))) {
                    node.getBoundsInScreen(bounds)
                    if (bounds.height() >= screenHeight * 0.6) hasClipsViewer = true
                }

                if (!node.isVisibleToUser) {
                    for (i in 0 until node.childCount) {
                        node.getChild(i)?.let { deque.add(it) }
                    }
                    continue
                }

                val text = node.text?.toString()?.trim() ?: ""
                val desc = node.contentDescription?.toString()?.trim() ?: ""
                val lowerDesc = desc.lowercase()
                val lowerText = text.lowercase()

                node.getBoundsInScreen(bounds)

                // 1. Stories check ("Your story" or Stories tray) -> DEFINITELY Home screen!
                if (lowerText.contains("your story") || lowerDesc.contains("your story") ||
                    lowerText.contains("add to story") || lowerDesc.contains("add to story") ||
                    viewId.contains("stories_tray") || viewId.contains("reel_tray")) {
                    return true
                }

                // 2. Instagram main logo header at top (Feed header) -> DEFINITELY Home screen!
                if (bounds.top < screenHeight * 0.18 && (lowerText == "instagram" || lowerDesc == "instagram")) {
                    return true
                }

                // 3. Search edit text -> DEFINITELY Explore search screen!
                if (viewId.contains("action_bar_search_edit_text")) {
                    return true
                }

                // 4. Edit profile -> DEFINITELY Profile screen!
                if (lowerText == "edit profile" || lowerDesc == "edit profile") {
                    return true
                }

                // 5. Bottom navigation tab bar when NO clips viewer is active
                if (!hasClipsViewer && bounds.top > screenHeight * 0.80) {
                    val isSelected = node.isSelected || lowerDesc.contains("selected")
                    if (isSelected) {
                        if (lowerDesc.contains("home") || viewId.contains("feed_tab") || viewId.contains("home_tab") ||
                            lowerDesc.contains("search") || lowerDesc.contains("explore") ||
                            lowerDesc.contains("profile") || lowerDesc.contains("direct") || lowerDesc.contains("messages")) {
                            return true
                        }
                    }
                }

                for (i in 0 until node.childCount) {
                    node.getChild(i)?.let { deque.add(it) }
                }
            }
            return false
        } catch (_: Exception) {
            return false
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Ultra-Fast Reels Screen Detection (Home Shield + Instant 1st Reel)
    // ─────────────────────────────────────────────────────────────────────────
    private fun isInstagramReelsScreen(root: AccessibilityNodeInfo?): Boolean {
        if (root == null) return false
        try {
            val screenMetrics = resources.displayMetrics
            val screenWidth = screenMetrics.widthPixels
            val screenHeight = screenMetrics.heightPixels

            var hasHomeFeedMarkers = false
            var isHomeTabSelected = false
            var isReelsTabSelected = false
            var isOtherTabSelected = false
            var hasReelsTopHeader = false
            var rightActionCount = 0
            var hasClipsContainer = false
            var hasAudioTrack = false
            var hasStoryViewer = false

            val deque = ArrayDeque<AccessibilityNodeInfo>()
            deque.add(root)
            var visited = 0
            val bounds = Rect()

            while (deque.isNotEmpty() && visited < 400) {
                val node = deque.removeFirst()
                visited++

                val viewId = node.viewIdResourceName?.lowercase() ?: ""

                // FIX (bubble on Home / other pages): Instagram keeps the Reels page alive
                // (invisible) behind other tabs, and the Home feed plays small reels inside
                // posts. Only a VISIBLE reels player that fills the screen counts now.
                if (node.isVisibleToUser &&
                    (viewId.contains("clips_viewer") || viewId.contains("clips_video") ||
                        viewId.contains("layout_clips") ||
                        viewId.contains("clips_swipe_refresh_container"))) {
                    node.getBoundsInScreen(bounds)
                    if (bounds.height() >= screenHeight * 0.6 && bounds.width() >= screenWidth * 0.9) {
                        hasClipsContainer = true
                    }
                }

                if (!node.isVisibleToUser) {
                    for (i in 0 until node.childCount) {
                        node.getChild(i)?.let { deque.add(it) }
                    }
                    continue
                }

                val text = node.text?.toString()?.trim() ?: ""
                val desc = node.contentDescription?.toString()?.trim() ?: ""
                val lowerDesc = desc.lowercase()
                val lowerText = text.lowercase()

                node.getBoundsInScreen(bounds)

                // 0. STORY SHIELD: Instagram calls Stories "reel" inside (reel_viewer_*), but a
                //    story is not a Reel. Story viewer ids, or the "Send message" reply box at the
                //    bottom, mean someone's story is open -> no bubble, no count.
                if (viewId.contains("reel_viewer") || viewId.contains("story_viewer") ||
                    viewId.contains("stories_viewer") || viewId.contains("reel_progress") ||
                    viewId.contains("story_progress") || viewId.contains("story_reply") ||
                    viewId.contains("reel_reply") || viewId.contains("message_composer")) {
                    hasStoryViewer = true
                }
                // The story reply box at the bottom ("Send message" / "Reply to ..."), in any
                // app language. Full-screen Reels never have a typing box there (the comments
                // sheet is handled separately as a modal).
                if (bounds.top > screenHeight * 0.80) {
                    val cls = node.className?.toString() ?: ""
                    val hint = if (android.os.Build.VERSION.SDK_INT >= 26) (node.hintText?.toString()?.lowercase() ?: "") else ""
                    if (lowerText == "send message" || lowerDesc == "send message" || hint.contains("send message") ||
                        lowerText.startsWith("reply to ") || lowerDesc.startsWith("reply to ") || hint.startsWith("reply to ") ||
                        lowerText.contains("मैसेज भेजें") || hint.contains("मैसेज भेजें") ||
                        (cls.endsWith("EditText") && (hint.contains("message") || hint.contains("reply")))) {
                        hasStoryViewer = true
                    }
                }

                // 1. HARD HOME FEED SHIELD (Stories tray or top Instagram logo) -> Disqualify Home Feed!
                if (lowerText.contains("your story") || lowerDesc.contains("your story") ||
                    lowerText.contains("add to story") || lowerDesc.contains("add to story") ||
                    viewId.contains("stories_tray") || viewId.contains("reel_tray")) {
                    hasHomeFeedMarkers = true
                }

                if (bounds.top < screenHeight * 0.18 && (lowerText == "instagram" || lowerDesc == "instagram")) {
                    hasHomeFeedMarkers = true
                }

                // 2. Search / Explore edit text or Profile edit
                if (viewId.contains("action_bar_search_edit_text") || lowerText == "edit profile" || lowerDesc == "edit profile") {
                    return false
                }

                // 3. Top Reels Header ("Reels", "Reels | Friends") in top 20%
                if (bounds.top < screenHeight * 0.20 && (lowerText == "reels" || lowerDesc == "reels" || lowerText.startsWith("reels"))) {
                    hasReelsTopHeader = true
                }

                // 4. Bottom navigation tab bar
                if (bounds.top > screenHeight * 0.82) {
                    val isSelected = node.isSelected || lowerDesc.contains("selected")
                    if (lowerDesc.contains("home") || viewId.contains("feed_tab") || viewId.contains("home_tab")) {
                        if (isSelected) isHomeTabSelected = true
                    } else if (lowerDesc.contains("reels") || lowerDesc.contains("clips") || viewId.contains("clips_tab") || viewId.contains("reels_tab")) {
                        if (isSelected || node.isFocused) isReelsTabSelected = true
                    } else if (lowerDesc.contains("search") || lowerDesc.contains("explore") || lowerDesc.contains("profile") || lowerDesc.contains("messages") || lowerDesc.contains("direct")) {
                        if (isSelected) isOtherTabSelected = true
                    }
                }

                // 5. Right-side action column of a reel (Like, Comment, Share, Remix):
                //    the buttons sit at the far right edge. Feed posts have them on the left.
                if (bounds.left > screenWidth * 0.78 && bounds.top > screenHeight * 0.3 && bounds.bottom < screenHeight * 0.95) {
                    if (lowerDesc.contains("like") || lowerDesc.contains("comment") ||
                        lowerDesc.contains("share") || lowerDesc.contains("remix") ||
                        lowerDesc.contains("repost") || viewId.contains("like_button") ||
                        viewId.contains("comment_button") || viewId.contains("share_button")) {
                        rightActionCount++
                    }
                }

                // 6. Audio / Music track
                if (lowerDesc.contains("audio") || lowerText.contains("original audio") || viewId.contains("music") || viewId.contains("sound")) {
                    hasAudioTrack = true
                }

                for (i in 0 until node.childCount) {
                    node.getChild(i)?.let { deque.add(it) }
                }
            }

            // CRITICAL HOME FEED SHIELD: If Stories tray or top Instagram logo is visible, NEVER treat as Reels!
            if (hasHomeFeedMarkers) {
                return false
            }

            // Someone's story is open: not Reels. The story viewer is drawn ON TOP of the page
            // it was opened from, and Android still reports that page (Reels tab, Home) as
            // "visible", so a story opened over Reels used to look like Reels. Story wins.
            if (hasStoryViewer) {
                return false
            }

            // Home / Search / Profile / Messages tab: not Reels, unless a full-screen
            // reel was opened from there (then the big reels player is on screen).
            if ((isHomeTabSelected || isOtherTabSelected) && !isReelsTabSelected && !hasClipsContainer) {
                return false
            }

            // ── POSITIVE REELS CONFIRMATION (INSTANT ON REEL 1) ─────────────
            // 1. Clips viewer container is active (Instant 1st reel confirmation!)
            if (hasClipsContainer) return true

            // 2. Bottom Reels tab is selected
            if (isReelsTabSelected) return true

            // 3. Top Reels header is visible
            if (hasReelsTopHeader) return true

            // 4. A reel's right-side buttons (2+ of Like / Comment / Share) together with
            //    its audio line. One button or audio alone (feed posts) is not enough.
            if (rightActionCount >= 2 && hasAudioTrack) return true

            return false
        } catch (_: Exception) {
            return false
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Active Reel Username & 100% Visibility Detection
    // ─────────────────────────────────────────────────────────────────────────
    private val USERNAME_REGEX = Regex("^[a-zA-Z0-9._]{2,30}$")
    private val COLLAB_USERNAME_REGEX = Regex("^([a-zA-Z0-9._]{2,30})\\s+(and|&)\\s+([a-zA-Z0-9._]{2,30}|\\d+\\s+others?)$", RegexOption.IGNORE_CASE)
    private val COUNT_NUMBER_REGEX = Regex("^[0-9]+([.,][0-9]+)?[kmbKMB]?$")
    private val STATIC_UI_WORDS = setOf(
        "follow", "following", "requested", "sponsored", "paid", "partnership",
        "more", "less", "like", "unlike", "likes", "comment", "comments",
        "share", "send", "save", "saved", "remix", "repost", "audio", "music",
        "sound", "mute", "unmute", "reels", "friends", "home", "search",
        "explore", "profile", "camera", "create", "live", "shop", "ad", "ads",
        "original", "trending", "verified", "subscribe", "subscribed", "video",
        "reel", "clip", "clips", "instagram", "for", "you", "nearby", "new",
        "watch", "learn", "install", "download", "open", "play", "pause",
        "back", "close", "done", "next", "skip", "options", "menu", "add"
    )

    private fun isModalSheetOpen(root: AccessibilityNodeInfo?): Boolean {
        if (root == null) return false
        try {
            val screenHeight = resources.displayMetrics.heightPixels
            val deque = ArrayDeque<AccessibilityNodeInfo>()
            deque.add(root)
            var visited = 0
            val bounds = Rect()

            while (deque.isNotEmpty() && visited < 220) {
                val node = deque.removeFirst()
                visited++

                node.getBoundsInScreen(bounds)
                if (bounds.width() > 0 && bounds.height() > 0 &&
                    (bounds.bottom <= 0 || bounds.top >= screenHeight)) {
                    continue
                }

                if (node.isVisibleToUser) {
                    val viewId = node.viewIdResourceName?.lowercase() ?: ""
                    if (viewId.contains("comment_composer") ||
                        viewId.contains("comments_sheet") ||
                        viewId.contains("layout_comment_thread") ||
                        viewId.contains("direct_share_sheet") ||
                        viewId.contains("reshare_sheet") ||
                        viewId.contains("clips_comment")) {
                        return true
                    }

                    val className = node.className?.toString()?.lowercase() ?: ""
                    val text = node.text?.toString()?.trim()?.lowercase() ?: ""
                    val desc = node.contentDescription?.toString()?.trim()?.lowercase() ?: ""

                    if (className.contains("edittext") &&
                        (text.contains("comment") || desc.contains("comment") ||
                         text.contains("search") || desc.contains("search"))) {
                        return true
                    }

                    if ((text == "comments" || desc == "comments") &&
                        bounds.top > screenHeight * 0.12 && bounds.top < screenHeight * 0.65) {
                        return true
                    }
                }

                for (i in 0 until node.childCount) {
                    node.getChild(i)?.let { deque.add(it) }
                }
            }
            return false
        } catch (_: Exception) {
            return false
        }
    }

    private fun cleanUsernameCandidate(raw: String): String {
        var s = raw.trim()
        if (s.isBlank()) return ""
        // Strip leading @
        if (s.startsWith("@")) s = s.substring(1).trim()
        // Strip trailing verified / follow / dot markers
        s = s.replace(Regex("\\s*[•·]\\s*(follow|following|sponsored|paid partnership).*$", RegexOption.IGNORE_CASE), "")
            .replace(Regex("\\s+verified$", RegexOption.IGNORE_CASE), "")
            .trim()
        // Check collab format ("user1 and user2" / "user1 and 2 others")
        if (COLLAB_USERNAME_REGEX.matches(s)) {
            return s.lowercase(Locale.US)
        }
        // Take first token if extra accessibility suffix exists (e.g. "virat.kohli Verified account")
        val firstToken = s.split(Regex("\\s+")).firstOrNull()?.trim() ?: return ""
        return if (isValidUsername(firstToken)) firstToken.lowercase(Locale.US) else ""
    }

    private fun isValidUsername(token: String): Boolean {
        if (token.length !in 2..30) return false
        if (!USERNAME_REGEX.matches(token)) return false
        val lower = token.lowercase(Locale.US)
        if (lower in STATIC_UI_WORDS) return false
        if (COUNT_NUMBER_REGEX.matches(lower)) return false
        if (lower.all { it == '.' || it == '_' || it.isDigit() }) return false
        return true
    }

    private fun extractUsernameFromContentDesc(desc: String): String {
        val trimmed = desc.trim()
        if (trimmed.length < 4 || trimmed.length > 120) return ""

        val patterns = listOf(
            Regex("^(?:profile picture of|profile photo of|reel by|clip by|video by|post by|follow|following)\\s+@?([a-zA-Z0-9._]{2,30})(?:[.,!\\s].*)?$", RegexOption.IGNORE_CASE),
            Regex("^@?([a-zA-Z0-9._]{2,30})(?:'s|’s)\\s+(?:profile picture|profile photo|profile|reel)\\b.*$", RegexOption.IGNORE_CASE),
            Regex("^(?:go to|view)\\s+@?([a-zA-Z0-9._]{2,30})(?:'s|’s)\\s+profile.*$", RegexOption.IGNORE_CASE)
        )
        for (regex in patterns) {
            val match = regex.find(trimmed)
            val group = match?.groupValues?.getOrNull(1)?.trim() ?: continue
            if (isValidUsername(group)) {
                return group.lowercase(Locale.US)
            }
        }
        return ""
    }

    private fun extractActiveReelInfo(root: AccessibilityNodeInfo): ActiveReelInfo? {
        try {
            val screenMetrics = resources.displayMetrics
            val screenWidth = screenMetrics.widthPixels
            val screenHeight = screenMetrics.heightPixels

            var hasModalSheet = false
            var hasVideoContainer = false
            var isVideoContainerFullScreen = false

            var p1Username = ""
            var p1Top = -1
            var p2Username = ""
            var p2Top = -1
            var p2IsFullScreen = false
            var p3Username = ""
            var p3Top = -1

            var captionSnippet = ""
            var audioSnippet = ""

            val deque = ArrayDeque<AccessibilityNodeInfo>()
            deque.add(root)
            var visited = 0
            val bounds = Rect()

            while (deque.isNotEmpty() && visited < 450) {
                val node = deque.removeFirst()
                visited++

                node.getBoundsInScreen(bounds)

                // Skip subtrees that are completely off-screen (preloaded prev/next reels, hidden tabs)
                if (bounds.width() > 0 && bounds.height() > 0) {
                    if (bounds.bottom <= 0 || bounds.top >= screenHeight ||
                        bounds.right <= 0 || bounds.left >= screenWidth) {
                        continue
                    }
                }

                if (node.isVisibleToUser && bounds.width() > 0 && bounds.height() > 0) {
                    val viewId = node.viewIdResourceName?.lowercase() ?: ""
                    val className = node.className?.toString()?.lowercase() ?: ""
                    val text = node.text?.toString()?.trim() ?: ""
                    val desc = node.contentDescription?.toString()?.trim() ?: ""
                    val lowerText = text.lowercase(Locale.US)
                    val lowerDesc = desc.lowercase(Locale.US)

                    // 1. Detect Comments / Share / Bottom sheet overlay (Reel NOT 100% on screen)
                    if (viewId.contains("comment_composer") ||
                        viewId.contains("comments_sheet") ||
                        viewId.contains("layout_comment_thread") ||
                        viewId.contains("direct_share_sheet") ||
                        viewId.contains("reshare_sheet") ||
                        viewId.contains("clips_comment") ||
                        (className.contains("edittext") &&
                            (lowerText.contains("comment") || lowerDesc.contains("comment") ||
                             lowerText.contains("search") || lowerDesc.contains("search"))) ||
                        ((lowerText == "comments" || lowerDesc == "comments") &&
                            bounds.top > screenHeight * 0.12 && bounds.top < screenHeight * 0.65)) {
                        hasModalSheet = true
                    }

                    // 2. Check active Reels video/media container coverage (100% settled check)
                    if (viewId.contains("clips_video_container") ||
                        viewId.contains("clips_media_component") ||
                        viewId.contains("clips_viewer_video") ||
                        viewId.contains("media_container") ||
                        viewId.contains("video_view")) {
                        val visibleTop = maxOf(0, bounds.top)
                        val visibleBottom = minOf(screenHeight, bounds.bottom)
                        val visibleHeight = visibleBottom - visibleTop
                        if (visibleHeight > screenHeight * 0.25) {
                            hasVideoContainer = true
                            val nearFullCoverage = visibleHeight >= (screenHeight * 0.72).toInt() &&
                                bounds.top <= (screenHeight * 0.16).toInt() &&
                                bounds.bottom >= (screenHeight * 0.78).toInt()
                            if (nearFullCoverage) {
                                isVideoContainerFullScreen = true
                            }
                        }
                    }

                    // 2b. Full-screen video node contentDescription (e.g. "Reel by <username>")
                    if (p2Username.isEmpty() && desc.isNotBlank() &&
                        bounds.top <= (screenHeight * 0.16).toInt() &&
                        bounds.bottom >= (screenHeight * 0.78).toInt()) {
                        val parsed = extractUsernameFromContentDesc(desc)
                        if (parsed.isNotEmpty()) {
                            p2Username = parsed
                            p2Top = bounds.top
                            p2IsFullScreen = true
                        }
                    }

                    // 3. Only extract username/caption from nodes strictly inside viewport (ignore top bar & bottom nav)
                    val isInsideViewport = bounds.left >= -12 &&
                        bounds.right <= screenWidth + 12 &&
                        bounds.top >= (screenHeight * 0.40).toInt() &&
                        bounds.bottom <= (screenHeight * 0.94).toInt()

                    if (isInsideViewport) {
                        val isBottomLeftZone = bounds.left < (screenWidth * 0.68).toInt() &&
                            bounds.top >= (screenHeight * 0.44).toInt() &&
                            bounds.bottom <= (screenHeight * 0.93).toInt()

                        // Priority 1: View ID explicitly identifies Reels author username
                        if (p1Username.isEmpty() && isBottomLeftZone &&
                            (viewId.contains("clips_author_username") ||
                             viewId.contains("author_username") ||
                             viewId.contains("reel_username") ||
                             viewId.contains("owner_username") ||
                             viewId.contains("profile_name") ||
                             viewId.contains("username") ||
                             viewId.contains("clips_author_info"))) {
                            val candidate = cleanUsernameCandidate(text.ifBlank { desc })
                            if (candidate.isNotEmpty()) {
                                p1Username = candidate
                                p1Top = bounds.top
                            }
                        }

                        // Priority 2: Accessibility ContentDescription ("Profile picture of X", "Reel by X", "Follow X")
                        if (p2Username.isEmpty() && desc.isNotBlank()) {
                            val parsed = extractUsernameFromContentDesc(desc)
                            if (parsed.isNotEmpty()) {
                                p2Username = parsed
                                p2Top = bounds.top
                                p2IsFullScreen = false
                            }
                        }

                        // Priority 3: Bottom-left TextView/Button matching Instagram username format
                        if (p3Username.isEmpty() && isBottomLeftZone &&
                            bounds.left < (screenWidth * 0.55).toInt() &&
                            bounds.right < (screenWidth * 0.84).toInt() &&
                            text.isNotBlank() && text.length in 2..45 &&
                            !viewId.contains("caption") &&
                            !viewId.contains("music") &&
                            !viewId.contains("audio") &&
                            !viewId.contains("like") &&
                            !viewId.contains("comment") &&
                            !viewId.contains("share")) {
                            val candidate = cleanUsernameCandidate(text)
                            if (candidate.isNotEmpty()) {
                                p3Username = candidate
                                p3Top = bounds.top
                            }
                        }

                        // Secondary key: Caption & Audio (used to distinguish multiple reels by the SAME creator)
                        if (isBottomLeftZone) {
                            if (captionSnippet.isEmpty() &&
                                (viewId.contains("caption") || viewId.contains("description"))) {
                                val cap = text.ifBlank { desc }.trim()
                                if (cap.length >= 2) {
                                    captionSnippet = cap.take(50)
                                }
                            }
                            if (audioSnippet.isEmpty() &&
                                (viewId.contains("audio") || viewId.contains("music") || viewId.contains("sound") ||
                                 lowerDesc.contains("original audio") || lowerText.contains("original audio"))) {
                                val aud = text.ifBlank { desc }.trim()
                                val audLower = aud.lowercase(Locale.US)
                                if (aud.length >= 3 &&
                                    !audLower.contains("muted") &&
                                    !audLower.contains("unmute") &&
                                    audLower != "audio") {
                                    audioSnippet = aud.take(40)
                                }
                            }
                        }
                    }
                }

                for (i in 0 until node.childCount) {
                    node.getChild(i)?.let { deque.add(it) }
                }
            }

            val chosenUsername: String
            val chosenTop: Int
            var chosenIsFullScreen = false
            when {
                p1Username.isNotEmpty() -> {
                    chosenUsername = p1Username
                    chosenTop = p1Top
                }
                p2Username.isNotEmpty() -> {
                    chosenUsername = p2Username
                    chosenTop = p2Top
                    chosenIsFullScreen = p2IsFullScreen
                }
                p3Username.isNotEmpty() -> {
                    chosenUsername = p3Username
                    chosenTop = p3Top
                }
                else -> {
                    chosenUsername = ""
                    chosenTop = -1
                }
            }

            // Reel page is 100% settled on screen when:
            // - No Comments/Share sheet is covering it
            // - Video container (if exposed) covers the full viewport
            // - Username sits in its normal settled bottom-left zone (or full-screen Reel container)
            val usernameInSettledZone = chosenIsFullScreen ||
                chosenTop in (screenHeight * 0.42).toInt()..(screenHeight * 0.93).toInt()
            val containerSettled = !hasVideoContainer || isVideoContainerFullScreen
            val is100PercentVisible = !hasModalSheet && containerSettled && (chosenUsername.isEmpty() || usernameInSettledZone)

            // FIX (same creator's next reel not counted): the audio of a creator's reels is
            // usually the same ("Original audio - <creator>"), so creator + audio looked like
            // the SAME reel and their next reel was skipped. Only the caption tells two reels
            // of one creator apart; the audio is used only when no username is visible at all.
            val secondaryKey = captionSnippet
            val fallbackKey = listOf(captionSnippet, audioSnippet)
                .filter { it.isNotBlank() }
                .joinToString("|")

            return ActiveReelInfo(
                username = chosenUsername,
                secondaryKey = secondaryKey,
                fallbackKey = fallbackKey,
                usernameBoundsTop = chosenTop,
                is100PercentVisible = is100PercentVisible
            )
        } catch (_: Exception) {
            return null
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Synchronized Counting Logic (Instagram)
    // ─────────────────────────────────────────────────────────────────────────
    private fun cancelPendingCount() {
        pendingCountRunnable?.let {
            main.removeCallbacks(it)
            pendingCountRunnable = null
        }
        synchronized(countLock) {
            pendingTargetUsername = ""
            pendingTargetSecondary = ""
            pendingTargetScrollGen = -1L
        }
    }

    /**
     * Identity of a reel: the creator username. FIX: if Instagram doesn't expose the
     * username, fall back to caption/audio instead of never counting the reel.
     */
    private fun baseIdentityOf(info: ActiveReelInfo): String = when {
        info.username.isNotBlank() -> info.username
        info.fallbackKey.isNotBlank() -> "~" + info.fallbackKey
        else -> ""
    }

    private fun evaluateActiveReel(root: AccessibilityNodeInfo) {
        val now = System.currentTimeMillis()
        val info = extractActiveReelInfo(root) ?: return
        val screenHeight = resources.displayMetrics.heightPixels

        // While the swipe animation is still running, just remember large movements & wait
        val isStillScrolling: Boolean
        synchronized(countLock) {
            isStillScrolling = (now - lastScrollEventTime) < SCROLL_QUIET_MS
            if (isStillScrolling && info.usernameBoundsTop > 0 && preScrollUsernameTop > 0) {
                if (Math.abs(info.usernameBoundsTop - preScrollUsernameTop) > (screenHeight * 0.14).toInt()) {
                    didSignificantVerticalMove = true
                }
            }
        }
        if (isStillScrolling) return

        // Reel page must be fully on screen (no comments sheet etc.)
        if (!info.is100PercentVisible) {
            cancelPendingCount()
            return
        }

        val baseIdentity = baseIdentityOf(info)
        val targetIdentity: String
        val targetScrollGen: Long
        synchronized(countLock) {
            syncCountWithStorage(forceReload = false)

            val hasNewScroll = scrollGeneration != lastCountedScrollGen
            val pageMoved = if (hasDeltaInfo) {
                Math.abs(netScrollDy) >= (screenHeight * 0.35).toInt()
            } else {
                didSignificantVerticalMove
            }

            // FIX: coming back to the SAME reel (after comments, another app, notification
            // shade...) must not count it again.
            if (!hasCountedActiveReel && lastCommitTime > 0L) {
                val sameAsLast = baseIdentity.isNotEmpty() && baseIdentity == currentCountedUsername &&
                    (now - lastCommitTime) < REENTRY_DEDUPE_MS
                val unknownButJustCounted = baseIdentity.isEmpty() && (now - lastCommitTime) < 60_000L
                if ((sameAsLast || unknownButJustCounted) && !(hasNewScroll && pageMoved)) {
                    hasCountedActiveReel = true
                    lastCountedScrollGen = scrollGeneration
                    netScrollDy = 0
                    hasDeltaInfo = false
                    didSignificantVerticalMove = false
                    return
                }
            }

            val identity = when {
                baseIdentity.isNotEmpty() -> baseIdentity
                !hasCountedActiveReel || (hasNewScroll && pageMoved) -> "#g$scrollGeneration"
                else -> return
            }

            val isFirstReel = !hasCountedActiveReel
            val isIdentityChanged = identity != currentCountedUsername

            // Same creator's NEXT reel: a real page move, a new pager index or new caption/audio.
            // FIX: earlier a swipe that bounced back to the same reel was counted again.
            val pagerIndexChanged = lastPagerIndex >= 0 && lastCountedPagerIndex >= 0 &&
                lastPagerIndex != lastCountedPagerIndex
            val secondaryKnown = info.secondaryKey.isNotBlank() && currentCountedSecondary.isNotBlank()
            val secondaryChanged = secondaryKnown && info.secondaryKey != currentCountedSecondary
            val isSameCreatorNewReel = hasCountedActiveReel &&
                !isIdentityChanged &&
                hasNewScroll &&
                (pagerIndexChanged || secondaryChanged || (pageMoved && !(secondaryKnown && !secondaryChanged)))

            if (!isFirstReel && !isIdentityChanged && !isSameCreatorNewReel) {
                // Same reel. Consume this scroll so it can't be counted later by mistake.
                if (hasNewScroll) {
                    lastCountedScrollGen = scrollGeneration
                    netScrollDy = 0
                    hasDeltaInfo = false
                    didSignificantVerticalMove = false
                }
                if (info.usernameBoundsTop > 0) {
                    preScrollUsernameTop = info.usernameBoundsTop
                }
                return
            }

            // Dwell timer already running for this exact reel: let it finish
            if (pendingCountRunnable != null &&
                pendingTargetUsername == identity &&
                pendingTargetScrollGen == scrollGeneration) {
                return
            }

            pendingTargetUsername = identity
            pendingTargetSecondary = info.secondaryKey
            pendingTargetScrollGen = scrollGeneration
            targetIdentity = identity
            targetScrollGen = scrollGeneration
        }

        pendingCountRunnable?.let { main.removeCallbacks(it) }

        val runnable = Runnable {
            pendingCountRunnable = null
            try {
                val liveRoot = appRoot() ?: return@Runnable
                if (liveRoot.packageName?.toString() != INSTAGRAM_PACKAGE) return@Runnable
                if (!isInstagramReelsScreen(liveRoot)) return@Runnable

                val checkNow = System.currentTimeMillis()
                synchronized(countLock) {
                    if (scrollGeneration != targetScrollGen) return@Runnable
                    if (checkNow - lastScrollEventTime < SCROLL_QUIET_MS) return@Runnable
                    if (pendingTargetUsername != targetIdentity) return@Runnable
                }

                val liveInfo = extractActiveReelInfo(liveRoot) ?: return@Runnable
                if (!liveInfo.is100PercentVisible) return@Runnable
                if (!targetIdentity.startsWith("#g") && baseIdentityOf(liveInfo) != targetIdentity) return@Runnable
                if (currentLock().locked) return@Runnable

                commitReelCount(liveInfo, targetIdentity, targetScrollGen)
            } catch (_: Exception) {}
        }
        pendingCountRunnable = runnable
        main.postDelayed(runnable, REEL_SETTLE_DELAY_MS)
    }

    private fun syncCountWithStorage(forceReload: Boolean = false) {
        synchronized(countLock) {
            val prefs = BrainPalStore.prefs(this)
            val todayStr = BrainPalStore.today()

            if (lastCountDate != todayStr) {
                val savedDate = prefs.getString("flutter.last_reel_date", "")
                if (savedDate != todayStr) {
                    cachedTodayCount = 0
                    resetReelTrackingStateLocked()
                    prefs.edit()
                        .putLong("flutter.reels_count_today", 0L)
                        .putLong("flutter.today_reels", 0L)
                        .putString("flutter.last_reel_date", todayStr)
                        .putLong("flutter.reels_seconds_today", 0L)
                        .commit()
                } else {
                    cachedTodayCount = maxOf(
                        getSafeInt(prefs, "flutter.reels_count_today"),
                        getSafeInt(prefs, "flutter.today_reels")
                    )
                }
                lastCountDate = todayStr
            } else if (cachedTodayCount < 0 || forceReload) {
                cachedTodayCount = maxOf(
                    getSafeInt(prefs, "flutter.reels_count_today"),
                    getSafeInt(prefs, "flutter.today_reels")
                )
            }
            currentTodayCount = cachedTodayCount
        }
    }

    /**
     * Key used to remember an Instagram reel for the day: creator + caption.
     * Empty when the caption is unknown (creator alone, or creator + their usual audio,
     * would block all their reels).
     */
    private fun seenKeyOf(info: ActiveReelInfo): String =
        if (info.secondaryKey.isBlank()) "" else info.username + "|" + info.secondaryKey

    private fun commitReelCount(info: ActiveReelInfo, identity: String, confirmedScrollGen: Long) {
        var newCount = -1
        val seenKey = seenKeyOf(info)
        synchronized(countLock) {
            syncCountWithStorage(forceReload = false)

            // Guard against double-commit if state already moved on
            if (scrollGeneration != confirmedScrollGen) return

            // FIX (re-count bug): scrolling back UP (swipe top -> bottom) to an older reel,
            // or coming back down to one already seen today, must not count again.
            val screenHeight = resources.displayMetrics.heightPixels
            val wentBackUp = (hasDeltaInfo && netScrollDy <= -(screenHeight * 0.35).toInt()) ||
                (lastPagerIndex >= 0 && maxCountedPagerIndex >= 0 && lastPagerIndex < maxCountedPagerIndex)
            val alreadySeen = SeenReels.isSeen(this, BrainPalStore.APP_INSTAGRAM, seenKey)

            hasCountedActiveReel = true
            currentCountedUsername = identity
            currentCountedSecondary = info.secondaryKey
            lastCountedScrollGen = confirmedScrollGen
            lastCountedPagerIndex = lastPagerIndex
            if (lastPagerIndex > maxCountedPagerIndex) maxCountedPagerIndex = lastPagerIndex
            didSignificantVerticalMove = false
            netScrollDy = 0
            hasDeltaInfo = false
            lastCommitTime = System.currentTimeMillis()
            if (info.usernameBoundsTop > 0) {
                preScrollUsernameTop = info.usernameBoundsTop
            }
            pendingTargetUsername = ""
            pendingTargetSecondary = ""
            pendingTargetScrollGen = -1L

            if (wentBackUp || alreadySeen) {
                // Known reel: it becomes the "current" reel, but the count stays the same.
                Log.d(TAG, "Instagram reel NOT counted (back=$wentBackUp seen=$alreadySeen): $identity")
                return
            }
            newCount = recordReelLocked(BrainPalStore.APP_INSTAGRAM)
            SeenReels.markSeen(this, BrainPalStore.APP_INSTAGRAM, seenKey)
        }
        Log.d(TAG, "Instagram reel counted: $identity -> $newCount")
        afterReelRecorded(newCount, BrainPalStore.APP_INSTAGRAM)
    }

    /** Short counted by ShortsAppTracker (YouTube, Facebook, Snapchat, TikTok). */
    private fun commitGenericReel(appKey: String) {
        try {
            if (currentLock().locked) return
            val newCount: Int
            synchronized(countLock) {
                syncCountWithStorage(forceReload = false)
                newCount = recordReelLocked(appKey)
            }
            Log.d(TAG, "$appKey short counted -> $newCount")
            afterReelRecorded(newCount, appKey)
        } catch (_: Exception) {}
    }

    /** Writes one reel to storage (total, hourly, daily, per-app). Call inside countLock. */
    private fun recordReelLocked(appKey: String): Int {
        cachedTodayCount = maxOf(0, cachedTodayCount) + 1
        val newCount = cachedTodayCount
        currentTodayCount = newCount

        val hour = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
        val hourKey = "flutter.reels_hour_${lastCountDate}_${hour}"
        val appDayKey = "flutter.reels_app_${lastCountDate}_$appKey"
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val hourCount = getSafeInt(prefs, hourKey) + 1
        val appCount = getSafeInt(prefs, appDayKey) + 1

        prefs.edit()
            .putLong("flutter.reels_count_today", newCount.toLong())
            .putLong("flutter.today_reels", newCount.toLong())
            .putString("flutter.last_reel_date", lastCountDate)
            .putLong(hourKey, hourCount.toLong())
            .putLong(appDayKey, appCount.toLong())
            .putLong("flutter.reels_daily_$lastCountDate", newCount.toLong())
            .commit()
        return newCount
    }

    private fun afterReelRecorded(newCount: Int, appKey: String) {
        LockManager.onReelCounted(this, newCount)
        LimitNotifier.onReelCounted(this, newCount)
        BackendSync.maybeSync(this)
        main.post {
            updatePillDisplay(newCount, animate = true)
            try { nudges.onReelCounted(appKey, newCount) } catch (_: Throwable) {}
            try {
                onReelCountUpdated?.invoke(newCount)
            } catch (_: Throwable) {}
            ReelsWidgetProvider.refresh(this)
            recheckLockNow()
        }
    }

    /** Show the lock screen immediately if the user is on reels and a lock just started. */
    fun recheckLockNow() {
        try {
            val root = appRoot() ?: return
            val pkg = root.packageName?.toString() ?: return
            if (!isTrackedPackage(pkg) || !isReelsScreenFor(pkg, root)) return
            if (currentLock().locked) {
                cancelPendingCount()
                shortsTracker.onShortsHidden()
                removePill()
                showLockOverlay()
                startWatchdog()
            } else {
                hideLockOverlay()
                updatePillDisplay(maxOf(0, cachedTodayCount), animate = false)
            }
            ReelsWidgetProvider.refresh(this)
        } catch (_: Exception) {}
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Floating pill
    // ─────────────────────────────────────────────────────────────────────────
    private fun overlayWindowType(): Int = when {
        // Accessibility overlays need no "Display over other apps" permission and are
        // not blocked by MIUI "pop-up" restrictions.
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1 ->
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY
        else -> @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    /** Pill look: 0 normal, 1 near the limit, 2 at/over the limit. */
    private fun pillState(count: Int): Int {
        val limit = BrainPalStore.dailyLimit(this)
        val left = LockManager.reelsLeftBeforeLock(this, count)
        return when {
            limit > 0 && count >= limit -> 2
            left in 1..5 || (limit > 0 && count >= limit * 0.8f) -> 1
            else -> 0
        }
    }

    /**
     * Bubble look (like the real app): brown circle with our mascot on top,
     * a cream count badge under it. Badge turns orange near the limit, red over it.
     */
    private fun applyPillColors(state: Int) {
        val circleBorder = when (state) {
            2 -> "#E2554A"
            1 -> "#E58A3A"
            else -> "#5A2E0A"
        }
        val (badgeBg, badgeBorder, text) = when (state) {
            2 -> Triple("#FFE2554A", "#8E1F17", "#FFFFFF")
            1 -> Triple("#FFFFB36B", "#7A3E12", "#3A1C06")
            else -> Triple("#FFFFF1D6", "#5A2E0A", "#4A2508")
        }
        pillBackground?.setStroke(dp(2).coerceAtLeast(3), Color.parseColor(circleBorder))
        pillBadgeBg?.setColor(Color.parseColor(badgeBg))
        pillBadgeBg?.setStroke(dp(2).coerceAtLeast(3), Color.parseColor(badgeBorder))
        pillText?.setTextColor(Color.parseColor(text))
    }

    private fun updatePillDisplay(count: Int, animate: Boolean = false) {
        val displayCount = if (count < 0) 0 else count
        val changed = displayCount != lastDisplayedPillCount
        lastDisplayedPillCount = displayCount
        pillText?.let { tv ->
            val targetText = displayCount.toString()
            if (tv.text?.toString() != targetText) {
                tv.text = targetText
            }
            applyPillColors(pillState(displayCount))
            pillMascot?.setMood(MascotArt.moodFor(displayCount, BrainPalStore.dailyLimit(this)))
            if (animate && changed) {
                try {
                    val bounce = overlayView ?: tv
                    bounce.animate().cancel()
                    bounce.animate()
                        .scaleX(1.15f)
                        .scaleY(1.15f)
                        .setDuration(75)
                        .withEndAction {
                            bounce.animate()
                                .scaleX(1.0f)
                                .scaleY(1.0f)
                                .setDuration(75)
                                .start()
                        }
                        .start()
                } catch (_: Exception) {}
            }
        }
    }

    private fun ensureOverlayVisible() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP_MR1 &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            removePill()
            return
        }
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("flutter.overlay_enabled", true) ||
            BrainPalStore.getLong(prefs, "flutter.pill_hidden_until", 0L) > System.currentTimeMillis()) {
            removePill()
            return
        }

        main.post {
            val root = appRoot()
            val activePkg = root?.packageName?.toString()
            if (activePkg != null && !isTrackedPackage(activePkg) && !isTransientSystemPackage(activePkg)) {
                removePill()
                return@post
            }
            if (isLockAttached) return@post

            syncCountWithStorage(forceReload = false)

            // FIX: rely on our own flag. isAttachedToWindow is false for one frame after
            // addView, which made the pill get re-created (flicker / time reset).
            if (isOverlayAttached && overlayView != null) {
                if (lastDisplayedPillCount != maxOf(0, cachedTodayCount)) {
                    updatePillDisplay(cachedTodayCount, animate = false)
                }
                return@post
            }

            tryAddOverlay()
        }
    }

    /** Screen Y (px) of the bubble's bottom edge, so cards open right under it. -1 = no bubble. */
    private fun bubbleBottomOnScreen(): Int {
        val v = overlayView ?: return -1
        if (!isOverlayAttached || v.height <= 0) return -1
        return try {
            val loc = IntArray(2)
            v.getLocationOnScreen(loc)
            loc[1] + v.height
        } catch (_: Exception) {
            -1
        }
    }

    /** Long-press on the pill: hide it for a while (counting continues). */
    private fun hidePillFor(ms: Long) {
        BrainPalStore.prefs(this).edit()
            .putLong("flutter.pill_hidden_until", System.currentTimeMillis() + ms).apply()
        removePill()
        try {
            android.widget.Toast.makeText(this, NativeTr.s(this@BrainPalAccessibilityService, "Counter hidden for 1 hour"), android.widget.Toast.LENGTH_SHORT).show()
        } catch (_: Exception) {}
    }

    /** Removes only the pill (tracking state is kept). */
    private fun removePill() {
        main.post {
            try {
                if (overlayView != null) {
                    try {
                        windowManager?.removeViewImmediate(overlayView)
                    } catch (_: Exception) {
                        try { windowManager?.removeView(overlayView) } catch (_: Exception) {}
                    }
                }
            } catch (_: Exception) {
            } finally {
                overlayView = null
                pillText = null
                pillBackground = null
                pillBadgeBg = null
                pillMascot = null
                isOverlayAttached = false
                lastDisplayedPillCount = -1
                consecutiveNonReelsChecks = 0
            }
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun tryAddOverlay() {
        try {
            val wm = windowManager ?: (getSystemService(Context.WINDOW_SERVICE) as? WindowManager).also { windowManager = it } ?: return

            val root = appRoot()
            val activePkg = root?.packageName?.toString()
            if (activePkg != null && !isTrackedPackage(activePkg) && !isTransientSystemPackage(activePkg)) {
                return
            }

            if (isOverlayAttached && overlayView != null) {
                updatePillDisplay(cachedTodayCount, animate = false)
                return
            }

            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
                overlayWindowType(),
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                x = savedX
                y = savedY
            }
            overlayParams = params

            // small | normal | large (Counter size in Profile)
            val size = BrainPalStore.getString(BrainPalStore.prefs(this), "flutter.pill_size", "normal")
            val scale = when (size) { "small" -> 0.8f; "large" -> 1.25f; else -> 1f }
            fun sp(v: Int) = (dp(v) * scale).toInt()

            // Round brown circle with the mascot inside (top) ...
            val circleSize = sp(64)
            val bg = GradientDrawable(
                GradientDrawable.Orientation.TL_BR,
                intArrayOf(Color.parseColor("#8A4A1C"), Color.parseColor("#5A2E0A"))
            ).apply {
                shape = GradientDrawable.OVAL
                setStroke(dp(2).coerceAtLeast(3), Color.parseColor("#5A2E0A"))
            }
            pillBackground = bg
            val displayCount = if (cachedTodayCount < 0) 0 else cachedTodayCount
            val mascot = MascotView(this).apply {
                setMood(MascotArt.moodFor(displayCount, BrainPalStore.dailyLimit(this@BrainPalAccessibilityService)))
            }
            val circle = FrameLayout(this).apply {
                background = bg
                elevation = dp(6).toFloat()
                addView(mascot, FrameLayout.LayoutParams(sp(46), sp(40), Gravity.CENTER))
            }

            // ... and the cream count badge overlapping its bottom edge.
            val badgeBg = GradientDrawable().apply {
                cornerRadius = dp(40).toFloat()
                setColor(Color.parseColor("#FFFFF1D6"))
                setStroke(dp(2).coerceAtLeast(3), Color.parseColor("#5A2E0A"))
            }
            pillBadgeBg = badgeBg
            val tv = TextView(this).apply {
                text = displayCount.toString()
                textSize = 19f * scale
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                includeFontPadding = false
                gravity = Gravity.CENTER
                minWidth = sp(44)
                setPadding(sp(10), sp(4), sp(10), sp(4))
                background = badgeBg
                elevation = dp(8).toFloat()
            }
            lastDisplayedPillCount = displayCount
            pillText = tv
            pillMascot = mascot

            val badgeOverlap = sp(14)
            val pill = FrameLayout(this).apply {
                clipChildren = false
                clipToPadding = false
                setPadding(sp(4), sp(2), sp(4), sp(4))
                addView(circle, FrameLayout.LayoutParams(circleSize, circleSize, Gravity.TOP or Gravity.CENTER_HORIZONTAL))
                addView(tv, FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                    Gravity.TOP or Gravity.CENTER_HORIZONTAL
                ).apply { topMargin = circleSize - badgeOverlap })
            }
            updatePillDisplay(displayCount, animate = false)

            var ix = 0; var iy = 0; var tx = 0f; var ty = 0f; var dragging = false
            var longPressed = false
            val longPress = Runnable {
                if (!dragging) {
                    longPressed = true
                    hidePillFor(60 * 60_000L)
                }
            }
            pill.setOnTouchListener { _, e ->
                try {
                    val p = overlayParams ?: return@setOnTouchListener false
                    when (e.action) {
                        MotionEvent.ACTION_DOWN -> {
                            ix = p.x; iy = p.y; tx = e.rawX; ty = e.rawY; dragging = false; longPressed = false
                            main.postDelayed(longPress, 700L)
                            true
                        }
                        MotionEvent.ACTION_MOVE -> {
                            if (Math.abs(e.rawX - tx) > 8 || Math.abs(e.rawY - ty) > 8) {
                                dragging = true
                                main.removeCallbacks(longPress)
                                p.x = ix + (e.rawX - tx).toInt()
                                p.y = iy + (e.rawY - ty).toInt()
                                savedX = p.x; savedY = p.y
                                try { wm.updateViewLayout(overlayView, p) } catch (_: Exception) {}
                            }
                            true
                        }
                        MotionEvent.ACTION_UP -> {
                            main.removeCallbacks(longPress)
                            if (!dragging && !longPressed) {
                                try {
                                    packageManager.getLaunchIntentForPackage(packageName)?.let {
                                        it.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                                        startActivity(it)
                                    }
                                } catch (_: Exception) {}
                            }
                            true
                        }
                        else -> false
                    }
                } catch (_: Exception) { false }
            }

            overlayView = pill
            wm.addView(pill, params)
            if (shadeOpen) pill.visibility = View.INVISIBLE // notification shade is down
            isOverlayAttached = true

            startWatchdog()
        } catch (t: Throwable) {
            isOverlayAttached = false
            overlayView = null
            pillText = null
            pillBackground = null
            pillBadgeBg = null
            pillMascot = null
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Full-screen lock overlay ("Reels are locked")
    // ─────────────────────────────────────────────────────────────────────────
    private val lockTicker = object : Runnable {
        override fun run() {
            if (!isLockAttached) return
            updateLockTexts()
            if (isLockAttached) main.postDelayed(this, 1000L)
        }
    }

    private fun makeButton(label: String, filled: Boolean, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(15), dp(20), dp(15))
            setTextColor(if (filled) Color.parseColor("#2B1600") else Color.parseColor("#FFB367"))
            background = GradientDrawable().apply {
                cornerRadius = dp(28).toFloat()
                if (filled) {
                    setColor(Color.parseColor("#FFB367"))
                } else {
                    setColor(Color.TRANSPARENT)
                    setStroke(dp(2), Color.parseColor("#FFB367"))
                }
            }
            isClickable = true
            setOnClickListener { onClick() }
        }
    }

    private fun showLockOverlay() {
        main.post {
            try {
                if (isLockAttached && lockView != null) {
                    updateLockTexts()
                    return@post
                }
                val wm = windowManager ?: (getSystemService(Context.WINDOW_SERVICE) as? WindowManager).also { windowManager = it } ?: return@post

                val params = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.MATCH_PARENT,
                    overlayWindowType(),
                    // NOT_FOCUSABLE keeps the reels app as the "active window" so our
                    // watchdog still knows where the user is. The view itself eats touches.
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                    PixelFormat.TRANSLUCENT
                ).apply { gravity = Gravity.CENTER }

                val rootView = FrameLayout(this).apply {
                    setBackgroundColor(Color.parseColor("#F50A0907"))
                    isClickable = true
                    isFocusable = false
                }

                val column = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dp(28), 0, dp(28), 0)
                }

                val face = MascotView(this).apply { setMood(MascotArt.PANIC) }
                val title = TextView(this).apply {
                    textSize = 26f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.parseColor("#FCFFFA"))
                    gravity = Gravity.CENTER
                }
                val subtitle = TextView(this).apply {
                    textSize = 15f
                    setTextColor(Color.parseColor("#A8A69E"))
                    gravity = Gravity.CENTER
                    setLineSpacing(0f, 1.2f)
                }
                val timer = TextView(this).apply {
                    textSize = 44f
                    typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
                    setTextColor(Color.parseColor("#FFB367"))
                    gravity = Gravity.CENTER
                }
                val exitButton = makeButton(NativeTr.s(this@BrainPalAccessibilityService, "Exit Reels"), true) { exitReels() }
                val challengeButton = makeButton(NativeTr.s(this@BrainPalAccessibilityService, "Unlock with a challenge"), false) { openChallenge() }

                fun lp(top: Int): LinearLayout.LayoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply { topMargin = dp(top) }

                column.addView(face, LinearLayout.LayoutParams(dp(130), dp(110)).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                })
                column.addView(title, lp(12))
                column.addView(subtitle, lp(10))
                column.addView(timer, lp(24))
                column.addView(exitButton, lp(36))
                column.addView(challengeButton, lp(12))

                rootView.addView(
                    column,
                    FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        Gravity.CENTER
                    )
                )

                lockTitleText = title
                lockSubtitleText = subtitle
                lockTimerText = timer
                lockChallengeButton = challengeButton
                lockMascot = face

                wm.addView(rootView, params)
                lockView = rootView
                isLockAttached = true
                updateLockTexts()
                main.removeCallbacks(lockTicker)
                main.postDelayed(lockTicker, 1000L)
                startWatchdog()
            } catch (t: Throwable) {
                Log.e(TAG, "lock overlay failed", t)
                isLockAttached = false
                lockView = null
            }
        }
    }

    private fun formatRemaining(ms: Long): String {
        val total = (ms / 1000).coerceAtLeast(0)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
        else String.format(Locale.US, "%02d:%02d", m, s)
    }

    private fun updateLockTexts() {
        if (!isLockAttached) return
        val state = currentLock()
        if (!state.locked) {
            hideLockOverlay()
            return
        }
        val count = maxOf(0, cachedTodayCount)
        val (title, subtitle) = when (state.kind) {
            LockManager.KIND_COOLDOWN -> Pair(
                NativeTr.s(this@BrainPalAccessibilityService, "Cooldown time ⏳"),
                NativeTr.s(this@BrainPalAccessibilityService, "Take a short break.\nReels unlock when the timer ends.")
            )
            LockManager.KIND_NIGHT -> Pair(
                NativeTr.s(this@BrainPalAccessibilityService, "Night lock is on 🌙"),
                NativeTr.s(this@BrainPalAccessibilityService, "Sleep beats one more reel.\nReels open again in the morning.")
            )
            LockManager.KIND_MANUAL -> Pair(
                NativeTr.s(this@BrainPalAccessibilityService, "Reels are locked 🔒"),
                NativeTr.s(this@BrainPalAccessibilityService, "You chose to take a break.\nReels open when the timer ends.")
            )
            LockManager.KIND_SCHEDULE -> Pair(
                NativeTr.s(this@BrainPalAccessibilityService, "Scheduled lock 📅"),
                NativeTr.s(this@BrainPalAccessibilityService, "Your lock schedule is on right now.\nReels open when it ends.")
            )
            else -> Pair(
                NativeTr.s(this@BrainPalAccessibilityService, "Daily limit reached"),
                NativeTr.s(this@BrainPalAccessibilityService, "You watched {0} reels today.\nReels open again at midnight.", count)
            )
        }
        lockMascot?.setMood(
            when (state.kind) {
                LockManager.KIND_MANUAL, LockManager.KIND_SCHEDULE -> MascotArt.OKAY
                LockManager.KIND_NIGHT, LockManager.KIND_COOLDOWN -> MascotArt.TIRED
                else -> MascotArt.PANIC
            }
        )
        lockTitleText?.text = title
        lockSubtitleText?.text = subtitle
        lockTimerText?.text = formatRemaining(state.untilMs - System.currentTimeMillis())
        lockChallengeButton?.visibility = if (state.allowChallenge) View.VISIBLE else View.GONE
    }

    private fun hideLockOverlay() {
        if (!isLockAttached && lockView == null) return
        main.post {
            try {
                main.removeCallbacks(lockTicker)
                lockView?.let {
                    try {
                        windowManager?.removeViewImmediate(it)
                    } catch (_: Exception) {
                        try { windowManager?.removeView(it) } catch (_: Exception) {}
                    }
                }
            } catch (_: Exception) {
            } finally {
                lockView = null
                lockTitleText = null
                lockSubtitleText = null
                lockTimerText = null
                lockMascot = null
                lockChallengeButton = null
                isLockAttached = false
            }
        }
    }

    private fun exitReels() {
        try {
            performGlobalAction(GLOBAL_ACTION_BACK)
        } catch (_: Exception) {}
        main.postDelayed({
            try {
                val root = appRoot()
                val pkg = root?.packageName?.toString()
                if (pkg != null && isTrackedPackage(pkg) && isReelsScreenFor(pkg, root) && currentLock().locked) {
                    performGlobalAction(GLOBAL_ACTION_HOME)
                }
            } catch (_: Exception) {}
        }, 800L)
    }

    private fun openChallenge() {
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                putExtra(MainActivity.EXTRA_ROUTE, MainActivity.ROUTE_CHALLENGE)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            startActivity(intent)
        } catch (t: Throwable) {
            Log.e(TAG, "open challenge failed", t)
        }
        hideLockOverlay()
    }

    // ─────────────────────────────────────────────────────────────────────────
    override fun onInterrupt() {
        cancelPendingHide()
        removePill()
        hideLockOverlay()
    }

    override fun onDestroy() {
        try {
            if (isReceiverRegistered) {
                unregisterReceiver(screenOffReceiver)
                isReceiverRegistered = false
            }
        } catch (_: Exception) {}

        try { super.onDestroy() } catch (_: Throwable) {}
        if (serviceInstance == this) {
            serviceInstance = null
        }
        isServiceRunning = false
        main.removeCallbacks(overlayWatchdog)
        main.removeCallbacks(lockTicker)
        cancelPendingHide()
        removePill()
        hideLockOverlay()
    }
}
