import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import 'onboarding_limit_screen.dart';
import '../services/auto_tr.dart';

/// Onboarding story: your brain battery drains reel by reel through the day,
/// then a hammer smashes the reels phone ("BrainPal stops the drain").
class BrainStoryScreen extends StatefulWidget {
  const BrainStoryScreen({super.key});

  @override
  State<BrainStoryScreen> createState() => _BrainStoryScreenState();
}

class _BrainStoryScreenState extends State<BrainStoryScreen> with TickerProviderStateMixin {
  late final AnimationController _drain =
      AnimationController(vsync: this, duration: const Duration(seconds: 7))..forward();
  late final AnimationController _hammer =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _showHammer = false;

  static const _steps = [
    (0.00, 'Your day starts\nat 100%.'),
    (0.18, 'Every reel uses\nyour energy.'),
    (0.38, 'More at\nlunch.'),
    (0.58, 'Hours\nafter work.'),
    (0.78, 'Then\n9 pm.'),
    (0.92, 'Nothing left for\nwhat matters.'),
  ];

  @override
  void initState() {
    super.initState();
    _drain.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _showHammer = true);
        Future.delayed(const Duration(milliseconds: 400), () {
          if (!mounted) return;
          _hammer.forward();
          Future.delayed(const Duration(milliseconds: 450), () => HapticFeedback.heavyImpact());
        });
      }
    });
  }

  @override
  void dispose() {
    _drain.dispose();
    _hammer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _next, child: Text(L('Skip'))),
              ),
              Expanded(child: _showHammer ? _hammerScene() : _batteryScene()),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _showHammer ? _next : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPeach,
                    foregroundColor: AppTheme.primaryPeachText,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  child: Text(L('I\'m in'), style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _next() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const OnboardingLimitScreen()));
  }

  Widget _batteryScene() {
    return AnimatedBuilder(
      animation: _drain,
      builder: (context, _) {
        final t = Curves.easeIn.transform(_drain.value);
        final level = (1 - t).clamp(0.0, 1.0);
        final text = L(_steps.lastWhere((s) => _drain.value >= s.$1).$2);
        final color = level > 0.5
            ? AppTheme.accentGreen
            : level > 0.2
                ? AppTheme.accentOrange
                : AppTheme.accentRed;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(L('Your energy'), style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 16)),
            const SizedBox(height: 12),
            // Battery
            Container(
              width: 140,
              height: 260,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70, width: 4),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: level,
                  child: Container(
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('${(level * 100).round()}%',
                style: GoogleFonts.outfit(fontSize: 40, fontWeight: FontWeight.w900, color: Colors.white)),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(text,
                  key: ValueKey(text),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.cream)),
            ),
          ],
        );
      },
    );
  }

  Widget _hammerScene() {
    return AnimatedBuilder(
      animation: _hammer,
      builder: (context, _) {
        final v = _hammer.value;
        final swing = v < 0.5 ? -1.2 * (v / 0.5) : -1.2 + 2.0 * ((v - 0.5) / 0.5);
        final smashed = v > 0.55;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 300,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // The reels phone
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: smashed ? 0.0 : 1.0,
                    child: Container(
                      width: 120,
                      height: 210,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C1A15),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Colors.white38, width: 3),
                      ),
                      child: Center(
                        child: Text(L('REELS\n∞'),
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
                      ),
                    ),
                  ),
                  // Shards
                  if (smashed)
                    ...List.generate(10, (i) {
                      final angle = i * math.pi / 5;
                      final dist = 40 + 120 * ((v - 0.55) / 0.45);
                      return Transform.translate(
                        offset: Offset(math.cos(angle) * dist, math.sin(angle) * dist),
                        child: Transform.rotate(
                          angle: angle * 3 * v,
                          child: Container(width: 18, height: 26, color: Colors.white24),
                        ),
                      );
                    }),
                  // Hammer
                  Positioned(
                    top: 0,
                    right: 40,
                    child: Transform.rotate(
                      angle: swing,
                      alignment: Alignment.bottomRight,
                      child: const Text('🔨', style: TextStyle(fontSize: 90)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 400),
              opacity: smashed ? 1 : 0,
              child: Text(L('ReelBreak\nstops the drain.'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w900, color: AppTheme.primaryPeach)),
            ),
          ],
        );
      },
    );
  }
}
