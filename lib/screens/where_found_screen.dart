import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/backend_service.dart';
import '../services/auto_tr.dart';

/// "Where did you find BrainPal?" (+ optional creator code), then goes to [next].
class WhereFoundScreen extends StatefulWidget {
  final Widget next;
  const WhereFoundScreen({super.key, required this.next});

  @override
  State<WhereFoundScreen> createState() => _WhereFoundScreenState();
}

class _WhereFoundScreenState extends State<WhereFoundScreen> {
  String? _choice;
  final _code = TextEditingController();

  static const _options = {
    'instagram_creator': '📸 Instagram creator',
    'youtube': '▶️ YouTube',
    'friend': '🤝 A friend',
    'play_store': '🔎 Play Store search',
    'ad': '📢 An ad',
    'other': '✨ Other',
  };

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _go() {
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (context, a, b) => widget.next,
        transitionsBuilder: (context, a, b, child) => FadeTransition(opacity: a, child: child),
      ),
    );
  }

  Future<void> _continue() async {
    if (_choice != null) {
      try {
        await BackendService.instance.setFoundVia(_choice!, _code.text.trim());
      } catch (_) {}
    }
    if (mounted) _go();
  }

  @override
  Widget build(BuildContext context) {
    final showCode = _choice == 'instagram_creator' || _choice == 'youtube';
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _go, child: Text(L('Skip'))),
              ),
              Text(L('Where did you find ReelBreak?'),
                  style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  children: [
                    ..._options.entries.map((e) {
                      final sel = _choice == e.key;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GestureDetector(
                          onTap: () => setState(() => _choice = e.key),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: sel ? const Color(0xFF2B1F10) : AppTheme.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: sel ? AppTheme.primaryPeach : AppTheme.surfaceBorder, width: sel ? 2 : 1),
                            ),
                            child: Text(L(e.value),
                                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      );
                    }),
                    if (showCode)
                      TextField(
                        controller: _code,
                        maxLength: 30,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: L('Creator\'s name or code (optional)'),
                          hintStyle: const TextStyle(color: AppTheme.textSubtle),
                          filled: true,
                          fillColor: AppTheme.surface,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _choice == null ? null : _continue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPeach,
                    foregroundColor: AppTheme.primaryPeachText,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  child: Text(L('Continue'), style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
