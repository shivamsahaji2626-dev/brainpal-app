import 'package:shared_preferences/shared_preferences.dart';

import 'native_bridge_service.dart';
import 'storage_service.dart';
import 'analytics_service.dart';

/// Asks for a Play Store rating with Google's in-app review popup, at a happy moment:
/// the app has been used for 5+ days, the user is on a 3+ day streak (under the limit),
/// and we have not asked in the last 60 days (at most 3 times ever).
class ReviewService {
  static final ReviewService instance = ReviewService._();
  ReviewService._();

  static const _firstKey = 'review_first_open_ms';
  static const _lastKey = 'review_last_ask_ms';
  static const _countKey = 'review_ask_count';

  Future<void> maybeAsk() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final first = prefs.getInt(_firstKey) ?? 0;
      if (first == 0) {
        await prefs.setInt(_firstKey, now);
        return;
      }
      const day = 24 * 60 * 60 * 1000;
      final last = prefs.getInt(_lastKey) ?? 0;
      final count = prefs.getInt(_countKey) ?? 0;
      if (now - first < 5 * day) return;
      if (count >= 3 || now - last < 60 * day) return;
      if (StorageService.instance.currentStreak.value < 3) return;
      await prefs.setInt(_lastKey, now);
      await prefs.setInt(_countKey, count + 1);
      AnalyticsService.instance.log('review_prompt');
      await NativeBridgeService.instance.requestReview();
    } catch (_) {}
  }
}
