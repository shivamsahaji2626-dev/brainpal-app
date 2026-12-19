import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/native_bridge_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import 'main_layout.dart';
import '../services/auto_tr.dart';

class OpenInstagramScreen extends StatefulWidget {
  const OpenInstagramScreen({super.key});

  @override
  State<OpenInstagramScreen> createState() => _OpenInstagramScreenState();
}

class _OpenInstagramScreenState extends State<OpenInstagramScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  bool _isOpening = false;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    ));

    _fadeController.forward();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  Future<void> _handleOpenInstagram() async {
    if (_isOpening) return;
    setState(() => _isOpening = true);
    HapticFeedback.heavyImpact();

    // Trigger opening Instagram Reels directly
    await NativeBridgeService.instance.openInstagramReels();

    // Navigate to MainLayout so when user returns, BrainPal is on Dashboard
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        PageRouteBuilder(
          pageBuilder: (context, anim, secAnim) => const MainLayout(),
          transitionsBuilder: (context, anim, secAnim, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
        (route) => false,
      );
    }
  }

  void _navigateToDashboard() {
    HapticFeedback.lightImpact();
    Navigator.pushAndRemoveUntil(
      context,
      PageRouteBuilder(
        pageBuilder: (context, anim, secAnim) => const MainLayout(),
        transitionsBuilder: (context, anim, secAnim, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 16),

                  // ── Title: Open Instagram. Get roasted. ──
                  RichText(
                    textAlign: TextAlign.center,
                    text: TextSpan(
                      style: GoogleFonts.outfit(
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.8,
                        height: 1.15,
                      ),
                      children: [
                        TextSpan(text: L('Open ')),
                        TextSpan(
                          text: L('Instagram.'),
                          style: TextStyle(
                            color: Color(0xFFFF9E3D), // Vibrant warm Instagram peach/gold
                          ),
                        ),
                        TextSpan(text: L('\nGet roasted.')),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  Text(
                    L('Watch reels while ReelBreak tracks your doomscroll in real time with the live floating pill.'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textGrey,
                      height: 1.4,
                    ),
                  ),

                  const Spacer(flex: 1),

                  // ── Center Card: Mascot + Instagram Logo ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14130F),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: const Color(0xFF28251E),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Cute Brain Mascot
                        const BrainMascotAvatar(
                          size: 110,
                          mood: BrainMood.waving,
                          animate: true,
                        ),

                        const SizedBox(height: 24),

                        // Subtle glowing connector pill
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF221F18),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFF332D22)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF79D056),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                L('READY TO TRACK'),
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFFD4AF37),
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Authentic Instagram Icon Container
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            gradient: const RadialGradient(
                              center: Alignment(-0.8, 0.9),
                              radius: 1.3,
                              colors: [
                                Color(0xFFFEDA75),
                                Color(0xFFFA7E1E),
                                Color(0xFFD62976),
                                Color(0xFF962FBF),
                                Color(0xFF4F5BD5),
                              ],
                              stops: [0.0, 0.25, 0.5, 0.75, 1.0],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFD62976).withOpacity(0.35),
                                blurRadius: 24,
                                spreadRadius: 2,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Center(
                            child: CustomPaint(
                              size: const Size(40, 40),
                              painter: _InstagramCameraPainter(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 2),

                  // ── Bottom Button: Open Instagram ──
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFFFE59E),
                            Color(0xFFFFB367),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFB367).withOpacity(0.35),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        onPressed: _isOpening ? null : _handleOpenInstagram,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: const Color(0xFF2B1600),
                          shadowColor: Colors.transparent,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_isOpening) ...[
                              const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Color(0xFF2B1600),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                L('Opening Reels...'),
                                style: GoogleFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF2B1600),
                                ),
                              ),
                            ] else ...[
                              Text(
                                L('Open Instagram'),
                                style: GoogleFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF2B1600),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 20,
                                color: Color(0xFF2B1600),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Secondary skip button
                  TextButton(
                    onPressed: _navigateToDashboard,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.textGrey,
                    ),
                    child: Text(
                      L('Go to Dashboard'),
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textGrey,
                      ),
                    ),
                  ),

                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Custom Painter for Instagram Glyph ──
class _InstagramCameraPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Outer rounded square
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 2, size.width - 4, size.height - 4),
      const Radius.circular(10),
    );
    canvas.drawRRect(rect, paint);

    // Center circle
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, 7.5, paint);

    // Small dot (flash) at top-right
    final dotCenter = Offset(size.width - 8.5, 8.5);
    canvas.drawCircle(dotCenter, 2.0, fillPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
