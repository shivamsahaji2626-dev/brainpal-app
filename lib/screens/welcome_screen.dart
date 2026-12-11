import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../widgets/phone_mockup.dart';
import '../widgets/primary_button.dart';
import 'onboarding_platforms_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final loc = LocalizationService.instance;
  int _previewCount = 1;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: loc.currentLocale,
      builder: (context, locale, _) {
        return Scaffold(
          backgroundColor: AppTheme.background,
          body: SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.of(context).size.height -
                      MediaQuery.of(context).padding.top -
                      MediaQuery.of(context).padding.bottom,
                ),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                    child: Column(
                      children: [
                        // ── Top Bar ──
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              loc.tr('app_name'),
                              style: GoogleFonts.fredoka(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.primaryPeach,
                                letterSpacing: 1.0,
                              ),
                            ),
                            GestureDetector(
                              onTap: loc.toggleLanguage,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E1E22),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFF2E2E34)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.translate_rounded, size: 16, color: Colors.white),
                                    const SizedBox(width: 6),
                                    Text(
                                      loc.tr('lang_button'),
                                      style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),

                        const Spacer(flex: 1),

                        // ── Phone Mockup ──
                        PhoneMockupWidget(
                          count: _previewCount,
                          onPillTap: () {
                            setState(() => _previewCount++);
                          },
                        ),

                        const Spacer(flex: 1),

                        // ── Headline ──
                        Text(
                          loc.tr('see_reels_count'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textWhite,
                            letterSpacing: -0.5,
                          ),
                        ),

                        const SizedBox(height: 20),

                        // ── Social Icons ──
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _socialIcon(Icons.camera_alt_outlined),
                            const SizedBox(width: 24),
                            _socialIcon(Icons.play_circle_outline),
                            const SizedBox(width: 24),
                            _socialIcon(Icons.chat_bubble_outline),
                            const SizedBox(width: 24),
                            _socialIcon(Icons.facebook),
                          ],
                        ),

                        const Spacer(flex: 2),

                        // ── Get Started Button ──
                        PrimaryPillButton(
                          text: loc.tr('get_started'),
                          onPressed: () {
                            Navigator.push(
                              context,
                              PageRouteBuilder(
                                pageBuilder: (context, animation, secondaryAnimation) =>
                                    const OnboardingPlatformsScreen(),
                                transitionsBuilder:
                                    (context, animation, secondaryAnimation, child) =>
                                        FadeTransition(opacity: animation, child: child),
                              ),
                            );
                          },
                        ),

                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _socialIcon(IconData icon) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFF161618),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: Icon(icon, size: 22, color: const Color(0xFF6E6E73)),
      ),
    );
  }
}
