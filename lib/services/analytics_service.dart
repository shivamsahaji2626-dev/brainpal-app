import 'dart:async';
import 'dart:ui';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';

/// Firebase start-up + Analytics (events) + Crashlytics (crash reports)
/// + Performance Monitoring (app start, screen speed, custom traces).
///
/// Everything here is safe without Firebase: if android/app/google-services.json
/// is missing, Firebase does not start and every call simply does nothing.
class AnalyticsService {
  static final AnalyticsService instance = AnalyticsService._();
  AnalyticsService._();

  bool _ready = false;
  bool get firebaseReady => _ready;

  /// Call once at app start, before runApp.
  Future<void> init() async {
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 8));
      _ready = true;
    } catch (_) {
      _ready = false; // no google-services.json -> run without Firebase
      return;
    }

    // Crash reports: Flutter errors + errors outside Flutter
    try {
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
      FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    } catch (_) {}

    // Performance monitoring: app start time, slow/frozen frames, plus our own traces
    try {
      await FirebasePerformance.instance.setPerformanceCollectionEnabled(!kDebugMode);
    } catch (_) {}
  }

  /// Times a piece of work in Firebase Performance (e.g. 'backend_sync', 'load_paywall').
  Future<T> trace<T>(String name, Future<T> Function() work) async {
    if (!_ready) return work();
    Trace? tr;
    try {
      tr = FirebasePerformance.instance.newTrace(name);
      await tr.start();
    } catch (_) {
      tr = null;
    }
    try {
      return await work();
    } finally {
      try {
        await tr?.stop();
      } catch (_) {}
    }
  }

  /// Logs one event (names: letters, numbers, _ ; max 40 chars).
  void log(String name, [Map<String, Object>? params]) {
    if (!_ready) return;
    unawaited(FirebaseAnalytics.instance.logEvent(name: name, parameters: params).catchError((_) {}));
  }

  void setUserId(String? id) {
    if (!_ready) return;
    unawaited(FirebaseAnalytics.instance.setUserId(id: id).catchError((_) {}));
    unawaited(FirebaseCrashlytics.instance.setUserIdentifier(id ?? '').catchError((_) {}));
  }

  /// Records a caught error (does not crash the app).
  void recordError(Object error, StackTrace? stack) {
    if (!_ready) return;
    unawaited(FirebaseCrashlytics.instance.recordError(error, stack).catchError((_) {}));
  }
}
