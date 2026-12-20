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
import 'daily_limit_screen.dart';
import 'welcome_screen.dart';
import 'challenge_screen.dart';
import 'special_offer_screen.dart';
import '../config.dart';
import '../services/billing_service.dart';
import '../services/auto_tr.dart';
import '../services/remote_settings.dart';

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
                      child: Text(t('login_or_create'),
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

            // Same rows as the real BrainPal app's Settings, in the same order.
            _group([
              _row(Icons.group_rounded, t('friends'), onTap: _openBattle),
            ]),
            _group([
              _row(Icons.timer_rounded, t('daily_limit'),
                  onTap: _limitSheet, trailing: '${storage.dailyLimit.value}'),
              _row(Icons.bubble_chart_rounded, t('counter_size'), onTap: _counterSize, trailing: _sizeLabel(storage.pillSize.value)),
              _row(Icons.translate_rounded, t('language'),
                  onTap: _pickLanguage,
                  trailing: LocalizationService.supportedLanguages[loc.currentLocale.value] ?? 'English'),
              _switchRow(Icons.notifications_rounded, t('set_event_notifications'), storage.eventNotifications,
                  (v) => storage.setEventNotifications(v)),
              _pauseRow(),
            ]),
            _group([
              _row(Icons.feedback_rounded, t('send_feedback'), onTap: () => _open(const FeedbackScreen())),
              _row(Icons.star_rounded, t('set_rate_playstore'), onTap: () => NativeBridgeService.instance.openPlayStore()),
              _row(Icons.info_rounded, t('legal'), onTap: _legal),
            ]),
            _group([
              if (backend.isRegistered) _row(Icons.logout_rounded, t('logout'), onTap: _logout),
              _row(Icons.delete_outline_rounded, t('set_delete_data'), onTap: _deleteData),
            ]),
            const SizedBox(height: 16),
            Center(
              child: Text(
                _version.isEmpty ? 'ReelBreak' : '${t('version')} $_version',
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
      animation: Listenable.merge(
          [storage.hasProSubscription, storage.proUntil, storage.freePro, RemoteSettings.instance.paymentsOn]),
      builder: (context, _) {
        // Payments switched off in the admin dashboard: no "Subscribe to Pro" / offer here.
        // People who really bought Pro still see "Manage your subscription".
        final paymentsOn = RemoteSettings.instance.paymentsOn.value;
        if (!paymentsOn && !storage.boughtPro) return const SizedBox.shrink();
        final pro = storage.boughtPro || (paymentsOn && storage.isPro);
        final pct = (pro || !paymentsOn) ? 0 : BillingService.instance.percentOff(kProYearlyId);
        final card = GestureDetector(
          onTap: () async {
            if (pro) {
              await NativeBridgeService.instance.openManageSubscription(
                  BillingService.instance.product(kProYearlyId) != null ? kProYearlyId : '');
            } else {
              await openPaywall(context);
            }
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
                      Text(pro ? t('set_manage_sub') : t('set_subscribe_pro'),
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text(t('set_pro_desc'), style: GoogleFonts.inter(fontSize: 14, color: Colors.white.withValues(alpha: 0.85))),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        );
        if (pct <= 0) return card;
        // "Claim 40% Off" under the card (real Play discount offer, free users only)
        return Column(
          children: [
            card,
            const SizedBox(height: 10),
            OutlineWideButton(
              label: tf('set_claim_off', {'n': pct}),
              icon: Icons.local_offer_rounded,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SpecialOfferScreen())),
            ),
          ],
        );
      },
    );
  }

  /// "Pause Brainpal blocking: On/Off" — on = locks stop until it is turned off.
  /// Strict lock does not allow it (asks the challenge first while reels are locked).
  Widget _pauseRow() {
    return ValueListenableBuilder<int>(
      valueListenable: storage.blockingPausedUntil,
      builder: (context, until, _) {
        final paused = until > DateTime.now().millisecondsSinceEpoch;
        final n = ValueNotifier<bool>(paused);
        return _switchRow(Icons.pause_circle_rounded, paused ? t('set_pause_on') : t('set_pause_off'), n, (v) async {
          if (v) {
            if (storage.strictMode.value) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('set_pause_strict'))));
              return;
            }
            if (!await confirmTurnOffWhileLocked(context)) return;
            await storage.pauseBlocking(DateTime.now().add(const Duration(days: 3650)));
          } else {
            await storage.pauseBlocking(null);
          }
        });
      },
    );
  }

  /// "Delete all data?" — server + this phone, then back to the start.
  Future<void> _deleteData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text(t('set_delete_title'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(t('set_delete_msg'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('set_cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('set_delete_yes'), style: const TextStyle(color: AppTheme.accentRed))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await backend.deleteAccount();
    } catch (_) {}
    await storage.wipeAll();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const WelcomeScreen()), (route) => false);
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

  /// Full-screen wheel picker, like the real app. Can be changed any time:
  /// lower = starts today, higher = starts tomorrow.
  Future<void> _limitSheet() async {
    await openDailyLimitScreen(context);
    if (mounted) setState(() {});
  }

  Future<void> _appsSheet() => _sheet(t('apps_to_count'), () {
        final apps = storage.trackedApps.value;
        return Column(
          children: kTrackedApps
              .map((a) => _sheetSwitch(a.label, L('Count and lock'), apps[a.key] ?? true, (v) async {
                    if (!v && !await _confirmOff()) return;
                    await storage.setAppTracked(a.key, v);
                  }))
              .toList(),
        );
      });

  Future<void> _nudgesSheet() => _sheet(t('nudges_roasts'), () {
        return Column(
          children: [
            _sheetSwitch(L('Nudges while scrolling'), L('Milestones, late night, "back already?"'), storage.nudgesEnabled.value,
                storage.setNudgesEnabled),
            _sheetSwitch(L('Roast every 50 reels'), L('A funny roast in your language'), storage.roastsEnabled.value,
                storage.setRoastsEnabled),
          ],
        );
      });

  Future<void> _notificationsSheet() => _sheet(t('notifications'), () {
        return Column(
          children: [
            _sheetSwitch(L('Limit alerts'), L('"5 reels left" and "limit reached"'), storage.limitNotifications.value,
                storage.setLimitNotifications),
            _sheetSwitch(L('Daily updates'), L('Morning summary, streak reminder, battle results'),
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Strict lock is on. Wait for the timer.'))));
      }
      return false;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text(L('Reels are locked'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(L('Turn this off anyway?'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Keep it'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(L('Turn off'))),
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
      'app': 'ReelBreak',
      'version': 1,
      'saved_at': DateTime.now().toIso8601String(),
      'data': storage.exportBackup(),
    };
    final name = 'reelbreak-backup-${storage.formatDate(DateTime.now())}.json';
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
      if (j is Map<String, dynamic> && (j['app'] == 'ReelBreak' || j['app'] == 'BrainPal') && j['data'] is Map<String, dynamic>) {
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
    final d = await showChoiceSheet<Duration>(context, L('Hide counter for'), [
      (L('1 hour'), const Duration(hours: 1)),
      (L('1 day'), const Duration(days: 1)),
      (L('Show it again now'), Duration.zero),
    ]);
    if (d == null || !mounted) return;
    if (d == Duration.zero) {
      await storage.showPillAgain();
    } else {
      await storage.hidePillFor(d);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(d == Duration.zero ? L('Counter is back') : L('Counter hidden. Counting continues.')),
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
        title: Text(L('Privacy'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        content: Text(
          L('ReelBreak counts reels on your phone. We never read your messages or see what you watch. Only your daily reel count is shared with friends you battle.'),
          style: GoogleFonts.inter(color: AppTheme.textGrey, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => NativeBridgeService.instance.openUrl(kPrivacyUrl),
            child: Text(L('Privacy Policy')),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: Text(t('set_logout_q'), style: GoogleFonts.outfit(color: AppTheme.textWhite, fontWeight: FontWeight.w800)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('set_cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t('set_logout_yes'))),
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
          title: Text(L('Update available'), style: TextStyle(color: Colors.white)),
          content: Text(cfg?['update_message'] as String? ?? L('A new version is ready.'),
              style: const TextStyle(color: AppTheme.textGrey)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Later'))),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(L('Update'))),
          ],
        ),
      );
      if (go == true) await NativeBridgeService.instance.openPlayStore();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Lf('You have the latest version{0}.', [name.isEmpty ? '' : ' ($name)']))),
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
