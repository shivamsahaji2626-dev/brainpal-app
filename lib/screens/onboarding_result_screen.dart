import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../services/storage_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/primary_button.dart';
import 'special_offer_screen.dart';
import '../services/auto_tr.dart';

class OnboardingResultScreen extends StatelessWidget {
  const OnboardingResultScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = LocalizationService.instance;
    final storage = StorageService.instance;

    // Numbers come from the user's own answer ("How much time do you spend scrolling daily?").
    final h = storage.selectedHours.value;
    double hoursPerDay = 2;
    if (h == loc.tr('opt_hours_1') || h.contains('Under') || h.contains('कम')) {
      hoursPerDay = 0.75;
    } else if (h == loc.tr('opt_hours_2') || h.contains('1 - 2') || h.contains('१ - २')) {
      hoursPerDay = 1.5;
    } else if (h == loc.tr('opt_hours_3') || h.contains('2 - 4') || h.contains('२ - ४')) {
      hoursPerDay = 3;
    } else if (h == loc.tr('opt_hours_4') || h.contains('4+') || h.contains('४+')) {
      hoursPerDay = 4.5;
    }
    final daysLostPerYear = (hoursPerDay * 365 / 24).round();
    final rotIndex = hoursPerDay <= 0.75 ? 32 : hoursPerDay <= 1.5 ? 54 : hoursPerDay <= 3 ? 78 : 91;

    return ValueListenableBuilder<String>(
      valueListenable: loc.currentLocale,
      builder: (context, locale, _) {
        // Derive dynamic highlight text from chosen goal
        String goalText = loc.tr('study_time');
        final firstGoal = storage.selectedGoals.value.isNotEmpty
            ? storage.selectedGoals.value.first.toLowerCase()
            : 'studies';

        if (firstGoal.contains('work')) {
          goalText = loc.tr('work_time');
        } else if (firstGoal.contains('sleep')) {
          goalText = loc.tr('sleep_time');
        } else if (firstGoal.contains('fitness')) {
          goalText = loc.tr('fitness_time');
        } else if (firstGoal.contains('family')) {
          goalText = loc.tr('family_time');
        } else if (firstGoal.contains('peace')) {
          goalText = loc.tr('peace_time');
        }

        return Scaffold(
          backgroundColor: AppTheme.background,
          body: SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                child: Column(
                  children: [
                    const SizedBox(height: 12),

                    // Badge: Report Ready
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryPeach.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppTheme.primaryPeach.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        loc.tr('report_title'),
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryPeach,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Mascot with animated pulse
                    const Center(
                      child: BrainMascotAvatar(
                        size: 130,
                        animate: true,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Stat Cards Row: Brain Rot Index & Days Lost
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  '$rotIndex%',
                                  style: GoogleFonts.outfit(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFFEF4444),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  loc.tr('rot_index'),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.textGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppTheme.primaryPeach.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  Lf('{0} Days', [daysLostPerYear]),
                                  style: GoogleFonts.outfit(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primaryPeach,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  loc.tr('days_lost_year'),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.textGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 32),

                    // Heading: "Win back"
                    Text(
                      loc.tr('win_back'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textWhite,
                        letterSpacing: -0.5,
                      ),
                    ),

                    const SizedBox(height: 4),

                    // Dynamic Highlight: "study time"
                    Text(
                      goalText,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primaryPeach,
                        letterSpacing: -0.5,
                      ),
                    ),

                    const SizedBox(height: 10),

                    // Subheading: "Starting today."
                    Text(
                      loc.tr('starting_today'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textGrey,
                      ),
                    ),

                    const SizedBox(height: 40),

                    // Bottom Button: "See Offer"
                    PrimaryPillButton(
                      text: loc.tr('see_offer'),
                      onPressed: () {
                        Navigator.push(
                          context,
                          PageRouteBuilder(
                            pageBuilder: (context, animation, secondaryAnimation) =>
                                const SpecialOfferScreen(),
                            transitionsBuilder: (context, animation, secondaryAnimation, child) {
                              return FadeTransition(opacity: animation, child: child);
                            },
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
        );
      },
    );
  }
}
