package com.brainpal.app.brainpal

import android.app.AppOpsManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val EXTRA_ROUTE = "brainpal_route"
        const val ROUTE_CHALLENGE = "challenge"
    }

    private val CHANNEL = "com.brainpal.app/service"
    private var methodChannel: MethodChannel? = null
    private var pendingRoute: String? = null

    /** Route from the lock screen extra, or "invite:CODE" from a reelbreak://invite/CODE link. */
    private fun routeFromIntent(intent: Intent?): String? {
        if (intent == null) return null
        intent.getStringExtra(EXTRA_ROUTE)?.let { return it }
        val data = intent.data ?: return null
        if (data.scheme == "reelbreak" && data.host == "invite") {
            val code = data.pathSegments?.firstOrNull()?.trim()?.uppercase()
            if (!code.isNullOrEmpty() && code.matches(Regex("^[A-Z0-9-]{4,16}$"))) return "invite:$code"
        }
        return null
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        pendingRoute = routeFromIntent(intent)
        super.onCreate(savedInstanceState)
        BrainPalAlarmReceiver.schedule(this)
        Notifier.ensureAll(this)
    }

    override fun onPause() {
        super.onPause()
        isResumedNow = false
        disableReader() // keeps nfcWanted: reading starts again in onResume
    }

    override fun onResume() {
        super.onResume()
        isResumedNow = true
        if (nfcWanted) enableReader()
        hidePermissionHint()
        try {
            val live = BrainPalAccessibilityService.currentTodayCount
            val effective = if (live > 0) {
                live
            } else {
                val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                maxOf(getSafeInt(prefs, "flutter.reels_count_today"), getSafeInt(prefs, "flutter.today_reels"))
            }
            methodChannel?.invokeMethod("onReelCountChanged", effective)
        } catch (_: Exception) {}
    }

    // ── NFC "tap any card" challenge ─────────────────────────────────────────
    // FIX: reader mode only works while this screen is in front (resumed). Before, it was
    // switched off in onPause (notification shade, NFC settings, any popup) and never
    // switched back on, and starting it while the screen was not resumed failed silently.
    // Now the challenge "wants" NFC until it ends, and onResume turns reading back on.
    private var nfcWanted = false
    private var nfcReading = false
    private var isResumedNow = false
    private var lastTagMs = 0L

    /** true = NFC is on and we will read cards while this screen is in front. */
    private fun startNfc(): Boolean {
        val adapter = android.nfc.NfcAdapter.getDefaultAdapter(this) ?: return false
        if (!adapter.isEnabled) return false
        nfcWanted = true
        if (isResumedNow) enableReader()
        return true
    }

    private fun enableReader() {
        if (nfcReading || !nfcWanted) return
        val adapter = android.nfc.NfcAdapter.getDefaultAdapter(this) ?: return
        if (!adapter.isEnabled) return
        val flags = android.nfc.NfcAdapter.FLAG_READER_NFC_A or
            android.nfc.NfcAdapter.FLAG_READER_NFC_B or
            android.nfc.NfcAdapter.FLAG_READER_NFC_F or
            android.nfc.NfcAdapter.FLAG_READER_NFC_V or
            android.nfc.NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
        val extras = android.os.Bundle().apply {
            // Ask the card more often, so a quick tap is not missed
            putInt(android.nfc.NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, 250)
        }
        try {
            adapter.enableReaderMode(this, { tag ->
                // We never read card numbers: only "a card was tapped"
                val now = System.currentTimeMillis()
                if (now - lastTagMs < 1500) return@enableReaderMode // same tap seen twice
                lastTagMs = now
                val id = tag?.id?.joinToString("") { String.format("%02x", it) } ?: ""
                runOnUiThread {
                    try { methodChannel?.invokeMethod("onNfcTag", id.take(4)) } catch (_: Throwable) {}
                }
            }, flags, extras)
            nfcReading = true
        } catch (_: Exception) {
            nfcReading = false
        }
    }

    private fun disableReader() {
        if (!nfcReading) return
        try { android.nfc.NfcAdapter.getDefaultAdapter(this)?.disableReaderMode(this) } catch (_: Exception) {}
        nfcReading = false
    }

    /** The challenge ended or was closed. */
    private fun stopNfc() {
        nfcWanted = false
        disableReader()
    }

    // ── Share a PNG (share cards) ────────────────────────────────────────────
    private fun shareImage(bytes: ByteArray, text: String): Boolean {
        return try {
            val dir = java.io.File(cacheDir, "share").apply { mkdirs() }
            val file = java.io.File(dir, "reelbreak_share.png")
            file.writeBytes(bytes)
            val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.share", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "Share").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            })
            true
        } catch (_: Exception) {
            false
        }
    }

    // ── Google sign-in (Credential Manager) ─────────────────────────────────
    private fun googleSignIn(serverClientId: String, result: MethodChannel.Result) {
        try {
            val option = com.google.android.libraries.identity.googleid.GetGoogleIdOption.Builder()
                .setFilterByAuthorizedAccounts(false)
                .setServerClientId(serverClientId)
                .setAutoSelectEnabled(false)
                .build()
            val request = androidx.credentials.GetCredentialRequest.Builder()
                .addCredentialOption(option)
                .build()
            val manager = androidx.credentials.CredentialManager.create(this)
            manager.getCredentialAsync(
                this,
                request,
                android.os.CancellationSignal(),
                androidx.core.content.ContextCompat.getMainExecutor(this),
                object : androidx.credentials.CredentialManagerCallback<
                    androidx.credentials.GetCredentialResponse,
                    androidx.credentials.exceptions.GetCredentialException> {
                    override fun onResult(result0: androidx.credentials.GetCredentialResponse) {
                        val cred = result0.credential
                        if (cred is androidx.credentials.CustomCredential &&
                            cred.type == com.google.android.libraries.identity.googleid.GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                            try {
                                val g = com.google.android.libraries.identity.googleid.GoogleIdTokenCredential.createFrom(cred.data)
                                result.success(
                                    mapOf(
                                        "idToken" to g.idToken,
                                        "email" to g.id,
                                        "name" to (g.displayName ?: ""),
                                        "photo" to (g.profilePictureUri?.toString() ?: "")
                                    )
                                )
                            } catch (e: Exception) {
                                result.error("SIGN_IN_FAILED", e.message, null)
                            }
                        } else {
                            result.error("SIGN_IN_FAILED", "Unexpected credential", null)
                        }
                    }

                    override fun onError(e: androidx.credentials.exceptions.GetCredentialException) {
                        val code = when (e) {
                            is androidx.credentials.exceptions.GetCredentialCancellationException -> "CANCELLED"
                            is androidx.credentials.exceptions.NoCredentialException -> "NO_ACCOUNT"
                            else -> "SIGN_IN_FAILED"
                        }
                        result.error(code, e.message, null)
                    }
                }
            )
        } catch (e: Throwable) {
            result.error("SIGN_IN_FAILED", e.message, null)
        }
    }

    // ── Floating hint while the user is in system Settings (permission guide) ──
    private var hintView: android.view.View? = null

    private fun showPermissionHint(text: String): Boolean {
        hidePermissionHint()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) return false
        return try {
            val wm = getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager
            val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                android.view.WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else @Suppress("DEPRECATION") android.view.WindowManager.LayoutParams.TYPE_PHONE
            val density = resources.displayMetrics.density
            val tv = android.widget.TextView(this).apply {
                this.text = "🧠  $text"
                textSize = 15f
                setTextColor(android.graphics.Color.WHITE)
                setPadding((18 * density).toInt(), (14 * density).toInt(), (18 * density).toInt(), (14 * density).toInt())
                background = android.graphics.drawable.GradientDrawable().apply {
                    cornerRadius = 20 * density
                    setColor(android.graphics.Color.parseColor("#F018181B"))
                    setStroke((2 * density).toInt(), android.graphics.Color.parseColor("#FFB367"))
                }
                setOnClickListener { hidePermissionHint() }
            }
            val params = android.view.WindowManager.LayoutParams(
                android.view.WindowManager.LayoutParams.MATCH_PARENT,
                android.view.WindowManager.LayoutParams.WRAP_CONTENT,
                type,
                android.view.WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    android.view.WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                android.graphics.PixelFormat.TRANSLUCENT
            ).apply {
                gravity = android.view.Gravity.BOTTOM
                y = (40 * density).toInt()
                horizontalMargin = 0.04f
            }
            wm.addView(tv, params)
            hintView = tv
            android.os.Handler(mainLooper).postDelayed({ hidePermissionHint() }, 30_000L)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun hidePermissionHint() {
        hintView?.let {
            try {
                (getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager).removeViewImmediate(it)
            } catch (_: Exception) {}
        }
        hintView = null
    }

    // ── Backup file (Settings → Backup → Save to file / Restore from file) ──
    private val reqSaveBackup = 7301
    private val reqOpenBackup = 7302
    private var backupResult: MethodChannel.Result? = null
    private var backupJson: String = ""

    /** Asks Android where to save the file (Downloads, Drive, ...). */
    private fun saveBackupFile(json: String, name: String, result: MethodChannel.Result) {
        backupResult?.success(false)
        backupResult = result
        backupJson = json
        try {
            val i = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/json"
                putExtra(Intent.EXTRA_TITLE, name)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(i, reqSaveBackup)
        } catch (_: Exception) {
            backupResult = null
            result.success(false)
        }
    }

    /** Lets the user pick a backup file; returns its text (or null). */
    private fun openBackupFile(result: MethodChannel.Result) {
        backupResult?.success(null)
        backupResult = result
        try {
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
            }
            @Suppress("DEPRECATION")
            startActivityForResult(i, reqOpenBackup)
        } catch (_: Exception) {
            backupResult = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqSaveBackup && requestCode != reqOpenBackup) return
        val r = backupResult ?: return
        backupResult = null
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (requestCode == reqSaveBackup) {
            if (uri == null) { r.success(false); return }
            try {
                contentResolver.openOutputStream(uri, "wt")?.use { it.write(backupJson.toByteArray(Charsets.UTF_8)) }
                r.success(true)
            } catch (_: Exception) {
                r.success(false)
            }
            backupJson = ""
        } else {
            if (uri == null) { r.success(null); return }
            try {
                val text = contentResolver.openInputStream(uri)?.use { input ->
                    // a backup is small; refuse anything over 2 MB
                    val bytes = input.readBytes()
                    if (bytes.size > 2 * 1024 * 1024) null else String(bytes, Charsets.UTF_8)
                }
                r.success(text)
            } catch (_: Exception) {
                r.success(null)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = routeFromIntent(intent) ?: return
        // App already running: tell Flutter to open the screen now
        try {
            methodChannel?.invokeMethod("openRoute", route)
        } catch (_: Throwable) {
            pendingRoute = route
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isAccessibilityGranted" -> {
                    result.success(BrainPalAccessibilityService.isAccessibilityEnabled(this))
                }
                "openAccessibilitySettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                        PermissionVideoActivity.openWithVideo(this, PermissionVideoActivity.KIND_ACCESSIBILITY, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "isOverlayGranted" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        result.success(Settings.canDrawOverlays(this))
                    } else {
                        result.success(true)
                    }
                }
                "openOverlaySettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                            PermissionVideoActivity.openWithVideo(this, PermissionVideoActivity.KIND_OVERLAY, intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "isUsageStatsGranted" -> {
                    val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
                    val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        appOps.unsafeCheckOpNoThrow(
                            AppOpsManager.OPSTR_GET_USAGE_STATS,
                            Process.myUid(),
                            packageName
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        appOps.checkOpNoThrow(
                            AppOpsManager.OPSTR_GET_USAGE_STATS,
                            Process.myUid(),
                            packageName
                        )
                    }
                    result.success(mode == AppOpsManager.MODE_ALLOWED)
                }
                "openUsageSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        PermissionVideoActivity.openWithVideo(this, PermissionVideoActivity.KIND_USAGE, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "openBatteryOptimizationSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                            PermissionVideoActivity.openWithVideo(this, PermissionVideoActivity.KIND_BATTERY, intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "openAppSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.fromParts("package", packageName, null)
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "isXiaomiDevice" -> {
                    val man = Build.MANUFACTURER.lowercase()
                    result.success(man.contains("xiaomi") || man.contains("redmi") || man.contains("poco"))
                }
                "isBackgroundPopupGranted" -> {
                    val man = Build.MANUFACTURER.lowercase()
                    val isXiaomi = man.contains("xiaomi") || man.contains("redmi") || man.contains("poco")
                    if (!isXiaomi) {
                        // On non-Xiaomi devices, check overlay or battery optimization
                        result.success(true)
                    } else {
                        try {
                            val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
                            val method = AppOpsManager::class.java.getMethod(
                                "checkOpNoThrow",
                                Int::class.javaPrimitiveType,
                                Int::class.javaPrimitiveType,
                                String::class.java
                            )
                            // 10021 is MIUI's OP_BACKGROUND_START_ACTIVITY
                            val mode = method.invoke(appOps, 10021, Process.myUid(), packageName) as Int
                            result.success(mode == AppOpsManager.MODE_ALLOWED)
                        } catch (e: Exception) {
                            result.success(true)
                        }
                    }
                }
                "openBackgroundPopupSettings" -> {
                    var opened = false
                    try {
                        val intent = Intent("miui.intent.action.APP_PERM_EDITOR")
                        intent.setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")
                        intent.putExtra("extra_pkgname", packageName)
                        intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        startActivity(intent)
                        opened = true
                    } catch (e: Exception) {}

                    if (!opened) {
                        try {
                            val intent = Intent("miui.intent.action.APP_PERM_EDITOR")
                            intent.setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.AppPermissionsEditorActivity")
                            intent.putExtra("extra_pkgname", packageName)
                            intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            startActivity(intent)
                            opened = true
                        } catch (e: Exception) {}
                    }

                    if (!opened) {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", packageName, null)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            opened = true
                        } catch (e: Exception) {}
                    }
                    result.success(opened)
                }
                "isBatteryOptimizationIgnored" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    } else {
                        result.success(true)
                    }
                }
                "requestIgnoreBatteryOptimization" -> {
                    // Google Play: the direct "Allow ignore battery optimisation?" popup needs the
                    // REQUEST_IGNORE_BATTERY_OPTIMIZATIONS permission, which Play allows only for a
                    // few kinds of apps. So we open the battery optimisation list instead, where the
                    // user picks BrainPal -> "Don't optimise" (same result, no special permission).
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e2: Exception) {
                            result.error("ERROR", e2.message, null)
                        }
                    }
                }
                "isAutoStartGranted" -> {
                    val man = Build.MANUFACTURER.lowercase()
                    val isXiaomi = man.contains("xiaomi") || man.contains("redmi") || man.contains("poco")
                    if (!isXiaomi) {
                        result.success(true)
                    } else {
                        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        val granted = prefs.getBoolean("flutter.autostart_granted", false)
                        result.success(granted)
                    }
                }
                "openAutoStartSettings" -> {
                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    prefs.edit().putBoolean("flutter.autostart_granted", true).apply()

                    val intents = listOf(
                        Intent().setComponent(android.content.ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")),
                        Intent().setComponent(android.content.ComponentName("com.letv.android.letvsafe", "com.letv.android.letvsafe.AutobootManageActivity")),
                        Intent().setComponent(android.content.ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity")),
                        Intent().setComponent(android.content.ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                        Intent().setComponent(android.content.ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")),
                        Intent("miui.intent.action.OP_AUTO_START").addCategory(Intent.CATEGORY_DEFAULT)
                    )
                    var opened = false
                    for (intent in intents) {
                        try {
                            intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            startActivity(intent)
                            opened = true
                            break
                        } catch (e: Exception) {}
                    }
                    if (!opened) {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", packageName, null)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            opened = true
                        } catch (e: Exception) {}
                    }
                    result.success(opened)
                }
                "isNotificationGranted" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    result.success(nm.areNotificationsEnabled())
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 101)
                        result.success(true)
                    } else {
                        try {
                            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ERROR", e.message, null)
                        }
                    }
                }
                "getReelsCount" -> {
                    val live = BrainPalAccessibilityService.currentTodayCount
                    if (live > 0) {
                        result.success(live)
                    } else {
                        try {
                            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                            val p1 = getSafeInt(prefs, "flutter.reels_count_today")
                            val p2 = getSafeInt(prefs, "flutter.today_reels")
                            result.success(maxOf(p1, p2))
                        } catch (_: Exception) {
                            result.success(0)
                        }
                    }
                }
                "getInstagramUsageTimeToday" -> {
                    try {
                        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
                        val calendar = java.util.Calendar.getInstance().apply {
                            set(java.util.Calendar.HOUR_OF_DAY, 0)
                            set(java.util.Calendar.MINUTE, 0)
                            set(java.util.Calendar.SECOND, 0)
                            set(java.util.Calendar.MILLISECOND, 0)
                        }
                        val startTime = calendar.timeInMillis
                        val endTime = System.currentTimeMillis()
                        val stats = usm?.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, startTime, endTime)
                        var totalTimeMs = 0L
                        stats?.forEach { stat ->
                            if (stat.packageName == "com.instagram.android") {
                                totalTimeMs += stat.totalTimeInForeground
                            }
                        }
                        result.success(totalTimeMs / 1000)
                    } catch (e: Exception) {
                        result.success(0L)
                    }
                }
                "resetReelsCount" -> {
                    BrainPalAccessibilityService.resetCount()
                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    val today = BrainPalStore.today()
                    val edit = prefs.edit()
                        .putLong("flutter.reels_count_today", 0L)
                        .putLong("flutter.today_reels", 0L)
                    for (key in listOf(
                        BrainPalStore.APP_INSTAGRAM, BrainPalStore.APP_YOUTUBE, BrainPalStore.APP_FACEBOOK,
                        BrainPalStore.APP_SNAPCHAT, BrainPalStore.APP_TIKTOK
                    )) {
                        edit.remove("flutter.reels_app_${today}_$key")
                    }
                    edit.commit()
                    ReelsWidgetProvider.refresh(this)
                    BrainPalAccessibilityService.onSettingsChanged()
                    result.success(true)
                }
                "nfcStatus" -> {
                    val adapter = android.nfc.NfcAdapter.getDefaultAdapter(this)
                    result.success(mapOf("supported" to (adapter != null), "enabled" to (adapter?.isEnabled == true)))
                }
                "openNfcSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_NFC_SETTINGS).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK })
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "startNfc" -> result.success(startNfc())
                "stopNfc" -> {
                    stopNfc()
                    result.success(true)
                }
                "shareImage" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val text = call.argument<String>("text") ?: ""
                    result.success(if (bytes != null) shareImage(bytes, text) else false)
                }
                "saveBackupFile" -> saveBackupFile(
                    call.argument<String>("json") ?: "{}",
                    call.argument<String>("name") ?: "reelbreak-backup.json",
                    result
                )
                "openBackupFile" -> openBackupFile(result)
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    try {
                        if (!url.startsWith("https://")) throw IllegalArgumentException("https only")
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "openManageSubscription" -> {
                    // Google Play's own "Manage subscription" page (cancel, change plan, payment method)
                    val sku = call.argument<String>("sku") ?: ""
                    val url = if (sku.isBlank()) "https://play.google.com/store/account/subscriptions"
                    else "https://play.google.com/store/account/subscriptions?sku=${Uri.encode(sku)}&package=$packageName"
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "requestReview" -> {
                    // Google Play in-app review popup (Google decides if it really shows)
                    try {
                        val manager = com.google.android.play.core.review.ReviewManagerFactory.create(this)
                        manager.requestReviewFlow().addOnCompleteListener { task ->
                            if (task.isSuccessful) {
                                manager.launchReviewFlow(this, task.result)
                                    .addOnCompleteListener { result.success(true) }
                            } else {
                                result.success(false)
                            }
                        }
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "integrityToken" -> {
                    // Play Integrity: is this the real app from Play, on a real phone?
                    val nonce = call.argument<String>("nonce") ?: ""
                    val projectNumber = (call.argument<Any>("cloudProjectNumber") as? Number)?.toLong() ?: 0L
                    try {
                        val manager = com.google.android.play.core.integrity.IntegrityManagerFactory.create(applicationContext)
                        val builder = com.google.android.play.core.integrity.IntegrityTokenRequest.builder().setNonce(nonce)
                        if (projectNumber > 0) builder.setCloudProjectNumber(projectNumber)
                        manager.requestIntegrityToken(builder.build())
                            .addOnSuccessListener { r -> result.success(r.token()) }
                            .addOnFailureListener { e -> result.error("INTEGRITY_FAILED", e.message, null) }
                    } catch (e: Throwable) {
                        result.error("INTEGRITY_FAILED", e.message, null)
                    }
                }
                "openAddGoogleAccount" -> {
                    // "There is no Google account on this phone yet" -> Add a Google account
                    try {
                        val i = Intent(Settings.ACTION_ADD_ACCOUNT)
                        i.putExtra(Settings.EXTRA_ACCOUNT_TYPES, arrayOf("com.google"))
                        i.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        try {
                            val i = Intent(Settings.ACTION_SYNC_SETTINGS)
                            i.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            startActivity(i)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "googleSignIn" -> {
                    val clientId = call.argument<String>("serverClientId") ?: ""
                    if (clientId.isBlank()) result.error("NOT_CONFIGURED", "Google client id missing", null)
                    else googleSignIn(clientId, result)
                }
                "getAppVersion" -> {
                    try {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
                        else @Suppress("DEPRECATION") info.versionCode.toLong()
                        result.success(mapOf("code" to code, "name" to (info.versionName ?: "")))
                    } catch (_: Exception) {
                        result.success(mapOf("code" to 0L, "name" to ""))
                    }
                }
                "openPlayStore" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$packageName")).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW,
                                Uri.parse("https://play.google.com/store/apps/details?id=$packageName")).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                        } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                "openUninstall" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_DELETE, Uri.parse("package:$packageName")).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "getManufacturer" -> result.success(Build.MANUFACTURER.lowercase())
                "showPermissionHint" -> result.success(showPermissionHint(call.argument<String>("text") ?: ""))
                "hidePermissionHint" -> {
                    hidePermissionHint()
                    result.success(true)
                }
                "setManualLock" -> {
                    val until = (call.argument<Number>("untilMs") ?: 0).toLong()
                    LockManager.setManualLock(this, until)
                    BrainPalAccessibilityService.onSettingsChanged()
                    ReelsWidgetProvider.refresh(this)
                    result.success(true)
                }
                "startBackupCounter" -> {
                    FallbackCounterService.startIfNeeded(this)
                    result.success(true)
                }
                "isBackupCounterActive" -> {
                    result.success(BrainPalStore.getBool(BrainPalStore.prefs(this), "flutter.fallback_active", false))
                }
                "getDeviceId" -> {

                    val id = try {
                        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
                    } catch (_: Exception) { "" }
                    result.success(id)
                }
                "syncNow" -> {
                    BackendSync.maybeSync(this, force = true)
                    result.success(true)
                }
                "shareText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val whatsapp = call.argument<Boolean>("whatsapp") ?: false
                    var ok = false
                    if (whatsapp) {
                        try {
                            val wa = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, text)
                                setPackage("com.whatsapp")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(wa)
                            ok = true
                        } catch (_: Exception) {}
                    }
                    if (!ok) {
                        try {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            startActivity(Intent.createChooser(send, NativeTr.s(this@MainActivity, "Invite a friend")).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                            ok = true
                        } catch (_: Exception) {}
                    }
                    result.success(ok)
                }
                "getLaunchRoute" -> {
                    val route = pendingRoute
                    pendingRoute = null
                    result.success(route)
                }
                "getLockState" -> {
                    result.success(LockManager.currentState(this).toMap())
                }
                "grantChallengeUnlock" -> {
                    val reels = call.argument<Int>("reels") ?: LockManager.CHALLENGE_BONUS_REELS
                    LockManager.grantChallengeUnlock(this, reels)
                    BrainPalAccessibilityService.onSettingsChanged()
                    ReelsWidgetProvider.refresh(this)
                    result.success(true)
                }
                "reloadCount" -> {
                    BrainPalAccessibilityService.reloadCount()
                    ReelsWidgetProvider.refresh(this)
                    result.success(true)
                }
                "settingsChanged" -> {
                    BrainPalAccessibilityService.onSettingsChanged()
                    ReelsWidgetProvider.refresh(this)
                    result.success(true)
                }
                "refreshWidget" -> {
                    ReelsWidgetProvider.refresh(this)
                    result.success(true)
                }
                "showNotification" -> {
                    // A push message that arrived while the app is open
                    val title = call.argument<String>("title") ?: "ReelBreak"
                    val body = call.argument<String>("body") ?: ""
                    val route = call.argument<String>("route")
                    Notifier.show(this, Notifier.ID_PUSH + (System.currentTimeMillis() % 50).toInt(),
                        Notifier.CH_FRIENDS, title, body, route = route)
                    result.success(true)
                }
                "requestPinWidget" -> {
                    var ok = false
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val mgr = android.appwidget.AppWidgetManager.getInstance(this)
                            if (mgr.isRequestPinAppWidgetSupported) {
                                val provider = when (call.argument<String>("kind")) {
                                    "reels_wide" -> ReelsWideWidgetProvider::class.java
                                    "buddy" -> BuddyWidgetProvider::class.java
                                    "battle" -> BattleWidgetProvider::class.java
                                    else -> ReelsWidgetProvider::class.java
                                }
                                ok = mgr.requestPinAppWidget(
                                    android.content.ComponentName(this, provider),
                                    null,
                                    null
                                )
                            }
                        }
                    } catch (_: Exception) {}
                    result.success(ok)
                }
                "isAppInstalled" -> {
                    val pkg = call.argument<String>("package") ?: ""
                    val installed = try {
                        packageManager.getPackageInfo(pkg, 0)
                        true
                    } catch (_: Exception) {
                        false
                    }
                    result.success(installed)
                }
                "openInstagramReels" -> {
                    try {
                        val uri = Uri.parse("https://www.instagram.com/reels/")
                        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                            setPackage("com.instagram.android")
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        try {
                            val launchIntent = packageManager.getLaunchIntentForPackage("com.instagram.android")
                            if (launchIntent != null) {
                                launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                startActivity(launchIntent)
                                result.success(true)
                            } else {
                                val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse("https://www.instagram.com/reels/")).apply {
                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                }
                                startActivity(webIntent)
                                result.success(true)
                            }
                        } catch (e2: Exception) {
                            result.error("ERROR", e2.message, null)
                        }
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        // Connect real-time reel updates to Flutter safely
        BrainPalAccessibilityService.onReelCountUpdated = { newCount ->
            try {
                runOnUiThread {
                    try {
                        methodChannel?.invokeMethod("onReelCountChanged", newCount)
                    } catch (t: Throwable) {
                        // Safely ignore background exceptions
                    }
                }
            } catch (t: Throwable) {
                // Safely ignore background exceptions
            }
        }
    }

    private fun getSafeInt(prefs: android.content.SharedPreferences, key: String): Int {
        return try {
            prefs.getLong(key, 0L).toInt()
        } catch (_: Exception) {
            try {
                prefs.getInt(key, 0)
            } catch (_: Exception) {
                0
            }
        }
    }

}
