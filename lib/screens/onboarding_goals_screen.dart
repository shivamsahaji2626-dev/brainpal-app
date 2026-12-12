import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../services/storage_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/custom_bubble.dart';
import '../widgets/custom_checkbox_tile.dart';
import '../widgets/primary_button.dart';
import 'money_screen.dart';
import 'analysing_screen.dart';

class OnboardingGoalsScreen extends StatefulWidget {
  const OnboardingGoalsScreen({super.key});

  @override
  State<OnboardingGoalsScreen> createState() => _OnboardingGoalsScreenState();
}

class _OnboardingGoalsScreenState extends State<OnboardingGoalsScreen> {
  final loc = LocalizationService.instance;
  final storage = StorageService.instance;

  late Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {};
  }

  void _toggle(String goal) {
    setState(() {
      if (_selected.contains(goal)) {
        _selected.remove(goal);
      } else {
        _selected.add(goal);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: loc.currentLocale,
      builder: (context, locale, _) {
        final options = [
          loc.tr('opt_studies'),
          loc.tr('opt_work'),
          loc.tr('opt_sleep'),
          loc.tr('opt_fitness'),
          loc.tr('opt_family'),
          loc.tr('opt_peace'),
        ];

        return Scaffold(
          backgroundColor: AppTheme.background,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Step Indicator: "5 of 6"
                  Text(
                    loc.tr('step_5_of_6'),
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
                          text: loc.tr('q_time_back'),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Subtitle: "Pick all that apply"
                  Center(
                    child: Text(
                      loc.tr('pick_all_apply'),
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textGrey,
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Options List
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      children: options.map((opt) {
                        final isSel = _selected.contains(opt);
                        return CustomCheckboxTile(
                          title: opt,
                          isSelected: isSel,
                          onTap: () => _toggle(opt),
                        );
                      }).toList(),
                    ),
                  ),

                  // Bottom Button: "Continue"
                  PrimaryPillButton(
                    text: loc.tr('btn_continue'),
                    isEnabled: _selected.isNotEmpty,
                    onPressed: () {
                      storage.selectedGoals.value = _selected.toList();
                      Navigator.push(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (context, animation, secondaryAnimation) =>
                              const AnalysingScreen(next: MoneyScreen()),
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
