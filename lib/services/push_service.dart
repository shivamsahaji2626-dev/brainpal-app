import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'analytics_service.dart';
import 'backend_service.dart';
import 'native_bridge_service.dart';

/// Background push handler (runs in its own isolate). Android shows the
/// notification itself for "notification" messages, so nothing to do here.
@pragma('vm:entry-point')
Future<void> brainpalPushBackgroundHandler(RemoteMessage message) async {}

/// Firebase Cloud Messaging: friend reactions, "friend joined your battle", ...
/// The server sends them (see backend/src/google.js). Needs Firebase set up.
class PushService {
  static final PushService instance = PushService._();
  PushService._();

  bool _started = false;

  Future<void> init() async {
    if (_started || !AnalyticsService.instance.firebaseReady) return;
    _started = true;
    try {
      final fm = FirebaseMessaging.instance;
      FirebaseMessaging.onBackgroundMessage(brainpalPushBackgroundHandler);
      await fm.requestPermission(alert: true, badge: true, sound: true);

      final token = await fm.getToken();
      if (token != null) await BackendService.instance.sendPushToken(token);
      fm.onTokenRefresh.listen((t) => BackendService.instance.sendPushToken(t));

      // App open: show it like our other notifications (Android hides them otherwise)
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n == null) return;
        NativeBridgeService.instance.showNotification(
          n.title ?? 'ReelBreak',
          n.body ?? '',
          route: m.data['route'] as String?,
        );
      });

      // Tapped a push -> open the right tab
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final first = await fm.getInitialMessage();
      if (first != null) _open(first);
    } catch (_) {}
  }

  /// Sends the token again (e.g. right after the user creates a battle profile).
  Future<void> syncToken() async {
    if (!AnalyticsService.instance.firebaseReady) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await BackendService.instance.sendPushToken(token);
    } catch (_) {}
  }

  void _open(RemoteMessage m) {
    final route = m.data['route'] as String?;
    if (route != null && route.isNotEmpty) NativeBridgeService.instance.routeRequest.value = route;
  }
}
