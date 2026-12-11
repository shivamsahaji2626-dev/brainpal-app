import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/localization_service.dart';
import '../services/storage_service.dart';
import '../services/backend_service.dart';
import '../services/native_bridge_service.dart';
import '../widgets/ui_kit.dart';
import '../widgets/brain_mascot_avatar.dart';
import 'account_screen.dart';
import '../widgets/login_sheet.dart';
import 'feedback_screen.dart';
import 'paywall_screen.dart';

/// Profile page (opened from the avatar): who you are + all settings as simple rows.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final loc = LocalizationService.instance;
  final storage = StorageService.instance;
  final backend = BackendService.instance;
  String _version = '';

  @override
  void initState() {
    super.initState();
    NativeBridgeService.instance.getAppVersion().then((v) {
      if (mounted) setState(() => _version = v.$2);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF1F1D18)),
                  child: const Icon(Icons.chevron_left_rounded, color: AppTheme.textWhite, size: 32),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ── Who you are ──
            const Center(child: ProfileAvatar(size: 112)),
            const SizedBox(height: 16),
            ValueListenableBuilder<String>(
              valueListenable: storage.userName,
              builder: (context, name, _) => Text(
                name.isEmpty ? t('you') : name,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite),
              ),
            ),
            ValueListenableBuilder<String>(
              valueListenable: storage.userEmail,
              builder: (context, email, _) => email.isEmpty
                  ? TextButton(
                      onPressed: () async {
                        if (canOfferGoogleLogin) {
                          await showLoginSheet(context);
                          if (mounted) setState(() {});
                        } else {
                          _open(const AccountScreen());
                        }
                      },
                      child: Text(canOfferGoogleLogin ? t('login_or_create') : t('sign_in_backup'),
                          style: GoogleFonts.inter(fontSize: 15, color: AppTheme.primaryPeach)),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(email,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
                    ),
            ),
            const SizedBox(height: 28),

            // ── Pro ──
            _proCard(),
            const SizedBox(height: 16),

            // ── Widgets ──
            AppCard(
              onTap: _addWidget,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
              child: Row(
                children: [
                  const BrainMascotAvatar(size: 84, mood: BrainMood.okay, animate: false),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t('widgets'),
                            style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                        const SizedBox(height: 2),
                        Text(t('widgets_sub'),
                            style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppTheme.textGrey),
                ],
              ),
            ),
            const SizedBox(height: 16),

            _group([
              _row(Icons.timer_rounded, t('daily_limit'), onTap: _limitSheet,
                  trailing: '${storage.dailyLimit.value}'),
              _row(Icons.group_rounded, t('friends'), onTap: _openBattle),
            ]),
            _group([
              _row(Icons.apps_rounded, t('apps_to_count'), onTap: _appsSheet),
              _row(Icons.tips_and_updates_rounded, t('nudges_roasts'), onTap: _nudgesSheet),
              _row(Icons.notifications_rounded, t('notifications'), onTap: _notificationsSheet),
            ]),
            _group([
              _row(Icons.feedback_rounded, t('send_feedback'), onTap: () => _open(const FeedbackScreen())),
              _row(Icons.translate_rounded, t('language'),
                  onTap: _pickLanguage,
                  trailing: LocalizationService.supportedLanguages[loc.currentLocale.value] ?? 'English'),
              _row(Icons.star_rounded, t('rate_us'), onTap: () => NativeBridgeService.instance.openPlayStore()),
            ]),
            _group([
              _row(Icons.cloud_rounded, t('account_backup'), onTap: () => _open(const AccountScreen())),
              _row(Icons.save_alt_rounded, t('backup_to_file'), onTap: _saveBackupFile),
              _row(Icons.file_open_rounded, t('restore_from_file'), onTap: _restoreBackupFile),
              _row(Icons.info_rounded, t('legal'), onTap: _legal),
              _row(Icons.system_update_rounded, t('check_updates'), onTap: _checkUpdate),
            ]),
            _group([
              _row(Icons.bubble_chart_rounded, t('counter_size'), onTap: _counterSize, trailing: _sizeLabel(storage.pillSize.value)),
              _row(Icons.visibility_off_rounded, t('hide_counter'), onTap: _hideCounter),
              _row(Icons.wb_twilight_rounded, t('day_starts_at'), onTap: _dayStart,
                  trailing: _hourLabel(storage.dayStartHour.value)),
              _switchRow(Icons.picture_in_picture_alt_rounded, t('floating_counter'), storage.isOverlayActive,
                  (v) => storage.toggleOverlay(v)),
              _switchRow(Icons.backup_rounded, t('backup_counter'), storage.fallbackEnabled, storage.setFallbackEnabled),
            ]),
            _group([
              if (backend.isRegistered) _row(Icons.logout_rounded, t('logout'), onTap: _logout),
              _row(Icons.delete_outline_rounded, t('uninstall'),
                  onTap: () => _open(const FeedbackScreen(initialKind: 'uninstall'))),
            ]),
            const SizedBox(height: 16),
            Center(
              child: Text(
                _version.isEmpty ? 'BrainPal' : '${t('version')} $_version',
                style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proCard() {
    return AnimatedBuilder(
      animation: Listenable.merge([storage.hasProSubscription, storage.proUntil]),
      builder: (context, _) {
        final pro = storage.isPro;
        return GestureDetector(
          onTap: () async {
            await openPaywall(context);
            if (mounted) setState(() {});
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                colors: [Color(0xFF8A5A2E), Color(0xFF7A3E08), Color(0xFF5A2E0A)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(color: AppTheme.cream, borderRadius: BorderRadius.circular(24)),
                  child: Text('PRO',
                      style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w900, color: const Color(0xFF3A2210))),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pro ? t('pro_is_on') : t('pro_subscribe'),
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text(t('pro_sub'), style: GoogleFonts.inter(fontSize: 14, color: Colors.white.withValues(alpha: 0.85))),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Row building blocks ────────────────────────────────────────────────────
  Widget _group(List<Widget> rows) {
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      children.add(rows[i]);
      if (i < rows.length - 1) {
        children.add(const Divider(height: 1, thickness: 1, indent: 64, color: Color(0xFF2A2721)));
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(22)),
        child: Column(children: children),
      ),
    );
  }

  Widget _row(IconData icon, String title, {required VoidCallback onTap, String? trailing}) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF8A8172), size: 28),
            const SizedBox(width: 18),
            Expanded(
              child: Text(title, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w500, color: AppTheme.textWhite)),
            ),
            if (trailing != null) ...[
              Text(trailing, style: GoogleFonts.inter(fontSize: 16, color: AppTheme.textGrey)),
              const SizedBox(width: 6),
            ],
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF8A8172)),
          ],
        ),
      ),
    );
  }

  Widget _switchRow(IconData icon, String title, ValueNotifier<bool> value, ValueChanged<bool> onChanged) {
    return ValueListenableBuilder<bool>(
      valueListenable: value,
      builder: (context, v, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF8A8172), size: 28),
            const SizedBox(width: 18),
            Expanded(
              child: Text(title, style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w500, color: AppTheme.textWhite)),
            ),
            PillSwitch(value: v, onChanged: onChanged),
          ],
        ),
      ),
    );
  }

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  /// Friends live on the Battle tab: close the profile and switch tabs.
  void _openBattle() {
    NativeBridgeService.instance.routeRequest.value = 'battle';
    Navigator.pop(context);
  }

  String _sizeLabel(String s) => s == 'small' ? t('size_small') : (s == 'large' ? t('size_large') : t('size_medium'));

  // ── Actions ────────────────────────────────────────────────────────────────
  /// Bottom sheet with a preview of the widget and one "Add Widget" button
  /// (then Android's own "Add to Home screen?" box opens).
  Future<void> _addWidget() async {
    final add = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(color: const Color(0xFF55524A), borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(height: 28),
              Text(t('add_widget_title'),
                  style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              const SizedBox(height: 10),
              Text(t('add_widget_sub'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 17, color: AppTheme.textGrey, height: 1.4)),
              const SizedBox(height: 28),
              const _WidgetPreview(),
              const SizedBox(height: 32),
              PeachButton(label: t('add_widget_btn'), onTap: () => Navigator.pop(context, 'reels')),
              const SizedBox(height: 10),
              OutlineWideButton(label: t('add_widget_wide'), onTap: () => Navigator.pop(context, 'reels_wide')),
            ],
          ),
        ),
      ),
    );
    if (add == null || !mounted) return;
    final ok = await NativeBridgeService.instance.requestPinWidget(kind: add);
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('widget_manual'))));
  }

  Future<void> _sheet(String title, Widget Function() body) async {
    await showModalBottomSheet<void>(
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
              storage.trackedApps,
              storage.nudgesEnabled,
              storage.roastsEnabled,
              storage.eventNotifications,
              storage.limitNotifications,
            ]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                const SizedBox(height: 12),
                body(),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _sheetSwitch(String title, String sub, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w600, color: AppTheme.textWhite)),
                Text(sub, style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          PillSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Future<void> _limitSheet() => _sheet(t('daily_limit'), () {
        final limit = storage.dailyLimit.value;
        final pending = storage.pendingLimit.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Text('$limit reels a day',
                  style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: AppTheme.primaryPeach,
                thumbColor: AppTheme.primaryPeach,
                inactiveTrackColor: const Color(0xFF2C2A25),
              ),
              child: Slider(
                value: limit.toDouble().clamp(10.0, 200.0),
                min: 10,
                max: 200,
                divisions: 19,
                onChanged: (v) => storage.setDailyLimit(v.toInt()),
              ),
            ),
            Text(
              pending > 0
                  ? 'From tomorrow: $pending a day. Raising the limit starts tomorrow.'
                  : 'Lowering the limit starts today.',
              style: GoogleFonts.inter(fontSize: 13, color: pending > 0 ? AppTheme.accentOrange : AppTheme.textGrey),
            ),
          ],
        );
      });

  Future<void> _appsSheet() => _sheet(t('apps_to_count'), () {
        final apps = storage.trackedApps.value;
        return Column(
          children: kTrackedApps
              .map((a) => _sheetSwitch(a.label, 'Count and lock', apps[a.key] ?? true, (v) async {
                    if (!v && !await _confirmOff()) return;
                    await storage.setAppTracked(a.key, v);
                  }))
              .toList(),
        );
      });

  Future<void> _nudgesSheet() => _sheet(t('nudges_roasts'), () {
        return Column(
          children: [
            _sheetSwitch('Nudges while scrolling', 'Milestones, late night, "back already?"', storage.nudgesEnabled.value,
                storage.setNudgesEnabled),
            _sheetSwitch('Roast every 50 reels', 'A funny roast in your language', storage.roastsEnabled.value,
                storage.setRoastsEnabled),
          ],
        );
      });

  Future<void> _notificationsSheet() => _sheet(t('notifications'), () {
        return Column(
          children: [
            _sheetSwitch('Limit alerts', '"5 reels left" and "limit reached"', storage.limitNotifications.value,
                storage.setLimitNotifications),
            _sheetSwitch('Daily updates', 'Morning summary, streak reminder, battle results',
                storage.eventNotifications.value, storage.setEventNotifications),
          ],
        );
      });

  /// Turning an app off while reels are locked counts as a way around the lock.
  Future<bool> _confirmOff() async {
    final lock = storage.lockState.value;
    if (lock['locked'] != true) return true;
    if (storage.strictMode.value) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Strict lock is on. Wait for the timer.')));
      }
      return false;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text('Reels are locked', style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text('Turn this off anyway?', style: GoogleFonts.inter(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Turn off')),
        ],
      ),
    );
    return ok == true;
  }

  String _hourLabel(int h) => h == 0 ? t('midnight') : '$h AM';

  /// "Day starts at": reels after midnight still count for the day before until this hour.
  Future<void> _dayStart() async {
    final pick = await showChoiceSheet<int>(context, t('day_starts_at'), [
      for (var h = 0; h <= 6; h++) (_hourLabel(h), h),
    ]);
    if (pick == null) return;
    await storage.setDayStartHour(pick);
    await NativeBridgeService.instance.settingsChanged();
    if (mounted) setState(() {});
  }

  Future<void> _saveBackupFile() async {
    final data = {
      'app': 'BrainPal',
      'version': 1,
      'saved_at': DateTime.now().toIso8601String(),
      'data': storage.exportBackup(),
    };
    final name = 'brainpal-backup-${storage.formatDate(DateTime.now())}.json';
    final ok = await NativeBridgeService.instance.saveBackupFile(jsonEncode(data), name);
    if (mounted && ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('backup_saved'))));
    }
  }

  Future<void> _restoreBackupFile() async {
    final text = await NativeBridgeService.instance.openBackupFile();
    if (text == null || !mounted) return;
    Map<String, dynamic>? data;
    try {
      final j = jsonDecode(text);
      if (j is Map<String, dynamic> && j['app'] == 'BrainPal' && j['data'] is Map<String, dynamic>) {
        data = j['data'] as Map<String, dynamic>;
      }
    } catch (_) {}
    if (data == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('backup_bad_file'))));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text(t('restore_from_file'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(t('restore_confirm'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t('restore'))),
        ],
      ),
    );
    if (ok != true) return;
    final n = await storage.importBackup(data);
    await NativeBridgeService.instance.settingsChanged();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tf('backup_restored', {'n': n}))));
      setState(() {});
    }
  }

  Future<void> _counterSize() async {
    final pick = await showChoiceSheet<String>(context, t('counter_size'), [
      (t('size_small'), 'small'),
      (t('size_medium'), 'normal'),
      (t('size_large'), 'large'),
    ]);
    if (pick == null) return;
    await storage.setPillSize(pick);
    await NativeBridgeService.instance.settingsChanged();
    if (mounted) setState(() {});
  }

  Future<void> _hideCounter() async {
    final d = await showChoiceSheet<Duration>(context, 'Hide counter for', [
      ('1 hour', const Duration(hours: 1)),
      ('1 day', const Duration(days: 1)),
      ('Show it again now', Duration.zero),
    ]);
    if (d == null || !mounted) return;
    if (d == Duration.zero) {
      await storage.showPillAgain();
    } else {
      await storage.hidePillFor(d);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(d == Duration.zero ? 'Counter is back' : 'Counter hidden. Counting continues.'),
    ));
  }

  Future<void> _pickLanguage() async {
    final code = await showChoiceSheet<String>(
      context,
      t('language'),
      LocalizationService.supportedLanguages.entries.map((e) => (e.value, e.key)).toList(),
    );
    if (code != null) {
      loc.setLanguage(code);
      if (mounted) setState(() {});
    }
  }

  void _legal() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text('Privacy', style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(
          'BrainPal counts reels on your phone. We never read your messages or see what you watch. '
          'Only your daily reel count is shared with friends you battle.',
          style: GoogleFonts.inter(color: AppTheme.textGrey, height: 1.4),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text('Logout?', style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text('Your reels stay on this phone. Battles pause until you log in again.',
            style: GoogleFonts.inter(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Logout')),
        ],
      ),
    );
    if (ok != true) return;
    await backend.logout();
    if (mounted) setState(() {});
  }

  Future<void> _checkUpdate() async {
    final cfg = await backend.appConfig();
    final (code, name) = await NativeBridgeService.instance.getAppVersion();
    if (!mounted) return;
    final latest = (cfg?['latest_version_code'] as num?)?.toInt() ?? 0;
    if (latest > code) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppTheme.card,
          title: const Text('Update available', style: TextStyle(color: Colors.white)),
          content: Text(cfg?['update_message'] as String? ?? 'A new version is ready.',
              style: const TextStyle(color: AppTheme.textGrey)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
          ],
        ),
      );
      if (go == true) await NativeBridgeService.instance.openPlayStore();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You have the latest version${name.isEmpty ? '' : ' ($name)'}.')),
      );
    }
  }
}

