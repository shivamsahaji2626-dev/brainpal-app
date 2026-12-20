import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/native_bridge_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/ui_kit.dart';
import 'settings_screen.dart';
import 'challenge_screen.dart';
import 'wrapped_screen.dart';
import 'paywall_screen.dart';
import '../services/analytics_service.dart';
import '../widgets/login_sheet.dart';
import '../services/remote_settings.dart';
import '../services/auto_tr.dart';
import '../widgets/accessibility_disclosure.dart';

/// "Today" tab: one ring, the mascot, today's count and one big button.
class DashboardScreen extends StatefulWidget {
  /// Lets the Today screen jump to another tab (e.g. Blocks).
  final ValueChanged<int>? onOpenTab;
  const DashboardScreen({super.key, this.onOpenTab});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final storage = StorageService.instance;

  Timer? _ticker;
  bool _accessibilityOn = true;
  bool _comebackDismissed = false;
  int _tick = 0;

  Future<void> _checkAccessibility() async {
    final on = await NativeBridgeService.instance.isAccessibilityGranted();
    if (mounted && on != _accessibilityOn) setState(() => _accessibilityOn = on);
  }

  @override
  void initState() {
    super.initState();
    _checkAccessibility();
    storage.syncWithNative();
    RemoteSettings.instance.homeNotice.addListener(_refresh);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      // Refresh the lock countdown every second, accessibility every 10 s.
      if (storage.lockState.value['locked'] == true) setState(() {});
      if (++_tick % 10 == 0) _checkAccessibility();
    });
  }

  @override
  void dispose() {
    RemoteSettings.instance.homeNotice.removeListener(_refresh);
    _ticker?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _formatRemaining(int untilMs) {
    final diff = untilMs - DateTime.now().millisecondsSinceEpoch;
    final total = diff > 0 ? diff ~/ 1000 : 0;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: AnimatedBuilder(
            animation: Listenable.merge([
              storage.todayReelsCount,
              storage.lockState,
              storage.dailyLimit,
              storage.currentStreak,
              storage.historyVersion,
            ]),
            builder: (context, _) {
              final count = storage.todayReelsCount.value;
              final limit = storage.dailyLimit.value;
              final lock = storage.lockState.value;
              final banner = _topBanner(count, limit);
              return Column(
                children: [
                  _topBar(),
                  Expanded(child: Center(child: _ring(count, limit, lock))),
                  if (banner != null) ...[banner, const SizedBox(height: 14)],
                  _mainButton(lock),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // ── Top bar: avatar (opens profile) + streak pill ──────────────────────────
  Widget _topBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ProfileAvatar(
          size: 52,
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
        GestureDetector(
          onTap: () => widget.onOpenTab?.call(3),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF231A12),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: const Color(0xFF5A4126), width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🔥', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 6),
                Text('${storage.currentStreak.value}',
                    style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── Big ring with mascot and count ─────────────────────────────────────────
  Widget _ring(int count, int limit, Map<String, dynamic> lock) {
    final locked = lock['locked'] == true;
    final fraction = limit > 0 ? (count / limit).clamp(0.0, 1.0) : 0.0;
    final over = count >= limit && limit > 0;
    final Color ringColor = over
        ? AppTheme.accentRed
        : (fraction >= 0.8 ? const Color(0xFFFFA24D) : const Color(0xFFFFE3B8));

    final String sub;
    if (locked) {
      sub = tf('locked_opens', {'t': _formatRemaining(lock['untilMs'] as int? ?? 0)});
    } else if (over) {
      sub = count == limit ? t('limit_reached') : tf('over_by', {'n': count - limit, 'limit': limit});
    } else {
      sub = Lf('{0} left of {1}', [limit - count, limit]);
    }

    return LayoutBuilder(builder: (context, c) {
      final size = math.min(c.maxWidth, c.maxHeight).clamp(200.0, 320.0).toDouble();
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(fraction.toDouble(), ringColor),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              BrainMascotAvatar(size: size * 0.3, mood: moodForCount(count, limit)),
              Text(
                '$count',
                style: GoogleFonts.outfit(
                  fontSize: size * 0.24,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textWhite,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 10),
              _subLine(sub, locked, over, limit, count),
            ],
          ),
        ),
      );
    });
  }

  Widget _subLine(String text, bool locked, bool over, int limit, int count) {
    if (locked || over) {
      return Text(text,
          style: GoogleFonts.inter(fontSize: 16, color: locked ? AppTheme.primaryPeach : AppTheme.accentRed));
    }
    // "136 left of 200" with the number in cream
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${limit - count}', style: const TextStyle(color: AppTheme.cream)),
        TextSpan(text: ' ${tf('left_of', {'limit': limit})}', style: const TextStyle(color: AppTheme.textGrey)),
      ]),
      style: GoogleFonts.inter(fontSize: 17),
    );
  }

  // ── Main button ───────────────────────────────────────────────────────────
  Widget _mainButton(Map<String, dynamic> lock) {
    final locked = lock['locked'] == true;
    if (locked && lock['allowChallenge'] == true) {
      return PeachButton(
        label: t('unlock_challenge'),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChallengeScreen())),
      );
    }
    if (locked) {
      return PeachButton(label: t('reels_locked'), icon: Icons.lock_rounded, onTap: () => widget.onOpenTab?.call(1));
    }
    return PeachButton(label: t('lock_reels'), onTap: _showQuickLock);
  }

  Future<void> _showQuickLock() async {
    if (!await requirePro(context)) return;
    if (!mounted) return;
    final now = DateTime.now();
    var morning = DateTime(now.year, now.month, now.day, 7);
    if (!morning.isAfter(now)) morning = morning.add(const Duration(days: 1));
    // Same choices as the real app: 1 hour / 3 hours / Overnight (till 7 am)
    final choice = await showChoiceSheet<DateTime>(context, t('lock_for'), [
      (t('opt_1h'), now.add(const Duration(hours: 1))),
      (t('opt_3h'), now.add(const Duration(hours: 3))),
      ('${t('opt_overnight')} · ${t('opt_till7')}', morning),
    ]);
    if (choice == null) return;
    await storage.quickLock(null, until: choice);
    AnalyticsService.instance.log('lock_reels', {'minutes': choice.difference(DateTime.now()).inMinutes});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('snack_locked'))));
    }
  }

  // ── One small banner at most (setup problem, streak repair, tips) ──────────
  Widget? _topBanner(int count, int limit) {
    if (!_accessibilityOn) {
      final fallback = storage.fallbackActive.value;
      return _banner(
        fallback ? t('backup_on') : t('counting_stopped'),
        fallback ? t('backup_on_sub') : t('counting_stopped_sub'),
        t('fix'),
        () async {
          // Google Play: explain the Accessibility data use and get consent first.
          if (await confirmAccessibilityDisclosure(context)) {
            await NativeBridgeService.instance.openAccessibilitySettings();
          }
        },
        danger: !fallback,
      );
    }
    // Notice written in the admin dashboard (e.g. an offer)
    final notice = RemoteSettings.instance.homeNotice.value;
    if (notice.isNotEmpty && !storage.noticeDismissed(notice)) {
      return _banner(
        '📣 ReelBreak',
        notice,
        (storage.isPro || !RemoteSettings.instance.paymentsOn.value) ? 'OK' : 'Pro',
        () async {
          if (storage.isPro || !RemoteSettings.instance.paymentsOn.value) {
            await storage.dismissNotice(notice);
          } else {
            await openPaywall(context);
          }
          if (mounted) setState(() {});
        },
        onClose: () async {
          await storage.dismissNotice(notice);
          if (mounted) setState(() {});
        },
      );
    }
    // "Create an account to save your progress, even on a new phone." (reference app's home card)
    if (canOfferGoogleLogin && !isGoogleSignedIn && !storage.signInCardHidden && (storage.isPro || storage.signInCardDue)) {
      return _banner(
        t('home_signin_title'),
        storage.isPro ? t('home_signin_text_pro') : t('home_signin_text'),
        t('home_signin_action'),
        () async {
          final r = await showLoginSheet(context, reason: LoginReason.saveProgress);
          if (r == LoginResult.skipped) await storage.hideSignInCard();
          if (mounted) setState(() {});
        },
        onClose: () async {
          await storage.hideSignInCard();
          if (mounted) setState(() {});
        },
      );
    }
    if (storage.canRepairYesterday && storage.repairsLeftThisMonth > 0) {
      return _banner(
        Lf('Yesterday: {0} reels', [storage.yesterdayCount]),
        Lf('Save your {0}-day streak? {1} repairs left.', [storage.streakBeforeYesterday, storage.repairsLeftThisMonth]),
        L('Repair'),
        () async {
          if (await storage.repairYesterday() && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Streak repaired 🔥'))));
          }
          if (mounted) setState(() {});
        },
      );
    }
    final suggestion = storage.suggestedLowerLimit;
    if (suggestion != null) {
      return _banner(
        Lf('7 days under {0} 🎉', [limit]),
        Lf('Try a limit of {0} next week?', [suggestion]),
        Lf('Make it {0}', [suggestion]),
        () async {
          await storage.setDailyLimit(suggestion);
          if (mounted) setState(() {});
        },
        onClose: () async {
          await storage.dismissLimitSuggestion();
          if (mounted) setState(() {});
        },
      );
    }
    final since = storage.comebackSince;
    if (since != null && !_comebackDismissed) {
      return _banner(L('Welcome back 👋'), L('Good to see you again.'), 'OK', () => setState(() => _comebackDismissed = true));
    }
    if (storage.isBestWeekSoFar) {
      return _banner(L('Best week yet 🏆'), L('Fewest reels since you started.'), L('See'),
          () => openWrapped(context));
    }
    return null;
  }

  Widget _banner(String title, String body, String cta, VoidCallback onTap,
      {bool danger = false, VoidCallback? onClose}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: danger ? const Color(0xFF2E1414) : AppTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: danger ? AppTheme.accentRed.withValues(alpha: 0.5) : const Color(0xFF26231C)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                const SizedBox(height: 2),
                Text(body, style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              ],
            ),
          ),
          TextButton(
            onPressed: onTap,
            child: Text(cta, style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded, size: 18, color: AppTheme.textGrey),
            ),
        ],
      ),
    );
  }
}

/// Grey track + light progress arc that starts at the top.
class _RingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  _RingPainter(this.fraction, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.shortestSide / 2 - stroke);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = AppTheme.ringTrack
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.fraction != fraction || old.color != color;
}
