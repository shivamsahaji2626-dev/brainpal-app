import 'package:flutter/foundation.dart';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'storage_service.dart';

class NativeBridgeService {
  static final NativeBridgeService instance = NativeBridgeService._internal();

  NativeBridgeService._internal() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const MethodChannel _channel = MethodChannel('com.brainpal.app/service');

  final ValueNotifier<int> nativeReelsCount = ValueNotifier<int>(0);

  /// Screen the native side wants to open (e.g. 'challenge' from the lock screen).
  final ValueNotifier<String?> routeRequest = ValueNotifier<String?>(null);

  /// Increments every time an NFC card is tapped while scanning.
  final ValueNotifier<int> nfcTag = ValueNotifier<int>(0);

  Future<T?> _call<T>(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (e) {
      debugPrint('Native $method failed: $e');
      return null;
    }
  }

  Future<Map<String, bool>> nfcStatus() async {
    final r = await _call<Map<dynamic, dynamic>>('nfcStatus');
    return {'supported': r?['supported'] == true, 'enabled': r?['enabled'] == true};
  }

  Future<void> openNfcSettings() => _call('openNfcSettings');
  Future<bool> startNfc() async => await _call<bool>('startNfc') ?? false;
  Future<void> stopNfc() => _call('stopNfc');

  Future<bool> shareImage(Uint8List bytes, {String text = ''}) async =>
      await _call<bool>('shareImage', {'bytes': bytes, 'text': text}) ?? false;

  /// Returns {idToken, email, name} or throws PlatformException (code CANCELLED / NO_ACCOUNT / ...).
  Future<Map<String, String>> googleSignIn(String serverClientId) async {
    final r = await _channel.invokeMethod<Map<dynamic, dynamic>>('googleSignIn', {'serverClientId': serverClientId});
    return {
      'idToken': r?['idToken'] as String? ?? '',
      'email': r?['email'] as String? ?? '',
      'name': r?['name'] as String? ?? '',
      'photo': r?['photo'] as String? ?? '',
    };
  }

  /// Saves text to a file the user picks (Downloads, Drive, ...). true = saved.
  Future<bool> saveBackupFile(String json, String name) async =>
      await _channel.invokeMethod<bool>('saveBackupFile', {'json': json, 'name': name}) ?? false;

  /// Lets the user pick a backup file; returns its text, or null if cancelled.
  Future<String?> openBackupFile() => _channel.invokeMethod<String>('openBackupFile');

  Future<bool> openUrl(String url) async => await _call<bool>('openUrl', {'url': url}) ?? false;

  /// Google Play's "Manage subscription" page for this app.
  Future<bool> openManageSubscription([String sku = '']) async =>
      await _call<bool>('openManageSubscription', {'sku': sku}) ?? false;

  /// Google Play in-app review popup. Google decides whether it actually shows.
  Future<bool> requestReview() async => await _call<bool>('requestReview') ?? false;

  /// Play Integrity token for the server to check (throws PlatformException on failure).
  Future<String> integrityToken(String nonce, {int cloudProjectNumber = 0}) async =>
      await _channel.invokeMethod<String>(
              'integrityToken', {'nonce': nonce, 'cloudProjectNumber': cloudProjectNumber}) ??
          '';

  /// Opens Android "Add account" for Google (used when the phone has no Google account).
  Future<bool> openAddGoogleAccount() async => await _call<bool>('openAddGoogleAccount') ?? false;

  Future<(int, String)> getAppVersion() async {
    final r = await _call<Map<dynamic, dynamic>>('getAppVersion');
    return ((r?['code'] as num?)?.toInt() ?? 0, r?['name'] as String? ?? '');
  }

  Future<void> openPlayStore() => _call('openPlayStore');
  Future<void> openUninstall() => _call('openUninstall');
  Future<String> getManufacturer() async => await _call<String>('getManufacturer') ?? '';
  Future<void> showPermissionHint(String text) => _call('showPermissionHint', {'text': text});
  Future<void> hidePermissionHint() => _call('hidePermissionHint');

