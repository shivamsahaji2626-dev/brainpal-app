import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'brain_mascot_avatar.dart';

/// Flutter copy of the floating counter (used in the in-app reels demo).
/// Same look as the real bubble drawn by the accessibility service:
/// brown circle with the mascot on top, cream count badge under it.
/// The badge turns orange near the limit and red over it.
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
    final circleBorder = over ? const Color(0xFFE2554A) : (near ? const Color(0xFFE58A3A) : const Color(0xFF5A2E0A));
    final badgeBg = over ? const Color(0xFFE2554A) : (near ? const Color(0xFFFFB36B) : const Color(0xFFFFF1D6));
    final badgeBorder = over ? const Color(0xFF8E1F17) : (near ? const Color(0xFF7A3E12) : const Color(0xFF5A2E0A));
    final text = over ? Colors.white : (near ? const Color(0xFF3A1C06) : const Color(0xFF4A2508));
    const circle = 64.0;
    const overlap = 14.0;

    return GestureDetector(
      onTap: onTap,
      child: Transform.scale(
        scale: scale,
        child: SizedBox(
          width: circle + 8,
          height: circle + 26,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Container(
                width: circle,
                height: circle,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF8A4A1C), Color(0xFF5A2E0A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: circleBorder, width: 2),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 12, offset: const Offset(0, 4)),
                  ],
                ),
                child: Center(child: MiniMascot(size: 44, mood: moodForCount(count, limit))),
              ),
              Positioned(
                top: circle - overlap,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: badgeBorder, width: 2),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutBack,
                    transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                    child: Text(
                      '$count',
                      key: ValueKey<int>(count),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.fredoka(fontSize: 20, fontWeight: FontWeight.w700, color: text, height: 1.0),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
