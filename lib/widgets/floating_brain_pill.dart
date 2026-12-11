import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'brain_mascot_avatar.dart';

/// Flutter copy of the floating counter (used in the in-app reels demo).
/// Same look as the real pill drawn by the accessibility service:
/// mini mascot + number only, colour follows how close you are to the limit.
class FloatingBrainPill extends StatelessWidget {
  final int count;
  final int limit;
  final double scale;
  final VoidCallback? onTap;

  const FloatingBrainPill({
    super.key,
    required this.count,
    this.limit = 0,
    this.scale = 1.0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final over = limit > 0 && count >= limit;
    final near = !over && limit > 0 && count >= limit * 0.8;
    final bg = over ? const Color(0xFF2E1212) : (near ? const Color(0xFF2A1A0E) : const Color(0xFF1C1A16));
    final border = over ? const Color(0xFFE2554A) : (near ? const Color(0xFFE58A3A) : const Color(0xFF3A3328));
    final text = over ? const Color(0xFFFF8A80) : (near ? const Color(0xFFFFB36B) : const Color(0xFFFFD9A8));

    return GestureDetector(
      onTap: onTap,
      child: Transform.scale(
        scale: scale,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: border, width: 1.5),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniMascot(size: 30, mood: moodForCount(count, limit)),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                child: Text(
                  '$count',
                  key: ValueKey<int>(count),
                  style: GoogleFonts.fredoka(fontSize: 24, fontWeight: FontWeight.w700, color: text, height: 1.0),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