  /// Quick lock: reels stay closed until [until] (null / past = end the quick lock).
  Future<void> setManualLock(DateTime? until) =>
      _call('setManualLock', {'untilMs': until?.millisecondsSinceEpoch ?? 0});

  Future<void> startBackupCounter() => _call('startBackupCounter');
  Future<bool> isBackupCounterActive() async => await _call<bool>('isBackupCounterActive') ?? false;

  /// Where the "Allow" switch is on this phone brand (shown as a floating hint in Settings).
  Future<String> accessibilityHint() async {
    final m = await getManufacturer();
    if (m.contains('samsung')) return 'Tap "Installed apps" → "BrainPal Reel Counter" → turn it ON';
    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return 'Tap "Downloaded apps" → "BrainPal Reel Counter" → turn it ON';
    }
    if (m.contains('vivo') || m.contains('iqoo')) {
      return 'Tap "Downloaded services" → "BrainPal Reel Counter" → ON. A warning shows: wait 10 s, then "Allow"';
    }
    if (m.contains('oppo') || m.contains('realme') || m.contains('oneplus')) {
      return 'Tap "Downloaded apps" → "BrainPal Reel Counter" → turn it ON → "Allow"';
    }
    return 'Find "BrainPal Reel Counter" → turn it ON → tap "Allow"';
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onReelCountChanged') {
      final newCount = call.arguments as int? ?? 0;
      nativeReelsCount.value = newCount;
      StorageService.instance.syncWithNative(newCount);
    } else if (call.method == 'onNfcTag') {
      nfcTag.value = (nfcTag.value) + 1;
    } else if (call.method == 'openRoute') {
      final route = call.arguments as String?;
      if (route != null) {
        // Reset first so the same route can be requested twice in a row
        routeRequest.value = null;
        routeRequest.value = route;
      }
    }
  }

  /// Route the app was launched with (from the lock screen), read once.
  Future<String?> getLaunchRoute() async {
    try {
      return await _channel.invokeMethod<String>('getLaunchRoute');
    } catch (_) {
      return null;
    }
  }

  /// {locked: bool, kind: 'none'|'limit'|'cooldown'|'night', untilMs: int, allowChallenge: bool}
  Future<Map<String, dynamic>> getLockState() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getLockState');
      if (res != null) {
        return {
          'locked': res['locked'] == true,
          'kind': (res['kind'] as String?) ?? 'none',
          'untilMs': (res['untilMs'] as num?)?.toInt() ?? 0,
          'allowChallenge': res['allowChallenge'] == true,
        };
      }
    } catch (_) {}
    return {'locked': false, 'kind': 'none', 'untilMs': 0, 'allowChallenge': false};
  }

  /// A challenge was completed: unlock a few reels (or end the cooldown).
  Future<void> grantChallengeUnlock({int reels = 5}) async {
    try {
      await _channel.invokeMethod('grantChallengeUnlock', {'reels': reels});
    } catch (e) {
      debugPrint('Error granting unlock: $e');
    }
  }

  /// Tell the accessibility service that limits / lock settings changed.
  Future<void> settingsChanged() async {
    try {
      await _channel.invokeMethod('settingsChanged');
    } catch (_) {}
  }

  Future<void> refreshWidget() async {
    try {
      await _channel.invokeMethod('refreshWidget');
    } catch (_) {}
  }

  /// Ask the launcher to add the BrainPal widget. Returns false if not supported.
  /// Shows a notification now (used for push messages while the app is open).
  Future<void> showNotification(String title, String body, {String? route}) async {
    try {
      await _channel.invokeMethod('showNotification', {'title': title, 'body': body, 'route': route});
    } catch (_) {}
  }

  /// kind: 'reels' (2 x 2), 'reels_wide' (4 x 2), 'buddy', 'battle'.
  Future<bool> requestPinWidget({String kind = 'reels'}) async {
    try {
      final res = await _channel.invokeMethod<bool>('requestPinWidget', {'kind': kind});
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isAppInstalled(String packageName) async {
    try {
      final res = await _channel.invokeMethod<bool>('isAppInstalled', {'package': packageName});
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isAccessibilityGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isAccessibilityGranted');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAccessibilitySettings() async {
    try {
      final hint = await accessibilityHint();
      await _channel.invokeMethod('openAccessibilitySettings');
      // Floating step-by-step hint on top of the Settings app (needs "Display over other apps")
      await showPermissionHint(hint);
    } catch (e) {
      debugPrint('Error opening accessibility settings: $e');
    }
  }

  Future<bool> isOverlayGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isOverlayGranted');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openOverlaySettings() async {
    try {
      await _channel.invokeMethod('openOverlaySettings');
    } catch (e) {
      debugPrint('Error opening overlay settings: $e');
    }
  }

  Future<bool> isUsageStatsGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isUsageStatsGranted');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openUsageSettings() async {
    try {
      await _channel.invokeMethod('openUsageSettings');
    } catch (e) {
      debugPrint('Error opening usage settings: $e');
    }
  }

  Future<void> openBatteryOptimizationSettings() async {
    try {
      await _channel.invokeMethod('openBatteryOptimizationSettings');
    } catch (e) {
      debugPrint('Error opening battery settings: $e');
    }
  }

  Future<void> openAppSettings() async {
    try {
      await _channel.invokeMethod('openAppSettings');
    } catch (e) {
      debugPrint('Error opening app settings: $e');
    }
  }

  Future<bool> isXiaomiDevice() async {
    try {
      final res = await _channel.invokeMethod<bool>('isXiaomiDevice');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isBackgroundPopupGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isBackgroundPopupGranted');
      return res ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<void> openBackgroundPopupSettings() async {
    try {
      await _channel.invokeMethod('openBackgroundPopupSettings');
    } catch (e) {
      debugPrint('Error opening background popup settings: $e');
    }
  }

  Future<bool> isBatteryOptimizationIgnored() async {
    try {
      final res = await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return res ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimization() async {
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimization');
    } catch (e) {
      debugPrint('Error requesting battery optimization: $e');
    }
  }

  Future<bool> isAutoStartGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isAutoStartGranted');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAutoStartSettings() async {
    try {
      await _channel.invokeMethod('openAutoStartSettings');
    } catch (e) {
      debugPrint('Error opening autostart settings: $e');
    }
  }

  Future<bool> isNotificationGranted() async {
    try {
      final res = await _channel.invokeMethod<bool>('isNotificationGranted');
      return res ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestNotificationPermission() async {
    try {
      await _channel.invokeMethod('requestNotificationPermission');
    } catch (e) {
      debugPrint('Error requesting notification permission: $e');
    }
  }

  Future<bool> areAllPermissionsGranted() async {
    final overlay = await isOverlayGranted();
    final accessibility = await isAccessibilityGranted();
    final bgPopup = await isBackgroundPopupGranted();
    final battery = await isBatteryOptimizationIgnored();
    final autostart = await isAutoStartGranted();
    final notification = await isNotificationGranted();
    return overlay && accessibility && bgPopup && battery && autostart && notification;
  }

  Future<int> getReelsCount() async {
    try {
      final count = await _channel.invokeMethod<int>('getReelsCount');
      if (count != null) {
        nativeReelsCount.value = count;
        return count;
      }
    } catch (_) {}
    return nativeReelsCount.value;
  }

  Future<int> getInstagramUsageTimeToday() async {
    try {
      final res = await _channel.invokeMethod<int>('getInstagramUsageTimeToday');
      return res ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// After a cloud restore: the counting service reloads today's count from storage.
  Future<void> reloadCount() async => _call<bool>('reloadCount');

  Future<void> resetReelsCount() async {
    try {
      await _channel.invokeMethod('resetReelsCount');
      nativeReelsCount.value = 0;
    } catch (_) {}
  }

  Future<bool> openInstagramReels() async {
    try {
      final res = await _channel.invokeMethod<bool>('openInstagramReels');
      return res ?? false;
    } catch (e) {
      debugPrint('Error opening Instagram reels: $e');
      return false;
    }
  }
}
