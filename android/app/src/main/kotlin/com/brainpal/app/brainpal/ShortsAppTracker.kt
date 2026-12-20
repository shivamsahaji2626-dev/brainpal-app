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
 * Seen today: every counted fingerprint is remembered for the day ([isSeen] / [markSeen]),
 * so scrolling back up to an older short, or coming back down to one already seen,
 * does not count it again. In the scroll fallback, a move UP never counts.
 *
 * Instagram keeps its own username based logic in BrainPalAccessibilityService.
 */
class ShortsAppTracker(
    private val screenHeightProvider: () -> Int,
    private val screenWidthProvider: () -> Int,
    private val onCount: (appKey: String) -> Unit,
    private val isSeen: (appKey: String, key: String) -> Boolean = { _, _ -> false },
    private val markSeen: (appKey: String, key: String) -> Unit = { _, _ -> }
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
            "description", "top comments", "newest first",
            // Facebook comments sheet
            "write a comment", "write a comment...", "write a comment…", "most relevant",
            "टिप्पणी लिखें", "टिप्पणी लिखें..."
        )

        /** Snapchat chat screen: view IDs (same in every language) ... */
        private val SNAP_CHAT_IDS = listOf(
            "chat_input", "chat_message", "chat_fragment", "chat_list", "chat_recycler",
            "messaging", "input_bar", "friends_feed", "ff_list", "conversation"
        )
        /** ... and the hint / label of the chat typing box. */
        private val SNAP_CHAT_WORDS = listOf(
            "send a chat", "send a message", "type a message", "chat with", "चैट भेजें", "मैसेज भेजें"
        )

        /** Facebook Reels page title (English and Hindi phone language). */
        private val FB_REELS_WORDS = setOf("reels", "reel", "रील्स", "रील")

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
    private var latestSig = ""          // fingerprint read most recently (may not be confirmed yet)
    private var lastPageChangeTime = 0L // when a new page was last confirmed by fingerprint
    private var swipeStartTime = 0L     // first scroll event of the current swipe
    private var fbWatchdog: Runnable? = null
    private var sigWorks = false        // this app shows readable fingerprints

    // Scroll fallback tracking
    private var lastCountedIndex = -1
    private var maxCountedIndex = -1     // furthest page reached (going back up never counts)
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
                if (b.top < h * 0.18 && (text in FB_REELS_WORDS || desc in FB_REELS_WORDS)) headerReels = true
                if (b.height() >= h * 0.75 &&
                    (id.contains("reel") || id.contains("clips") || desc.contains("reel") || desc.contains("रील"))) {
                    fullScreenReel = true
                }
            }
            headerReels && fullScreenReel
        }
        return fullScreenReel || (headerReels && bigNode)
    }

    /**
     * Snapchat Spotlight = the full-screen Spotlight player is on screen AND no chat is open.
     *
     * FIX (chat bug): before, the word "Spotlight" anywhere (the bottom tab, a Spotlight
     * snap shared in a chat) was enough, and Snapchat keeps the Spotlight page alive
     * behind an open chat. So the pill showed in chats and new chat messages were
     * counted as new videos. Now:
     *  - any sign of a chat or typing box = NOT Spotlight (checked first, always wins)
     *  - the "spotlight" player must really fill the screen (not off to the side)
     *  - the Spotlight tab only counts when it is the SELECTED tab in the bottom bar
     *    and a full-screen video page is showing.
     */
    private fun isSnapchatSpotlight(root: AccessibilityNodeInfo): Boolean {
        val h = screenHeightProvider()
        val w = screenWidthProvider()
        var bigSpotlightPlayer = false
        var spotlightTabSelected = false
        var fullScreenPage = false
        var chatOpen = false
        walk(root, 500) { node, b ->
            if (!node.isVisibleToUser || b.height() <= 0) return@walk false
            val text = node.text?.toString()?.trim()?.lowercase(Locale.US) ?: ""
            val desc = node.contentDescription?.toString()?.trim()?.lowercase(Locale.US) ?: ""
            val hint = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) node.hintText?.toString() else null)
                ?.trim()?.lowercase(Locale.US) ?: ""
            val id = node.viewIdResourceName?.lowercase(Locale.US) ?: ""
            val cls = node.className?.toString() ?: ""
            val onScreen = b.left < w * 0.1 && b.right > w * 0.9

            // 1. Chat / messaging screens -> never Spotlight.
            if (SNAP_CHAT_IDS.any { id.contains(it) } ||
                SNAP_CHAT_WORDS.any { text.startsWith(it) || desc.startsWith(it) || hint.startsWith(it) } ||
                (cls.contains("EditText") && b.top > h * 0.5 && b.width() > w * 0.5)) {
                chatOpen = true
                return@walk true
            }

            // 2. The real Spotlight player, filling the screen.
            if (id.contains("spotlight") && onScreen && b.height() >= h * 0.7 && b.top <= h * 0.15) {
                bigSpotlightPlayer = true
            }
            // 3. Spotlight tab selected in the bottom navigation bar.
            if ((text == "spotlight" || desc.startsWith("spotlight")) && node.isSelected && b.top > h * 0.75) {
                spotlightTabSelected = true
            }
            // Some Snapchat versions don't mark the tab as selected but show a
            // "Spotlight" title at the very top of the Spotlight page.
            if (text == "spotlight" && b.top < h * 0.12 && b.height() < h * 0.1) {
                spotlightTabSelected = true
            }
            if (onScreen && b.height() >= h * 0.8 &&
                (cls.contains("ViewPager") || cls.contains("RecyclerView") || cls.contains("TextureView") ||
                    cls.contains("SurfaceView"))) {
                fullScreenPage = true
            }
            false
        }
        if (chatOpen) return false
        return bigSpotlightPlayer || (spotlightTabSelected && fullScreenPage)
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
    private fun pageSignature(root: AccessibilityNodeInfo, appKey: String = ""): String? {
        val h = screenHeightProvider()
        var handle = ""
        var handleTop = -1
        var title = ""
        var titleTop = Int.MAX_VALUE
        // Facebook: names have no "@handle", so the caption (lowest text line) is added too.
        val isFacebook = appKey == BrainPalStore.APP_FACEBOOK
        var caption = ""
        var captionTop = -1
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
                // Facebook caption: the lowest longer line. The moving music line
                // ("name · original audio") is skipped, it changes while it scrolls.
                if (isFacebook && t.length >= 12 && !t.contains('·') && b.top > captionTop) {
                    caption = t
                    captionTop = b.top
                }
            }
            false
        }
        if (sheetOpen) return null
        val cleanTitle = title.filter { it.isLetterOrDigit() }.take(24)
        if (handle.isEmpty() && cleanTitle.length < 6) return ""
        if (isFacebook && caption.isNotEmpty() && caption != title) {
            val cleanCaption = caption.filter { it.isLetterOrDigit() }.take(24)
            return "$handle#$cleanTitle#$cleanCaption"
        }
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
            val sig = try { pageSignature(root, appKey) } catch (_: Exception) { "" }
            if (sig == null) {
                candidateSig = "" // comments / description open: wait
            } else if (sig.isNotEmpty()) {
                latestSig = sig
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
            lastSig = sig
            lastPageChangeTime = now
            candidateSig = ""
            // FIX (re-count bug): a short already seen today (scrolled back up to it,
            // or came back down to it) becomes the current one but is NOT counted again.
            if (isSeen(appKey, sig)) {
                Log.d(TAG, "seen before, not counted $appKey: $sig")
            } else {
                Log.d(TAG, "count new short $appKey: $sig")
                onCount(appKey)
                markSeen(appKey, sig)
            }
            // keep the scroll fallback in sync
            netDeltaY = 0
            hasDeltaInfo = false
            if (pendingIndex >= 0) {
                lastCountedIndex = pendingIndex
                if (pendingIndex > maxCountedIndex) maxCountedIndex = pendingIndex
            }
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
        fbWatchdog?.let { main.removeCallbacks(it) }
        fbWatchdog = null
        swipeStartTime = 0L
        netDeltaY = 0
        hasDeltaInfo = false
    }

    /** Left the app: forget everything (coming back later starts fresh). */
    fun reset() {
        onShortsHidden()
        activeApp = null
        lastSig = ""
        latestSig = ""
        lastPageChangeTime = 0L
        sigWorks = false
        lastCountedIndex = -1
        maxCountedIndex = -1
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

        // Fingerprints handle this app: nothing else to do ...
        if (sigWorks) {
            // ... except on Facebook: its names have no "@handle", so the fingerprint can stay
            // the same for every reel and nothing was counted. If a clear swipe settles and no
            // new page was confirmed by fingerprint, count the swipe instead.
            if (appKey == BrainPalStore.APP_FACEBOOK) scheduleFacebookWatchdog(appKey, h)
            return
        }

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

    private fun scheduleFacebookWatchdog(appKey: String, screenHeight: Int) {
        val now = System.currentTimeMillis()
        if (fbWatchdog == null) swipeStartTime = now
        fbWatchdog?.let { main.removeCallbacks(it) }
        val r = Runnable {
            fbWatchdog = null
            val started = swipeStartTime
            swipeStartTime = 0L
            if (!sessionActive || activeApp != appKey) return@Runnable
            // The fingerprint already confirmed a new page for this swipe: done.
            if (lastPageChangeTime >= started) {
                netDeltaY = 0
                hasDeltaInfo = false
                return@Runnable
            }
            // A new fingerprint is on screen but not confirmed yet: confirm it now.
            if (latestSig.isNotEmpty() && latestSig != lastSig) {
                lastSig = latestSig
                lastPageChangeTime = System.currentTimeMillis()
                candidateSig = ""
                if (!isSeen(appKey, latestSig)) {
                    Log.d(TAG, "count new short (watchdog) $appKey: $latestSig")
                    onCount(appKey)
                    markSeen(appKey, latestSig)
                }
                netDeltaY = 0
                hasDeltaInfo = false
                if (pendingIndex >= 0) {
                    lastCountedIndex = pendingIndex
                    if (pendingIndex > maxCountedIndex) maxCountedIndex = pendingIndex
                }
                return@Runnable
            }
            // Fingerprint did not change at all: judge the swipe itself.
            evaluateSettledPage(appKey, screenHeight, force = true)
        }
        fbWatchdog = r
        main.postDelayed(r, SETTLE_MS + SIGNATURE_DWELL_MS + 300L)
    }

    private fun evaluateSettledPage(appKey: String, screenHeight: Int, force: Boolean = false) {
        if (!sessionActive || activeApp != appKey || (sigWorks && !force)) return
        // FIX: earlier an unchanged index vetoed the swipe. Some apps report the same
        // index for every page, so after the first swipe nothing was counted. Now any
        // ONE clear sign of a page move is enough.
        val indexKnown = pendingIndex >= 0 && lastCountedIndex >= 0
        val indexMoved = indexKnown && pendingIndex != lastCountedIndex
        val deltaMoved = hasDeltaInfo && Math.abs(netDeltaY) >= (screenHeight * 0.35).toInt()
        val movedToNewPage = indexMoved || deltaMoved || (!indexKnown && !hasDeltaInfo)
        // FIX (re-count bug): swipe top -> bottom = going back to an older short. Never count.
        val wentBackUp = (hasDeltaInfo && netDeltaY < 0) ||
            (pendingIndex >= 0 && maxCountedIndex >= 0 && pendingIndex < maxCountedIndex)
        if (movedToNewPage && !wentBackUp) {
            Log.d(TAG, "count swipe $appKey idx=$pendingIndex dy=$netDeltaY")
            onCount(appKey)
        } else if (wentBackUp) {
            Log.d(TAG, "went back up, not counted $appKey idx=$pendingIndex dy=$netDeltaY")
        }
        if (pendingIndex >= 0) {
            lastCountedIndex = pendingIndex
            if (!wentBackUp && pendingIndex > maxCountedIndex) maxCountedIndex = pendingIndex
        }
        netDeltaY = 0
        hasDeltaInfo = false
    }
}
