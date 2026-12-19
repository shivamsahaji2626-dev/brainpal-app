import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import 'dashboard_screen.dart';
import 'battles_screen.dart';
import 'analytics_screen.dart';
import 'locks_screen.dart';
import '../widgets/ui_kit.dart';

import '../services/review_service.dart';
import '../services/integrity_service.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import 'permission_screen.dart';
import 'challenge_screen.dart';
import 'wrapped_screen.dart';
import 'paywall_screen.dart';
import 'gift_box_screen.dart';
import '../services/backend_service.dart';
import '../widgets/pro_tour.dart';
import '../services/auto_tr.dart';
import '../services/remote_settings.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> with WidgetsBindingObserver {
  int _currentIndex = 0;
  Timer? _syncTimer;

  final GlobalKey<BattlesScreenState> _battleKey = GlobalKey<BattlesScreenState>();
  late final List<Widget> _screens = [
    DashboardScreen(onOpenTab: _goToTab),
    const LocksScreen(embedded: true),
    BattlesScreen(key: _battleKey),
    const AnalyticsScreen(),
  ];

  static const int _tabBattle = 2;
  static const int _tabProgress = 3;

  void _goToTab(int index) {
    if (!mounted) return;
    if (index == _tabBattle) _battleKey.currentState?.refresh(silent: true);
    setState(() => _currentIndex = index);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StorageService.instance.syncWithNative();
    _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) {
        StorageService.instance.syncWithNative();
      }
    });

    // Lock screen -> "Unlock with a challenge"
    NativeBridgeService.instance.routeRequest.addListener(_onRouteRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final route = await NativeBridgeService.instance.getLaunchRoute() ??
          NativeBridgeService.instance.routeRequest.value;
      NativeBridgeService.instance.routeRequest.value = null;
      if (route != null) _openRoute(route);
      if (!mounted) return;
      // The Pro tour ends on the Pro screen: only once payments are on.
      if (!StorageService.instance.proTourShown && RemoteSettings.instance.paymentsOn.value) {
        await StorageService.instance.markProTourShown();
        if (mounted) await showProTour(context);
      }
      // Signed-in users: once, pull the day-by-day history the server already has
      // (fixes phones that were reinstalled before this was added), then back up.
      SharedPreferences.getInstance().then((p) async {
        if (BackendService.instance.googleEmail.value.isNotEmpty && p.getBool('history_merged_v1') != true) {
          final n = await BackendService.instance.restoreHistoryFromServer();
          if (n >= 0) await p.setBool('history_merged_v1', true);
        }
        await BackendService.instance.autoBackup();
      });
      // Post-setup gift box (once, only when Play has an offer and the user is not Pro)
      if (mounted && route == null) await maybeShowSetupGift(context);
      _checkForUpdate();
      // Play Store rating popup at a happy moment (5+ days, 3+ day streak)
      Future.delayed(const Duration(seconds: 4), ReviewService.instance.maybeAsk);
      // Anti-piracy check once a day (what happens is set in the admin dashboard)
      Future.delayed(const Duration(seconds: 6), () {
        if (mounted) IntegrityService.instance.maybeCheck(context);
      });
    });
  }

  /// "A new version is ready" (version info comes from the server's /app/config).
  Future<void> _checkForUpdate() async {
    final cfg = await BackendService.instance.appConfig();
    if (cfg == null || !mounted) return;
    final (code, _) = await NativeBridgeService.instance.getAppVersion();
    final latest = (cfg['latest_version_code'] as num?)?.toInt() ?? 0;
    final minimum = (cfg['min_version_code'] as num?)?.toInt() ?? 0;
    if (latest <= code || !mounted) return;
    final mustUpdate = code < minimum;
    final go = await showDialog<bool>(
      context: context,
      barrierDismissible: !mustUpdate,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(L('Update available'), style: TextStyle(color: Colors.white)),
        content: Text(cfg['update_message'] as String? ?? L('A new version is ready.'),
            style: const TextStyle(color: AppTheme.textGrey)),
        actions: [
          if (!mustUpdate) TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Later'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(L('Update'))),
        ],
      ),
    );
    if (go == true) await NativeBridgeService.instance.openPlayStore();
  }

  void _onRouteRequest() {
    final route = NativeBridgeService.instance.routeRequest.value;
    if (route == null) return;
    // Clear it so the same route (e.g. "battle") can be asked for again later.
    NativeBridgeService.instance.routeRequest.value = null;
    _openRoute(route);
  }

  bool _challengeOpen = false;

  void _openRoute(String route) {
    if (!mounted) return;
    if (route == 'challenge' && !_challengeOpen) {
      _challengeOpen = true;
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ChallengeScreen()))
          .then((_) => _challengeOpen = false);
    } else if (route == 'wrapped') {
      openWrapped(context);
    } else if (route == 'battle') {
      _goToTab(_tabBattle);
    } else if (route == 'stats') {
      setState(() => _currentIndex = _tabProgress);
    } else if (route == 'blocks') {
      setState(() => _currentIndex = 1);
    } else if (route == 'home') {
      setState(() => _currentIndex = 0);
    } else if (route == 'add_widget') {
      // From the "See my reels at a glance" notification
      NativeBridgeService.instance.requestPinWidget(kind: 'reels');
    } else if (route == 'paywall') {
      // From the "Lock reels  Pro" button on the floating card
      openPaywall(context);
    } else if (route == 'manage_subscription') {
      // From the "free trial ends tomorrow" notification
      SharedPreferences.getInstance().then(
          (p) => NativeBridgeService.instance.openManageSubscription(p.getString('trial_product') ?? ''));
    } else if (route == 'rate') {
      if (!StorageService.instance.ratingPromptShown) {
        StorageService.instance.markRatingPromptShown();
        NativeBridgeService.instance.openPlayStore();
      }
    } else if (route.startsWith('invite:')) {
      // Opened from a battle invite link: reelbreak://invite/CODE
      final code = route.substring('invite:'.length);
      setState(() => _currentIndex = _tabBattle);
      showJoinBattleDialog(context, code: code).then((joined) {
        if (joined) _battleKey.currentState?.refresh();
      });
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    NativeBridgeService.instance.routeRequest.removeListener(_onRouteRequest);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      StorageService.instance.syncWithNative();
      _verifyPermissions();
    } else if (state == AppLifecycleState.paused) {
      // Leaving the app: save the latest counts to the cloud (signed-in users)
      BackendService.instance.autoBackup();
    }
  }

  Future<void> _verifyPermissions() async {
    final hasPerms = await NativeBridgeService.instance.areAllPermissionsGranted();
    if (!hasPerms && mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        PageRouteBuilder(
          pageBuilder: (context, anim, secAnim) => const PermissionScreen(),
          transitionsBuilder: (context, anim, secAnim, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
          border: Border(top: BorderSide(color: Color(0xFF1A1813), width: 1)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(
              children: [
                _navItem(0, Icons.home_rounded, t('nav_today')),
                _navItem(1, Icons.lock_rounded, t('nav_blocks')),
                _navItem(_tabBattle, Icons.emoji_events_rounded, t('nav_battle'), dot: true),
                _navItem(_tabProgress, Icons.bar_chart_rounded, t('nav_progress')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label, {bool dot = false}) {
    final selected = _currentIndex == index;
    final color = selected ? AppTheme.primaryPeach : const Color(0xFF7D786C);
    return Expanded(
      child: InkWell(
        onTap: () => _goToTab(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 28, color: color),
                if (dot)
                  Positioned(
                    top: -3,
                    right: -5,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF4861),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.background, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
