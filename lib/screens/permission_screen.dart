import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import 'open_instagram_screen.dart';
import '../services/auto_tr.dart';
import '../widgets/accessibility_disclosure.dart';

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen> with WidgetsBindingObserver {
  final storage = StorageService.instance;
  final nativeBridge = NativeBridgeService.instance;

  bool _isOverlayGranted = false;
  bool _isBackgroundPopupGranted = false;
  bool _isBatteryIgnored = false;
  bool _isAutoStartGranted = false;
  bool _isAccessibilityGranted = false;
  bool _isNotificationGranted = false;
  bool _isXiaomi = false;

  final List<Map<String, dynamic>> _permissions = [
    {
      'id': 'overlay',
      'title': L('Display over other apps'),
      'subtitle': null,
      'icon': Icons.layers_rounded,
      'stepBadge': L('Step 1'),
      'settingTitle': L('Display over other apps'),
      'step1': L('Find "ReelBreak" in the apps list'),
      'step2': L('Tap on "ReelBreak"'),
      'step3': L('Turn the toggle switch ON ("Allow display over other apps")'),
      'action': () => NativeBridgeService.instance.openOverlaySettings(),
    },
    {
      'id': 'background_popup',
      'title': L('Display pop-up windows'),
      'subtitle': null,
      'icon': Icons.picture_in_picture_alt_rounded,
      'stepBadge': L('Step 2'),
      'settingTitle': L('Display pop-up windows while running in the background'),
      'step1': L('Tap on "Other permissions" on the settings page'),
      'step2': L('Tap on "Display pop-up windows while running in the background"'),
      'step3': L('Select "Always allow" (हरा टिक ✔️)'),
      'action': () => NativeBridgeService.instance.openBackgroundPopupSettings(),
    },
    {
      'id': 'background_battery',
      'title': L('Background'),
      'subtitle': null,
      'icon': Icons.battery_charging_full_rounded,
      'stepBadge': L('Step 3'),
      'settingTitle': L('Battery saver'),
      'step1': L('Tap on "Battery saver" on the app settings page'),
      'step2': L('Select "No restrictions" (कोई प्रतिबंध नहीं)'),
      'step3': L('Return back to ReelBreak'),
      'action': () => NativeBridgeService.instance.requestIgnoreBatteryOptimization(),
    },
    {
      'id': 'autostart',
      'title': L('Auto Start'),
      'subtitle': null,
      'icon': Icons.restart_alt_rounded,
      'stepBadge': L('Step 4'),
      'settingTitle': L('Autostart'),
      'step1': L('Find "ReelBreak" in the Autostart list'),
      'step2': L('Turn the toggle switch ON'),
      'step3': L('Return back to ReelBreak'),
      'action': () => NativeBridgeService.instance.openAutoStartSettings(),
    },
    {
      'id': 'accessibility',
      'title': L('Accessibility'),
      'subtitle': null,
      'icon': Icons.accessibility_new_rounded,
      'stepBadge': L('Step 5'),
      'settingTitle': L('ReelBreak Accessibility Service'),
      'step1': L('Tap on "Downloaded apps" or "Installed Services"'),
      'step2': L('Find "ReelBreak" in the list'),
      'step3': L('Turn the toggle switch ON'),
      'action': () => NativeBridgeService.instance.openAccessibilitySettings(),
    },
    {
      'id': 'notification',
      'title': L('Notification'),
      'subtitle': L('To send daily reels count'),
      'icon': Icons.notifications_active_rounded,
      'stepBadge': L('Step 6'),
      'settingTitle': L('Notifications'),
      'step1': L('Allow notification permission prompt'),
      'step2': L('Or turn the notification switch ON'),
      'step3': L('Return back to ReelBreak'),
      'action': () => NativeBridgeService.instance.requestNotificationPermission(),
    },
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    final overlay = await nativeBridge.isOverlayGranted();
    final bgPopup = await nativeBridge.isBackgroundPopupGranted();
    final battery = await nativeBridge.isBatteryOptimizationIgnored();
    final autostart = await nativeBridge.isAutoStartGranted();
    final accessibility = await nativeBridge.isAccessibilityGranted();
    final notification = await nativeBridge.isNotificationGranted();
    final isXiaomi = await nativeBridge.isXiaomiDevice();

    if (!mounted) return;

    final wasAllGranted = _isOverlayGranted &&
        _isBackgroundPopupGranted &&
        _isBatteryIgnored &&
        _isAutoStartGranted &&
        _isAccessibilityGranted &&
        _isNotificationGranted;

    final isNowAllGranted = overlay && bgPopup && battery && autostart && accessibility && notification;

    setState(() {
      _isOverlayGranted = overlay;
      _isBackgroundPopupGranted = bgPopup;
      _isBatteryIgnored = battery;
      _isAutoStartGranted = autostart;
      _isAccessibilityGranted = accessibility;
      _isNotificationGranted = notification;
      _isXiaomi = isXiaomi;
    });

    if (!wasAllGranted && isNowAllGranted) {
      HapticFeedback.heavyImpact();
    }
  }

  bool _isPermGranted(String id) {
    switch (id) {
      case 'overlay':
        return _isOverlayGranted;
      case 'background_popup':
        return _isBackgroundPopupGranted;
      case 'background_battery':
        return _isBatteryIgnored;
      case 'autostart':
        return _isAutoStartGranted;
      case 'accessibility':
        return _isAccessibilityGranted;
      case 'notification':
        return _isNotificationGranted;
      default:
        return false;
    }
  }

  bool get _allGranted =>
      _isOverlayGranted &&
      _isBackgroundPopupGranted &&
      _isBatteryIgnored &&
      _isAutoStartGranted &&
      _isAccessibilityGranted &&
      _isNotificationGranted;

  void _finishAll() {
    if (!_allGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L('Please grant all permissions to continue.'),
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFFC62828),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    storage.saveAllQuizAnswers(
      platforms: storage.selectedPlatforms.value,
      hours: storage.selectedHours.value,
      timing: storage.selectedTiming.value,
      feeling: storage.selectedFeeling.value,
      goals: storage.selectedGoals.value,
      limit: storage.dailyLimit.value,
    );

    Navigator.pushAndRemoveUntil(
      context,
      PageRouteBuilder(
        pageBuilder: (context, anim, secAnim) => const OpenInstagramScreen(),
        transitionsBuilder: (context, anim, secAnim, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
      (route) => false,
    );
  }

  void _openGuideModal(Map<String, dynamic> perm) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _PermissionGuideSheet(
          permissionData: perm,
          onGotIt: () async {
            Navigator.pop(context);
            // Google Play: explain the Accessibility data use and get consent first.
            if (perm['id'] == 'accessibility') {
              if (!mounted || !await confirmAccessibilityDisclosure(this.context)) return;
            }
            final action = perm['action'] as Future<void> Function()?;
            await action?.call();
          },
        );
      },
    );
  }

  void _showRestrictedSettingsDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF14130F),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: Color(0xFF28251E), width: 1.5)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF332E24),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFF352410),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.lock_open_rounded, color: AppTheme.primaryPeach, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L('Setting Unavailable / Disabled?'),
                          style: GoogleFonts.outfit(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          L('Android 13 & 14 Restricted Settings Fix'),
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppTheme.textGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                L('On Android 13 & 14, apps installed from outside Google Play Store have accessibility disabled by default. Follow these quick steps to unlock it:'),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFFCCCCCC),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              _buildNumberedStep(1, L('Tap "Open App Info" button below.')),
              const SizedBox(height: 8),
              _buildNumberedStep(2, L('Tap the 3 dots (⋮) in the top-right corner of the screen.')),
              const SizedBox(height: 8),
              _buildNumberedStep(3, L('Tap "Allow restricted settings" and verify PIN/fingerprint.')),
              const SizedBox(height: 8),
              _buildNumberedStep(4, L('Come back here and turn ON the permissions!')),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await nativeBridge.openAppSettings();
                  },
                  icon: const Icon(Icons.settings_outlined, color: Color(0xFF2B1600)),
                  label: Text(
                    L('Open App Info'),
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF2B1600),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cream,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showWhyPermissionDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF14130F),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: Color(0xFF28251E), width: 1.5)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF332E24),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              const Icon(Icons.security_rounded, size: 48, color: AppTheme.primaryPeach),
              const SizedBox(height: 16),
              Text(
                L('Why does ReelBreak need this?'),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                L('ReelBreak requires these permissions solely to count the reels you scroll in Instagram and to display your live floating badge. We NEVER access your private messages, photos, passwords, or financial information.'),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppTheme.textGrey,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cream,
                    foregroundColor: const Color(0xFF2B1600),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                  child: Text(
                    L('Got It'),
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF2B1600),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNumberedStep(int number, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: AppTheme.cream,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$number',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF2B1600),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionRow(Map<String, dynamic> perm) {
    final isGranted = _isPermGranted(perm['id'] as String);
    final hasSubtitle = perm['subtitle'] != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  perm['title'] as String,
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.2,
                  ),
                ),
                if (hasSubtitle) ...[
                  const SizedBox(height: 3),
                  Text(
                    perm['subtitle'] as String,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF9E9B94),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(width: 14),

          // Right: Circular checkmark if granted, else peach Allow button
          if (isGranted)
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                color: Color(0xFF6B6861),
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Icon(Icons.check, size: 20, color: Colors.black),
              ),
            )
          else
            ElevatedButton(
              onPressed: () => _openGuideModal(perm),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFB380),
                foregroundColor: const Color(0xFF2B1600),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
              child: Text(
                L('Allow'),
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF2B1600),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                L('Please grant all permissions to use ReelBreak.'),
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              backgroundColor: const Color(0xFF2B1600),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 24),

                // Headline exactly matching reference app
                Text(
                  L('Enable permissions to start\ncounting reels'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: -0.4,
                    height: 1.25,
                  ),
                ),

                const SizedBox(height: 24),

                // 6 Permissions List
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      children: [
                        for (final perm in _permissions)
                          _buildPermissionRow(perm),

                        const SizedBox(height: 12),

                        // Android 13/14 "Restricted Setting" helper pill
                        GestureDetector(
                          onTap: _showRestrictedSettingsDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF14130F),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFF28251E)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.help_outline_rounded, size: 18, color: AppTheme.primaryPeach),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    L("Setting disabled or grayed out? Tap here to fix"),
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFFFFCC99),
                                    ),
                                  ),
                                ),
                                const Icon(Icons.chevron_right, size: 16, color: AppTheme.textGrey),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // Bottom Pill: "Why should I give this permission? >"
                GestureDetector(
                  onTap: () => _showWhyPermissionDialog(context),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161511),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFF26231C)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFD494),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Icon(Icons.verified, size: 14, color: Color(0xFF2B1600)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            L('Why should I give this permission?'),
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right, size: 18, color: Color(0xFF8C8880)),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // Continue to BrainPal Button
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: _allGranted ? _finishAll : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _allGranted ? AppTheme.cream : const Color(0xFF1E1B15),
                      foregroundColor: _allGranted ? const Color(0xFF2B1600) : const Color(0xFF555044),
                      disabledBackgroundColor: const Color(0xFF1C1914),
                      disabledForegroundColor: const Color(0xFF6E6758),
                      elevation: _allGranted ? 4 : 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                        side: BorderSide(
                          color: _allGranted ? Colors.transparent : const Color(0xFF2D271E),
                          width: 1,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!_allGranted) ...[
                          const Icon(Icons.lock_outline_rounded, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            L('Grant all permissions to continue'),
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ] else ...[
                          Text(
                            L('Continue to ReelBreak'),
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF2B1600),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward_rounded, size: 20, color: Color(0xFF2B1600)),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Permission Guide Animated Bottom Sheet ──
class _PermissionGuideSheet extends StatelessWidget {
  final Map<String, dynamic> permissionData;
  final VoidCallback onGotIt;

  const _PermissionGuideSheet({
    required this.permissionData,
    required this.onGotIt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF12110D),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        border: Border(top: BorderSide(color: Color(0xFF28251E), width: 1.5)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFF332E24),
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          const SizedBox(height: 14),

          // Header: Back Arrow + BrainPal
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Text(
                'ReelBreak',
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textWhite,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Mock Setting Preview
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1813),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF2C2820)),
            ),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ReelBreak',
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      L('Settings'),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppTheme.textGrey,
                      ),
                    ),
                    const SizedBox(height: 12),

                    _mockSettingRow(L('Home screen shortcuts'), isGranted: false),
                    const SizedBox(height: 8),
                    _mockSettingRow(L('Show on Lock screen'), isGranted: false),
                    const SizedBox(height: 8),
                    _mockSettingRow(
                      permissionData['settingTitle'] as String,
                      isGranted: false,
                      isTarget: true,
                    ),
                    const SizedBox(height: 8),
                    _mockSettingRow(L('Display pop-up windows'), isGranted: true),
                    const SizedBox(height: 24),
                  ],
                ),

                // Step Badge
                Positioned(
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      permissionData['stepBadge'] as String,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Steps list (1, 2, 3)
          _buildNumberedStep(1, permissionData['step1'] as String),
          const SizedBox(height: 10),
          _buildNumberedStep(2, permissionData['step2'] as String),
          const SizedBox(height: 10),
          _buildNumberedStep(3, permissionData['step3'] as String),

          const SizedBox(height: 24),

          // Open Settings Button
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              onPressed: onGotIt,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.cream,
                foregroundColor: const Color(0xFF2B1600),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              child: Text(
                L('Open Settings'),
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF2B1600),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mockSettingRow(String title, {required bool isGranted, bool isTarget = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isTarget ? const Color(0xFF26221A) : const Color(0xFF14130F),
        borderRadius: BorderRadius.circular(10),
        border: isTarget
            ? Border.all(color: const Color(0xFFFFB367).withValues(alpha: 0.6), width: 1.5)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: Colors.white.withValues(alpha: 0.9),
                fontWeight: isTarget ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (isTarget) ...[
            const Text('👆', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 6),
          ],
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isGranted ? const Color(0xFF2E7D32) : const Color(0xFFC62828),
            ),
            child: Center(
              child: Icon(
                isGranted ? Icons.check : Icons.close,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
        ],
      ),
    );
  }

  Widget _buildNumberedStep(int number, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: AppTheme.cream,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$number',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF2B1600),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.textWhite,
            ),
          ),
        ),
      ],
    );
  }
}
