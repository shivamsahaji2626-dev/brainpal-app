import 'package:flutter/material.dart';
import 'widgets/ui_scale.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';
import 'theme/app_theme.dart';
import 'services/storage_service.dart';
import 'services/native_bridge_service.dart';
import 'services/backend_service.dart';
import 'services/localization_service.dart';
import 'services/analytics_service.dart';
import 'services/billing_service.dart';
import 'services/push_service.dart';
import 'services/remote_settings.dart';
import 'screens/welcome_screen.dart';
import 'screens/permission_screen.dart';
import 'screens/main_layout.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Set system UI overlay style to dark
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize storage & native bridge
  await LocalizationService.instance.load();
  await StorageService.instance.init();
  await BackendService.instance.init();
  // Settings from the admin dashboard (paywall, locks need Pro, home notice)
  RemoteSettings.instance.init();
  // Roast GIF key for the native roast card (empty = animated mascot instead)
  SharedPreferences.getInstance().then((p) => p.setString('tenor_api_key', kTenorApiKey));
  // Firebase (crash reports, analytics, push). Does nothing without google-services.json.
  await AnalyticsService.instance.init();
  // Pro subscription + push run in the background so the app opens fast.
  BillingService.instance.init().then((_) => BillingService.instance.refreshExpiry());
  PushService.instance.init();
  BackendService.onAccountReady = () {
    PushService.instance.syncToken();
    AnalyticsService.instance.setUserId(BackendService.instance.myUserId.value);
  };

  runApp(const BrainPalApp());
}

class BrainPalApp extends StatelessWidget {
  const BrainPalApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuild the whole app when the language changes, so every screen shows the new
    // language at once (before, screens kept the old text until the app restarted).
    return ValueListenableBuilder<String>(
      valueListenable: LocalizationService.instance.currentLocale,
      builder: (context, lang, _) => MaterialApp(
        key: ValueKey<String>('app_$lang'),
        title: 'ReelBreak',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        builder: (context, child) => Directionality(
          textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          child: UiScale(scale: kUiScale, child: child ?? const SizedBox.shrink()),
        ),
        home: const _AppStartupGate(),
      ),
    );
  }
}

class _AppStartupGate extends StatefulWidget {
  const _AppStartupGate();

  @override
  State<_AppStartupGate> createState() => _AppStartupGateState();
}

class _AppStartupGateState extends State<_AppStartupGate> {
  bool _isLoading = true;
  bool _isOnboardingCompleted = false;
  bool _hasAllPermissions = false;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    final onboardingDone = StorageService.instance.isOnboardingCompleted;
    final permsGranted = await NativeBridgeService.instance.areAllPermissionsGranted();

    if (mounted) {
      setState(() {
        _isOnboardingCompleted = onboardingDone;
        _hasAllPermissions = permsGranted;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: CircularProgressIndicator(
            color: AppTheme.primaryPeach,
            strokeWidth: 2.5,
          ),
        ),
      );
    }

    // If onboarding was never done, begin onboarding flow
    if (!_isOnboardingCompleted) {
      return const WelcomeScreen();
    }

    // If onboarding is done but permissions are missing, enforce PermissionScreen
    if (!_hasAllPermissions) {
      return const PermissionScreen();
    }

    // Both onboarding & permissions are satisfied -> show Home
    return const MainLayout();
  }
}
