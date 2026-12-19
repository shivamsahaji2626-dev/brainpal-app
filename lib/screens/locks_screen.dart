import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import 'challenge_screen.dart';
import '../widgets/ui_kit.dart';
import 'paywall_screen.dart';
import 'daily_limit_screen.dart';
import '../services/auto_tr.dart';

/// "Blocks" tab: when reels lock (night, at my limit, all-day breaks, schedules)
/// plus strict lock and pause. Also opened as a normal page (embedded = false).
class LocksScreen extends StatefulWidget {
  final bool embedded;
  const LocksScreen({super.key, this.embedded = false});

  @override
  State<LocksScreen> createState() => _LocksScreenState();
}

class _LocksScreenState extends State<LocksScreen> {
  final storage = StorageService.instance;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    storage.syncWithNative();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _remaining(int untilMs) {
    final diff = untilMs - DateTime.now().millisecondsSinceEpoch;
    if (diff <= 0) return '00:00';
    final total = diff ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// Turning something OFF while a lock is running needs a challenge (or is blocked in strict mode).
  Future<void> _guardedOff(bool newValue, Future<void> Function(bool) apply) async {
    if (!newValue && !await confirmTurnOffWhileLocked(context)) return;
    await apply(newValue);
  }

  Future<void> _quickLock(Duration? d, {DateTime? until}) async {
    HapticFeedback.mediumImpact();
    await storage.quickLock(d, until: until);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Reels locked 🔒'))));
    }
  }

