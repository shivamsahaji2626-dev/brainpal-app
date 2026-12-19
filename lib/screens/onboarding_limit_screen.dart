import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'create_account_screen.dart';
import '../services/auto_tr.dart';

class OnboardingLimitScreen extends StatefulWidget {
  const OnboardingLimitScreen({super.key});

  @override
  State<OnboardingLimitScreen> createState() => _OnboardingLimitScreenState();
}

class _OnboardingLimitScreenState extends State<OnboardingLimitScreen> {
  final storage = StorageService.instance;
  int? _selectedLimit;

  final List<int> _limits = [25, 50, 100, 150];

  @override
  Widget build(BuildContext context) {
    final bool isLimitChosen = _selectedLimit != null;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 16),

              // Title: Reels cost you
              Text(
                L('Reels cost you'),
                style: GoogleFonts.outfit(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textWhite,
                  letterSpacing: -0.5,
                ),
              ),

              const SizedBox(height: 24),

              // Golden Card: ₹1,80,000
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFD56B), Color(0xFFE8AE38)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFE8AE38).withValues(alpha: 0.25),
                      blurRadius: 30,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      '₹1,80,000',
                      style: GoogleFonts.outfit(
                        fontSize: 44,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFFFF4861),
                        letterSpacing: -1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      L('of your time, every year'),
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B4500),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // "You scroll 5x more than BrainPal users"
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textWhite.withValues(alpha: 0.9),
                  ),
                  children: [
                    TextSpan(text: L('You scroll ')),
                    TextSpan(
                      text: '5x ',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFFFF9548),
                      ),
                    ),
                    TextSpan(text: L('more than ReelBreak users')),
                  ],
                ),
              ),

              const Spacer(),

              // "Your limit from today"
              Text(
                L('Your limit from today'),
                style: GoogleFonts.outfit(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textWhite,
                ),
              ),

              const SizedBox(height: 20),

              // Limit Pills: 25, 50, 100, 150
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final limit in _limits)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6.0),
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _selectedLimit = limit);
                          storage.setDailyLimit(limit);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 66,
                          height: 52,
                          decoration: BoxDecoration(
                            color: _selectedLimit == limit ? const Color(0xFF1E1C18) : const Color(0xFF141310),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: _selectedLimit == limit ? AppTheme.primaryPeach : const Color(0xFF28251E),
                              width: _selectedLimit == limit ? 2 : 1,
                            ),
                            boxShadow: _selectedLimit == limit
                                ? [
                                    BoxShadow(
                                      color: AppTheme.primaryPeach.withValues(alpha: 0.35),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              '$limit',
                              style: GoogleFonts.outfit(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: _selectedLimit == limit ? AppTheme.primaryPeach : AppTheme.textWhite,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 10),

              Text(
                L('reels a day'),
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppTheme.textGrey,
                ),
              ),

              const Spacer(flex: 2),

              // Start my plan button (Highlights when a limit is clicked!)
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton(
                  onPressed: isLimitChosen
                      ? () {
                          storage.setDailyLimit(_selectedLimit!);
                          Navigator.push(
                            context,
                            PageRouteBuilder(
                              pageBuilder: (context, anim, secAnim) => const CreateAccountScreen(),
                              transitionsBuilder: (context, anim, secAnim, child) =>
                                  FadeTransition(opacity: anim, child: child),
                            ),
                          );
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isLimitChosen ? AppTheme.primaryPeach : const Color(0xFF1F1D19),
                    foregroundColor: isLimitChosen ? const Color(0xFF2B1600) : AppTheme.textGrey,
                    disabledBackgroundColor: const Color(0xFF1A1916),
                    disabledForegroundColor: const Color(0xFF55524B),
                    elevation: isLimitChosen ? 4 : 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                      side: BorderSide(
                        color: isLimitChosen ? AppTheme.primaryPeach : const Color(0xFF332E24),
                      ),
                    ),
                  ),
                  child: Text(
                    L('Start my plan'),
                    style: GoogleFonts.inter(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: isLimitChosen ? const Color(0xFF2B1600) : const Color(0xFF6B655B),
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
