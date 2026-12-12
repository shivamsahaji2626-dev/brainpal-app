import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../widgets/ui_kit.dart';

/// Onboarding "Reading your answers…" screen, like the real app.
/// Ticks off 4 lines one by one, then opens [next] by itself:
///   Reading your answers · 3 hours of reels a day · 45 days a year lost · Your limit: 60 reels a day
class AnalysingScreen extends StatefulWidget {
  final Widget next;
  const AnalysingScreen({super.key, required this.next});

  @override
  State<AnalysingScreen> createState() => _AnalysingScreenState();
}

class _AnalysingScreenState extends State<AnalysingScreen> {
  int _done = 0; // lines finished
  bool _left = false;

  double get _hoursPerDay {
    final h = StorageService.instance.selectedHours.value;
    if (h.contains('Under') || h.contains('कम')) return 0.75;
    if (h.contains('1 - 2') || h.contains('१ - २')) return 1.5;
    if (h.contains('2 - 4') || h.contains('२ - ४')) return 3;
    if (h.contains('4+') || h.contains('४+')) return 4.5;
    return 2;
  }

  /// About 20 s a reel; suggest half of today's amount, rounded to 10.
  int get _suggestedLimit {
    final perDay = _hoursPerDay * 3600 / 20;
    return ((perDay / 2 / 10).round() * 10).clamp(20, 200).toInt();
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    for (var i = 1; i <= 4; i++) {
      await Future.delayed(const Duration(milliseconds: 1000));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _done = i);
    }
    await Future.delayed(const Duration(milliseconds: 900));
    _goNext();
  }

  void _goNext() {
    if (!mounted || _left) return;
    _left = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      pageBuilder: (context, a, b) => widget.next,
      transitionsBuilder: (context, a, b, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  String _hoursText(double h) => h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final h = _hoursPerDay;
    final daysYear = (h * 365 / 24).round();
    final lines = [
      t('an_reading'),
      tf('an_hours', {'n': _hoursText(h)}),
      tf('an_year_lost', {'n': daysYear}),
      tf('an_limit', {'n': _suggestedLimit}),
    ];
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: GestureDetector(
          onTap: _done >= 4 ? _goNext : null,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                const Spacer(flex: 2),
                BrainMascotAvatar(size: 120, mood: _done >= 3 ? BrainMood.tired : BrainMood.okay),
                const SizedBox(height: 28),
                for (var i = 0; i < lines.length; i++)
                  AnimatedOpacity(
                    opacity: i <= _done ? 1 : 0.25,
                    duration: const Duration(milliseconds: 300),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: i < _done
                                ? const Icon(Icons.check_circle_rounded, color: AppTheme.primaryPeach, size: 28)
                                : (i == _done
                                    ? const CircularProgressIndicator(strokeWidth: 3, color: AppTheme.primaryPeach)
                                    : const Icon(Icons.circle_outlined, color: AppTheme.textSubtle, size: 28)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(lines[i],
                                style: GoogleFonts.inter(
                                    fontSize: 19,
                                    fontWeight: i == 2 ? FontWeight.w800 : FontWeight.w600,
                                    color: i == 2 && i < _done ? const Color(0xFFFF8A80) : AppTheme.textWhite)),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(flex: 3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
