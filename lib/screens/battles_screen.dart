import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/backend_service.dart';
import '../widgets/login_sheet.dart';
import '../widgets/ui_kit.dart';
import '../services/analytics_service.dart';
import '../widgets/brain_mascot_avatar.dart';
import '../services/auto_tr.dart';

const _brainStates = [
  ('😊', 'Fresh'),
  ('🙂', 'Strain'),
  ('😓', 'Drained'),
  ('😵', 'Very tired'),
  ('🧟', 'Rotten'),
];

const _reactionInfo = {
  'high_five': ('👏', 'High-five', 'sent you a high-five'),
  'tomato': ('🍅', 'Rotten tomato', 'threw a rotten tomato at you'),
  'egg': ('🥚', 'Rotten egg', 'threw a rotten egg at you'),
};

/// Join a friend's battle by code. Used by the Battle tab and by invite links
/// (reelbreak://invite/CODE).
Future<bool> showJoinBattleDialog(BuildContext context, {String? code}) async {
  final backend = BackendService.instance;
  if (!backend.isConfigured) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L('Battle server is not set up yet.'))),
    );
    return false;
  }
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _JoinSheet(initialCode: code),
  );
  return result == true;
}

class BattlesScreen extends StatefulWidget {
  const BattlesScreen({super.key});

  @override
  State<BattlesScreen> createState() => BattlesScreenState();
}

class BattlesScreenState extends State<BattlesScreen> {
  final storage = StorageService.instance;
  final backend = BackendService.instance;

  bool _yesterday = false;
  bool _week = false;
  int _voteTotal = 0;
  Map<String, int> _votes = {};
  bool _loading = false;
  String? _error;
  List<DuelEntry> _board = [];
  Timer? _refreshTimer;
  final _nameController = TextEditingController();

  final List<String> _inviteIdeas = [
    L('Invite your Bestie 🤝'),
    L('Invite the Reel Addict 📱'),
    L('Invite the Night Owl 🦉'),
    L('Invite a Doomscroller 🧟'),
    L('Invite a Rival 😈'),
  ];

  @override
  void initState() {
    super.initState();
    _nameController.text = storage.userName.value;
    refresh();
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) refresh(silent: true);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> refresh({bool silent = false}) async {
    if (!backend.isConfigured || !backend.isRegistered) {
      if (mounted) setState(() {});
      return;
    }
    if (!silent && mounted) setState(() => _loading = true);
    try {
      await backend.syncNow();
      final day = _yesterday ? DateTime.now().subtract(const Duration(days: 1)) : DateTime.now();
      final board = _week ? await backend.fetchWeek(DateTime.now()) : await backend.fetchBoard(day);
      final reactions = await backend.fetchNewReactions();
      try {
        final (total, votes) = await backend.voteSummary();
        _voteTotal = total;
        _votes = votes;
      } catch (_) {}
      backend.fetchProUntil();
      if (!mounted) return;
      setState(() {
        _board = board;
        _error = null;
      });
      for (final r in reactions) {
        final info = _reactionInfo[r.kind];
        if (info == null) continue;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${info.$1} ${r.fromName} ${L(info.$3)}')),
        );
      }
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _register() async {
    final name = _nameController.text.trim();
    if (name.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Please enter your name.'))));
      return;
    }
    setState(() => _loading = true);
    try {
      await backend.register(name);
      await storage.saveUserProfile(name: name, email: storage.userEmail.value);
      await refresh();
    } on BackendException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shareInvite({bool whatsapp = true, bool copyOnly = false}) async {
    // Reference app: "Login or Create an account to invite a friend"
    if (!await askLoginIfNeeded(context, LoginReason.invite)) return;
    if (!mounted) return;
    AnalyticsService.instance.log('invite_share');
    try {
      final (code, link) = await backend.createInviteLink();
      final text = Lf('Join me on ReelBreak and let\'s find out who scrolls less! 🧠⚔️\n{0}\n\nOr open ReelBreak → Battle → Join with code: {1}', [link, code]);
      if (copyOnly) {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(L('Copied. Share with a friend!'))),
          );
        }
        return;
      }
      await backend.shareText(text, whatsapp: whatsapp);
    } on BackendException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  // 0 = today, 1 = yesterday, 2 = last 7 days
  int get _view => _week ? 2 : (_yesterday ? 1 : 0);

