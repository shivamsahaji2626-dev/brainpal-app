package com.brainpal.app.brainpal

import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.ArrayDeque
import java.util.Locale

/**
 * Counts short videos in apps other than Instagram:
 * YouTube Shorts, Facebook Reels, Snapchat Spotlight and TikTok.
 *
 * Main rule (works even when the app sends no useful scroll events):
 *   We read the "fingerprint" of the short on screen (channel @handle + first words of
 *   the title). When the fingerprint changes and stays the same for ~0.6 s, that is a
 *   NEW short -> count 1. Coming back to the same short is not counted again.
 *
 * Fallback (only when an app shows no readable handle/title):
 *   the old scroll rule - count when the full-screen pager settles on a new page.
 *
 * Instagram keeps its own username based logic in BrainPalAccessibilityService.
 */
class ShortsAppTracker(
    private val screenHeightProvider: () -> Int,
    private val screenWidthProvider: () -> Int,
    private val onCount: (appKey: String) -> Unit
) {
    companion object {
        private const val TAG = "BrainPalShorts"
        private const val SETTLE_MS = 450L
        private const val ENTRY_DWELL_MS = 500L
        private const val SIGNATURE_DWELL_MS = 500L
        private const val SIGNATURE_EVERY_MS = 200L
        private const val REENTRY_GRACE_MS = 5_000L

        /**
         * IDs of the full-screen Shorts PLAYER only. Words like "shorts_shelf" or
         * "reel_like_button" are NOT here: the Shorts row on YouTube's Home page uses
         * similar names, and that made the pill show up on the Home page.
         */
        private val YOUTUBE_PLAYER_IDS = listOf(
            "reel_recycler", "reel_player_page_container", "reel_watch_player",
            "reel_watch_fragment", "shorts_player"
        )

        /** Button / tab labels that are never part of a short's title. */
        private val STOP_WORDS = setOf(
            "like", "dislike", "comments", "comment", "share", "remix", "subscribe", "subscribed",
            "shorts", "home", "search", "live", "sound", "more", "original sound", "subscriptions",
            "you", "create", "library", "notifications", "follow", "following", "send", "save",
            "reels", "spotlight", "for you", "friends", "inbox", "profile", "discover", "explore",
            "pause", "play", "mute", "unmute", "back", "more options", "menu", "view product"
        )

        /** When these are on screen a sheet (comments, description) is open: don't judge pages. */
        private val SHEET_MARKERS = setOf(
            "add a comment", "add a comment...", "add a comment…", "add a reply", "replies",
            "description", "top comments", "newest first"
        )

        private val HANDLE = Regex("^@[a-z0-9._\\-]{2,40}$")
        private val COUNT_LIKE = Regex("^[0-9.,]+\\s*[kmb]?( views| likes| comments)?$")
    }

    private val main = Handler(Looper.getMainLooper())

    private var activeApp: String? = null
    private var sessionActive = false
    private var lastSessionEndTime = 0L
    private var entryRunnable: Runnable? = null

    // Fingerprint tracking
    private var lastSig = ""            // fingerprint of the last counted short
    private var candidateSig = ""       // new fingerprint waiting to stay stable
    private var candidateSince = 0L
    private var lastSigCheck = 0L
    private var sigWorks = false        // this app shows readable fingerprints

    // Scroll fallback tracking
    private var lastCountedIndex = -1
    private var pendingIndex = -1
    private var netDeltaY = 0
    private var hasDeltaInfo = false
    private var settleRunnable: Runnable? = null

    // ── Screen detection ────────────────────────────────────────────────────
    fun isShortsScreen(appKey: String, root: AccessibilityNodeInfo?): Boolean {
        if (root == null) return false
        return try {
            when (appKey) {
                BrainPalStore.APP_YOUTUBE -> isYouTubeShorts(root)
                BrainPalStore.APP_FACEBOOK -> isFacebookReels(root)
                BrainPalStore.APP_SNAPCHAT -> isSnapchatSpotlight(root)
                BrainPalStore.APP_TIKTOK -> isTikTokFeed(root)
                else -> false
            }
        } catch (_: Exception) {
            false
        }
    }

    private inline fun walk(root: AccessibilityNodeInfo, maxNodes: Int, visit: (AccessibilityNodeInfo, Rect) -> Boolean) {
        val deque = ArrayDeque<AccessibilityNodeInfo>()
        deque.add(root)
        var visited = 0
        val bounds = Rect()
        while (deque.isNotEmpty() && visited < maxNodes) {
            val node = deque.removeFirst()
            visited++
            node.getBoundsInScreen(bounds)
            if (visit(node, bounds)) return
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { deque.add(it) }
            }
        }
    }

    private fun isYouTubeShorts(root: AccessibilityNodeInfo): Boolean {
        val h = screenHeightProvider()
        val w = screenWidthProvider()
        var found = false
        // Shorts = the Shorts player fills the screen. A Shorts row or a small preview
        // on the Home / Subscriptions / Search page is NOT Shorts, so the pill stays away.
        walk(root, 600) { node, b ->
            val id = node.viewIdResourceName?.lowercase(Locale.US) ?: ""
            if (id.isNotEmpty() && node.isVisibleToUser && YOUTUBE_PLAYER_IDS.any { id.contains(it) } &&
                b.height() >= h * 0.7 && b.width() >= w * 0.9 && b.top <= h * 0.15) {
                found = true
                return@walk true
            }
            false
        }
        return found
    }

    private fun isFacebookReels(root: AccessibilityNodeInfo): Boolean {
        val h = screenHeightProvider()
        var headerReels = false
        var fullScreenReel = false
        var bigNode = false
        walk(root, 300) { node, b ->
            if (node.isVisibleToUser) {
                if (b.height() >= h * 0.8) bigNode = true
                val text = node.text?.toString()?.trim()?.lowercase(Locale.US) ?: ""
                val desc = node.contentDescription?.toString()?.trim()?.lowercase(Locale.US) ?: ""
                val id = node.viewIdResourceName?.lowercase(Locale.US) ?: ""
                if (b.top < h * 0.18 && (text == "reels" || desc == "reels")) headerReels = true
                if (b.height() >= h * 0.75 &&
                    (id.contains("reel") || id.contains("clips") || desc.contains("reel"))) {
                    fullScreenReel = true
                }
            }
            headerReels && fullScreenReel
        }
        return fullScreenReel || (headerReels && bigNode)
    }

    private fun isSnapchatSpotlight(root: AccessibilityNodeInfo): Boolean {
        val h = screenHeightProvider()
        var found = false
        walk(root, 300) { node, b ->
            if (node.isVisibleToUser) {
                val text = node.text?.toString()?.trim()?.lowercase(Locale.US) ?: ""
                val desc = node.contentDescription?.toString()?.trim()?.lowercase(Locale.US) ?: ""
                val id = node.viewIdResourceName?.lowercase(Locale.US) ?: ""
                if (id.contains("spotlight") && b.height() > h * 0.5) found = true
                if ((text == "spotlight" || desc.startsWith("spotlight")) &&
                    (node.isSelected || b.top < h * 0.15)) found = true
            }
            found
        }
        return found
    }

    private fun isTikTokFeed(root: AccessibilityNodeInfo): Boolean {
        val h = screenHeightProvider()
        var bigPager = false
        var otherScreen = false
        walk(root, 260) { node, b ->
            if (node.isVisibleToUser) {
                val cls = node.className?.toString() ?: ""
                if (b.height() >= h * 0.7 && (cls.contains("ViewPager") || cls.contains("RecyclerView"))) {
                    bigPager = true
                }
                val text = node.text?.toString()?.trim()?.lowercase(Locale.US) ?: ""
                if (text == "edit profile" || text == "all activity") otherScreen = true
            }
            false
        }
        return bigPager && !otherScreen
    }

    // ── Fingerprint of the short on screen ──────────────────────────────────
    /**
     * Returns "" when nothing readable is found, null when a sheet (comments...) is open,
     * otherwise "@handle#first words of the title".
     */
    private fun pageSignature(root: AccessibilityNodeInfo): String? {
        val h = screenHeightProvider()
        var handle = ""
        var handleTop = -1
        var title = ""
        var titleTop = Int.MAX_VALUE
        var sheetOpen = false
        walk(root, 700) { node, b ->
            if (!node.isVisibleToUser || b.height() <= 0) return@walk false
            // Only nodes on screen: the previous / next short (above or below) is ignored.
            if (b.top < 0 || b.top >= h) return@walk false
            val raw = (node.text ?: node.contentDescription)?.toString()?.trim() ?: return@walk false
            if (raw.isEmpty()) return@walk false
            val t = raw.lowercase(Locale.US)
            if (t in SHEET_MARKERS && b.height() < h * 0.2) {
                sheetOpen = true
                return@walk true
            }
            if (b.top < h * 0.45) return@walk false // channel name and title sit in the lower part
            if (HANDLE.matches(t)) {
                // the channel handle of the short (the lowest one if several)
                if (b.top > handleTop) {
                    handle = t
                    handleTop = b.top
                }
            } else if (t.length in 6..300 && t !in STOP_WORDS && !COUNT_LIKE.matches(t) &&
                t.any { it.isLetter() } && b.height() < h * 0.25) {
                // title / caption: the top-most text line in the lower part
                if (b.top < titleTop) {
                    title = t
                    titleTop = b.top
                }
            }
            false
        }
        if (sheetOpen) return null
        val cleanTitle = title.filter { it.isLetterOrDigit() }.take(24)
        if (handle.isEmpty() && cleanTitle.length < 6) return ""
        return "$handle#$cleanTitle"
    }

    // ── Session lifecycle ───────────────────────────────────────────────────
    /** Called (repeatedly: every event + every 120 ms) while the shorts player is visible. */
    fun onShortsVisible(appKey: String, root: AccessibilityNodeInfo?) {
        if (activeApp != appKey) {
            reset()
            activeApp = appKey
        }
        val now = System.currentTimeMillis()
        val startingSession = !sessionActive
        sessionActive = true

        // 1. Fingerprint check (throttled)
        if (root != null && now - lastSigCheck >= SIGNATURE_EVERY_MS) {
            lastSigCheck = now
            val sig = try { pageSignature(root) } catch (_: Exception) { "" }
            if (sig == null) {
                candidateSig = "" // comments / description open: wait
            } else if (sig.isNotEmpty()) {
                if (!sigWorks) {
                    sigWorks = true
                    // fingerprints work here: the timer based entry count is not needed
                    entryRunnable?.let { main.removeCallbacks(it) }
                    entryRunnable = null
                }
                handleSignature(appKey, sig, now)
            }
        }

        // 2. Fallback entry count, only for apps without readable fingerprints
        if (startingSession && !sigWorks) {
            if (now - lastSessionEndTime < REENTRY_GRACE_MS) return
            entryRunnable?.let { main.removeCallbacks(it) }
            val r = Runnable {
                entryRunnable = null
                if (sessionActive && activeApp == appKey && !sigWorks) {
                    Log.d(TAG, "count entry $appKey")
                    onCount(appKey)
                }
            }
            entryRunnable = r
            main.postDelayed(r, ENTRY_DWELL_MS)
        }
    }

    private fun handleSignature(appKey: String, sig: String, now: Long) {
        if (sig == lastSig) {
            candidateSig = ""
            return
        }
        if (sig != candidateSig) {
            candidateSig = sig
            candidateSince = now
            return
        }
        if (now - candidateSince >= SIGNATURE_DWELL_MS) {
            Log.d(TAG, "count new short $appKey: $sig (was $lastSig)")
            lastSig = sig
            candidateSig = ""
            onCount(appKey)
            // keep the scroll fallback in sync
            netDeltaY = 0
            hasDeltaInfo = false
            if (pendingIndex >= 0) lastCountedIndex = pendingIndex
        }
    }

    /** Called when the user is in the app but not on the shorts player. */
    fun onShortsHidden() {
        if (sessionActive) lastSessionEndTime = System.currentTimeMillis()
        sessionActive = false
        candidateSig = ""
        entryRunnable?.let { main.removeCallbacks(it) }
        entryRunnable = null
        settleRunnable?.let { main.removeCallbacks(it) }
        settleRunnable = null
        netDeltaY = 0
        hasDeltaInfo = false
    }

    /** Left the app: forget everything (coming back later starts fresh). */
    fun reset() {
        onShortsHidden()
        activeApp = null
        lastSig = ""
        sigWorks = false
        lastCountedIndex = -1
        pendingIndex = -1
    }

    // ── Scroll fallback ─────────────────────────────────────────────────────
    fun onScrollEvent(appKey: String, event: AccessibilityEvent) {
        if (!sessionActive || activeApp != appKey) return
        val h = screenHeightProvider()
        val w = screenWidthProvider()

        val source = event.source
        if (source != null) {
            val b = Rect()
            source.getBoundsInScreen(b)
            if (b.height() in 1 until (h * 0.55).toInt()) return
            if (b.width() in 1 until (w * 0.6).toInt()) return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            if (event.scrollDeltaX != 0 && event.scrollDeltaY == 0) return
            if (event.scrollDeltaY != 0) {
                netDeltaY += event.scrollDeltaY
                hasDeltaInfo = true
            }
        }
        if (event.fromIndex >= 0) pendingIndex = event.fromIndex

        // Fingerprints handle this app: nothing else to do.
        if (sigWorks) return

        entryRunnable?.let {
            main.removeCallbacks(it)
            entryRunnable = null
            Log.d(TAG, "count entry (early swipe) $appKey")
            onCount(appKey)
        }

        settleRunnable?.let { main.removeCallbacks(it) }
        val r = Runnable {
            settleRunnable = null
            evaluateSettledPage(appKey, h)
        }
        settleRunnable = r
        main.postDelayed(r, SETTLE_MS)
    }

    private fun evaluateSettledPage(appKey: String, screenHeight: Int) {
        if (!sessionActive || activeApp != appKey || sigWorks) return
        // FIX: earlier an unchanged index vetoed the swipe. Some apps report the same
        // index for every page, so after the first swipe nothing was counted. Now any
        // ONE clear sign of a page move is enough.
        val indexKnown = pendingIndex >= 0 && lastCountedIndex >= 0
        val indexMoved = indexKnown && pendingIndex != lastCountedIndex
        val deltaMoved = hasDeltaInfo && Math.abs(netDeltaY) >= (screenHeight * 0.35).toInt()
        val movedToNewPage = indexMoved || deltaMoved || (!indexKnown && !hasDeltaInfo)
        if (movedToNewPage) {
            Log.d(TAG, "count swipe $appKey idx=$pendingIndex dy=$netDeltaY")
            onCount(appKey)
        }
        if (pendingIndex >= 0) lastCountedIndex = pendingIndex
        netDeltaY = 0
        hasDeltaInfo = false
    }
}
