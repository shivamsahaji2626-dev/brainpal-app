import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../services/analytics_service.dart';
import '../services/billing_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/ui_kit.dart';
import 'special_offer_screen.dart';
import '../services/remote_settings.dart';

/// Shows the post-setup gift once (after the first setup), like the real app:
/// "You've earned a gift for taking the first step!" -> tap one of 3 gift boxes ->
/// it opens and shows the real Play offer (discount, or free trial). Nothing is shown
/// when the user is Pro or Play has no offer.
Future<void> maybeShowSetupGift(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool('setup_gift_shown') == true) return;
  if (!RemoteSettings.instance.paymentsOn.value) return; // payments off in the admin dashboard
  if (StorageService.instance.isPro || !StorageService.instance.isOnboardingCompleted) return;
  final billing = BillingService.instance;
  await billing.init();
  await billing.loadProducts();
  final pct = billing.percentOff(kProYearlyId);
  final trial = billing.trialOffer(kProYearlyId)?.trialDays ?? 0;
  if (pct <= 0 && trial <= 0) return; // no offer on Play -> no gift
  await prefs.setBool('setup_gift_shown', true);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => GiftBoxScreen(percentOff: pct, trialDays: trial),
  ));
}

class GiftBoxScreen extends StatefulWidget {
  final int percentOff;
  final int trialDays;
  const GiftBoxScreen({super.key, required this.percentOff, required this.trialDays});

  @override
  State<GiftBoxScreen> createState() => _GiftBoxScreenState();
}

class _GiftBoxScreenState extends State<GiftBoxScreen> with SingleTickerProviderStateMixin {
  bool _intro = true; // "You've earned a gift" page first
  int? _opened;
  late final AnimationController _shake =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void initState() {
    super.initState();
    AnalyticsService.instance.log('setup_gift_view');
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  String get _giftText => widget.percentOff > 0
      ? tf('gift_pct_off', {'n': widget.percentOff})
      : tf('gift_trial', {'n': widget.trialDays});

  void _open(int i) {
    if (_opened != null) return;
    HapticFeedback.heavyImpact();
    _shake.stop();
    setState(() => _opened = i);
    AnalyticsService.instance.log('setup_gift_opened', {'box': i});
  }

  void _claim() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const SpecialOfferScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: _intro ? _introPage() : _boxesPage(),
        ),
      ),
    );
  }

  Widget _introPage() {
    return Column(
      children: [
        const Spacer(),
        const BrainMascotAvatar(size: 140),
        const SizedBox(height: 22),
        Text(t('gift_earned'),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite, height: 1.15)),
        const SizedBox(height: 12),
        Text(t('gift_earned_sub'),
            textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey)),
        const Spacer(),
        PeachButton(label: t('gift_unlock'), onTap: () => setState(() => _intro = false)),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('gift_later'),
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
        ),
      ],
    );
  }

  Widget _boxesPage() {
    final opened = _opened != null;
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, color: AppTheme.textGrey, size: 28),
          ),
        ),
        const Spacer(),
        Text(opened ? t('gift_yours') : t('gift_choose'),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
        const SizedBox(height: 8),
        Text(opened ? t('gift_one_time') : t('gift_tap_box'),
            textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey)),
        const SizedBox(height: 40),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [for (var i = 0; i < 3; i++) _box(i)],
        ),
        const SizedBox(height: 40),
        AnimatedOpacity(
          opacity: opened ? 1 : 0,
          duration: const Duration(milliseconds: 300),
          child: Column(
            children: [
              Text(_giftText,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.fredoka(fontSize: 40, fontWeight: FontWeight.w700, color: AppTheme.primaryPeach)),
              if (widget.percentOff > 0)
                Text(t('gift_on_yearly'), style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
            ],
          ),
        ),
        const Spacer(),
        if (opened) PeachButton(label: t('gift_claim'), onTap: _claim),
      ],
    );
  }

  Widget _box(int i) {
    final isOpen = _opened == i;
    final dim = _opened != null && !isOpen;
    return GestureDetector(
      onTap: () => _open(i),
      child: AnimatedBuilder(
        animation: _shake,
        builder: (context, child) {
          // Small wobble, each box a bit out of step, until one is opened.
          final a = _opened == null ? sin((_shake.value * 2 * pi) + i * 1.3) * 0.08 : 0.0;
          return Transform.rotate(angle: a, child: child);
        },
        child: AnimatedScale(
          scale: isOpen ? 1.25 : (dim ? 0.85 : 1),
          duration: const Duration(milliseconds: 300),
          child: AnimatedOpacity(
            opacity: dim ? 0.35 : 1,
            duration: const Duration(milliseconds: 300),
            child: Text(isOpen ? '🎉' : '🎁', style: const TextStyle(fontSize: 72)),
          ),
        ),
      ),
    );
  }
}
