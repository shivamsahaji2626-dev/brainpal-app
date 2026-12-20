import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/auto_tr.dart';

/// Google Play "prominent disclosure" for the Accessibility Service.
/// Shown every time before the user is sent to Accessibility settings.
/// Returns true only when the user taps "Agree & continue".
Future<bool> confirmAccessibilityDisclosure(BuildContext context) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return Container(
        decoration: const BoxDecoration(
          color: Color(0xFF14130F),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: Color(0xFF28251E), width: 1.5)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 20),
              const Icon(Icons.accessibility_new_rounded, size: 40, color: AppTheme.primaryPeach),
              const SizedBox(height: 12),
              Text(
                L('How ReelBreak uses Accessibility'),
                style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 12),
              Text(
                L('ReelBreak uses the Accessibility Service to see which app is open and the reel on your screen, only to count your reels and show your counter and limits.'),
                style: GoogleFonts.inter(fontSize: 14.5, color: AppTheme.textGrey, height: 1.5),
              ),
              const SizedBox(height: 10),
              Text(
                L('This stays on your phone and is never shared. It does not read your messages, what you type, passwords or payment apps.'),
                style: GoogleFonts.inter(fontSize: 14.5, color: AppTheme.textGrey, height: 1.5),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cream,
                    foregroundColor: const Color(0xFF2B1600),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
                  ),
                  child: Text(
                    L('Agree & continue'),
                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: const Color(0xFF2B1600)),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(L('Not now'), style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  return ok == true;
}