  void _setView(int v) {
    setState(() {
      _yesterday = v == 1;
      _week = v == 2;
    });
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(
        children: [
          _header(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  /// Brown header: avatar, SCROLL BATTLE, Friends button and the day switcher.
  Widget _header() {
    final labels = [t('nav_today'), t('yesterday'), t('last_7')];
    final ready = backend.isConfigured && backend.isRegistered;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF4A2508), Color(0xFF1C1208)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Column(
            children: [
              Row(
                children: [
                  const ProfileAvatar(size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(t('scroll_battle'),
                        style: GoogleFonts.fredoka(
                            fontSize: 24, fontWeight: FontWeight.w700, color: AppTheme.primaryPeach, letterSpacing: 0.5)),
                  ),
                  GestureDetector(
                    onTap: _friendsSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.group_rounded, color: AppTheme.textWhite, size: 20),
                          const SizedBox(width: 8),
                          Text(t('friends'),
                              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textWhite)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DateSwitcher(
                      label: labels[_view],
                      onBack: () => _setView((_view + 1).clamp(0, 2)),
                      onForward: _view > 0 ? () => _setView(_view - 1) : null,
                    ),
                  ),
                ],
              ),
              if (ready && _loading)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppTheme.primaryPeach,
                  backgroundColor: Colors.transparent,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (backend.isConfigured && !backend.isRegistered) return _registerView();

    final rows = <Widget>[];
    if (!backend.isConfigured) {
      // No server yet: show only me, plus invite slots.
      rows.add(_row(
        rank: 1,
        name: storage.userName.value.isEmpty ? t('you') : storage.userName.value,
        count: storage.todayReelsCount.value,
        isMe: true,
      ));
    } else {
      for (var i = 0; i < _board.length; i++) {
        final e = _board[i];
        rows.add(_row(
          rank: i + 1,
          name: e.isMe ? '${e.displayName} (${t('you')})' : e.displayName,
          count: e.count,
          isMe: e.isMe,
          over: e.count > e.dailyLimit,
          sub: e.isUninstalled ? L('Uninstalled') : null,
          onTap: e.isMe ? null : () => _friendActions(e),
        ));
      }
    }

    // Fill empty places with invite rows (up to 5 places).
    final ideas = [
      t('inv_sibling'),
      t('inv_rival'),
      t('inv_addict'),
      t('inv_crush'),
      t('inv_bestie'),
    ];
    final taken = rows.length;
    for (var i = 0; taken + i < 5 && i < ideas.length; i++) {
      rows.add(_inviteRow(taken + i + 1, ideas[i]));
    }

    return RefreshIndicator(
      color: AppTheme.primaryPeach,
      onRefresh: () => refresh(),
      child: ListView(
        padding: EdgeInsets.zero,
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(_error!, textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.accentRed)),
            ),
          ...rows,
          if (_view == 0 && _board.length >= 2)
            Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), child: _tugCard()),
          if (_board.length >= 2) Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _voteCard()),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _medal(int rank) {
    if (rank > 3) {
      return SizedBox(
        width: 40,
        child: Text('$rank', style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textWhite)),
      );
    }
    final colors = {1: const Color(0xFFE6B422), 2: const Color(0xFFBFC1C6), 3: const Color(0xFFC07A3C)};
    return SizedBox(
      width: 40,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 30,
          height: 34,
          decoration: BoxDecoration(
            color: colors[rank],
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6), bottom: Radius.circular(15)),
          ),
          child: Center(
            child: Text('$rank',
                style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w900, color: const Color(0xFF3A2600))),
          ),
        ),
      ),
    );
  }

  Widget _row({
    required int rank,
    required String name,
    required int count,
    bool isMe = false,
    bool over = false,
    String? sub,
    VoidCallback? onTap,
  }) {
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return GestureDetector(
      onTap: onTap,
      child: Container(
        color: isMe ? const Color(0xFF2A241C) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          children: [
            _medal(rank),
            CircleAvatar(
              radius: 26,
              backgroundColor: const Color(0xFF3A2C1E),
              child: Text(initial,
                  style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.cream)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 18, color: const Color(0xFFB9B3A6))),
                  if (sub != null) Text(sub, style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSubtle)),
                ],
              ),
            ),
            Text('$count',
                style: GoogleFonts.inter(
                    fontSize: 22, fontWeight: FontWeight.w700, color: over ? AppTheme.accentRed : AppTheme.textWhite)),
          ],
        ),
      ),
    );
  }

  Widget _inviteRow(int rank, String text) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF221F19)))),
      child: Row(
        children: [
          SizedBox(width: 40, child: Text('$rank', style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textWhite))),
          Expanded(child: Text(text, style: GoogleFonts.inter(fontSize: 17, color: const Color(0xFFB9B3A6)))),
          GestureDetector(
            onTap: _inviteTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFE3C2), Color(0xFFFFB774)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Text(t('invite'),
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: const Color(0xFF6B3A10))),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _inviteTap() async {
    if (!backend.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Battle server is not set up yet (see backend/DEPLOY.md).')),
      );
      return;
    }
    await _shareInvite(whatsapp: true);
  }

  Widget _registerView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const SizedBox(height: 12),
          const BrainMascotAvatar(size: 120),
          const SizedBox(height: 12),
          Text(L('Battle your friends'),
              style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w900, color: AppTheme.textWhite)),
          const SizedBox(height: 8),
          Text(
            L('Whoever scrolls fewer reels wins the day.\nFriends only see your reel count.'),
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey),
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _nameController,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 16),
            decoration: InputDecoration(
              labelText: L('Your name (friends will see this)'),
              labelStyle: GoogleFonts.inter(color: AppTheme.textGrey),
              filled: true,
              fillColor: AppTheme.card,
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: AppTheme.primaryPeach),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _loading
              ? const CircularProgressIndicator(color: AppTheme.primaryPeach)
              : PeachButton(label: L('Start battling'), onTap: _register),
        ],
      ),
    );
  }

  /// Friends button: my code, invite buttons, join with a code.
  Future<void> _friendsSheet() async {
    if (!backend.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Battle server is not set up yet (see backend/DEPLOY.md).')),
      );
      return;
    }
    if (!backend.isRegistered) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('friends'), style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
              const SizedBox(height: 4),
              Text(L('Tap a friend on the board to react or remove them.'),
                  style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              const SizedBox(height: 16),
              _inviteCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inviteCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: const Color(0xFF231C14), borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L('Your code'), style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              const SizedBox(height: 4),
              ValueListenableBuilder<String?>(
                valueListenable: backend.myUserId,
                builder: (context, id, _) => Text(
                  id ?? '...',
                  style: GoogleFonts.robotoMono(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.cream),
                ),
              ),
              const SizedBox(height: 8),
              Text(L('Give & Get: when a friend you invite uses ReelBreak for 3 days, you both get 7 days of Pro.'),
                  style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textGrey)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PeachButton(label: L('Invite on WhatsApp'), onTap: () => _shareInvite(whatsapp: true)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlineWideButton(
                label: L('Copy'),
                icon: Icons.copy_rounded,
                onTap: () => _shareInvite(copyOnly: true),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlineWideButton(
                label: L('Share'),
                icon: Icons.share_rounded,
                onTap: () => _shareInvite(whatsapp: false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () async {
            Navigator.of(context).maybePop();
            final joined = await showJoinBattleDialog(context);
            if (joined) refresh();
          },
          child: Text(L('Got a code? Join with code'),
              style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
        ),
      ],
    );
  }

  Future<void> _friendActions(DuelEntry friend) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(Lf('{0}: {1} reels', [friend.displayName, friend.count]),
                  style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 4),
              Text(L('High-fives for under the limit, tomatoes for over.'),
                  style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: _reactionInfo.entries
                    .map((r) => InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.pop(context, r.key),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              children: [
                                Text(r.value.$1, style: const TextStyle(fontSize: 40)),
                                const SizedBox(height: 4),
                                Text(L(r.value.$2), style: GoogleFonts.inter(fontSize: 12, color: Colors.white)),
                              ],
                            ),
                          ),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => Navigator.pop(context, 'vote'),
                icon: const Icon(Icons.how_to_vote_rounded, color: AppTheme.primaryPeach),
                label: Text(L('Guess which app they scroll most'),
                    style: GoogleFonts.inter(color: AppTheme.primaryPeach, fontWeight: FontWeight.w700)),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(context, 'remove'),
                icon: const Icon(Icons.person_remove_rounded, color: AppTheme.accentRed),
                label: Text(L('Remove friend'), style: GoogleFonts.inter(color: AppTheme.accentRed, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;

    try {
      if (action == 'vote') {
        await _castVote(friend);
        return;
      }
      if (action == 'remove') {
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: AppTheme.surface,
            title: Text(Lf('Delete {0} from your friend list?', [friend.displayName]),
                style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800)),
            content: Text(Lf('Battle data with {0} will be removed. You can invite them again later.', [friend.displayName]),
                style: GoogleFonts.inter(color: AppTheme.textGrey)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Cancel'))),
              TextButton(onPressed: () => Navigator.pop(context, true), child: Text(L('Delete'))),
            ],
          ),
        );
        if (ok != true) return;
        await backend.removeFriend(friend.brUserId);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Friend deleted'))));
        await refresh();
      } else {
        await backend.sendReaction(friend.brUserId, action, friend.count);
        final info = _reactionInfo[action]!;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(Lf('{0} {1} sent to {2}!', [info.$1, L(info.$2), friend.displayName]))),
          );
        }
      }
    } on BackendException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Me vs the closest rival today ("You're winning by 5", "Dead even").
  Widget _tugCard() {
    final me = _board.firstWhere((e) => e.isMe, orElse: () => _board.first);
    final others = _board.where((e) => !e.isMe).toList()
      ..sort((a, b) => (a.count - me.count).abs().compareTo((b.count - me.count).abs()));
    if (others.isEmpty) return const SizedBox.shrink();
    final rival = others.first;
    final diff = rival.count - me.count; // >0 means I have fewer reels = winning
    String text;
    if (_yesterday) {
      text = diff > 0 ? Lf('You beat {0}! 🏆', [rival.displayName]) : (diff < 0 ? Lf('{0} beat you', [rival.displayName]) : L('Dead even'));
    } else if (rival.lastSyncMs > 0 &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(rival.lastSyncMs)).inHours >= 12) {
      text = Lf('{0} hasn\'t opened ReelBreak today', [rival.displayName]);
    } else if (diff == 0) {
      text = L('Dead even 🤝');
    } else if (diff > 0) {
      text = diff <= 3 ? Lf('Up by {0}. Hold on!', [diff]) : Lf('You\'re winning by {0} 💪', [diff]);
    } else {
      text = -diff <= 3 ? Lf('Down {0}. Put it down!', [-diff]) : Lf('{0} is ahead by {1}', [rival.displayName, -diff]);
    }
    final total = (me.count + rival.count).clamp(1, 1 << 30);
    // My side of the rope grows when I have FEWER reels
    final myShare = rival.count / total;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(Lf('You {0}', [me.count]), style: GoogleFonts.inter(color: AppTheme.cream, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: myShare.toDouble(),
                    minHeight: 10,
                    backgroundColor: AppTheme.accentRed.withValues(alpha: 0.6),
                    valueColor: const AlwaysStoppedAnimation(AppTheme.accentGreen),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('${rival.count} ${rival.displayName}',
                  style: GoogleFonts.inter(color: Colors.white70, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }

  /// "Ask friends which app I scroll" — results of my friends' guesses.
  Widget _voteCard() {
    const names = {
      'instagram': 'Instagram',
      'youtube': 'YouTube',
      'facebook': 'Facebook',
      'snapchat': 'Snapchat',
      'tiktok': 'TikTok',
    };
    final sorted = _votes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L('🗳️ Which app do friends think you scroll?'),
              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 6),
          if (_voteTotal == 0)
            Text(L('No guesses yet. Ask friends to tap your name and guess!'),
                style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey))
          else
            ...sorted.map((e) => Text(Lf('{0}: {1} of {2}', [names[e.key] ?? e.key, e.value, _voteTotal]),
                style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey))),
          TextButton(
            onPressed: () => backend.shareText(
              L('Guess which app I scroll the most! 🧐 Open ReelBreak → Battle → tap my name.'),
              whatsapp: true,
            ),
            child: Text(L('Ask friends which app I scroll')),
          ),
        ],
      ),
    );
  }

  Future<void> _castVote(DuelEntry friend) async {
    final apps = {
      'instagram': L('📸 Instagram'),
      'youtube': L('▶️ YouTube'),
      'facebook': L('📘 Facebook'),
      'snapchat': L('👻 Snapchat'),
      'tiktok': L('🎵 TikTok'),
    };
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(Lf('Which app does {0} scroll most?', [friend.displayName]),
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
            ...apps.entries.map((e) => ListTile(
                  title: Text(e.value, style: const TextStyle(color: Colors.white)),
                  onTap: () => Navigator.pop(context, e.key),
                )),
          ],
        ),
      ),
    );
    if (pick == null) return;
    try {
      await backend.castVote(friend.brUserId, pick);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('Guess sent 🗳️'))));
      }
    } on BackendException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Widget _message(String emoji, String title, String body) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 56)),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet: enter a code (or confirm one from a link), create a profile if needed, join.
