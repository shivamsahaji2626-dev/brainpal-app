import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import 'before_you_go_screen.dart';
import 'where_found_screen.dart';
import '../services/backend_service.dart';
import '../services/auto_tr.dart';
import '../services/remote_settings.dart';
import 'privacy_safety_screen.dart';
import '../services/native_bridge_service.dart';
import '../config.dart';

class CreateAccountScreen extends StatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final storage = StorageService.instance;
  bool _isSigningIn = false;

  void _proceed(BuildContext context) {
    Navigator.push(
      context,
      PageRouteBuilder(
        // "Before you go" is the 70% gift / offer page: skipped while payments are off.
        pageBuilder: (context, anim, secAnim) => WhereFoundScreen(
            next: RemoteSettings.instance.paymentsOn.value
                ? const BeforeYouGoScreen()
                : const PrivacySafetyScreen()),
        transitionsBuilder: (context, anim, secAnim, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  /// Real Google login when the server + Google client ID are set up;
  /// otherwise the simple on-device profile sheet.
  Future<void> _signIn(BuildContext context) async {
    final backend = BackendService.instance;
    if (backend.isConfigured && backend.googleConfigured) {
      setState(() => _isSigningIn = true);
      try {
        final restored = await backend.signInWithGoogle();
        if (restored) await backend.restoreEverything();
        await storage.saveUserProfile(name: backend.myName.value, email: backend.googleEmail.value);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(restored ? L('Welcome back! Progress restored.') : L('You have successfully logged in'))),
        );
        _proceed(context);
      } on BackendException catch (e) {
        if (context.mounted && e.code != 'cancelled') {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        }
      } finally {
        if (mounted) setState(() => _isSigningIn = false);
      }
      return;
    }
    _showGoogleAccountPicker(context);
  }

  void _showGoogleAccountPicker(BuildContext context) {
    final emailController = TextEditingController();
    final nameController = TextEditingController();
    String? errorMessage;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final savedEmail = storage.userEmail.value;
            final savedName = storage.userName.value.isNotEmpty ? storage.userName.value : L('Google Account');

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF1E1E22),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag handle
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),

                    // Google Branding
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const _GoogleLogo4Color(size: 24),
                        const SizedBox(width: 10),
                        Text(
                          L('Sign in with Google'),
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      L('Enter your Google account to save ReelBreak progress'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey),
                    ),

                    const SizedBox(height: 20),

                    // If user already saved their own email earlier, display it
                    if (savedEmail.isNotEmpty) ...[
                      InkWell(
                        onTap: () async {
                          Navigator.pop(ctx);
                          setState(() => _isSigningIn = true);
                          await Future.delayed(const Duration(milliseconds: 600));
                          if (!mounted) return;
                          _proceed(context);
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF28282E),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFF383842)),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: const Color(0xFF4285F4),
                                child: Text(
                                  savedEmail.substring(0, 1).toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      savedName,
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                    Text(
                                      savedEmail,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        color: AppTheme.textGrey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.check_circle, color: Color(0xFF4285F4), size: 20),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Email input field for real user email
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: GoogleFonts.inter(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFF28282E),
                        hintText: L('Enter your email (e.g. name@gmail.com)'),
                        hintStyle: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 14),
                        prefixIcon: const Icon(Icons.email_outlined, color: AppTheme.textGrey, size: 20),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF4285F4), width: 1.5),
                        ),
                      ),
                    ),

                    if (errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          errorMessage!,
                          style: GoogleFonts.inter(color: const Color(0xFFFF5252), fontSize: 12),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Continue with Entered Email button
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: () async {
                          final email = emailController.text.trim();
                          if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
                            setSheetState(() {
                              errorMessage = L('Please enter a valid email address');
                            });
                            return;
                          }

                          final derivedName = nameController.text.trim().isNotEmpty
                              ? nameController.text.trim()
                              : email.split('@').first;

                          await storage.saveUserProfile(
                            name: derivedName,
                            email: email,
                          );

                          Navigator.pop(ctx);
                          setState(() => _isSigningIn = true);
                          await Future.delayed(const Duration(milliseconds: 500));
                          if (!mounted) return;
                          _proceed(context);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4285F4),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          L('Continue with this Email'),
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            children: [
              // Top Bar: Need Help?
              Align(
                alignment: Alignment.topRight,
                child: Text(
                  L('Need Help?'),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textWhite,
                    decoration: TextDecoration.underline,
                    decorationColor: AppTheme.textGrey,
                  ),
                ),
              ),

              const Spacer(flex: 1),

              // Real Waving Mascot Image
              const BrainMascotAvatar(
                size: 150,
                mood: BrainMood.waving,
              ),

              const SizedBox(height: 36),

              // Headline
              Text(
                L('Create an account\nto save your progress'),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textWhite,
                  letterSpacing: -0.5,
                  height: 1.25,
                ),
              ),

              const Spacer(flex: 2),

              // "Continue With Google [G]" Button
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton(
                  onPressed: _isSigningIn ? null : () => _signIn(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cream,
                    foregroundColor: AppTheme.primaryPeachText,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: _isSigningIn
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF2B1600)),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              L('Continue With Google'),
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF2B1600),
                              ),
                            ),
                            const SizedBox(width: 12),
                            const _GoogleLogo4Color(size: 22),
                          ],
                        ),
                ),
              ),

              const SizedBox(height: 14),

              // "Skip And Continue" Button
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton(
                  onPressed: () => _proceed(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1C1A16),
                    foregroundColor: AppTheme.textWhite,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                      side: const BorderSide(color: Color(0xFF2C2822)),
                    ),
                  ),
                  child: Text(
                    L('Skip And Continue'),
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textWhite,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Footer Privacy Policy (tap = open the full policy)
              GestureDetector(
                onTap: () => NativeBridgeService.instance.openUrl(kPrivacyUrl),
                child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppTheme.textGrey,
                    height: 1.4,
                  ),
                  children: [
                    TextSpan(text: L('By continuing, you have read and agree to our\n')),
                    TextSpan(
                      text: L('Privacy Policy'),
                      style: GoogleFonts.inter(
                        color: AppTheme.textWhite,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
              ),

              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Official 4-Color Google 'G' Logo ──
class _GoogleLogo4Color extends StatelessWidget {
  final double size;
  const _GoogleLogo4Color({this.size = 22});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      padding: EdgeInsets.all(size * 0.12),
      child: CustomPaint(
        painter: _GoogleGPainter(),
      ),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = w * 0.22;
    final radius = (w - stroke) / 2;
    final center = Offset(w / 2, h / 2);

    final rect = Rect.fromCircle(center: center, radius: radius);

    // Red: Top arc
    final redPaint = Paint()
      ..color = const Color(0xFFEA4335)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, -2.4, 1.4, false, redPaint);

    // Yellow: Left arc
    final yellowPaint = Paint()
      ..color = const Color(0xFFFBBC05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, -1.0, 1.2, false, yellowPaint);

    // Green: Bottom arc
    final greenPaint = Paint()
      ..color = const Color(0xFF34A853)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, 0.2, 1.4, false, greenPaint);

    // Blue: Right arc + horizontal bar
    final bluePaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, 1.6, 0.9, false, bluePaint);

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(w * 0.44, h * 0.39, w * 0.52, stroke),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
