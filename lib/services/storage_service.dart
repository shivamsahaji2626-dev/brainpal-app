import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native_bridge_service.dart';
import 'auto_tr.dart';

/// Apps BrainPal can count. Keys must match BrainPalStore.kt on the native side.
class TrackedApp {
  final String key;
  final String label;
  final String packageName;
  const TrackedApp(this.key, this.label, this.packageName);
}

const List<TrackedApp> kTrackedApps = [
  TrackedApp('instagram', 'Instagram Reels', 'com.instagram.android'),
  TrackedApp('youtube', 'YouTube Shorts', 'com.google.android.youtube'),
  TrackedApp('facebook', 'Facebook Reels', 'com.facebook.katana'),
  TrackedApp('snapchat', 'Snapchat Spotlight', 'com.snapchat.android'),
  TrackedApp('tiktok', 'TikTok', 'com.zhiliaoapp.musically'),
];

/// A lock schedule: reels closed on [days] (1 = Mon … 7 = Sun) from [startMin] to [endMin].
class LockSchedule {
  final String id;
  final List<int> days;
  final int startMin;
  final int endMin;
  final bool enabled;
  const LockSchedule({required this.id, required this.days, required this.startMin, required this.endMin, this.enabled = true});

  Map<String, dynamic> toJson() => {'id': id, 'days': days, 'start': startMin, 'end': endMin, 'enabled': enabled};
  factory LockSchedule.fromJson(Map<String, dynamic> j) => LockSchedule(
        id: j['id'] as String? ?? '${DateTime.now().millisecondsSinceEpoch}',
        days: ((j['days'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        startMin: (j['start'] as num?)?.toInt() ?? 0,
        endMin: (j['end'] as num?)?.toInt() ?? 0,
        enabled: j['enabled'] != false,
      );
  LockSchedule copyWith({bool? enabled}) =>
      LockSchedule(id: id, days: days, startMin: startMin, endMin: endMin, enabled: enabled ?? this.enabled);
}

/// One reels session logged by the native service (for Weekly Wrapped).
class ReelSession {
  final DateTime start;
  final DateTime end;
  final int reels;
  final String app;
  ReelSession(this.start, this.end, this.reels, this.app);
  Duration get duration => end.difference(start);
}

/// Everything shown on the Weekly Wrapped screen.
class WrappedData {
  final int total;
  final int seconds;
  final int lastWeekTotal;
  final List<int> daily; // Mon..Sun
  final Map<String, int> apps;
  final ReelSession? longest;
  final int peakHour; // -1 if none
  final List<int> hourly; // 24 buckets for the week
  final String personality;
  final String personalityLine;
  final String personalityEmoji;
  final int sessions;
  final int daysUnderLimit;
  WrappedData({
    required this.total,
    required this.seconds,
    required this.lastWeekTotal,
    required this.daily,
    required this.apps,
    required this.longest,
    required this.peakHour,
    required this.hourly,
    required this.personality,
    required this.personalityLine,
    required this.personalityEmoji,
    required this.sessions,
    required this.daysUnderLimit,
  });
}

class StorageService {
  static final StorageService instance = StorageService._internal();
  StorageService._internal();

  SharedPreferences? _prefs;

  // Reactive Notifiers
  final ValueNotifier<int> todayReelsCount = ValueNotifier<int>(0);
  final ValueNotifier<int> todaySecondsSpent = ValueNotifier<int>(0);
  final ValueNotifier<int> historyVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> dailyLimit = ValueNotifier<int>(50);
  final ValueNotifier<bool> isOverlayActive = ValueNotifier<bool>(true);
  final ValueNotifier<bool> isBlockerActive = ValueNotifier<bool>(true);
  final ValueNotifier<bool> hasProSubscription = ValueNotifier<bool>(false);

  // Lock settings (read by the native accessibility service)
  final ValueNotifier<bool> cooldownEnabled = ValueNotifier<bool>(false);
  final ValueNotifier<int> reelsPerUnlock = ValueNotifier<int>(10);
  final ValueNotifier<int> cooldownMinutes = ValueNotifier<int>(15);
  final ValueNotifier<bool> nightLockEnabled = ValueNotifier<bool>(false);
  final ValueNotifier<int> nightStartMin = ValueNotifier<int>(23 * 60);
  final ValueNotifier<int> nightEndMin = ValueNotifier<int>(7 * 60);
  final ValueNotifier<bool> strictMode = ValueNotifier<bool>(false);
  final ValueNotifier<bool> limitNotifications = ValueNotifier<bool>(true);
  final ValueNotifier<Map<String, bool>> trackedApps =
      ValueNotifier<Map<String, bool>>({for (final a in kTrackedApps) a.key: true});

  // Live lock state from native: {locked, kind, untilMs, allowChallenge}
  final ValueNotifier<Map<String, dynamic>> lockState =
      ValueNotifier<Map<String, dynamic>>({'locked': false, 'kind': 'none', 'untilMs': 0, 'allowChallenge': false});

  // Streak = consecutive past days under the daily limit
  final ValueNotifier<int> currentStreak = ValueNotifier<int>(0);
  final ValueNotifier<int> bestStreak = ValueNotifier<int>(0);

  // A raised limit starts tomorrow (0 = none pending)
  final ValueNotifier<int> pendingLimit = ValueNotifier<int>(0);

  // More settings
  final ValueNotifier<List<LockSchedule>> lockSchedules = ValueNotifier<List<LockSchedule>>([]);
  final ValueNotifier<String> pillSize = ValueNotifier<String>('normal'); // 'small' | 'normal'
  final ValueNotifier<bool> nudgesEnabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> roastsEnabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> eventNotifications = ValueNotifier<bool>(true);
  final ValueNotifier<bool> fallbackEnabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> fallbackActive = ValueNotifier<bool>(false);
  final ValueNotifier<int> challengeUnlockReels = ValueNotifier<int>(5);
  final ValueNotifier<int> blockingPausedUntil = ValueNotifier<int>(0);
  final ValueNotifier<int> proUntil = ValueNotifier<int>(0);

  /// Set when the app was opened after a long break (e.g. "since yesterday").
  DateTime? comebackSince;

  // User Profile
  final ValueNotifier<String> userEmail = ValueNotifier<String>('');
  final ValueNotifier<String> userName = ValueNotifier<String>('');

  final ValueNotifier<List<String>> selectedPlatforms = ValueNotifier<List<String>>([]);
  final ValueNotifier<String> selectedHours = ValueNotifier<String>('');
  final ValueNotifier<String> selectedTiming = ValueNotifier<String>('');
  final ValueNotifier<String> selectedFeeling = ValueNotifier<String>('');
  final ValueNotifier<List<String>> selectedGoals = ValueNotifier<List<String>>([]);

  /// Today's reels per app, e.g. {'instagram': 12, 'youtube': 4}
  final ValueNotifier<Map<String, int>> platformCounts = ValueNotifier<Map<String, int>>({});

  bool _syncing = false;
  bool _listening = false;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    dayStartHour.value = (_prefs?.getInt('day_start_hour') ?? 0).clamp(0, 6);

    dailyLimit.value = _prefs?.getInt('daily_reels_limit') ?? _prefs?.getInt('daily_limit') ?? 50;
    isOverlayActive.value = _prefs?.getBool('overlay_enabled') ?? _prefs?.getBool('overlay_active') ?? true;
    isBlockerActive.value = _prefs?.getBool('blocker_active') ?? true;
    hasProSubscription.value = _prefs?.getBool('has_pro_subscription') ?? false;
    freePro.value = _prefs?.getBool('free_pro') ?? false;

    cooldownEnabled.value = _prefs?.getBool('cooldown_enabled') ?? false;
    reelsPerUnlock.value = _prefs?.getInt('reels_per_unlock') ?? 10;
    cooldownMinutes.value = _prefs?.getInt('cooldown_minutes') ?? 15;
    nightLockEnabled.value = _prefs?.getBool('night_lock_enabled') ?? false;
    nightStartMin.value = _prefs?.getInt('night_start_min') ?? 23 * 60;
    nightEndMin.value = _prefs?.getInt('night_end_min') ?? 7 * 60;
    strictMode.value = _prefs?.getBool('strict_mode') ?? false;
    limitNotifications.value = _prefs?.getBool('limit_notifications') ?? true;
    trackedApps.value = {
      for (final a in kTrackedApps) a.key: _prefs?.getBool('track_app_${a.key}') ?? true,
    };
    bestStreak.value = _prefs?.getInt('best_streak') ?? 0;
    pendingLimit.value = _prefs?.getInt('pending_limit') ?? 0;
    lockSchedules.value = _loadSchedules();
    pillSize.value = _prefs?.getString('pill_size') ?? 'normal';
    nudgesEnabled.value = _prefs?.getBool('nudges_enabled') ?? true;
    roastsEnabled.value = _prefs?.getBool('roasts_enabled') ?? true;
    eventNotifications.value = _prefs?.getBool('event_notifications') ?? true;
    fallbackEnabled.value = _prefs?.getBool('fallback_enabled') ?? true;
    challengeUnlockReels.value = _prefs?.getInt('challenge_unlock_reels') ?? 5;
    blockingPausedUntil.value = _prefs?.getInt('blocking_paused_until') ?? 0;

    // "Missed you!" card when coming back after more than a day
    final lastOpen = _prefs?.getInt('last_app_open_ms') ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (lastOpen > 0 && nowMs - lastOpen > const Duration(hours: 30).inMilliseconds) {
      comebackSince = DateTime.fromMillisecondsSinceEpoch(lastOpen);
    }
    await _prefs?.setInt('last_app_open_ms', nowMs);

    // Remember the first day BrainPal was used (streaks never go before it)
    final todayStr = formatDate(dayNow());
    if ((_prefs?.getString('first_use_date') ?? '').isEmpty) {
      await _prefs?.setString('first_use_date', todayStr);
    }

    // Load User info
    userEmail.value = _prefs?.getString('user_email') ?? '';
    userName.value = _prefs?.getString('user_name') ?? '';

    final savedPlatforms = _prefs?.getStringList('selected_platforms');
    if (savedPlatforms != null && savedPlatforms.isNotEmpty) {
      selectedPlatforms.value = savedPlatforms;
    }

    final savedGoals = _prefs?.getStringList('selected_goals');
    if (savedGoals != null && savedGoals.isNotEmpty) {
      selectedGoals.value = savedGoals;
    }

    final savedTiming = _prefs?.getString('selected_timing');
    if (savedTiming != null && savedTiming.isNotEmpty) {
      selectedTiming.value = savedTiming;
    }

    final savedHours = _prefs?.getString('selected_hours');
    if (savedHours != null && savedHours.isNotEmpty) {
      selectedHours.value = savedHours;
    }

    final savedFeeling = _prefs?.getString('selected_feeling');
    if (savedFeeling != null && savedFeeling.isNotEmpty) {
      selectedFeeling.value = savedFeeling;
    }

    // Listen to the real-time native counter (once)
    if (!_listening) {
      _listening = true;
      NativeBridgeService.instance.nativeReelsCount.addListener(() {
        syncWithNative();
      });
    }

    // Load today's numbers (written by the native accessibility service)
    await syncWithNative();
  }

  /// Reads the latest numbers written by the native service.
  /// FIX: Flutter no longer writes reel counts / hourly counts itself. Earlier both sides
  /// wrote them, which doubled the hourly chart and added fake "35 sec per reel" time.
  Future<void> syncWithNative([int? forcedNativeCount]) async {
    if (_syncing) return;
    _syncing = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.reload();

      final now = dayNow();
      final todayStr = formatDate(now);
      final isToday = (_prefs?.getString('last_reel_date') ?? '') == todayStr;

      // A raised limit becomes active on its day
      final pending = _prefs?.getInt('pending_limit') ?? 0;
      final pendingFrom = _prefs?.getString('pending_limit_from') ?? '';
      if (pending > 0 && pendingFrom.isNotEmpty && todayStr.compareTo(pendingFrom) >= 0) {
        dailyLimit.value = pending;
        await _prefs?.setInt('daily_reels_limit', pending);
        await _prefs?.setInt('daily_limit', pending);
        await _prefs?.remove('pending_limit');
        await _prefs?.remove('pending_limit_from');
        pendingLimit.value = 0;
      }
      fallbackActive.value = _prefs?.getBool('fallback_active') ?? false;
      proUntil.value = _prefs?.getInt('pro_until') ?? 0;

      final p1 = _prefs?.getInt('reels_count_today') ?? 0;
      final p2 = _prefs?.getInt('today_reels') ?? 0;
      var count = isToday ? (p1 > p2 ? p1 : p2) : 0;
      if (forcedNativeCount != null && isToday && forcedNativeCount > count) {
        count = forcedNativeCount;
      }

      var changed = false;
      if (count != todayReelsCount.value) {
        todayReelsCount.value = count;
        changed = true;
      }

      // Time spent: native measures real seconds on the reels screen.
      final savedSeconds = isToday ? (_prefs?.getInt('reels_seconds_today') ?? 0) : 0;
      final daySeconds = _prefs?.getInt('reels_seconds_$todayStr') ?? 0;
      final seconds = savedSeconds > daySeconds ? savedSeconds : daySeconds;
      if (seconds != todaySecondsSpent.value) {
        todaySecondsSpent.value = seconds;
        changed = true;
      }

      final apps = getAppCountsForDate(now);
      if (!mapEquals(apps, platformCounts.value)) {
        platformCounts.value = apps;
        changed = true;
      }

      final lock = await NativeBridgeService.instance.getLockState();
      if (!mapEquals(lock, lockState.value)) {
        lockState.value = lock;
      }

      _computeStreak();

      if (changed) historyVersion.value++;
    } catch (e) {
      debugPrint('Error syncing with native: $e');
    } finally {
      _syncing = false;
    }
  }

  /// "Day starts at" (Settings → 0 = midnight, 3 = 3 AM). Reels at 1 AM then still
  /// count for the day before. The native side reads the same flutter.day_start_hour.
  final ValueNotifier<int> dayStartHour = ValueNotifier<int>(0);

  /// "Now" moved back by the day start hour: use it for which-day questions only.
  DateTime dayNow() => DateTime.now().subtract(Duration(hours: dayStartHour.value));

  Future<void> setDayStartHour(int h) async {
    dayStartHour.value = h.clamp(0, 6);
    await _prefs?.setInt('day_start_hour', dayStartHour.value);
    await syncWithNative();
  }

  String formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  List<int> getHourlyCounts(DateTime date) {
    final dateStr = formatDate(date);
    return List.generate(24, (h) => _prefs?.getInt('reels_hour_${dateStr}_$h') ?? 0);
  }

  int getTotalReelsForDate(DateTime date) {
    final dateStr = formatDate(date);
    final todayStr = formatDate(dayNow());
    if (dateStr == todayStr) {
      return todayReelsCount.value;
    }
    final saved = _prefs?.getInt('reels_daily_$dateStr');
    if (saved != null) return saved;
    final hourly = getHourlyCounts(date);
    return hourly.fold<int>(0, (sum, val) => sum + val);
  }

  int getSecondsSpentForDate(DateTime date) {
    final dateStr = formatDate(date);
    final todayStr = formatDate(dayNow());
    if (dateStr == todayStr) {
      return todaySecondsSpent.value;
    }
    return _prefs?.getInt('reels_seconds_$dateStr') ?? 0;
  }

  /// Reels per app for one day.
  Map<String, int> getAppCountsForDate(DateTime date) {
    final dateStr = formatDate(date);
    final result = <String, int>{};
    for (final a in kTrackedApps) {
      final v = _prefs?.getInt('reels_app_${dateStr}_${a.key}') ?? 0;
      if (v > 0) result[a.key] = v;
    }
    // Days recorded before per-app tracking existed: everything was Instagram
    if (result.isEmpty) {
      final total = getTotalReelsForDate(date);
      if (total > 0) result['instagram'] = total;
    }
    return result;
  }

  /// Reels per app for the week (Mon–Sun) containing [anchorDate].
  Map<String, int> getAppCountsForWeek(DateTime anchorDate) {
    final monday = anchorDate.subtract(Duration(days: anchorDate.weekday - 1));
    final result = <String, int>{};
    for (int i = 0; i < 7; i++) {
      getAppCountsForDate(monday.add(Duration(days: i))).forEach((k, v) {
        result[k] = (result[k] ?? 0) + v;
      });
    }
    return result;
  }

  List<int> getWeeklyCounts(DateTime anchorDate) {
    final monday = anchorDate.subtract(Duration(days: anchorDate.weekday - 1));
    return List.generate(7, (i) {
      final day = monday.add(Duration(days: i));
      return getTotalReelsForDate(day);
    });
  }

  int getWeeklyTotal(DateTime anchorDate) {
    final counts = getWeeklyCounts(anchorDate);
    return counts.fold<int>(0, (sum, val) => sum + val);
  }

  int getWeeklySecondsSpent(DateTime anchorDate) {
    final monday = anchorDate.subtract(Duration(days: anchorDate.weekday - 1));
    var totalSec = 0;
    for (int i = 0; i < 7; i++) {
      totalSec += getSecondsSpentForDate(monday.add(Duration(days: i)));
    }
    return totalSec;
  }

  String formatDuration(int totalSeconds) {
    if (totalSeconds < 60) return '< 1m';
    final totalMinutes = totalSeconds ~/ 60;
    if (totalMinutes < 60) return '${totalMinutes}m';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }

  // ── Streak ──────────────────────────────────────────────────────────────
  /// Days before today (back to the first day of use) where reels stayed within the limit.
  void _computeStreak() {
    final firstUse = DateTime.tryParse(_prefs?.getString('first_use_date') ?? '');
    final now = dayNow();
    final today = DateTime(now.year, now.month, now.day);
    final limit = dailyLimit.value;
    var streak = 0;
    if (firstUse != null) {
      var day = today.subtract(const Duration(days: 1));
      while (!day.isBefore(DateTime(firstUse.year, firstUse.month, firstUse.day))) {
        final dayStr = formatDate(day);
        final count = _prefs?.getInt('reels_daily_$dayStr') ?? 0;
        if (count > limit && !repairedDates.contains(dayStr)) break;
        streak++;
        day = day.subtract(const Duration(days: 1));
        if (streak > 3650) break;
      }
    }
    if (streak != currentStreak.value) {
      currentStreak.value = streak;
      _prefs?.setInt('current_streak', streak);
      NativeBridgeService.instance.refreshWidget();
    }
    if (streak > bestStreak.value) {
      bestStreak.value = streak;
      _prefs?.setInt('best_streak', streak);
    }
    // For the home-screen widget: "Streak paused. Open to repair."
    final repairable = canRepairYesterday && repairsLeftThisMonth > 0;
    if ((_prefs?.getBool('streak_repairable') ?? false) != repairable) {
      _prefs?.setBool('streak_repairable', repairable);
      NativeBridgeService.instance.refreshWidget();
    }
  }

  /// true when today is still under the limit (streak continues tomorrow).
  bool get isTodayUnderLimit => todayReelsCount.value <= dailyLimit.value;

  /// One day in the Progress streak row: 'win', 'lose', 'today', 'future' or
  /// 'none' (before the user started BrainPal).
  String dayResult(DateTime day) {
    final now = dayNow();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    if (d.isAfter(today)) return 'future';
    if (d == today) return 'today';
    final firstUse = DateTime.tryParse(_prefs?.getString('first_use_date') ?? '');
    if (firstUse != null && d.isBefore(DateTime(firstUse.year, firstUse.month, firstUse.day))) return 'none';
    final key = formatDate(d);
    final count = _prefs?.getInt('reels_daily_$key') ?? getTotalReelsForDate(d);
    if (count > dailyLimit.value && !repairedDates.contains(key)) return 'lose';
    return 'win';
  }

  /// Seconds spent per app on the given days (from the session log).
  Map<String, int> appSecondsFor(List<DateTime> days) {
    final out = <String, int>{};
    for (final day in days) {
      for (final s in sessionsFor(day)) {
        out[s.app] = (out[s.app] ?? 0) + s.duration.inSeconds;
      }
    }
    return out;
  }

  // ── Profile / onboarding ────────────────────────────────────────────────
  Future<void> saveUserProfile({required String name, required String email}) async {
    userName.value = name;
    userEmail.value = email;
    await _prefs?.setString('user_name', name);
    await _prefs?.setString('user_email', email);
  }

  /// Used only by the in-app Reels simulator (demo).
  Future<void> incrementReel({String platform = 'Instagram Reels'}) async {
    final now = dayNow();
    final tStr = formatDate(now);
    final newCount = todayReelsCount.value + 1;
    todayReelsCount.value = newCount;
    await _prefs?.setInt('today_reels', newCount);
    await _prefs?.setInt('reels_count_today', newCount);
    await _prefs?.setString('last_reel_date', tStr);

    final appKey = kTrackedApps
        .firstWhere((a) => a.label == platform, orElse: () => kTrackedApps.first)
        .key;
    final appCount = (_prefs?.getInt('reels_app_${tStr}_$appKey') ?? 0) + 1;
    await _prefs?.setInt('reels_app_${tStr}_$appKey', appCount);
    platformCounts.value = getAppCountsForDate(now);

    final curHourCount = (_prefs?.getInt('reels_hour_${tStr}_${now.hour}') ?? 0) + 1;
    await _prefs?.setInt('reels_hour_${tStr}_${now.hour}', curHourCount);
    await _prefs?.setInt('reels_daily_$tStr', newCount);

    historyVersion.value++;
  }

  Future<void> resetReels() async {
    todayReelsCount.value = 0;
    todaySecondsSpent.value = 0;
    await _prefs?.setInt('today_reels', 0);
    await _prefs?.setInt('reels_count_today', 0);
    await _prefs?.setInt('reels_seconds_today', 0);
    final tStr = formatDate(dayNow());
    await _prefs?.remove('reels_seconds_$tStr');
    for (int h = 0; h < 24; h++) {
      await _prefs?.remove('reels_hour_${tStr}_$h');
    }
    for (final a in kTrackedApps) {
      await _prefs?.remove('reels_app_${tStr}_${a.key}');
    }
    await _prefs?.remove('reels_daily_$tStr');
    platformCounts.value = {};
    await NativeBridgeService.instance.resetReelsCount();
    historyVersion.value++;
  }

  // ── Limit & lock settings ───────────────────────────────────────────────
  Future<void> _settingsChanged() async {
    await NativeBridgeService.instance.settingsChanged();
    lockState.value = await NativeBridgeService.instance.getLockState();
  }

  /// Lowering the limit works right away. Raising it starts TOMORROW
  /// (so it can't be used to escape today's lock), like BrainPal.
  /// A bigger limit waits until tomorrow ONLY when today's limit is already reached
  /// (so it can't be used to escape today's lock). Otherwise any change works right away.
  bool limitChangeWaitsForTomorrow(int limit) =>
      isOnboardingCompleted && limit > dailyLimit.value && todayReelsCount.value >= dailyLimit.value;

  Future<void> setDailyLimit(int limit, {bool applyNow = false}) async {
    if (!applyNow && limitChangeWaitsForTomorrow(limit)) {
      final tomorrow = formatDate(dayNow().add(const Duration(days: 1)));
      pendingLimit.value = limit;
      await _prefs?.setInt('pending_limit', limit);
      await _prefs?.setString('pending_limit_from', tomorrow);
    } else {
      dailyLimit.value = limit;
      pendingLimit.value = 0;
      await _prefs?.remove('pending_limit');
      await _prefs?.remove('pending_limit_from');
      await _prefs?.setInt('daily_limit', limit);
      await _prefs?.setInt('daily_reels_limit', limit);
    }
    _computeStreak();
    await _settingsChanged();
  }

  Future<void> toggleOverlay(bool value) async {
    isOverlayActive.value = value;
    await _prefs?.setBool('overlay_active', value);
    await _prefs?.setBool('overlay_enabled', value);
    await _settingsChanged();
  }

  Future<void> toggleBlocker(bool value) async {
    isBlockerActive.value = value;
    await _prefs?.setBool('blocker_active', value);
    await _settingsChanged();
  }

  Future<void> setCooldownEnabled(bool value) async {
    cooldownEnabled.value = value;
    await _prefs?.setBool('cooldown_enabled', value);
    if (!value) {
      await _prefs?.setInt('cooldown_until', 0);
      await _prefs?.setInt('cooldown_session_count', 0);
    }
    await _settingsChanged();
  }

  Future<void> setReelsPerUnlock(int value) async {
    reelsPerUnlock.value = value;
    await _prefs?.setInt('reels_per_unlock', value);
    await _settingsChanged();
  }

  Future<void> setCooldownMinutes(int value) async {
    cooldownMinutes.value = value;
    await _prefs?.setInt('cooldown_minutes', value);
    await _settingsChanged();
  }

  Future<void> setNightLockEnabled(bool value) async {
    nightLockEnabled.value = value;
    await _prefs?.setBool('night_lock_enabled', value);
    await _settingsChanged();
  }

  Future<void> setNightTimes({required int startMin, required int endMin}) async {
    nightStartMin.value = startMin;
    nightEndMin.value = endMin;
    await _prefs?.setInt('night_start_min', startMin);
    await _prefs?.setInt('night_end_min', endMin);
    await _settingsChanged();
  }

  Future<void> setStrictMode(bool value) async {
    strictMode.value = value;
    await _prefs?.setBool('strict_mode', value);
    await _settingsChanged();
  }

  Future<void> setLimitNotifications(bool value) async {
    limitNotifications.value = value;
    await _prefs?.setBool('limit_notifications', value);
  }

  Future<void> setAppTracked(String appKey, bool value) async {
    trackedApps.value = {...trackedApps.value, appKey: value};
    await _prefs?.setBool('track_app_$appKey', value);
    await _settingsChanged();
  }

  /// Pro is on: a store subscription, Pro days (Give & Get / verified purchase), or the admin
  /// switched payments Off with "Pro features free for everyone".
  bool get isPro => boughtPro || freePro.value;

  /// Really bought / earned Pro (not the free Pro of "payments off").
  bool get boughtPro => hasProSubscription.value || proUntil.value > DateTime.now().millisecondsSinceEpoch;

  /// Set from the admin dashboard (RemoteSettings): payments Off + Pro features free.
  final ValueNotifier<bool> freePro = ValueNotifier<bool>(false);

  Future<void> setProUntil(int ms) async {
    proUntil.value = ms;
    await _prefs?.setInt('pro_until', ms);
  }

  Future<void> setProSubscription(bool value) async {
    hasProSubscription.value = value;
    await _prefs?.setBool('has_pro_subscription', value);
  }

  Future<void> saveAllQuizAnswers({
    required List<String> platforms,
    required String hours,
    required String timing,
    required String feeling,
    required List<String> goals,
    required int limit,
  }) async {
    selectedPlatforms.value = platforms;
    selectedHours.value = hours;
    selectedTiming.value = timing;
    selectedFeeling.value = feeling;
    selectedGoals.value = goals;
    dailyLimit.value = limit;

    await _prefs?.setStringList('selected_platforms', platforms);
    await _prefs?.setString('selected_hours', hours);
    await _prefs?.setString('selected_timing', timing);
    await _prefs?.setString('selected_feeling', feeling);
    await _prefs?.setStringList('selected_goals', goals);
    await _prefs?.setInt('daily_reels_limit', limit);
    await _prefs?.setBool('onboarding_completed', true);
    await _settingsChanged();
  }

  Future<void> resetOnboarding() async {
    await _prefs?.setBool('onboarding_completed', false);
  }

  bool get isOnboardingCompleted => _prefs?.getBool('onboarding_completed') ?? false;

  // ── Lock schedules / quick lock / pause ──────────────────────────────────
  List<LockSchedule> _loadSchedules() {
    try {
      final raw = _prefs?.getString('lock_schedules') ?? '';
      if (raw.isEmpty) return [];
      return (jsonDecode(raw) as List).map((e) => LockSchedule.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSchedules(List<LockSchedule> list) async {
    lockSchedules.value = List.unmodifiable(list);
    await _prefs?.setString('lock_schedules', jsonEncode(list.map((e) => e.toJson()).toList()));
    await _settingsChanged();
  }

  Future<void> quickLock(Duration? duration, {DateTime? until}) async {
    final end = until ?? (duration == null ? null : DateTime.now().add(duration));
    await NativeBridgeService.instance.setManualLock(end);
    lockState.value = await NativeBridgeService.instance.getLockState();
  }

  Future<void> pauseBlocking(DateTime? until) async {
    final ms = until?.millisecondsSinceEpoch ?? 0;
    blockingPausedUntil.value = ms;
    await _prefs?.setInt('blocking_paused_until', ms);
    await _settingsChanged();
  }

  Future<void> setChallengeUnlockReels(int n) async {
    challengeUnlockReels.value = n;
    await _prefs?.setInt('challenge_unlock_reels', n);
  }

  // ── Pill / nudges / notifications ────────────────────────────────────────
  Future<void> setPillSize(String size) async {
    pillSize.value = size;
    await _prefs?.setString('pill_size', size);
  }

  Future<void> hidePillFor(Duration d) async {
    await _prefs?.setInt('pill_hidden_until', DateTime.now().add(d).millisecondsSinceEpoch);
  }

  Future<void> showPillAgain() async => _prefs?.setInt('pill_hidden_until', 0);

  Future<void> setNudgesEnabled(bool v) async {
    nudgesEnabled.value = v;
    await _prefs?.setBool('nudges_enabled', v);
  }

  Future<void> setRoastsEnabled(bool v) async {
    roastsEnabled.value = v;
    await _prefs?.setBool('roasts_enabled', v);
  }

  Future<void> setEventNotifications(bool v) async {
    eventNotifications.value = v;
    await _prefs?.setBool('event_notifications', v);
  }

  Future<void> setFallbackEnabled(bool v) async {
    fallbackEnabled.value = v;
    await _prefs?.setBool('fallback_enabled', v);
    if (v) await NativeBridgeService.instance.startBackupCounter();
  }

  Future<void> setAppLanguage(String code) async => _prefs?.setString('app_language', code);

  // ── Streak repair ────────────────────────────────────────────────────────
  static const int freeRepairsPerMonth = 2;

  List<String> get repairedDates => _prefs?.getStringList('repaired_dates') ?? const [];

  String get _monthKey => 'streak_repairs_${formatDate(dayNow()).substring(0, 7)}';

  int get repairsLeftThisMonth => math.max(0, freeRepairsPerMonth - (_prefs?.getInt(_monthKey) ?? 0));

  /// Streak that existed before yesterday (what a repair would save).
  int get streakBeforeYesterday {
    final firstUse = DateTime.tryParse(_prefs?.getString('first_use_date') ?? '');
    if (firstUse == null) return 0;
    final now = dayNow();
    var day = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 2));
    var n = 0;
    while (!day.isBefore(DateTime(firstUse.year, firstUse.month, firstUse.day)) && n < 3650) {
      final ds = formatDate(day);
      final c = _prefs?.getInt('reels_daily_$ds') ?? 0;
      if (c > dailyLimit.value && !repairedDates.contains(ds)) break;
      n++;
      day = day.subtract(const Duration(days: 1));
    }
    return n;
  }

  /// Yesterday went over the limit and there was a streak to save.
  bool get canRepairYesterday {
    final y = formatDate(dayNow().subtract(const Duration(days: 1)));
    final c = _prefs?.getInt('reels_daily_$y') ?? 0;
    return c > dailyLimit.value && !repairedDates.contains(y) && streakBeforeYesterday > 0;
  }

  int get yesterdayCount =>
      _prefs?.getInt('reels_daily_${formatDate(dayNow().subtract(const Duration(days: 1)))}') ?? 0;

  Future<bool> repairYesterday() async {
    if (!canRepairYesterday || repairsLeftThisMonth <= 0) return false;
    final y = formatDate(dayNow().subtract(const Duration(days: 1)));
    await _prefs?.setStringList('repaired_dates', [...repairedDates, y]);
    await _prefs?.setInt(_monthKey, (_prefs?.getInt(_monthKey) ?? 0) + 1);
    _computeStreak();
    historyVersion.value++;
    return true;
  }

  // ── Limit suggestion: "7 days under 50. Try 40 next week?" ───────────────
  int? get suggestedLowerLimit {
    final firstUse = DateTime.tryParse(_prefs?.getString('first_use_date') ?? '');
    if (firstUse == null || dayNow().difference(firstUse).inDays < 7) return null;
    final dismissedWeek = _prefs?.getString('limit_suggestion_dismissed') ?? '';
    if (dismissedWeek == _weekKey(dayNow())) return null;
    final limit = dailyLimit.value;
    for (int i = 1; i <= 7; i++) {
      final c = _prefs?.getInt('reels_daily_${formatDate(dayNow().subtract(Duration(days: i)))}') ?? 0;
      if (c > limit * 0.8) return null;
    }
    final suggestion = ((limit * 0.8) ~/ 5) * 5;
    return suggestion >= 10 && suggestion < limit ? suggestion : null;
  }

  /// Admin "notice on Today screen": hidden after X until the admin writes a new one.
  bool noticeDismissed(String text) => _prefs?.getString('home_notice_dismissed') == text;
  Future<void> dismissNotice(String text) async => _prefs?.setString('home_notice_dismissed', text);

  /// Home "Save your progress / Sign in" card: hidden for 3 days after "Not now".
  bool get signInCardHidden =>
      (_prefs?.getInt('signin_card_hidden_until') ?? 0) > DateTime.now().millisecondsSinceEpoch;

  Future<void> hideSignInCard() async => _prefs?.setInt(
      'signin_card_hidden_until', DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch);

  /// Show the card only after the user has used the app for a day (not on day one).
  bool get signInCardDue {
    final first = _prefs?.getInt('signin_card_first_seen') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (first == 0) {
      _prefs?.setInt('signin_card_first_seen', now);
      return false;
    }
    return now - first > const Duration(hours: 20).inMilliseconds;
  }

  Future<void> dismissLimitSuggestion() async =>
      _prefs?.setString('limit_suggestion_dismissed', _weekKey(dayNow()));

  String _weekKey(DateTime d) {
    final monday = d.subtract(Duration(days: d.weekday - 1));
    return formatDate(monday);
  }

  // ── Misc for home cards ──────────────────────────────────────────────────
  int get happyNightsRun => _prefs?.getInt('happy_nights_run') ?? 0;

  bool get ratingPromptShown => _prefs?.getBool('rating_prompt_shown') ?? false;
  Future<void> markRatingPromptShown() async => _prefs?.setBool('rating_prompt_shown', true);

  bool get proTourShown => _prefs?.getBool('pro_tour_shown') ?? false;
  Future<void> markProTourShown() async => _prefs?.setBool('pro_tour_shown', true);

  int get daysUsed {
    final firstUse = DateTime.tryParse(_prefs?.getString('first_use_date') ?? '');
    return firstUse == null ? 0 : dayNow().difference(firstUse).inDays + 1;
  }

  /// Best (lowest) weekly total among previous weeks, or null.
  bool get isBestWeekSoFar {
    final now = dayNow();
    final thisWeek = getWeeklyTotal(now.subtract(const Duration(days: 7)));
    if (daysUsed < 14 || thisWeek == 0) return false;
    for (int w = 2; w <= 6; w++) {
      final t = getWeeklyTotal(now.subtract(Duration(days: 7 * w)));
      if (t > 0 && t <= thisWeek) return false;
    }
    return true;
  }

  // ── Sessions & Weekly Wrapped ────────────────────────────────────────────
  List<ReelSession> sessionsFor(DateTime day) {
    try {
      final raw = _prefs?.getString('sessions_${formatDate(day)}') ?? '';
      if (raw.isEmpty) return [];
      return (jsonDecode(raw) as List).map((e) {
        final m = e as Map<String, dynamic>;
        return ReelSession(
          DateTime.fromMillisecondsSinceEpoch((m['s'] as num).toInt()),
          DateTime.fromMillisecondsSinceEpoch((m['e'] as num).toInt()),
          (m['r'] as num?)?.toInt() ?? 0,
          m['a'] as String? ?? 'instagram',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Wrapped for the week (Mon–Sun) that contains [anchor].
  WrappedData buildWrapped(DateTime anchor) {
    final monday = DateTime(anchor.year, anchor.month, anchor.day).subtract(Duration(days: anchor.weekday - 1));
    final daily = getWeeklyCounts(monday);
    final total = daily.fold<int>(0, (a, b) => a + b);
    final lastWeekTotal = getWeeklyTotal(monday.subtract(const Duration(days: 7)));
    final seconds = getWeeklySecondsSpent(monday);
    final apps = getAppCountsForWeek(monday);
    final hourly = List<int>.filled(24, 0);
    final sessions = <ReelSession>[];
    var under = 0;
    for (int i = 0; i < 7; i++) {
      final day = monday.add(Duration(days: i));
      final h = getHourlyCounts(day);
      for (int k = 0; k < 24; k++) {
        hourly[k] += h[k];
      }
      sessions.addAll(sessionsFor(day));
      if (!day.isAfter(dayNow()) && daily[i] <= dailyLimit.value) under++;
    }
    ReelSession? longest;
    for (final s in sessions) {
      if (longest == null || s.duration > longest.duration) longest = s;
    }
    var peak = -1;
    var peakVal = 0;
    for (int k = 0; k < 24; k++) {
      if (hourly[k] > peakVal) {
        peakVal = hourly[k];
        peak = k;
      }
    }

    // Personality
    final night = [22, 23, 0, 1, 2, 3].fold<int>(0, (a, h) => a + hourly[h]);
    final morning = [5, 6, 7, 8].fold<int>(0, (a, h) => a + hourly[h]);
    final avgSession = sessions.isEmpty
        ? 0
        : sessions.fold<int>(0, (a, s) => a + s.duration.inSeconds) ~/ sessions.length;
    final activeDays = daily.where((c) => c > 0).length;
    final sessionsPerDay = activeDays == 0 ? 0.0 : sessions.length / activeDays;
    String name;
    String line;
    String emoji;
    if (total < 70) {
      (name, line, emoji) = (L('Light Touch'), L('You barely scrolled this week. Your brain is grateful.'), '🪶');
    } else if (total > 0 && night / total > 0.35) {
      (name, line, emoji) = (L('Night Owl'), L('Most of your reels came after 10 pm. Sleep is calling.'), '🦉');
    } else if (total > 0 && morning / total > 0.25) {
      (name, line, emoji) = (L('Early Bird'), L('You start the day with reels. Try a walk first.'), '🐦');
    } else if (avgSession > 15 * 60) {
      (name, line, emoji) = (L('Deep Diver'), L('Once you start, you go deep. Long sessions every time.'), '🤿');
    } else if (sessionsPerDay >= 8) {
      (name, line, emoji) = (L('Boomerang'), L('You keep coming back. Many short visits a day.'), '🪃');
    } else if (apps.length >= 3) {
      (name, line, emoji) = (L('Feed Hopper'), L('Reels, Shorts, Spotlight… you hop between feeds.'), '🐇');
    } else {
      (name, line, emoji) = (L('Snacker'), L('Quick bites of reels through the day.'), '🍿');
    }

    return WrappedData(
      total: total,
      seconds: seconds,
      lastWeekTotal: lastWeekTotal,
      daily: daily,
      apps: apps,
      longest: longest,
      peakHour: peak,
      hourly: hourly,
      personality: name,
      personalityLine: line,
      personalityEmoji: emoji,
      sessions: sessions.length,
      daysUnderLimit: under,
    );
  }

  // ── Backup / restore (cloud backup through the battle server) ───────────
  // EVERYTHING is backed up (counts, hour-by-hour, sessions, apps, streak, repairs, locks,
  // settings, onboarding answers, nudges ...) except the few keys below that belong to this
  // install only (login token, live lock timers, Pro state that the server/Play decide).
  static final RegExp _noBackupKey = RegExp(
      r'^(backend_|last_cloud_backup_ms|native_backup_ms|history_merged_v1|synced_final_date|native_|'
      r'has_pro_subscription|pro_until|reels_count_today|today_reels|last_reel_date|reels_seconds_today|'
      r'autostart_granted|fallback_active|upi_config_v1|locks_need_pro|counting_stopped_notified_ms|'
      r'battle_board_|cooldown_until|manual_lock_until|blocking_paused_until|pill_hidden_until|bonus_|'
      r'last_app_open_ms|found_via_sent|once_|checkout_remind_at_ms|free_pro|payments_on)');

  /// Count-like keys: on restore keep the BIGGER number (phone vs backup).
  static final RegExp _maxKey = RegExp(r'^(reels_daily_|reels_app_|reels_hour_|reels_seconds_|best_streak)');

  static bool _isBackupKey(String k) => !_noBackupKey.hasMatch(k);

  // How shared_preferences (Android) stores lists and doubles inside a string; the
  // native counting service uploads them like that.
  static const _listPrefix = 'VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!';
  static const _doublePrefix = 'VGhpcyBpcyB0aGUgcHJlZml4IGZvciBEb3VibGUu';

  Map<String, dynamic> exportBackup() {
    final out = <String, dynamic>{};
    for (final k in _prefs?.getKeys() ?? <String>{}) {
      if (!_isBackupKey(k)) continue;
      final v = _prefs?.get(k);
      if (v is int || v is bool || v is String || v is double) out[k] = v;
      if (v is List) out[k] = {'_list': v.map((e) => '$e').toList()};
    }
    return out;
  }

  Future<int> importBackup(Map<String, dynamic> data) async {
    var n = 0;
    for (final e in data.entries) {
      final k = e.key;
      if (!_isBackupKey(k)) continue;
      var v = e.value;
      // Values uploaded by the native service in shared_preferences' own format
      if (v is String && v.startsWith(_listPrefix)) {
        try {
          v = {'_list': (jsonDecode(v.substring(_listPrefix.length)) as List).map((x) => '$x').toList()};
        } catch (_) {
          continue;
        }
      } else if (v is String && v.startsWith(_doublePrefix)) {
        v = double.tryParse(v.substring(_doublePrefix.length));
        if (v == null) continue;
      } else if (v is String && v.startsWith('VGhpcyBpcyB0aGUgcHJlZml4')) {
        continue; // older list format we can't read
      }
      if (v is int) {
        final cur = _prefs?.get(k);
        if (_maxKey.hasMatch(k) && cur is int && cur >= v) continue;
        await _prefs?.setInt(k, v);
      } else if (v is bool) {
        await _prefs?.setBool(k, v);
      } else if (v is String) {
        // sessions: keep the longer log (more sessions)
        final cur = _prefs?.get(k);
        if (k.startsWith('sessions_') && cur is String && cur.length >= v.length) continue;
        await _prefs?.setString(k, v);
      } else if (v is double) {
        await _prefs?.setDouble(k, v);
      } else if (v is Map && v['_list'] is List) {
        await _prefs?.setStringList(k, (v['_list'] as List).map((x) => '$x').toList());
      } else {
        continue;
      }
      n++;
    }
    // Today's live counter is not in the backup: take today's restored count if bigger,
    // and make the counting service (native) use it too.
    final todayStr = formatDate(dayNow());
    final restoredToday = _prefs?.getInt('reels_daily_$todayStr') ?? 0;
    final nowToday = math.max(_prefs?.getInt('reels_count_today') ?? 0, _prefs?.getInt('today_reels') ?? 0);
    if (restoredToday > nowToday) {
      await _prefs?.setInt('reels_count_today', restoredToday);
      await _prefs?.setInt('today_reels', restoredToday);
      await _prefs?.setString('last_reel_date', todayStr);
    }
    await NativeBridgeService.instance.reloadCount();
    await init();
    await _settingsChanged();
    historyVersion.value++;
    return n;
  }

  static const Map<String, String> _pkgToApp = {
    'com.instagram.android': 'instagram',
    'com.google.android.youtube': 'youtube',
    'com.facebook.katana': 'facebook',
    'com.facebook.lite': 'facebook',
    'com.snapchat.android': 'snapchat',
    'com.zhiliaoapp.musically': 'tiktok',
    'com.ss.android.ugc.trill': 'tiktok',
  };

  /// Merges the server's day-by-day counts into this phone (keeps the bigger number),
  /// e.g. after a reinstall. Today's live counter and the counting service follow.
  Future<int> mergeServerHistory(List<Map> days) async {
    var merged = 0;
    String? firstDate;
    for (final d in days) {
      final date = d['date']?.toString() ?? '';
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) continue;
      firstDate ??= date;
      final apps = d['apps'] is Map ? (d['apps'] as Map) : const {};
      var total = 0;
      final perApp = <String, int>{};
      apps.forEach((pkg, v) {
        final c = (v as num?)?.toInt() ?? 0;
        total += c;
        final key = _pkgToApp[pkg.toString()];
        if (key != null) perApp[key] = (perApp[key] ?? 0) + c;
      });
      if ((_prefs?.getInt('reels_daily_$date') ?? 0) < total) {
        await _prefs?.setInt('reels_daily_$date', total);
        merged++;
      }
      for (final e in perApp.entries) {
        final k = 'reels_app_${date}_${e.key}';
        if ((_prefs?.getInt(k) ?? 0) < e.value) await _prefs?.setInt(k, e.value);
      }
      final secs = (d['seconds'] as num?)?.toInt() ?? 0;
      if ((_prefs?.getInt('reels_seconds_$date') ?? 0) < secs) await _prefs?.setInt('reels_seconds_$date', secs);
    }
    // History starts at the oldest day the server knows (streak + "Day 1" use this)
    final first = _prefs?.getString('first_use_date') ?? '';
    if (firstDate != null && (first.isEmpty || firstDate.compareTo(first) < 0)) {
      await _prefs?.setString('first_use_date', firstDate);
    }
    final todayStr = formatDate(dayNow());
    final restoredToday = _prefs?.getInt('reels_daily_$todayStr') ?? 0;
    final nowToday = math.max(_prefs?.getInt('reels_count_today') ?? 0, _prefs?.getInt('today_reels') ?? 0);
    if (restoredToday > nowToday) {
      await _prefs?.setInt('reels_count_today', restoredToday);
      await _prefs?.setInt('today_reels', restoredToday);
      await _prefs?.setString('last_reel_date', todayStr);
    }
    await NativeBridgeService.instance.reloadCount();
    await init();
    _computeStreak();
    historyVersion.value++;
    return merged;
  }

  /// Wipes everything on this phone (used by "Delete my data").
  Future<void> wipeAll() async {
    await _prefs?.clear();
    await NativeBridgeService.instance.resetReelsCount();
    await NativeBridgeService.instance.settingsChanged();
  }

  String formatMinuteOfDay(int minute) {
    final h = minute ~/ 60;
    final m = minute % 60;
    final period = h >= 12 ? 'pm' : 'am';
    var h12 = h % 12;
    if (h12 == 0) h12 = 12;
    return m == 0 ? '$h12 $period' : '$h12:${m.toString().padLeft(2, '0')} $period';
  }
}
