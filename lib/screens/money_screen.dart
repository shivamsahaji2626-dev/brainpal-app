import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'brain_story_screen.dart';
import '../services/auto_tr.dart';

/// Onboarding: "What is your monthly salary?" → how much your reels cost in ₹ every year.
class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key});

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  int? _salary;

  static const _options = [10000, 25000, 50000, 100000, 200000];

  String _rupees(num v) {
    if (v >= 10000000) return '₹${(v / 10000000).toStringAsFixed(1)} crore';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)} lakh';
    final s = v.round().toString();
    final b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final left = s.length - i;
      b.write(s[i]);
      if (left > 1 && (left == 4 || (left > 4 && (left - 4) % 2 == 0))) b.write(',');
    }
    return '₹$b';
  }

  double get _hoursPerDay {
    final h = StorageService.instance.selectedHours.value;
    if (h.contains('Under') || h.contains('कम')) return 0.75;
    if (h.contains('1 - 2') || h.contains('१ - २')) return 1.5;
    if (h.contains('2 - 4') || h.contains('२ - ४')) return 3;
    if (h.contains('4+') || h.contains('४+')) return 4.5;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final hoursYear = _hoursPerDay * 365;
    final cost = _salary == null ? 0.0 : hoursYear * (_salary! / (22 * 8));
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Text(L('What is your monthly salary?'),
                  style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 6),
              Text(L('Student? Pick what you expect to earn.'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _options.map((v) {
                  final sel = _salary == v;
                  final label = v == _options.last ? '${_rupees(v)}+' : _rupees(v);
                  return ChoiceChip(
                    label: Text(label),
                    selected: sel,
                    onSelected: (_) => setState(() => _salary = v),
                    selectedColor: AppTheme.primaryPeach,
                    backgroundColor: AppTheme.surface,
                    labelStyle: GoogleFonts.inter(
                        fontWeight: FontWeight.w800, color: sel ? AppTheme.primaryPeachText : Colors.white),
                  );
                }).toList(),
              ),
              const Spacer(),
              if (_salary != null) ...[
                Text(L('Your reels cost you'), style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textGrey)),
                Text(_rupees(cost),
                    style: GoogleFonts.outfit(fontSize: 52, fontWeight: FontWeight.w900, color: AppTheme.accentRed)),
                Text(Lf('every year — {0} hours, about {1} full days.', [hoursYear.round(), (hoursYear / 24).round()]),
                    style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
                const Spacer(),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _salary == null
                      ? null
                      : () async {
                          final p = await SharedPreferences.getInstance();
                          await p.setInt('monthly_salary', _salary!);
                          if (!context.mounted) return;
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const BrainStoryScreen()));
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPeach,
                    foregroundColor: AppTheme.primaryPeachText,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  child: Text(L('Win back my time'), style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
