import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'backend_service.dart';
import 'billing_service.dart';
import 'storage_service.dart';

/// Settings changed from the admin dashboard (/admin → App settings).
/// Loaded from the server's /app/config when the app opens; the last values are kept
/// on the phone so they also work offline.
class RemoteSettings {
  static final RemoteSettings instance = RemoteSettings._();
  RemoteSettings._();

  /// Admin "Payments in the app": false = no Pro screen, offers, gift box or UPI anywhere.
  /// Off until the server says otherwise (first launch, no internet).
  final ValueNotifier<bool> paymentsOn = ValueNotifier<bool>(false);

  /// While payments are off: 'free' = everyone gets Pro features, 'locked' = "coming soon".
  String proWhenPaymentsOff = 'free';

  /// 'default' (use config.dart), 'on', 'off'
  String requireProForLocks = 'default';
  String bestPlan = 'yearly';
  bool showMonthly = true;
  String paywallTitle = '';
  String paywallSubtitle = '';

  /// Real reviews for the Pro screen, set in the admin dashboard (empty = section hidden).
  List<PaywallReview> reviews = const [];

  /// Razorpay UPI (from /app/config "upi"): mode off | choice | test, and the plans.
  String upiMode = 'off';
  List<UpiPlan> upiPlans = const [];
  bool get upiEnabled => upiMode != 'off' && upiPlans.isNotEmpty;

  /// Past days' hour-by-hour chart is always Pro only.
  final bool pastStatsNeedPro = true;
  String _reviewsRaw = '';

  /// Short notice on the Today screen ("Diwali offer: 50% off Pro!"). Empty = none.
  final ValueNotifier<String> homeNotice = ValueNotifier<String>('');

  /// Locks are always Pro only (only people who bought Pro get Pro features).
  bool get locksNeedPro => true;

  bool get yearlyIsBest => bestPlan != 'monthly';

  static const _key = 'remote_settings_v1';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('locks_need_pro', locksNeedPro);
      try {
        final u = prefs.getString('upi_config_v1');
        if (u != null) _applyUpi(jsonDecode(u));
      } catch (_) {}
      final saved = prefs.getStringList(_key);
      if (saved != null && saved.length >= 6) {
        _apply({
          'require_pro_for_locks': saved[0],
          'best_plan': saved[1],
          'show_monthly': saved[2],
          'paywall_title': saved[3],
          'paywall_subtitle': saved[4],
          'home_notice': saved[5],
          if (saved.length >= 7) 'paywall_reviews': saved[6],
          if (saved.length >= 8) 'past_stats_need_pro': saved[7],
          if (saved.length >= 10) 'payments': saved[8],
          if (saved.length >= 10) 'pro_when_payments_off': saved[9],
        });
      }
    } catch (_) {}
    refresh();
  }

  Future<void> refresh() async {
    final cfg = await BackendService.instance.appConfig();
    _applyUpi(cfg?['upi']);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (cfg?['upi'] != null) await prefs.setString('upi_config_v1', jsonEncode(cfg!['upi']));
    } catch (_) {}
    final s = cfg?['settings'];
    if (s is! Map) return;
    final m = s.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
    _apply(m);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, [
        requireProForLocks,
        bestPlan,
        showMonthly ? 'true' : 'false',
        paywallTitle,
        paywallSubtitle,
        homeNotice.value,
        _reviewsRaw,
        pastStatsNeedPro ? 'on' : 'off',
        paymentsOn.value ? 'on' : 'off',
        proWhenPaymentsOff,
      ]);
    } catch (_) {}
  }

  void _applyUpi(dynamic u) {
    if (u is! Map) return;
    upiMode = (u['enabled'] == true) ? (u['mode']?.toString() ?? 'off') : 'off';
    final list = u['plans'];
    upiPlans = list is List
        ? list
            .whereType<Map>()
            .map((p) => UpiPlan(p['id'].toString(), (p['rupees'] as num?)?.toInt() ?? 0, (p['days'] as num?)?.toInt() ?? 0))
            .where((p) => p.rupees > 0)
            .toList()
        : const [];
    BillingService.instance.applyUpiMode(upiEnabled && paymentsOn.value ? upiMode : 'off');
  }

  /// Gives everyone the Pro features while payments are off (if the admin chose "free"),
  /// and tells the native side (locks, floating card) the same.
  void _applyPayments() {
    final free = !paymentsOn.value && proWhenPaymentsOff == 'free';
    StorageService.instance.freePro.value = free;
    BillingService.instance.applyUpiMode(paymentsOn.value && upiEnabled ? upiMode : 'off');
    SharedPreferences.getInstance().then((p) async {
      await p.setBool('free_pro', free);
      await p.setBool('payments_on', paymentsOn.value);
    }).catchError((_) {});
  }

  void _apply(Map<String, String> m) {
    requireProForLocks = m['require_pro_for_locks'] ?? requireProForLocks;
    bestPlan = m['best_plan'] ?? bestPlan;
    showMonthly = (m['show_monthly'] ?? (showMonthly ? 'true' : 'false')) != 'false';
    paywallTitle = (m['paywall_title'] ?? paywallTitle).trim();
    paywallSubtitle = (m['paywall_subtitle'] ?? paywallSubtitle).trim();
    homeNotice.value = (m['home_notice'] ?? homeNotice.value).trim();
    _reviewsRaw = m['paywall_reviews'] ?? _reviewsRaw;
    reviews = PaywallReview.parse(_reviewsRaw);
    if (m.containsKey('payments')) paymentsOn.value = m['payments'] == 'on';
    final when = m['pro_when_payments_off'];
    if (when == 'free' || when == 'locked') proWhenPaymentsOff = when!;
    _applyPayments();
    // The floating "Lock reels" card (native) shows a Pro chip / opens the paywall from this.
    SharedPreferences.getInstance().then((p) => p.setBool('locks_need_pro', locksNeedPro)).catchError((_) => true);
  }
}

/// One review line from the admin dashboard: "Name | 5 | review text".
class PaywallReview {
  final String name;
  final int stars;
  final String text;
  const PaywallReview(this.name, this.stars, this.text);

  static List<PaywallReview> parse(String raw) {
    final out = <PaywallReview>[];
    for (final line in raw.split('\n')) {
      final parts = line.split('|').map((e) => e.trim()).toList();
      if (parts.length < 3 || parts[0].isEmpty) continue;
      final text = parts.sublist(2).join(' | ').trim();
      if (text.isEmpty) continue;
      out.add(PaywallReview(parts[0], (int.tryParse(parts[1]) ?? 5).clamp(1, 5), text));
    }
    return out;
  }
}

/// A plan paid once with UPI (Razorpay): "year" (365 days) or "pass" (30 days).
class UpiPlan {
  final String id;
  final int rupees;
  final int days;
  const UpiPlan(this.id, this.rupees, this.days);
}