class _JoinSheet extends StatefulWidget {
  final String? initialCode;
  const _JoinSheet({this.initialCode});

  @override
  State<_JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends State<_JoinSheet> {
  final backend = BackendService.instance;
  late final TextEditingController _code = TextEditingController(text: widget.initialCode ?? '');
  final TextEditingController _name = TextEditingController(text: StorageService.instance.userName.value);
  bool _busy = false;
  String? _error;
  String? _inviterName;

  @override
  void initState() {
    super.initState();
    if ((widget.initialCode ?? '').isNotEmpty && backend.isRegistered) _lookup();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    try {
      final name = await backend.getInviteDetails(_code.text);
      if (mounted) setState(() => _inviterName = name);
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _join() async {
    final code = BackendService.normalizeCode(_code.text);
    if (code.length < 6) {
      setState(() => _error = L('Enter the 8-letter code your friend shared.'));
      return;
    }
    // Reference app: "Login or Create an account to join battle"
    if (!await askLoginIfNeeded(context, LoginReason.acceptBattle)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!backend.isRegistered) {
        final name = _name.text.trim();
        if (name.length < 2) {
          setState(() {
            _busy = false;
            _error = L('Please enter your name.');
          });
          return;
        }
        await backend.register(name);
        await StorageService.instance.saveUserProfile(name: name, email: StorageService.instance.userEmail.value);
      }
      final friendName = await backend.acceptInvite(code);
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Lf('Battle started! ⚔️ {0} joined the battle', [friendName]))),
      );
    } on BackendException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  InputDecoration _field(String label) => InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.inter(color: AppTheme.textGrey),
        filled: true,
        fillColor: const Color(0xFF1C1A15),
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.surfaceBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.primaryPeach),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _inviterName != null ? Lf('{0} challenged you! ⚔️', [_inviterName]) : L('Join a battle'),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            maxLength: 12,
            textCapitalization: TextCapitalization.characters,
            style: GoogleFonts.robotoMono(color: Colors.white, fontSize: 18, letterSpacing: 2),
            decoration: _field(L('Friend\'s code')),
          ),
          if (!backend.isRegistered) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 30,
              textCapitalization: TextCapitalization.words,
              style: GoogleFonts.inter(color: Colors.white, fontSize: 16),
              decoration: _field(L('Your name')),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.accentRed)),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _busy ? null : _join,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryPeach,
              foregroundColor: AppTheme.primaryPeachText,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            ),
            child: _busy
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryPeachText))
                : Text(L('Join battle'), style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}
