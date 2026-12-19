import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'wrapped_screen.dart';
import '../widgets/ui_kit.dart';
import '../widgets/share_cards.dart';
import 'dart:ui' show ImageFilter;
import '../services/remote_settings.dart';
import 'paywall_screen.dart';
import '../services/auto_tr.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  final storage = StorageService.instance;
  bool _isDaily = true;
  int _dailyOffset = 0; // 0 = Today, -1 = Yesterday, -2 = 2 days ago...
  int _weeklyOffset = 0; // 0 = This Week, -1 = Last Week...
  int? _selectedHourIndex;

  DateTime get _selectedDate => storage.dayNow().add(Duration(days: _dailyOffset));
  DateTime get _selectedWeekAnchor => storage.dayNow().add(Duration(days: _weeklyOffset * 7));

  String get _dateNavigationLabel {
    if (_isDaily) {
      if (_dailyOffset == 0) return t('nav_today');
      if (_dailyOffset == -1) return t('yesterday');
      return DateFormat('EEE, d MMM').format(_selectedDate);
    } else {
      if (_weeklyOffset == 0) return L('This Week');
      if (_weeklyOffset == -1) return L('Last Week');
      final monday = _selectedWeekAnchor.subtract(Duration(days: _selectedWeekAnchor.weekday - 1));
      final sunday = monday.add(const Duration(days: 6));
      return '${DateFormat('d MMM').format(monday)} - ${DateFormat('d MMM').format(sunday)}';
    }
  }

  @override
  void initState() {
    super.initState();
    storage.syncWithNative();
  }

  /// Like the real app: looking back at an older day / week is Pro, when the admin
  /// turns it on ("Past days hour-by-hour chart"). Today stays free.
  bool get _pastLocked =>
      RemoteSettings.instance.pastStatsNeedPro &&
      !storage.isPro &&
      (_isDaily ? _dailyOffset < 0 : _weeklyOffset < 0);

  Widget _lockedChart() {
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Opacity(opacity: 0.6, child: _buildRealBarChart()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_rounded, color: AppTheme.primaryPeach, size: 30),
              const SizedBox(height: 8),
              Text(_dailyOffset == -1 && _isDaily ? t('stats_lock_yesterday') : t('stats_lock_any'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () async {
                  await openPaywall(context);
                  if (mounted) setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(color: AppTheme.primaryPeach, borderRadius: BorderRadius.circular(30)),
                  child: Text(t('stats_lock_cta'),
                      style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800, color: const Color(0xFF5A2E0A))),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([
            storage.todayReelsCount,
            storage.todaySecondsSpent,
            storage.historyVersion,
          ]),
          builder: (context, _) {
            final totalReels = _isDaily
                ? storage.getTotalReelsForDate(_selectedDate)
                : storage.getWeeklyTotal(_selectedWeekAnchor);

            final totalSeconds = _isDaily
                ? storage.getSecondsSpentForDate(_selectedDate)
                : storage.getWeeklySecondsSpent(_selectedWeekAnchor);

            final timeSpentStr = storage.formatDuration(totalSeconds);

            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageTitle(t('progress'), loud: true),
                  const SizedBox(height: 18),

                  // ── Daily / Weekly ──
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _modePill(t('daily'), _isDaily, () => setState(() {
                            _isDaily = true;
                            _selectedHourIndex = null;
                          })),
                      const SizedBox(width: 12),
                      _modePill(t('weekly'), !_isDaily, () => setState(() {
                            _isDaily = false;
                            _selectedHourIndex = null;
                          })),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ── ‹ Today › ──
                  DateSwitcher(
                    label: _dateNavigationLabel,
                    onBack: () => setState(() {
                      if (_isDaily) {
                        _dailyOffset--;
                      } else {
                        _weeklyOffset--;
                      }
                      _selectedHourIndex = null;
                    }),
                    onForward: (_isDaily ? _dailyOffset < 0 : _weeklyOffset < 0)
                        ? () => setState(() {
                              if (_isDaily) {
                                _dailyOffset++;
                              } else {
                                _weeklyOffset++;
                              }
                              _selectedHourIndex = null;
                            })
                        : null,
                  ),
                  const SizedBox(height: 14),

                  _pastLocked ? _lockedChart() : _buildRealBarChart(),
                  const SizedBox(height: 16),

                  // ── Total reels | Time spent ──
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Row(
                      children: [
                        Expanded(child: _metric('$totalReels', t('total_reels'))),
                        Expanded(child: _metric(timeSpentStr, t('time_spent'))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Share my bill (instead of a Pro banner) ──
                  GestureDetector(
                    onTap: () => showShareCardDialog(context, const ReelReceiptCard(),
                        text: L('My reels bill today. Beat it, I dare you. 🧠')),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7A3E08), Color(0xFF5A2E0A), Color(0xFF8A5A2E)],
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(color: AppTheme.cream, borderRadius: BorderRadius.circular(22)),
                            child: Text('🧾', style: GoogleFonts.inter(fontSize: 16)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(t('share_bill'),
                                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ── Top apps ──
                  Text(t('top_apps'),
                      style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w600, color: AppTheme.textWhite)),
                  const SizedBox(height: 12),
                  _buildTopApps(
                    _isDaily
                        ? storage.getAppCountsForDate(_selectedDate)
                        : storage.getAppCountsForWeek(_selectedWeekAnchor),
                    totalReels,
                    timeSpentStr,
                  ),
                  const SizedBox(height: 16),

                  // ── Sessions (reference app: when, how long, how many, which app) ──
                  if (_isDaily) ...[
                    _sessionsCard(storage.sessionsFor(_selectedDate)),
                    const SizedBox(height: 16),
                  ],

                  // ── Streak ──
                  _streakCard(),
                  const SizedBox(height: 12),

                  // ── Weekly wrap ──
                  AppCard(
                    onTap: () => openWrapped(context),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(t('weekly_wrap'),
                              style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: AppTheme.textGrey),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static const _appNames = {
    'instagram': 'Instagram',
    'youtube': 'YouTube',
    'facebook': 'Facebook',
    'snapchat': 'Snapchat',
    'tiktok': 'TikTok',
  };

  String _hm(DateTime d) => DateFormat('h:mm a').format(d);

  Widget _sessionRow(ReelSession s) {
    final mins = s.duration.inMinutes;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF2A2721), borderRadius: BorderRadius.circular(12)),
            child: Text((_appNames[s.app] ?? s.app).substring(0, 1),
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_appNames[s.app] ?? s.app,
                    style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                Text(Lf('{0} – {1} · {2} min', [_hm(s.start), _hm(s.end), mins < 1 ? '<1' : mins]),
                    style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              ],
            ),
          ),
          Text(tf('n_reels', {'n': s.reels}),
              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
        ],
      ),
    );
  }

  Widget _sessionsCard(List<ReelSession> list) {
    final sessions = [...list]..sort((a, b) => b.start.compareTo(a.start));
    const shown = 5;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(t('sessions'),
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
              ),
              Text('${sessions.length}', style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
            ],
          ),
          const SizedBox(height: 6),
          if (sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(t('no_sessions'), style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
            )
          else ...[
            for (final s in sessions.take(shown)) _sessionRow(s),
            if (sessions.length > shown)
              TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  backgroundColor: AppTheme.background,
                  isScrollControlled: true,
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
                  builder: (_) => DraggableScrollableSheet(
                    expand: false,
                    initialChildSize: 0.7,
                    builder: (_, controller) => ListView(
                      controller: controller,
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                      children: [
                        Text(t('sessions'),
                            style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                        const SizedBox(height: 8),
                        for (final s in sessions) _sessionRow(s),
                      ],
                    ),
                  ),
                ),
                child: Text(tf('see_all_n', {'n': sessions.length}),
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.primaryPeach)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _modePill(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF7A3E08) : const Color(0xFF2A2721),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(label,
            style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: selected ? AppTheme.textWhite : const Color(0xFF8A8172))),
      ),
    );
  }

  Widget _metric(String value, String label) {
    return Column(
      children: [
        Text(value, style: GoogleFonts.outfit(fontSize: 34, fontWeight: FontWeight.w900, color: AppTheme.textWhite)),
        const SizedBox(height: 4),
        Text(label, style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
      ],
    );
  }

  /// M T W T F S S for the current week: 🔥 kept, ✕ over the limit, ring = today, empty = later.
  Widget _streakCard() {
    final now = storage.dayNow();
    final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final streak = storage.currentStreak.value;
    return AppCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(t('streak'),
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
              ),
              Text(tf('n_days', {'n': streak}),
                  style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (i) {
              final r = storage.dayResult(monday.add(Duration(days: i)));
              Widget dot;
              if (r == 'win') {
                dot = const SizedBox(width: 42, height: 42, child: Center(child: Text('🔥', style: TextStyle(fontSize: 28))));
              } else if (r == 'lose') {
                dot = Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3A3630)),
                  child: const Icon(Icons.close_rounded, color: Color(0xFF8A8172), size: 22),
                );
              } else {
                final today = r == 'today';
                dot = Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: today ? AppTheme.cream : const Color(0xFF3A3630), width: today ? 3 : 2),
                  ),
                );
              }
              return Column(
                children: [
                  dot,
                  const SizedBox(height: 4),
                  Text(letters[i], style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTopApps(Map<String, int> apps, int totalReels, String timeSpentStr) {
    const names = {
      'instagram': 'Instagram',
      'youtube': 'YouTube',
      'facebook': 'Facebook',
      'snapchat': 'Snapchat',
      'tiktok': 'TikTok',
    };
    const gradients = {
      'instagram': [Color(0xFF833AB4), Color(0xFFFD1D1D), Color(0xFFFCB045)],
      'youtube': [Color(0xFFFFFFFF), Color(0xFFF2F2F2)],
      'facebook': [Color(0xFF1877F2), Color(0xFF0A5BD3)],
      'snapchat': [Color(0xFFFFFC00), Color(0xFFF5E400)],
      'tiktok': [Color(0xFF111111), Color(0xFF222222)],
    };
    const icons = {
      'instagram': Icons.camera_alt_outlined,
      'youtube': Icons.play_arrow_rounded,
      'facebook': Icons.facebook,
      'snapchat': Icons.camera_rounded,
      'tiktok': Icons.music_note_rounded,
    };
    const iconColors = {
      'instagram': Colors.white,
      'youtube': Color(0xFFFF0000),
      'facebook': Colors.white,
      'snapchat': Colors.black,
      'tiktok': Color(0xFF25F4EE),
    };

    // Apps that are switched on, plus any app that has reels, most reels first.
    final enabled = storage.trackedApps.value;
    final keys = <String>{
      ...kTrackedApps.where((a) => enabled[a.key] ?? true).map((a) => a.key),
      ...apps.keys.where((k) => (apps[k] ?? 0) > 0),
    }.toList()
      ..sort((a, b) => (apps[b] ?? 0).compareTo(apps[a] ?? 0));

    final days = _isDaily
        ? [_selectedDate]
        : List.generate(7, (i) {
            final a = _selectedWeekAnchor;
            final monday = DateTime(a.year, a.month, a.day).subtract(Duration(days: a.weekday - 1));
            return monday.add(Duration(days: i));
          });
    final seconds = storage.appSecondsFor(days);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < keys.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: i == keys.length - 1
                    ? null
                    : const Border(bottom: BorderSide(color: Color(0xFF2A2721))),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: gradients[keys[i]] ?? const [Color(0xFF713A00), Color(0xFFB8732C)],
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                      ),
                    ),
                    child: Icon(icons[keys[i]] ?? Icons.movie, color: iconColors[keys[i]] ?? Colors.white, size: 26),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(names[keys[i]] ?? keys[i],
                        style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w600, color: AppTheme.textWhite)),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${apps[keys[i]] ?? 0}',
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                      if ((seconds[keys[i]] ?? 0) >= 60)
                        Text(storage.formatDuration(seconds[keys[i]] ?? 0),
                            style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRealBarChart() {
    if (_isDaily) {
      return _buildDailyChart();
    } else {
      return _buildWeeklyChart();
    }
  }

  Widget _buildDailyChart() {
    final hourlyCounts = storage.getHourlyCounts(_selectedDate);
    final maxCount = hourlyCounts.fold<int>(0, (m, v) => v > m ? v : m);

    // Calculate intelligent Y-axis max
    int yMax = 10;
    if (maxCount > 80) {
      yMax = ((maxCount / 50).ceil()) * 50;
    } else if (maxCount > 40) {
      yMax = 80;
    } else if (maxCount > 20) {
      yMax = 50;
    } else if (maxCount > 10) {
      yMax = 20;
    } else if (maxCount > 0) {
      yMax = 10;
    }
    final yMid = yMax ~/ 2;

    // Determine which bar to highlight with label
    int highlightHour = -1;
    if (_selectedHourIndex != null) {
      highlightHour = _selectedHourIndex!;
    } else if (maxCount > 0) {
      highlightHour = hourlyCounts.indexOf(maxCount);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 180,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Dynamic Y-Axis Labels
                SizedBox(
                  width: 32,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$yMax', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                      Text('$yMid', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                      Text('0', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Bars with Grid lines
                Expanded(
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Subtle Horizontal Baseline
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(height: 1, color: const Color(0xFF28251E)),
                      ),
                      Positioned(
                        bottom: 85,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 1,
                          color: const Color(0xFF1F1D17),
                        ),
                      ),

                      // 24 Hourly Bars
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(24, (hour) {
                          final count = hourlyCounts[hour];
                          const maxBarHeight = 145.0;
                          final double barHeight = count > 0
                              ? ((count / yMax) * maxBarHeight).clamp(8.0, maxBarHeight)
                              : 4.0;

                          final isHighlighted = hour == highlightHour && count > 0;
                          final barColor = count > 0
                              ? (isHighlighted ? AppTheme.cream : const Color(0xFFD69A52))
                              : const Color(0xFF2B1D0E);

                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                setState(() {
                                  _selectedHourIndex = (_selectedHourIndex == hour) ? null : hour;
                                });
                              },
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (isHighlighted) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF713A00),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '$count',
                                        style: GoogleFonts.outfit(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                  ],
                                  Container(
                                    width: 7,
                                    height: barHeight,
                                    decoration: BoxDecoration(
                                      color: barColor,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // X-Axis Labels: 12am, 6am, 12pm, 6pm, 12am
          Padding(
            padding: const EdgeInsets.only(left: 40.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('12am', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                Text('6am', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                Text('12pm', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                Text('6pm', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                Text('12am', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyChart() {
    final weeklyCounts = storage.getWeeklyCounts(_selectedWeekAnchor);
    final maxCount = weeklyCounts.fold<int>(0, (m, v) => v > m ? v : m);

    int yMax = 20;
    if (maxCount > 100) {
      yMax = ((maxCount / 50).ceil()) * 50;
    } else if (maxCount > 50) {
      yMax = 100;
    } else if (maxCount > 20) {
      yMax = 50;
    } else if (maxCount > 0) {
      yMax = 20;
    }
    final yMid = yMax ~/ 2;

    final days = [L('Mon'), L('Tue'), L('Wed'), L('Thu'), L('Fri'), L('Sat'), L('Sun')];
    final currentDayIndex = storage.dayNow().weekday - 1; // 0..6
    final isCurrentWeek = _weeklyOffset == 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 180,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Y-Axis Labels
                SizedBox(
                  width: 32,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$yMax', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                      Text('$yMid', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                      Text('0', style: GoogleFonts.inter(fontSize: 11, color: AppTheme.textGrey, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // 7 Weekly Bars
                Expanded(
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(height: 1, color: const Color(0xFF28251E)),
                      ),
                      Positioned(
                        bottom: 85,
                        left: 0,
                        right: 0,
                        child: Container(height: 1, color: const Color(0xFF1F1D17)),
                      ),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(7, (index) {
                          final count = weeklyCounts[index];
                          const maxBarHeight = 140.0;
                          final double barHeight = count > 0
                              ? ((count / yMax) * maxBarHeight).clamp(12.0, maxBarHeight)
                              : 6.0;

                          final isToday = isCurrentWeek && index == currentDayIndex;

                          return Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (count > 0) ...[
                                Text(
                                  '$count',
                                  style: GoogleFonts.outfit(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: isToday ? AppTheme.primaryPeach : Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              Container(
                                width: 24,
                                height: barHeight,
                                decoration: BoxDecoration(
                                  color: count > 0
                                      ? (isToday ? AppTheme.primaryPeach : AppTheme.cream)
                                      : const Color(0xFF2B1D0E),
                                  borderRadius: BorderRadius.circular(6),
                                  boxShadow: isToday && count > 0
                                      ? [
                                          BoxShadow(
                                            color: AppTheme.primaryPeach.withValues(alpha: 0.3),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ],
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // X-Axis Labels: Mon Tue Wed Thu Fri Sat Sun
          Padding(
            padding: const EdgeInsets.only(left: 40.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(7, (index) {
                final isToday = isCurrentWeek && index == currentDayIndex;
                return Text(
                  days[index],
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                    color: isToday ? AppTheme.cream : AppTheme.textGrey,
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