  /// Like the real app: "End early?  Reels open at 9:30 PM" -> End lock / Keep it locked.
  Future<void> _endQuickLock() async {
    final until = (storage.lockState.value['untilMs'] as num?)?.toInt() ?? 0;
    final opens = until > 0 ? TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(until)).format(context) : '';
    final end = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(t('end_early_q'),
            style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
        content: opens.isEmpty
            ? null
            : Text(tf('reels_open_at', {'t': opens}), style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('keep_locked'), style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('end_lock'), style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppTheme.textGrey)),
          ),
        ],
      ),
    );
    if (end != true || !mounted) return;
    if (!await confirmTurnOffWhileLocked(context)) return;
    await storage.quickLock(null);
  }

  Future<void> _pause() async {
    if (storage.strictMode.value) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L('Blocking can\'t be paused in strict mode.'))),
      );
      return;
    }
    final now = DateTime.now();
    final choice = await showModalBottomSheet<DateTime?>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(L('How long do you want to turn off blocking?'),
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
            ListTile(
              title: Text(L('Rest of the day'), style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(context, DateTime(now.year, now.month, now.day + 1)),
            ),
            ListTile(
              title: Text(L('Till tomorrow'), style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(context, DateTime(now.year, now.month, now.day + 1, 9)),
            ),
            ListTile(
              title: Text(L('7 days'), style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(context, now.add(const Duration(days: 7))),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (!await confirmTurnOffWhileLocked(context)) return;
    await storage.pauseBlocking(choice);
  }

  Future<void> _editSchedule([LockSchedule? existing]) async {
    final result = await showModalBottomSheet<LockSchedule>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _ScheduleEditor(initial: existing),
    );
    if (result == null) return;
    final list = [...storage.lockSchedules.value];
    final i = list.indexWhere((e) => e.id == result.id);
    if (i >= 0) {
      list[i] = result;
    } else {
      list.add(result);
    }
    await storage.saveSchedules(list);
  }

  Future<void> _deleteSchedule(LockSchedule sch) async {
    if (!await confirmTurnOffWhileLocked(context)) return;
    await storage.saveSchedules(storage.lockSchedules.value.where((e) => e.id != sch.id).toList());
  }

  String _daysLabel(List<int> days) {
    final names = [L('Mon'), L('Tue'), L('Wed'), L('Thu'), L('Fri'), L('Sat'), L('Sun')];
    final sorted = [...days]..sort();
    if (sorted.length == 7) return L('Every day');
    if (sorted.join(',') == '1,2,3,4,5') return L('Mon–Fri');
    if (sorted.join(',') == '6,7') return L('Weekends');
    return sorted.map((d) => names[(d - 1).clamp(0, 6)]).join(', ');
  }

  Future<void> _pickNightTime({required bool isStart}) async {
    final current = isStart ? storage.nightStartMin.value : storage.nightEndMin.value;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: isStart ? L('When do you sleep?') : L('When do you wake up?'),
    );
    if (picked == null) return;
    final minutes = picked.hour * 60 + picked.minute;
    await storage.setNightTimes(
      startMin: isStart ? minutes : storage.nightStartMin.value,
      endMin: isStart ? storage.nightEndMin.value : minutes,
    );
  }

  Future<void> _toggleStrict(bool value) async {
    if (!value) {
      if (!await confirmTurnOffWhileLocked(context)) return;
      await storage.setStrictMode(false);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(L('Turn on Strict mode?'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(
          L('When reels are locked there will be no "unlock with a challenge" option. You will have to wait for the timer.'),
          style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 14),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(L('Turn on'))),
        ],
      ),
    );
    if (ok == true) {
      HapticFeedback.mediumImpact();
      await storage.setStrictMode(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        if (widget.embedded) PageTitle(t('nav_blocks')),
        const SizedBox(height: 6),
        _statusLine(),
        const SizedBox(height: 22),
        Text(t('your_day'), style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
        const SizedBox(height: 10),
        _DayTimeline(spans: _todaySpans()),
        const SizedBox(height: 22),

        // ── Ready-made blocks ──
        ValueListenableBuilder<bool>(
          valueListenable: storage.nightLockEnabled,
          builder: (context, on, _) => _blockCard(
            title: t('blk_night'),
            subtitle: '${on ? t('night_on') : t('night_ready')} · '
                '${storage.formatMinuteOfDay(storage.nightStartMin.value)} ${t('to')} ${storage.formatMinuteOfDay(storage.nightEndMin.value)}',
            value: on,
            onChanged: (v) => _guardedOff(v, storage.setNightLockEnabled),
            onTap: _nightSheet,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: storage.isBlockerActive,
          builder: (context, on, _) => _blockCard(
            title: t('blk_limit'),
            subtitle: storage.pendingLimit.value > 0
                ? '${tf('at_reels', {'n': storage.dailyLimit.value})} · ${tf('from_tomorrow', {'n': storage.pendingLimit.value})}'
                : tf('at_reels', {'n': storage.dailyLimit.value}),
            value: on,
            onChanged: (v) => _guardedOff(v, storage.toggleBlocker),
            onTap: _limitSheet,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: storage.cooldownEnabled,
          builder: (context, on, _) => _blockCard(
            title: t('blk_allday'),
            subtitle: tf('allday_sub', {'n': storage.reelsPerUnlock.value, 'm': _minsLabel(storage.cooldownMinutes.value)}),
            value: on,
            onChanged: (v) => _guardedOff(v, storage.setCooldownEnabled),
            onTap: _cooldownSheet,
          ),
        ),

        // ── My schedules ──
        ValueListenableBuilder<List<LockSchedule>>(
          valueListenable: storage.lockSchedules,
          builder: (context, schedules, _) => Column(
            children: schedules
                .map((sch) => _blockCard(
                      title: _daysLabel(sch.days),
                      subtitle: '${storage.formatMinuteOfDay(sch.startMin)} ${t('to')} ${storage.formatMinuteOfDay(sch.endMin)}',
                      value: sch.enabled,
                      onChanged: (v) => _guardedOff(v, (x) async {
                        await storage.saveSchedules(storage.lockSchedules.value
                            .map((e) => e.id == sch.id ? e.copyWith(enabled: x) : e)
                            .toList());
                      }),
                      onTap: () async {
                        final pick = await showChoiceSheet<String>(context, t('lk_schedule'), [
                          (t('edit'), 'edit'),
                          (t('delete'), 'delete'),
                        ]);
                        if (pick == 'edit') await _editSchedule(sch);
                        if (pick == 'delete') await _deleteSchedule(sch);
                      },
                    ))
                .toList(),
          ),
        ),
        const SizedBox(height: 2),
        OutlineWideButton(
            label: t('add_schedule'),
            icon: Icons.add_rounded,
            onTap: () async {
              if (await requirePro(context)) await _editSchedule();
            }),
        const SizedBox(height: 18),

        // ── Strict lock ──
        ValueListenableBuilder<bool>(
          valueListenable: storage.strictMode,
          builder: (context, on, _) => _blockCard(
            title: t('strict_lock'),
            subtitle: on ? t('strict_sub') : null,
            value: on,
            onChanged: _toggleStrict,
          ),
        ),

        // ── Pause ──
        ValueListenableBuilder<int>(
          valueListenable: storage.blockingPausedUntil,
          builder: (context, until, _) {
            final paused = until > DateTime.now().millisecondsSinceEpoch;
            return Center(
              child: TextButton(
                onPressed: paused ? () => storage.pauseBlocking(null) : _pause,
                child: Text(
                  paused
                      ? tf('paused_till', {'t': _fmtDateTime(DateTime.fromMillisecondsSinceEpoch(until))})
                      : t('pause_all'),
                  style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textGrey),
                ),
              ),
            );
          },
        ),
      ],
    );

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: widget.embedded
          ? null
          : AppBar(
              backgroundColor: AppTheme.background,
              elevation: 0,
              iconTheme: const IconThemeData(color: Colors.white),
              title: Text(t('nav_blocks'), style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
            ),
      body: SafeArea(child: list),
    );
  }

  String _minsLabel(int m) => m >= 60 ? '${m ~/ 60} hr' : '$m min';

  String _fmtDateTime(DateTime d) {
    final n = DateTime.now();
    final sameDay = d.year == n.year && d.month == n.month && d.day == n.day;
    final time = storage.formatMinuteOfDay(d.hour * 60 + d.minute);
    return sameDay ? time : '${d.day}/${d.month} $time';
  }

  /// Line under the title: lock state or a short hint.
  Widget _statusLine() {
    final lock = storage.lockState.value;
    if (lock['locked'] == true) {
      final kind = lock['kind'] as String? ?? 'limit';
      final what = kind == 'night'
          ? t('lk_night')
          : kind == 'cooldown'
              ? t('lk_break')
              : kind == 'manual'
                  ? t('lk_quick')
                  : kind == 'schedule'
                      ? t('lk_schedule')
                      : t('lk_daily');
      return Row(
        children: [
          Expanded(
            child: Text(tf('is_on_opens', {'what': what, 't': _remaining(lock['untilMs'] as int? ?? 0)}),
                style: GoogleFonts.inter(fontSize: 17, color: AppTheme.primaryPeach)),
          ),
          if (kind == 'manual')
            TextButton(onPressed: _endQuickLock, child: Text(t('end_early')))
          else if (lock['allowChallenge'] == true)
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChallengeScreen())),
              child: Text(t('unlock')),
            ),
        ],
      );
    }
    return Text(t('blocks_hint'),
        style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey));
  }

  /// Minute ranges (0..1440, may wrap past midnight) that are blocked today.
  List<(int, int)> _todaySpans() {
    final spans = <(int, int)>[];
    if (storage.nightLockEnabled.value) spans.add((storage.nightStartMin.value, storage.nightEndMin.value));
    final wd = DateTime.now().weekday;
    for (final sch in storage.lockSchedules.value) {
      if (sch.enabled && sch.days.contains(wd)) spans.add((sch.startMin, sch.endMin));
    }
    final lock = storage.lockState.value;
    if (lock['locked'] == true) {
      final now = DateTime.now();
      final until = DateTime.fromMillisecondsSinceEpoch(lock['untilMs'] as int? ?? 0);
      final startMin = now.hour * 60 + now.minute;
      final mins = until.difference(now).inMinutes.clamp(1, 1440);
      spans.add((startMin, (startMin + mins) % 1440));
    }
    return spans;
  }

  Widget _blockCard({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(subtitle, style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            PillSwitch(
              // Blocks are Pro only: for a free user they show OFF (they don't lock anything)
              value: value && storage.isPro,
              onChanged: (v) async {
                // Turning a block ON needs Pro
                if (v && !await requirePro(context)) return;
                onChanged(v);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ── Settings sheet for each block ──────────────────────────────────────────
  Future<void> _sheet(String title, Widget Function() body) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: AnimatedBuilder(
            animation: Listenable.merge([
              storage.dailyLimit,
              storage.pendingLimit,
              storage.nightStartMin,
              storage.nightEndMin,
              storage.reelsPerUnlock,
              storage.cooldownMinutes,
            ]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                const SizedBox(height: 14),
                body(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Full-screen wheel picker, like the real app. Can be changed any time:
  /// lower = starts today, higher = starts tomorrow.
  Future<void> _limitSheet() async {
    await openDailyLimitScreen(context);
    if (mounted) setState(() {});
  }

  /// Like the real app: "When do you sleep and wake?" with Sleep earlier / later and
  /// Wake earlier / later (30 min steps). Tapping a time still opens the clock.
  Future<void> _nightSheet() => _sheet(t('night_q'), () {
        final start = storage.nightStartMin.value;
        final endM = storage.nightEndMin.value;
        Future<void> shift({required bool isStart, required int by}) async {
          int wrap(int m) => ((m % 1440) + 1440) % 1440;
          HapticFeedback.selectionClick();
          await storage.setNightTimes(
            startMin: isStart ? wrap(start + by) : start,
            endMin: isStart ? endM : wrap(endM + by),
          );
        }

        Widget block(String label, int minutes, bool isStart) => Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: BoxDecoration(color: const Color(0xFF1E1C18), borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  Text(label, style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
                  GestureDetector(
                    onTap: () => _pickNightTime(isStart: isStart),
                    child: Text(storage.formatMinuteOfDay(minutes),
                        style: GoogleFonts.outfit(fontSize: 34, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => shift(isStart: isStart, by: -30),
                          style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF3A3328)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                          child: Text(t(isStart ? 'sleep_earlier' : 'wake_earlier'),
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => shift(isStart: isStart, by: 30),
                          style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF3A3328)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                          child: Text(t(isStart ? 'sleep_later' : 'wake_later'),
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );

        final range = '${storage.formatMinuteOfDay(start)} – ${storage.formatMinuteOfDay(endM)}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('night_sub'), style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
            const SizedBox(height: 14),
            block(t('sleep'), start, true),
            const SizedBox(height: 10),
            block(t('wake'), endM, false),
            const SizedBox(height: 14),
            Text(
              storage.nightLockEnabled.value
                  ? tf('night_on_r', {'r': range})
                  : tf('night_ready_r', {'r': range}),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: storage.nightLockEnabled.value ? AppTheme.primaryPeach : AppTheme.textGrey),
            ),
          ],
        );
      });

  Future<void> _cooldownSheet() => _sheet(t('blk_allday'), () {
        final n = storage.reelsPerUnlock.value;
        final mins = storage.cooldownMinutes.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(t('watch_up_to'), style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 15)),
                Text('$n reels',
                    style: GoogleFonts.outfit(color: AppTheme.primaryPeach, fontSize: 22, fontWeight: FontWeight.w800)),
              ],
            ),
            _slider(
              value: n.toDouble(),
              min: 5,
              max: 50,
              divisions: 9,
              onChanged: (v) => storage.setReelsPerUnlock(v.toInt()),
            ),
            Text(t('then_break'), style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 15)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [5, 10, 15, 30, 60, 120]
                  .map((m) => _chip(label: _minsLabel(m), selected: mins == m, onTap: () => storage.setCooldownMinutes(m)))
                  .toList(),
            ),
          ],
        );
      });

  Widget _slider({
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: AppTheme.primaryPeach,
        thumbColor: AppTheme.primaryPeach,
        inactiveTrackColor: const Color(0xFF2C2C32),
      ),
      child: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
      ),
    );
  }

  Widget _chip({required String label, required bool selected, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryPeach : const Color(0xFF1C1A15),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? AppTheme.primaryPeach : AppTheme.surfaceBorder),
        ),
        child: Text(label,
            style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? AppTheme.primaryPeachText : AppTheme.textWhite)),
      ),
    );
  }

  Widget _timeTile({required String label, required String value, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1A15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.surfaceBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 12)),
            const SizedBox(height: 2),
            Text(value, style: GoogleFonts.outfit(color: AppTheme.textWhite, fontSize: 18, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet to add / edit a lock schedule.
class _ScheduleEditor extends StatefulWidget {
  final LockSchedule? initial;
  const _ScheduleEditor({this.initial});

  @override
  State<_ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<_ScheduleEditor> {
  late Set<int> _days = {...(widget.initial?.days ?? const [1, 2, 3, 4, 5])};
  late int _start = widget.initial?.startMin ?? 9 * 60;
  late int _end = widget.initial?.endMin ?? 18 * 60;

  Future<void> _pick(bool start) async {
    final cur = start ? _start : _end;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60));
    if (t == null) return;
    setState(() {
      if (start) {
        _start = t.hour * 60 + t.minute;
      } else {
        _end = t.hour * 60 + t.minute;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final storage = StorageService.instance;
    const names = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.initial == null ? L('Add schedule') : L('Edit schedule'),
              style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 16),
          Text(L('Days'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (i) {
              final d = i + 1;
              final sel = _days.contains(d);
              return GestureDetector(
                onTap: () => setState(() => sel ? _days.remove(d) : _days.add(d)),
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: sel ? AppTheme.primaryPeach : const Color(0xFF1C1A15),
                  child: Text(names[i],
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800, color: sel ? AppTheme.primaryPeachText : Colors.white)),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pick(true),
                  child: Text(Lf('Closes {0}', [storage.formatMinuteOfDay(_start)])),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pick(false),
                  child: Text(Lf('Opens {0}', [storage.formatMinuteOfDay(_end)])),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _days.isEmpty || _start == _end
                ? null
                : () => Navigator.pop(
                      context,
                      LockSchedule(
                        id: widget.initial?.id ?? '${DateTime.now().millisecondsSinceEpoch}',
                        days: _days.toList()..sort(),
                        startMin: _start,
                        endMin: _end,
                        enabled: widget.initial?.enabled ?? true,
                      ),
                    ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryPeach,
              foregroundColor: AppTheme.primaryPeachText,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            ),
            child: Text(L('Save')),
          ),
        ],
      ),
    );
  }
}

/// "Your day" bar from 6:00 to 6:00 with blocked parts and a "Now" line.
class _DayTimeline extends StatelessWidget {
  final List<(int, int)> spans;
  const _DayTimeline({required this.spans});

  /// minutes of the day -> 0..1 on a bar that starts at 6:00
  static double _pos(int minute) => (((minute - 360) % 1440) + 1440) % 1440 / 1440.0;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final nowPos = _pos(now.hour * 60 + now.minute);
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final bars = <Widget>[];
      for (final (start, end) in spans) {
        final a = _pos(start);
        var b = _pos(end);
        if (b <= a) b = 1.0; // runs past 6:00 next day: draw to the end
        bars.add(Positioned(
          left: a * w,
          width: ((b - a) * w).clamp(3.0, w),
          top: 0,
          bottom: 0,
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.primaryPeach.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ));
        // a span that crossed the 6:00 end also covers the start of the bar
        if (_pos(end) < a && _pos(end) > 0) {
          bars.add(Positioned(
            left: 0,
            width: (_pos(end) * w).clamp(3.0, w),
            top: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.primaryPeach.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ));
        }
      }
      final labels = ['6:00', '12:00', '18:00', '0:00'];
      return SizedBox(
        height: 96,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // "Now" label
            Positioned(
              left: (nowPos * w - 20).clamp(0.0, w - 40),
              top: 0,
              width: 40,
              child: Text(t('now'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
            ),
            // Bar
            Positioned(
              left: 0,
              right: 0,
              top: 26,
              height: 44,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  color: const Color(0xFF1F1D18),
                  child: Stack(children: bars),
                ),
              ),
            ),
            // Now line
            Positioned(
              left: nowPos * w - 1.5,
              top: 20,
              width: 3,
              height: 56,
              child: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            // Hour labels
            for (var i = 0; i < labels.length; i++)
              Positioned(
                left: (i / 4) * w,
                top: 76,
                child: Text(labels[i], style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
              ),
          ],
        ),
      );
    });
  }
}
