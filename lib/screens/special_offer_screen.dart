import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import '../theme/app_theme.dart';
import '../services/analytics_service.dart';
import '../services/billing_service.dart';
import '../services/storage_service.dart';
import '../widgets/ui_kit.dart';

/// "Special offer" (shown when someone leaves onboarding without Pro).
/// Prices come from Google Play: an offer tagged "discount" on each plan
/// (Play Console → Subscriptions → plan → Add offer). Without such an offer,
/// the normal prices are shown.
class SpecialOfferScreen extends StatefulWidget {
  const SpecialOfferScreen({super.key});

  @override
  State<SpecialOfferScreen> createState() => _SpecialOfferScreenState();
}

class _SpecialOfferScreenState extends State<SpecialOfferScreen> {
  final billing = BillingService.instance;
  final storage = StorageService.instance;
  String _selected = kProYearlyId;
  Timer? _timer;
  int _deadlineMs = 0;

  @override
  void initState() {
    super.initState();
    billing.message.value = null;
    billing.init().then((_) => billing.loadProducts());
    billing.message.addListener(_onMessage);
    AnalyticsService.instance.log('special_offer_view');
    _startDeadline();
  }

  /// The offer is shown for 3 hours from the first time this screen opens.
  Future<void> _startDeadline() async {
    final prefs = await SharedPreferences.getInstance();
    var d = prefs.getInt('offer_deadline_ms') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (d == 0) {
      d = now + const Duration(hours: 3).inMilliseconds;
      await prefs.setInt('offer_deadline_ms', d);
    }
    if (!mounted) return;
    setState(() => _deadlineMs = d);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    billing.message.removeListener(_onMessage);
    super.dispose();
  }

  void _onMessage() {
    final m = billing.message.value;
    if (m == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    if (storage.isPro) Navigator.of(context).maybePop();
  }

  String _left() {
    final ms = _deadlineMs - DateTime.now().millisecondsSinceEpoch;
    if (ms <= 0) return '';
    final s = ms ~/ 1000;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(s ~/ 3600)} : ${two((s % 3600) ~/ 60)} : ${two(s % 60)}';
  }

  /// Percent off for a plan's discount offer (first period price vs. normal price).
  int _percentOff(String id) {
    final o = billing.discountOffer(id);
    final first = o?.first, normal = o?.recurring;
    if (first == null || normal == null || normal.priceAmountMicros == 0) return 0;
    return (100 - first.priceAmountMicros * 100 / normal.priceAmountMicros).round();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([billing.products, billing.busy]),
          builder: (context, _) {
            final offerActive = _deadlineMs > DateTime.now().millisecondsSinceEpoch;
            final best = [kProYearlyId, kProMonthlyId].map(_percentOff).fold<int>(0, (a, b) => a > b ? a : b);
            final hasDiscount = offerActive && best > 0;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: AppTheme.textGrey, size: 28),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFDF9E), Color(0xFFFFC067)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    children: [
                      Text(hasDiscount ? '$best%' : 'Pro',
                          style: GoogleFonts.outfit(
                              fontSize: 54, fontWeight: FontWeight.w900, color: const Color(0xFF5E2E00), height: 1)),
                      Text(hasDiscount ? t('offer_discount') : t('pro_title'),
                          style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: const Color(0xFF5E2E00))),
                      if (hasDiscount) ...[
                        const SizedBox(height: 10),
                        Text(tf('offer_ends_in', {'t': _left()}),
                            style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF7A3E08))),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (billing.products.value.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(t('pro_no_plans'),
                        textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                  ),
                _planCard(kProYearlyId, t('pro_yearly'), hasDiscount),
                const SizedBox(height: 12),
                _planCard(kProMonthlyId, t('pro_monthly'), hasDiscount),
                const SizedBox(height: 22),
                billing.busy.value
                    ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryPeach))
                    : PeachButton(
                        label: t('pro_continue'),
                        onTap: () => billing.buy(_selected,
                            offer: hasDiscount && billing.discountOffer(_selected) != null ? 'discount' : null),
                      ),
                const SizedBox(height: 12),
                Text(t('pro_terms'),
                    textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSubtle)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _planCard(String id, String name, bool showDiscount) {
    final selected = _selected == id;
    final base = billing.product(id);
    final offer = showDiscount ? billing.discountOffer(id) : null;
    final pct = offer != null ? _percentOff(id) : 0;
    return GestureDetector(
      onTap: () => setState(() => _selected = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF2A1C10) : AppTheme.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? AppTheme.primaryPeach : const Color(0xFF2A2721), width: 2),
        ),
        child: Row(
          children: [
            Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: selected ? AppTheme.primaryPeach : AppTheme.textGrey),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text(name, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                    if (pct > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: AppTheme.primaryPeach, borderRadius: BorderRadius.circular(10)),
                        child: Text(tf('offer_pct_off', {'n': pct}),
                            style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF5A2E0A))),
                      ),
                    ],
                  ]),
                  if (offer != null && offer.recurring != null)
                    Text(tf('offer_then', {'p': offer.recurring!.formattedPrice}),
                        style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (offer != null && base != null)
                  Text(base.price,
                      style: GoogleFonts.inter(
                          fontSize: 13, color: AppTheme.textGrey, decoration: TextDecoration.lineThrough)),
                Text(offer?.first?.formattedPrice ?? _price(base),
                    style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _price(ProductDetails? p) => p?.price ?? '—';
}
