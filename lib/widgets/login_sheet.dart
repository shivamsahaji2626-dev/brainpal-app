import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../screens/feedback_screen.dart';
import '../services/analytics_service.dart';
import '../services/backend_service.dart';
import '../services/billing_service.dart';
import '../services/native_bridge_service.dart';
import '../config.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'brain_mascot_avatar.dart';
import 'ui_kit.dart';
import '../services/auto_tr.dart';

/// Why the login sheet is shown. The title changes with it (same as the reference app).
enum LoginReason { general, saveProgress, invite, acceptBattle, paywall, postPurchase }

enum LoginResult { signedIn, skipped, closed }

bool get isGoogleSignedIn => BackendService.instance.googleEmail.value.isNotEmpty;

/// Google login can only be offered when both the server and the Google client ID are set.
bool get canOfferGoogleLogin =>
    BackendService.instance.isConfigured && BackendService.instance.googleConfigured;

/// Shows "Welcome to BrainPal → Continue With Google" when the user is not signed in yet.
/// Returns true if the caller should go on (signed in, or the user chose "Skip").
Future<bool> askLoginIfNeeded(BuildContext context, LoginReason reason) async {
  if (!canOfferGoogleLogin || isGoogleSignedIn) return true;
  final r = await showLoginSheet(context, reason: reason);
  return r != LoginResult.closed;
}

Future<LoginResult> showLoginSheet(BuildContext context, {LoginReason reason = LoginReason.general}) async {
  if (!canOfferGoogleLogin) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t('login_not_setup'))),
    );
    return LoginResult.skipped;
  }
  if (isGoogleSignedIn) return LoginResult.signedIn;
  AnalyticsService.instance.log('login_sheet_view', {'reason': reason.name});
  final r = await showModalBottomSheet<LoginResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _LoginSheet(reason: reason),
  );
  return r ?? LoginResult.closed;
}

class _LoginSheet extends StatefulWidget {
  final LoginReason reason;
  const _LoginSheet({required this.reason});

  @override
  State<_LoginSheet> createState() => _LoginSheetState();
}

enum _Step { idle, signingIn, restoring, noAccount, error }

class _LoginSheetState extends State<_LoginSheet> {
  final backend = BackendService.instance;
  final storage = StorageService.instance;
  _Step _step = _Step.idle;
  String _error = '';

  String get _title {
    switch (widget.reason) {
      case LoginReason.saveProgress:
        return t('login_t_save');
      case LoginReason.invite:
        return t('login_t_invite');
      case LoginReason.acceptBattle:
        return t('login_t_battle');
      case LoginReason.paywall:
        return t('login_t_paywall');
      case LoginReason.postPurchase:
        return t('login_t_pro');
      case LoginReason.general:
        return t('login_welcome');
    }
  }

  bool get _busy => _step == _Step.signingIn || _step == _Step.restoring;

  Future<void> _google() async {
    setState(() => _step = _Step.signingIn);
    final wasPro = storage.isPro;
    try {
      final restored = await backend.signInWithGoogle();
      if (!mounted) return;
      setState(() => _step = _Step.restoring);
      if (restored) {
        // New phone / reinstall: bring back progress from the cloud backup.
        try {
          await backend.restoreEverything();
        } catch (_) {}
      } else {
        try {
          await backend.restoreHistoryFromServer();
          await backend.uploadBackup();
        } catch (_) {}
      }
      // Pro bought on another phone or earlier on this Google account.
      await backend.fetchProUntil();
      await BillingService.instance.restoreSilently();
      final email = backend.googleEmail.value;
      if (email.isNotEmpty) {
        await storage.saveUserProfile(
          name: storage.userName.value.isEmpty ? backend.myName.value : storage.userName.value,
          email: email,
        );
      }
      AnalyticsService.instance.log('login_success', {'reason': widget.reason.name, 'restored': restored});
      if (!mounted) return;
      final msg = (!wasPro && storage.isPro)
          ? t('login_pro_restored')
          : (restored ? t('login_progress_restored') : t('login_success'));
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, LoginResult.signedIn);
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } on BackendException catch (e) {
      if (!mounted) return;
      if (e.code == 'cancelled') {
        setState(() => _step = _Step.idle);
      } else if (e.code == 'no_account') {
        setState(() => _step = _Step.noAccount);
      } else {
        setState(() {
          _step = _Step.error;
          _error = (e.code == 'network' || e.code == 'timeout') ? t('login_no_internet') : t('login_error');
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _step = _Step.error;
        _error = t('login_error');
      });
    }
  }

