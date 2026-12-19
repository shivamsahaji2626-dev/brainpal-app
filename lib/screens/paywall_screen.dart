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
import 'upi_checkout_screen.dart';
import '../services/auto_tr.dart';

/// Opens the Pro screen when a Pro-only feature is used without Pro.
/// Returns true when the user may go on (= has Pro).
Future<bool> requirePro(BuildContext context) async {
  if (StorageService.instance.isPro) return true;
  await openPaywall(context);
  return StorageService.instance.isPro;
}

/// Opens the Pro screen the way the reference app does:
/// login sheet first ("Login or Create an account to upgrade to Pro"),
/// and after buying, "You are Pro now. Sign in so you never lose it".
Future<void> openPaywall(BuildContext context) async {
  final storage = StorageService.instance;
  // Admin switched payments Off: no Pro screen. Locked Pro features say "coming soon".
  if (!RemoteSettings.instance.paymentsOn.value) {
    if (!storage.isPro) await showProComingSoon(context);
    return;
  }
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

/// Shown instead of the Pro screen while payments are switched off in the admin dashboard
/// (and Pro features are set to "Locked").
Future<void> showProComingSoon(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L('Pro is coming soon ✨')),
      content: Text(L('Pro features will open here very soon. Thank you for waiting!')),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(L('OK'))),
      ],
    ),
  );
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
    billing.abandoned.addListener(_onAbandoned);
    billing.upiChoice.addListener(_onUpiChoice);
    AnalyticsService.instance.log('paywall_view');
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _proSku = p.getString('pro_product_id') ?? '');
    });
  }

  String _proSku = '';

  @override
  void dispose() {
    billing.message.removeListener(_onMessage);
    billing.abandoned.removeListener(_onAbandoned);
    billing.upiChoice.removeListener(_onUpiChoice);
    super.dispose();
  }

  /// Google's choice screen -> user picked "BrainPal UPI": open our Razorpay checkout.
  /// Monthly maps to the 30-day pass, yearly to "pay once for 1 year".
  Future<void> _onUpiChoice() async {
    final c = billing.upiChoice.value;
    if (c == null || !mounted) return;
    billing.upiChoice.value = null;
    final plans = remote.upiPlans.map((p) => p.id).toList();
    var plan = c.productId == kProMonthlyId ? 'pass' : 'year';
    if (!plans.contains(plan) && plans.isNotEmpty) plan = plans.first;
    final ok = await openUpiCheckout(context, plan: plan, externalToken: c.externalTransactionToken);
    if (ok && mounted) Navigator.of(context).maybePop();
  }

  bool _abandonSheetOpen = false;

  /// Like the real app: "Payment didn't finish? Pick up where you left off."
  Future<void> _onAbandoned() async {
    final a = billing.abandoned.value;
    if (a == null || !mounted || _abandonSheetOpen) return;
    _abandonSheetOpen = true;
    final canMonthly = a.productId == kProYearlyId && remote.showMonthly && billing.product(kProMonthlyId) != null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t('co_title'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              const SizedBox(height: 6),
              Text(t('co_sub'), textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
              const SizedBox(height: 22),
              PeachButton(label: t('co_try_again'), onTap: () => Navigator.pop(ctx, 'retry')),
              if (canMonthly) ...[
                const SizedBox(height: 10),
                OutlineWideButton(label: t('co_monthly'), icon: Icons.calendar_month_rounded, onTap: () => Navigator.pop(ctx, 'monthly')),
              ],
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'later'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(t('co_later'),
                      style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _abandonSheetOpen = false;
    if (!mounted) return;
    switch (choice) {
      case 'retry':
        a.productId == kProPassId ? billing.buyPass() : billing.buy(a.productId, offer: a.offer);
        break;
      case 'monthly':
        setState(() => _selected = kProMonthlyId);
        billing.buy(kProMonthlyId, offer: billing.trialOffer(kProMonthlyId) != null ? 'trial' : null);
        break;
      case 'later':
        final at = await billing.remindCheckoutLater();
        if (mounted) {
          final hh = TimeOfDay.fromDateTime(at).format(context);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tf('co_reminded', {'t': hh}))));
        }
        break;
      default:
        billing.abandoned.value = null;
    }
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
                  // TEST mode only (admin): try the Razorpay UPI checkout before Google
                  // approves User Choice Billing. Never leave this on for a public release.
                  if (remote.upiMode == 'test' && remote.upiEnabled) ...[
                    const SizedBox(height: 10),
                    OutlineWideButton(
                      label: t('upi_test_button'),
                      icon: Icons.qr_code_2_rounded,
                      onTap: () async {
                        final ok = await openUpiCheckout(context, plan: _selected == kProMonthlyId ? 'pass' : 'year');
                        if (ok && context.mounted) Navigator.of(context).maybePop();
                      },
                    ),
                  ],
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
                  // Free trial timeline: Today -> reminder -> charge day
                  if (billing.trialOffer(_selected) != null) ...[
                    const SizedBox(height: 26),
                    _trialTimeline(billing.trialOffer(_selected)!.trialDays, billing.product(_selected)?.price ?? ''),
                  ],
                  // Real reviews (set by the admin, hidden when empty)
                  if (remote.reviews.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    _reviews(),
                  ],
                  const SizedBox(height: 18),
                  _howToCancel(),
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

  /// Like the real app: "Today · Full access unlocks", "Day N-1 · We remind you",
  /// "Day N · Trial ends and you're charged X. Cancel anytime before."
  Widget _trialTimeline(int days, String price) {
    final rows = <(IconData, String, String)>[
      (Icons.lock_open_rounded, t('pw_tl_today'), t('pw_tl_today_sub')),
      if (days > 1) (Icons.notifications_active_rounded, tf('pw_tl_day', {'n': days - 1}), t('pw_tl_remind_sub')),
      (Icons.workspace_premium_rounded, tf('pw_tl_day', {'n': days}), tf('pw_tl_charge_sub', {'p': price})),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tf('pro_trial_then', {'n': days, 'p': price}),
              style: GoogleFonts.outfit(fontSize: 19, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
          const SizedBox(height: 14),
          for (var i = 0; i < rows.length; i++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == 0 ? AppTheme.primaryPeach : const Color(0xFF3A2614),
                      ),
                      child: Icon(rows[i].$1, size: 18, color: i == 0 ? const Color(0xFF5A2E0A) : AppTheme.primaryPeach),
                    ),
                    if (i < rows.length - 1) Container(width: 3, height: 30, color: const Color(0xFF3A2614)),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rows[i].$2,
                            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                        Text(rows[i].$3, style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// Reviews typed in by the admin (real ones from the Play Store), swipe sideways.
  Widget _reviews() {
    final list = remote.reviews;
    return SizedBox(
      height: 170,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final r = list[i];
          return Container(
            width: 260,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('★' * r.stars, style: const TextStyle(color: Color(0xFFFFB36B), fontSize: 16, letterSpacing: 2)),
                const SizedBox(height: 8),
                Expanded(
                  child: Text(r.text,
                      overflow: TextOverflow.fade,
                      style: GoogleFonts.inter(fontSize: 14, height: 1.35, color: AppTheme.textWhite)),
                ),
                const SizedBox(height: 6),
                Text(r.name, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
              ],
            ),
          );
        },
      ),
    );
  }

  /// "How do I cancel?" -> "Open Settings → Subscriptions → Cancel. Takes under a minute."
  Widget _howToCancel() {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        iconColor: AppTheme.textGrey,
        collapsedIconColor: AppTheme.textGrey,
        title: Text(t('pw_cancel_q'),
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(t('pw_cancel_a'), style: GoogleFonts.inter(fontSize: 14, height: 1.4, color: AppTheme.textGrey)),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => NativeBridgeService.instance.openManageSubscription(_proSku),
              child: Text(t('pro_manage'), style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.primaryPeach)),
            ),
          ),
        ],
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
