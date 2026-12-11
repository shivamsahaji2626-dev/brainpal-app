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
      final saved = prefs.getStringList(_key);
      if (saved != null && saved.length >= 6) {
        _apply({
          'require_pro_for_locks': saved[0],
          'best_plan': saved[1],
          'show_monthly': saved[2],
          'paywall_title': saved[3],
          'paywall_subtitle': saved[4],
          'home_notice': saved[5],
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
  }
}