  Future<void> _privacy() async {
    if (await NativeBridgeService.instance.openUrl(kPrivacyUrl)) return;
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text(L('Privacy Policy'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(
          L('We use your Google account only to log you in and keep your progress and Pro on every phone. We store your name and email. ReelBreak never reads your messages or what you watch; only your daily reel count is shared with friends you battle.'),
          style: GoogleFonts.inter(color: AppTheme.textGrey, height: 1.4),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skipLabel = widget.reason == LoginReason.general || widget.reason == LoginReason.saveProgress
        ? t('login_not_now')
        : t('login_skip');
    return PopScope(
      canPop: !_busy,
      child: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(24, 12, 24, 20 + MediaQuery.of(context).viewPadding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xFF3A362E), borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(height: 18),
            BrainMascotAvatar(
              size: 120,
              mood: widget.reason == LoginReason.postPurchase ? BrainMood.happy : BrainMood.waving,
            ),
            const SizedBox(height: 14),
            Text(
              _title,
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 25, height: 1.2, fontWeight: FontWeight.w800, color: AppTheme.textWhite),
            ),
            const SizedBox(height: 22),
            if (_busy) ..._busyView() else ..._actions(skipLabel),
          ],
        ),
      ),
    );
  }

  List<Widget> _busyView() => [
        const SizedBox(height: 8),
        const SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(strokeWidth: 3, color: AppTheme.primaryPeach),
        ),
        const SizedBox(height: 16),
        Text(_step == _Step.restoring ? t('login_restoring') : t('login_signing_in'),
            style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
        const SizedBox(height: 4),
        Text(t('login_hang_tight'), style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
        const SizedBox(height: 40),
      ];

  List<Widget> _actions(String skipLabel) => [
        if (_step == _Step.noAccount) ...[
          _note(t('login_no_account')),
          const SizedBox(height: 12),
          PeachButton(
            label: t('login_add_account'),
            icon: Icons.person_add_alt_1_rounded,
            onTap: () async {
              await NativeBridgeService.instance.openAddGoogleAccount();
              if (mounted) setState(() => _step = _Step.idle);
            },
          ),
          const SizedBox(height: 12),
        ],
        if (_step == _Step.error) ...[
          _note(_error, danger: true),
          const SizedBox(height: 12),
        ],
        _GoogleButton(label: t('login_google'), onTap: _google),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => Navigator.pop(context, LoginResult.skipped),
          child: Text(skipLabel,
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: _privacy,
          child: Text.rich(
            TextSpan(
              text: '${t('login_privacy')} ',
              children: [
                TextSpan(
                  text: L('Privacy Policy'),
                  style: GoogleFonts.inter(color: AppTheme.primaryPeach, decoration: TextDecoration.underline),
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 12.5, color: AppTheme.textGrey),
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () {
            final nav = Navigator.of(context);
            nav.pop(LoginResult.closed);
            nav.push(MaterialPageRoute(builder: (_) => const FeedbackScreen()));
          },
          child: Text(t('login_help'),
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textGrey)),
        ),
      ];

  Widget _note(String text, {bool danger = false}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: danger ? const Color(0xFF2E1414) : AppTheme.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(text,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 14, color: danger ? const Color(0xFFFF8A80) : AppTheme.textWhite)),
      );
}

/// White "Continue With Google" button with our own drawn G mark.
class _GoogleButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _GoogleButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(31),
      child: InkWell(
        borderRadius: BorderRadius.circular(31),
        onTap: onTap,
        child: SizedBox(
          height: 62,
          width: double.infinity,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 24, height: 24, child: CustomPaint(painter: _GMarkPainter())),
              const SizedBox(width: 12),
              Text(label, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: const Color(0xFF1F1F1F))),
            ],
          ),
        ),
      ),
    );
  }
}

class _GMarkPainter extends CustomPainter {
  const _GMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.14159265 / 180;
    canvas.drawArc(rect, -40 * deg, -100 * deg, false, p(const Color(0xFFEA4335))); // red, top
    canvas.drawArc(rect, -140 * deg, -95 * deg, false, p(const Color(0xFFFBBC05))); // yellow, left
    canvas.drawArc(rect, 125 * deg, -95 * deg, false, p(const Color(0xFF34A853))); // green, bottom
    canvas.drawArc(rect, 30 * deg, -30 * deg, false, p(const Color(0xFF4285F4))); // blue, right
    final bar = Paint()..color = const Color(0xFF4285F4);
    canvas.drawRect(Rect.fromLTWH(s * 0.5, s * 0.42, s * 0.5 - stroke / 2 + 0.5, stroke), bar);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
