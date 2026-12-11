import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'backend_service.dart';
import 'native_bridge_service.dart';

/// Play Integrity (anti-piracy): once a day the app asks Google for a signed answer to
/// "is this the real BrainPal from Play Store, on a real phone?" and the server checks it.
/// What happens to copies that are not from Play is set in the admin dashboard
/// (App settings → Play Integrity: off / only count / block).
class IntegrityService {
  static final IntegrityService instance = IntegrityService._();
  IntegrityService._();

  static const _lastKey = 'integrity_last_ms';
  bool _shown = false;

  Future<void> maybeCheck(BuildContext context) async {
    final backend = BackendService.instance;
    if (!backend.isConfigured || !backend.isRegistered) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - (prefs.getInt(_lastKey) ?? 0) < const Duration(hours: 24).inMilliseconds) return;
      await prefs.setInt(_lastKey, now);

      final rnd = Random.secure();
      final nonce = base64Url.encode(List<int>.generate(24, (_) => rnd.nextInt(256))).replaceAll('=', '');
      final token = await NativeBridgeService.instance.integrityToken(nonce, cloudProjectNumber: kCloudProjectNumber);
      if (token.isEmpty) return;
      final res = await backend.checkIntegrity(token, nonce);
      if (res?['action'] == 'block' && context.mounted && !_shown) {
        _shown = true;
        await _showBlock(context);
      }
    } catch (_) {
      // No Play Services / not installed from Play / server not set up: never bother the user.
    }
  }

  Future<void> _showBlock(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: AppTheme.card,
          title: Text(t('integrity_title'),
              style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
          content: Text(t('integrity_body'), style: GoogleFonts.inter(color: AppTheme.textGrey, height: 1.4)),
          actions: [
            TextButton(
              onPressed: () => NativeBridgeService.instance.openPlayStore(),
              child: Text(t('integrity_get')),
            ),
          ],
        ),
      ),
    );
  }
}
