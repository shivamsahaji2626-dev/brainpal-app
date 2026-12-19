import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/backend_service.dart';
import '../widgets/share_cards.dart';
import 'locks_screen.dart';
import 'paywall_screen.dart';
import '../services/auto_tr.dart';

/// "Reels Wrapped": your week in reels (like BrainPal's weekly wrap).
/// Weekly Wrapped is Pro: free users get the Pro screen first.
Future<void> openWrapped(BuildContext context) async {
  if (!await requirePro(context)) return;
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => const WrappedScreen()));
}

class WrappedScreen extends StatefulWidget {
  const WrappedScreen({super.key});

  @override
  State<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends State<WrappedScreen> {
  final storage = StorageService.instance;
  final _page = PageController();
  int _index = 0;
  bool _lastWeek = false;

  // "You vs everyone on BrainPal" (from the server; page hidden when not available)
  Map<String, dynamic>? _compare;
  String _compareKey = '';

  void _loadCompare(DateTime anchor) {
    final monday = DateTime(anchor.year, anchor.month, anchor.day).subtract(Duration(days: anchor.weekday - 1));
    final today = storage.dayNow();
    var sunday = monday.add(const Duration(days: 6));
    if (sunday.isAfter(today)) sunday = DateTime(today.year, today.month, today.day);
    final from = storage.formatDate(monday), to = storage.formatDate(sunday);
    final key = '$from/$to';
    if (key == _compareKey) return;
    _compareKey = key;
    _compare = null;
    BackendService.instance.compareStats(from, to).then((r) {
      if (mounted && _compareKey == key) setState(() => _compare = r);
    });
  }

  static const _appNames = {
    'instagram': 'Instagram',
    'youtube': 'YouTube Shorts',
    'facebook': 'Facebook',
    'snapchat': 'Snapchat',
    'tiktok': 'TikTok',
  };

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  String _hourLabel(int h) {
    if (h == 0) return 'midnight';
    final p = h >= 12 ? 'pm' : 'am';
    final x = h % 12 == 0 ? 12 : h % 12;
    return '$x $p';
  }

  @override
  Widget build(BuildContext context) {
    final today = StorageService.instance.dayNow();
    final anchor = _lastWeek ? today.subtract(const Duration(days: 7)) : today;
    final data = storage.buildWrapped(anchor);
    _loadCompare(anchor);
    final pages = _pages(data);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: Text(L('ReelBreak · Reels Wrapped'),
            style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _lastWeek = !_lastWeek;
              _index = 0;
              _page.jumpToPage(0);
            }),
            child: Text(_lastWeek ? L('This week') : L('Last week')),
          ),
        ],
      ),
      body: SafeArea(
        child: data.total == 0
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(L('No reels recorded yet. Your first wrap arrives on Sunday night.'),
                      textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 16)),
                ),
              )
            : Column(
                children: [
                  // progress dots
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      children: List.generate(
                        pages.length,
                        (i) => Expanded(
                          child: Container(
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: i <= _index ? AppTheme.primaryPeach : const Color(0xFF28251E),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _page,
                      onPageChanged: (i) => setState(() => _index = i),
                      children: pages,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  List<Widget> _pages(WrappedData d) {
    final diff = d.total - d.lastWeekTotal;
    final appTotal = d.apps.values.fold<int>(0, (a, b) => a + b);
    final sortedApps = d.apps.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxHour = math.max(1, d.hourly.fold<int>(0, math.max));

    return [
      _page1('📊', L('Your week in reels'), [
        _big('${d.total}', 'reels'),
        _line(Lf('{0} on reels screens', [storage.formatDuration(d.seconds)])),
        if (d.lastWeekTotal > 0)
          _line(diff <= 0 ? Lf('▼ {0} fewer than last week 💪', [-diff]) : Lf('▲ {0} more than last week', [diff]),
              color: diff <= 0 ? AppTheme.accentGreen : AppTheme.accentRed),
        _line(Lf('{0} of 7 days under your limit', [d.daysUnderLimit])),
      ]),
      _page1('📱', L('Where you scrolled'), [
        for (final e in sortedApps)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(_appNames[e.key] ?? e.key,
                          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white))),
                  Text('${appTotal > 0 ? (e.value * 100 / appTotal).round() : 0}%',
                      style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.cream)),
                ]),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: appTotal > 0 ? e.value / appTotal : 0,
                    minHeight: 8,
                    backgroundColor: const Color(0xFF28251E),
                    valueColor: const AlwaysStoppedAnimation(AppTheme.primaryPeach),
                  ),
                ),
              ],
            ),
          ),
      ]),
      _page1('⏰', L('How you got pulled back'), [
        if (d.peakHour >= 0)
          _line(Lf('Peak time: {0} – {1}', [_hourLabel(d.peakHour), _hourLabel((d.peakHour + 1) % 24)]), big: true),
        const SizedBox(height: 16),
        SizedBox(
          height: 140,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(24, (h) {
              final v = d.hourly[h];
              return Expanded(
                child: Container(
                  height: math.max(2.0, 130.0 * v / maxHour),
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: h == d.peakHour ? AppTheme.primaryPeach : const Color(0xFF5D3409),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              );
            }),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: ['12a', '6a', '12p', '6p', '12a']
              .map((t) => Text(t, style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textSubtle)))
              .toList(),
        ),
        const SizedBox(height: 12),
        _line(Lf('{0} times you opened reels this week', [d.sessions])),
      ]),
      _page1('🕳️', L('Your longest scrolling session'), [
        if (d.longest != null) ...[
          _big(storage.formatDuration(d.longest!.duration.inSeconds), ''),
          _line(Lf('{0} reels in one go', [d.longest!.reels])),
          _line('${_weekday(d.longest!.start)} at ${_hourLabel(d.longest!.start.hour)}'),
        ] else
          _line(L('Session details are saved from now on.')),
      ]),
      _page1(d.personalityEmoji, L('You are a…'), [
        _big(d.personality, ''),
        _line(d.personalityLine),
      ]),
      if (_compare != null) _vsEveryonePage(_compare!),
      _page1('🔒', L('Lock them now. Please.'), [
        _line(L('Make next week lighter: set a lock for your peak time.')),
        const SizedBox(height: 20),
        ElevatedButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LocksScreen())),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryPeach,
            foregroundColor: AppTheme.primaryPeachText,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          ),
          icon: const Icon(Icons.lock_rounded),
          label: Text(L('Lock Reels and Shorts')),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => showShareCardDialog(context, WeeklyStoryCard(data: d),
              text: Lf('This week I scrolled {0} reels. Beat my week? 🧠', [d.total])),
          icon: const Icon(Icons.ios_share_rounded),
          label: Text(L('Share my week')),
        ),
      ]),
    ];
  }

  /// Real app: "You vs everyone on BrainPal · You scrolled less than 72% of people".
  Widget _vsEveryonePage(Map<String, dynamic> c) {
    final pct = (c['less_than_pct'] as num?)?.toInt() ?? 0;
    final mine = (c['my_per_day'] as num?)?.toInt() ?? 0;
    final all = (c['everyone_per_day'] as num?)?.toInt() ?? 0;
    final better = pct >= 50;
    return _page1(better ? '🏆' : '😬', L('You vs everyone on ReelBreak'), [
      _line(better ? L('You scrolled less than') : L('You scrolled more than'), big: true),
      _big('${better ? pct : 100 - pct}%', L('of people')),
      const SizedBox(height: 8),
      _line(Lf('You: {0} reels a day', [mine])),
      _line(Lf('Everyone: {0} reels a day, on average', [all])),
      const SizedBox(height: 12),
      _line(better ? L('Most brains had it worse than me 🧠') : Lf('{0}% of brains had a better week than me', [100 - pct]),
          color: better ? AppTheme.accentGreen : AppTheme.accentRed),
    ]);
  }

  String _weekday(DateTime d) => [L('Monday'), L('Tuesday'), L('Wednesday'), L('Thursday'), L('Friday'), L('Saturday'), L('Sunday')][d.weekday - 1];

  Widget _page1(String emoji, String title, List<Widget> children) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 56)),
          const SizedBox(height: 12),
          Text(title, style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w900, color: AppTheme.textWhite)),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }

  Widget _big(String value, String unit) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RichText(
          text: TextSpan(children: [
            TextSpan(
                text: value,
                style: GoogleFonts.outfit(fontSize: 56, fontWeight: FontWeight.w900, color: AppTheme.cream)),
            if (unit.isNotEmpty)
              TextSpan(text: '  $unit', style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textGrey)),
          ]),
        ),
      );

  Widget _line(String text, {Color? color, bool big = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(text,
            style: GoogleFonts.inter(
                fontSize: big ? 20 : 16,
                fontWeight: big ? FontWeight.w800 : FontWeight.w500,
                color: color ?? AppTheme.textGrey)),
      );
}
