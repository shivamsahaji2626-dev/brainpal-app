import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/native_bridge_service.dart';
import '../services/auto_tr.dart';

/// Short feature tour shown once after setup.
Future<void> showProTour(BuildContext context) {
  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ProTour(),
  );
}

class _ProTour extends StatefulWidget {
  const _ProTour();

  @override
  State<_ProTour> createState() => _ProTourState();
}

class _ProTourState extends State<_ProTour> {
  final _page = PageController();
  int _i = 0;

  static const _slides = [
    ('🧠', 'Your count on every reel', 'A small counter shows up on Reels & Shorts. Long-press it to hide it for an hour.'),
    ('🔒', 'Lock reels anytime', 'Daily limit, cooldown, night lock, schedules — or a quick 1-hour lock from Home.'),
    ('⚔️', 'Battle a friend to scroll less', 'Invite friends. Whoever scrolls fewer reels wins the day.'),
    ('🤡', 'A roast every 50 reels', 'Funny roasts in your language when you overdo it.'),
    ('⭐', 'Help others find ReelBreak', 'If ReelBreak helps you, a rating on Play means a lot.'),
  ];

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _i == _slides.length - 1;
    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: SizedBox(
        height: 420,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context), child: Text(L('Skip'))),
            ),
            Expanded(
              child: PageView(
                controller: _page,
                onPageChanged: (i) => setState(() => _i = i),
                children: _slides
                    .map((s) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(s.$1, style: const TextStyle(fontSize: 64)),
                              const SizedBox(height: 16),
                              Text(L(s.$2),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                              const SizedBox(height: 8),
                              Text(L(s.$3),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                            ],
                          ),
                        ))
                    .toList(),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _slides.length,
                (i) => Container(
                  width: i == _i ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: i == _i ? AppTheme.primaryPeach : const Color(0xFF3A3630),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPeach,
                    foregroundColor: AppTheme.primaryPeachText,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                  ),
                  onPressed: () {
                    if (last) {
                      Navigator.pop(context);
                      NativeBridgeService.instance.openPlayStore();
                    } else {
                      _page.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
                    }
                  },
                  child: Text(last ? L('Rate us on Play') : L('Next'), style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