/// Live preview of the home screen widget (same colours and mascot as the real one).
class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview();

  @override
  Widget build(BuildContext context) {
    final storage = StorageService.instance;
    final count = storage.todayReelsCount.value;
    final limit = storage.dailyLimit.value;
    final f = limit > 0 ? count / limit : 0.0;
    final colors = f >= 1
        ? const [Color(0xFFE8364F), Color(0xFF6E1030)]
        : f >= 0.7
            ? const [Color(0xFFFF8A5C), Color(0xFFD63A3A)]
            : f >= 0.4
                ? const [Color(0xFFFFC24D), Color(0xFFE5701F)]
                : const [Color(0xFF8E6CFF), Color(0xFF3F2AB8)];
    final width = MediaQuery.of(context).size.width * 0.58;
    return Container(
      width: width,
      height: width * 1.25,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -width * 0.3,
            right: -width * 0.3,
            child: Container(
              width: width * 0.75,
              height: width * 0.75,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.13)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 30, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$count',
                    style: GoogleFonts.outfit(
                        fontSize: width * 0.3, fontWeight: FontWeight.w900, color: Colors.white, height: 1.0)),
                const SizedBox(height: 12),
                Text(t('reels_today'),
                    style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.9))),
              ],
            ),
          ),
          Positioned(
            right: -width * 0.04,
            bottom: -width * 0.06,
            child: BrainMascotAvatar(size: width * 0.52, mood: moodForCount(count, limit), animate: false),
          ),
        ],
      ),
    );
  }
}
