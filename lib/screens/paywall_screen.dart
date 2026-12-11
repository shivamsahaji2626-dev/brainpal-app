import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../config.dart';
import '../services/analytics_service.dart';
import '../services/billing_service.dart';
import '../services/native_bridge_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/remote_settings.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/login_sheet.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/ui_kit.dart';

/// Opens the Pro screen when a Pro-only feature is used without Pro.
/// Returns true when the user may go on (Pro, or Pro locks switched off in config).
Future<bool> requirePro(BuildContext context) async {
  if (!RemoteSettings.instance.locksNeedPro || StorageService.instance.isPro) return true;
  await openPaywall(context);
  return StorageService.instance.isPro;
}

/// Opens the Pro screen the way the reference app does:
/// login sheet first ("Login or Create an account to upgrade to Pro"),
/// and after buying, "You are Pro now. Sign in so you never lose it".
Future<void> openPaywall(BuildContext context) async {
  final storage = StorageService.instance;
  if (!storage.isPro) {
    if (!await askLoginIfNeeded(context, LoginReason.paywall)) return;
    if (!context.mounted || storage.isPro) return; // Pro came back with the login
  }
  final wasPro = storage.isPro;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => const PaywallScreen()));
  if (!wasPro && storage.isPro && context.mounted && canOfferGoogleLogin && !isGoogleSignedIn) {
    await showLoginSheet(context, reason: LoginReason.postPurchase);
  }
}

/// "BrainPal Pro" subscription screen.
class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  final billing = BillingService.instance;
  final storage = StorageService.instance;
  final remote = RemoteSettings.instance;
  late String _selected = (remote.yearlyIsBest || !remote.showMonthly) ? kProYearlyId : kProMonthlyId;

  @override
  void initState() {
    super.initState();
    billing.message.value = null;
    AnalyticsService.instance.trace('paywall_load', () => billing.init().then((_) => billing.loadProducts()));
    billing.message.addListener(_onMessage);
    AnalyticsService.instance.log('paywall_view');
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _proSku = p.getString('pro_product_id') ?? '');
    });
  }

  String _proSku = '';

  @override
  void dispose() {
    billing.message.removeListener(_onMessage);
    super.dispose();
  }

  void _onMessage() {
    final m = billing.message.value;
    if (m == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    if (storage.isPro) Navigator.of(context).maybePop();
  }

  String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([billing.products, billing.pass, billing.busy, storage.proUntil, storage.hasProSubscription]),
          builder: (context, _) {
            final products = billing.products.value;
            return ListView(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: AppTheme.textGrey, size: 28),
                  ),
                ),
                const Center(child: BrainMascotAvatar(size: 130)),
                const SizedBox(height: 8),
                Text(remote.paywallTitle.isNotEmpty ? remote.paywallTitle : t('pro_title'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.fredoka(fontSize: 34, fontWeight: FontWeight.w700, color: AppTheme.primaryPeach)),
                const SizedBox(height: 6),
                Text(remote.paywallSubtitle.isNotEmpty ? remote.paywallSubtitle : t('pro_sub'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey)),
                const SizedBox(height: 24),
                for (final k in ['pro_b1', 'pro_b2', 'pro_b3', 'pro_b4'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3A2614)),
                          child: const Icon(Icons.check_rounded, color: AppTheme.primaryPeach, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(t(k),
                              style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w600, color: AppTheme.textWhite)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                if (storage.isPro) ...[
                  AppCard(
                    child: Column(
                      children: [
                        Text('✅ ${t('pro_is_on')}',
                            style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                        if (storage.proUntil.value > 0) ...[
                          const SizedBox(height: 4),
                          Text(tf('pro_until', {'t': _date(storage.proUntil.value)}),
                              style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
                        ],
                      ],
                    ),
                  ),
                  if (storage.hasProSubscription.value) ...[
                    const SizedBox(height: 14),
                    // Cancel / change plan / payment method on Google Play
                    OutlineWideButton(
                      label: t('pro_manage'),
                      icon: Icons.manage_accounts_rounded,
                      onTap: () => NativeBridgeService.instance.openManageSubscription(_proSku),
                    ),
                  ],
                ] else ...[
                  if (products.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(t('pro_no_plans'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                    ),
                  // Order, "Best value" and monthly on/off come from the admin dashboard.
                  if (remote.yearlyIsBest || !remote.showMonthly) ...[
                    _plan(kProYearlyId, t('pro_yearly'), billing.product(kProYearlyId), best: true),
                    if (remote.showMonthly) ...[
                      const SizedBox(height: 12),
                      _plan(kProMonthlyId, t('pro_monthly'), billing.product(kProMonthlyId)),
                    ],
                  ] else ...[
                    _plan(kProMonthlyId, t('pro_monthly'), billing.product(kProMonthlyId), best: true),
                    const SizedBox(height: 12),
                    _plan(kProYearlyId, t('pro_yearly'), billing.product(kProYearlyId)),
                  ],
                  if (billing.pass.value != null) ...[
                    const SizedBox(height: 12),
                    _passCard(billing.pass.value!),
                  ],
                  const SizedBox(height: 22),
                  billing.busy.value
                      ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryPeach))
                      : Builder(builder: (context) {
                          final trial = billing.trialOffer(_selected);
                          return PeachButton(
                            label: trial != null ? tf('pro_start_trial', {'n': trial.trialDays}) : t('pro_continue'),
                            onTap: () => billing.buy(_selected, offer: trial != null ? 'trial' : null),
                          );
                        }),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: billing.busy.value ? null : billing.restore,
                      child: Text(t('pro_restore'),
                          style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
                    ),
                  ),
                  Text(t('pro_terms'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSubtle)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _plan(String id, String name, ProductDetails? p, {bool best = false}) {
    final selected = _selected == id;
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
                  Row(
                    children: [
                      Text(name,
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                      if (best) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: AppTheme.primaryPeach, borderRadius: BorderRadius.circular(10)),
                          child: Text(t('pro_best'),
                              style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF5A2E0A))),
                        ),
                      ],
                    ],
                  ),
                  if (billing.trialOffer(id) != null)
                    Text(tf('pro_trial_then', {'n': billing.trialOffer(id)!.trialDays, 'p': p?.price ?? ''}),
                        style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.primaryPeach))
                  else if (p != null && id == kProYearlyId && p.rawPrice > 0)
                    Text('${p.currencySymbol}${(p.rawPrice / 12).toStringAsFixed(0)} / month',
                        style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
                ],
              ),
            ),
            Text(p?.price ?? '—',
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
          ],
        ),
      ),
    );
  }

  /// "Pay once · No AutoPay": 30 days of Pro, paid one time (UPI, cards, wallets).
  Widget _passCard(ProductDetails p) {
    return GestureDetector(
      onTap: billing.busy.value ? null : billing.buyPass,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: AppTheme.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF2A2721), width: 2),
        ),
        child: Row(
          children: [
            const Icon(Icons.qr_code_2_rounded, color: AppTheme.primaryPeach),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tf('pro_pass_title', {'n': kProPassDays}),
                      style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                  Text(t('pro_pass_sub'), style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
                ],
              ),
            ),
            Text(p.price, style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
          ],
        ),
      ),
    );
  }
}
