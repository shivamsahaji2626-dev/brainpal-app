import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/storage_service.dart';
import '../widgets/ui_kit.dart';

/// Opens the full-screen "Daily limit" picker. Returns true when the user saved.
Future<bool> openDailyLimitScreen(BuildContext context) async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => const DailyLimitScreen(), fullscreenDialog: true),
  );
  return saved == true;
}

/// "Daily limit" settings screen, like the real BrainPal app:
///  - big number wheel ("360  reels a day"), Save + Not now
///  - can be changed ANY time and works right away ("Starts today.")
///  - only when today's limit is already reached, a HIGHER limit waits:
///    "Changes start tomorrow." (so it can't be used to escape today's lock).
///    A waiting change is shown as "From tomorrow: N a day."
class DailyLimitScreen extends StatefulWidget {
  const DailyLimitScreen({super.key});

  @override
  State<DailyLimitScreen> createState() => _DailyLimitScreenState();
}

class _DailyLimitScreenState extends State<DailyLimitScreen> {
  static const int _step = 10;
  static const int _min = 10;
  static const int _max = 500;
  static const double _itemExtent = 108;

  final storage = StorageService.instance;
  late final List<int> _values = [for (var v = _min; v <= _max; v += _step) v];
  late int _current; // limit used today
  late int _selected;
  late final FixedExtentScrollController _controller;

  @override
  void initState() {
    super.initState();
    _current = storage.dailyLimit.value;
    final pending = storage.pendingLimit.value;
    // Start on the waiting (tomorrow) limit if there is one, otherwise today's.
    _selected = _nearest(pending > 0 ? pending : _current);
    _controller = FixedExtentScrollController(initialItem: _values.indexOf(_selected));
  }

  int _nearest(int v) {
    final clamped = v.clamp(_min, _max);
    return ((clamped / _step).round() * _step).clamp(_min, _max);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Bigger limit after today's limit is already reached -> from tomorrow. Else today.
  bool get _startsTomorrow => storage.limitChangeWaitsForTomorrow(_selected);

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    await storage.setDailyLimit(_selected);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final pending = storage.pendingLimit.value;
    final String sub;
    if (_startsTomorrow) {
      sub = t('dl_starts_tomorrow');
    } else if (pending > 0 && _selected == pending) {
      sub = tf('dl_pending', {'n': pending});
    } else {
      sub = t('dl_starts_today');
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0B0A09),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            Text(t('daily_limit'),
                style: GoogleFonts.outfit(fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Text(
                sub,
                key: ValueKey(sub),
                style: GoogleFonts.inter(
                  fontSize: 18,
                  color: _startsTomorrow ? const Color(0xFFFFB36B) : const Color(0xFF9A958C),
                ),
              ),
            ),
            const Spacer(flex: 1),
            SizedBox(
              height: _itemExtent * 5,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Highlight bar behind the selected number
                  Container(
                    height: _itemExtent * 0.98,
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3A3022),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: const Color(0xFF6B5A3E), width: 1.5),
                    ),
                  ),
                  ListWheelScrollView.useDelegate(
                    controller: _controller,
                    itemExtent: _itemExtent,
                    diameterRatio: 3.2,
                    perspective: 0.0015,
                    physics: const FixedExtentScrollPhysics(),
                    onSelectedItemChanged: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _selected = _values[i]);
                    },
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: _values.length,
                      builder: (context, i) {
                        final v = _values[i];
                        final dist = (v - _selected).abs() ~/ _step;
                        final isSel = dist == 0;
                        final color = switch (dist) {
                          0 => const Color(0xFFFFE6B0),
                          1 => const Color(0xFF9A958C),
                          2 => const Color(0xFF3A3632),
                          _ => const Color(0xFF221F1C),
                        };
                        final size = switch (dist) { 0 => 64.0, 1 => 54.0, _ => 44.0 };
                        return Row(
                          children: [
                            Expanded(
                              flex: 11,
                              child: Text(
                                '$v',
                                textAlign: TextAlign.right,
                                style: GoogleFonts.outfit(
                                    fontSize: size, fontWeight: FontWeight.w900, color: color, height: 1.0),
                              ),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              flex: 9,
                              child: AnimatedOpacity(
                                opacity: isSel ? 1 : 0,
                                duration: const Duration(milliseconds: 120),
                                child: Text(t('dl_unit'),
                                    style: GoogleFonts.inter(fontSize: 19, color: const Color(0xFF9A958C))),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(flex: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: GestureDetector(
                onTap: _save,
                child: Container(
                  height: 64,
                  width: double.infinity,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(40),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFFE6C2), Color(0xFFFFB36B)],
                    ),
                  ),
                  child: Text(t('dl_save'),
                      style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w700, color: const Color(0xFF5A2E0A))),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(t('dl_not_now'),
                    style: GoogleFonts.outfit(fontSize: 19, fontWeight: FontWeight.w700, color: const Color(0xFF8C8780))),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
