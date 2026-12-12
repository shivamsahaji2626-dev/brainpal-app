import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'backend_service.dart';

/// Settings changed from the admin dashboard (/admin → App settings).
/// Loaded from the server's /app/config when the app opens; the last values are kept
/// on the phone so they also work offline.
class RemoteSettings {
  static final RemoteSettings instance = RemoteSettings._();
  RemoteSettings._();

  /// 'default' (use config.dart), 'on', 'off'
  String requireProForLocks = 'default';
  String bestPlan = 'yearly';
  bool showMonthly = true;
  String paywallTitle = '';
  String paywallSubtitle = '';

  /// Real reviews for the Pro screen, set in the admin dashboard (empty = section hidden).
  List<PaywallReview> reviews = const [];

  /// Past days' hour-by-hour chart is Pro only (admin: "Past days hour-by-hour chart").
  bool pastStatsNeedPro = false;
  String _reviewsRaw = '';

  /// Short notice on the Today screen ("Diwali offer: 50% off Pro!"). Empty = none.
  final ValueNotifier<String> homeNotice = ValueNotifier<String>('');

  bool get locksNeedPro => switch (requireProForLocks) {
        'on' => true,
        'off' => false,
        _ => kRequireProForLocks,
      };

  bool get yearlyIsBest => bestPlan != 'monthly';

  static const _key = 'remote_settings_v1';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('locks_need_pro', locksNeedPro);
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
        });
      }
    } catch (_) {}
    refresh();
  }

  Future<void> refresh() async {
    final cfg = await BackendService.instance.appConfig();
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
      ]);
    } catch (_) {}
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
    if (m['past_stats_need_pro'] != null) pastStatsNeedPro = m['past_stats_need_pro'] == 'on';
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
