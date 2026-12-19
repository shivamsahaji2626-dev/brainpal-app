import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../widgets/brain_mascot_avatar.dart';
import 'privacy_safety_screen.dart';
import 'special_offer_screen.dart';
import '../services/auto_tr.dart';

class BeforeYouGoScreen extends StatelessWidget {
  const BeforeYouGoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 12),

              // Sad cute mascot
              const BrainMascotAvatar(
                size: 110,
                mood: BrainMood.sad,
              ),

              const SizedBox(height: 20),

              // "Before you go"
              Text(
                L('Before you go'),
                style: GoogleFonts.outfit(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textWhite,
                  letterSpacing: -0.5,
                ),
              ),

              const Spacer(flex: 1),

              // Comparison Graph
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Left Bar: ₹1,80,000
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '₹1,80,000',
                        style: GoogleFonts.outfit(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFFFF4861),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: 120,
                        height: 180,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF4861),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        L('Reels cost you'),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textGrey,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(width: 32),

                  // Right Bar: ₹299
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '₹299',
                        style: GoogleFonts.outfit(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.primaryPeach,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: 120,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryPeach,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        L('ReelBreak costs'),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textGrey,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 8),

              Text(
                L('a year'),
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppTheme.textSubtle,
                ),
              ),

              const SizedBox(height: 24),

              // "Less than ₹1 a day" pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1C18),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFF2C2822)),
                ),
                child: Text(
                  L('Less than ₹1 a day'),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textWhite,
                  ),
                ),
              ),

              const Spacer(flex: 2),

              // "Keep my 70% gift" Button
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      PageRouteBuilder(
                        pageBuilder: (context, anim, secAnim) => const SpecialOfferScreen(),
                        transitionsBuilder: (context, anim, secAnim, child) =>
                            FadeTransition(opacity: anim, child: child),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cream,
                    foregroundColor: const Color(0xFF2B1600),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: Text(
                    L('Keep my 70% gift'),
                    style: GoogleFonts.inter(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF2B1600),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // "Not now" Button
              GestureDetector(
                onTap: () {
                  Navigator.push(
                    context,
                    PageRouteBuilder(
                      pageBuilder: (context, anim, secAnim) => const PrivacySafetyScreen(),
                      transitionsBuilder: (context, anim, secAnim, child) =>
                          FadeTransition(opacity: anim, child: child),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Text(
                    L('Not now'),
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textGrey,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
