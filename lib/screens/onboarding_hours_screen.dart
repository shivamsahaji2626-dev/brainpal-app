import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../services/storage_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/custom_bubble.dart';
import '../widgets/custom_checkbox_tile.dart';
import '../widgets/primary_button.dart';
import 'onboarding_timing_screen.dart';

class OnboardingHoursScreen extends StatefulWidget {
  const OnboardingHoursScreen({super.key});

  @override
  State<OnboardingHoursScreen> createState() => _OnboardingHoursScreenState();
}

class _OnboardingHoursScreenState extends State<OnboardingHoursScreen> {
  final loc = LocalizationService.instance;
  final storage = StorageService.instance;

  String? _selectedHours;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: loc.currentLocale,
      builder: (context, locale, _) {
        final options = [
          loc.tr('opt_hours_1'),
          loc.tr('opt_hours_2'),
          loc.tr('opt_hours_3'),
          loc.tr('opt_hours_4'),
        ];

        return Scaffold(
          backgroundColor: AppTheme.background,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Step Indicator: "2 of 6"
                  Text(
                    loc.tr('step_2_of_6'),
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textGrey,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Mascot + Speech Bubble Row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const BrainMascotAvatar(size: 78),
                      const SizedBox(width: 14),
                      Expanded(
                        child: CustomSpeechBubble(
                          text: loc.tr('q_hours_scroll'),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Options List
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      children: options.map((opt) {
                        final isSel = _selectedHours == opt;
                        return CustomCheckboxTile(
                          title: opt,
                          isSelected: isSel,
                          onTap: () {
                            setState(() {
                              _selectedHours = opt;
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),

                  // Bottom Button: "Continue"
                  PrimaryPillButton(
                    text: loc.tr('btn_continue'),
                    isEnabled: _selectedHours != null,
                    onPressed: () {
                      if (_selectedHours == null) return;
                      storage.selectedHours.value = _selectedHours!;
                      Navigator.push(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (context, animation, secondaryAnimation) =>
                              const OnboardingTimingScreen(),
                          transitionsBuilder: (context, animation, secondaryAnimation, child) {
                            return FadeTransition(opacity: animation, child: child);
                          },
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
