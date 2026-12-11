import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../services/storage_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/custom_bubble.dart';
import '../widgets/custom_radio_tile.dart';
import '../widgets/primary_button.dart';
import 'onboarding_goals_screen.dart';

class OnboardingFeelingScreen extends StatefulWidget {
  const OnboardingFeelingScreen({super.key});

  @override
  State<OnboardingFeelingScreen> createState() => _OnboardingFeelingScreenState();
}

class _OnboardingFeelingScreenState extends State<OnboardingFeelingScreen> {
  final loc = LocalizationService.instance;
  final storage = StorageService.instance;

  String? _selectedFeeling;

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
          loc.tr('opt_feel_guilty'),
          loc.tr('opt_feel_brainrot'),
          loc.tr('opt_feel_tired'),
          loc.tr('opt_feel_addicted'),
        ];

        return Scaffold(
          backgroundColor: AppTheme.background,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Step Indicator: "4 of 6"
                  Text(
                    loc.tr('step_4_of_6'),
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
                          text: loc.tr('q_how_feel'),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 36),

                  // Options List
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      children: options.map((opt) {
                        final isSel = _selectedFeeling == opt;
                        return CustomRadioTile(
                          title: opt,
                          isSelected: isSel,
                          onTap: () {
                            setState(() {
                              _selectedFeeling = opt;
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),

                  // Bottom Button: "Continue"
                  PrimaryPillButton(
                    text: loc.tr('btn_continue'),
                    isEnabled: _selectedFeeling != null,
                    onPressed: () {
                      if (_selectedFeeling == null) return;
                      storage.selectedFeeling.value = _selectedFeeling!;
                      Navigator.push(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (context, animation, secondaryAnimation) =>
                              const OnboardingGoalsScreen(),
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
