import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/native_bridge_service.dart';
import '../services/auto_tr.dart';

enum ChallengeType { nfc, walk, jump, flip, forehead, thumb, scroll }

class ChallengeInfo {
  final ChallengeType type;
  final String emoji;
  final String title;
  final String subtitle;
  final int target;
  final String unit;
  const ChallengeInfo(this.type, this.emoji, this.title, this.subtitle, this.target, this.unit);
}

const kChallenges = [
  ChallengeInfo(ChallengeType.nfc, '💳', 'Tap a card', 'Tap any NFC / contactless card', 1, 'tap'),
  ChallengeInfo(ChallengeType.walk, '🚶', 'Walk', 'Get up and walk it off', 30, 'steps'),
  ChallengeInfo(ChallengeType.jump, '🦘', 'Jump', 'Get those feet off the ground', 15, 'jumps'),
  ChallengeInfo(ChallengeType.flip, '📱', 'Phone Flip Down', 'Keep your phone face down', 30, 'sec'),
  ChallengeInfo(ChallengeType.forehead, '🧘', 'Forehead Scan', 'Hold your phone on your forehead', 30, 'sec'),
  ChallengeInfo(ChallengeType.thumb, '👍', 'Thumb Detox', 'Press both thumbs on the screen', 30, 'sec'),
  ChallengeInfo(ChallengeType.scroll, '📜', 'Boring Scroll', 'Scroll through boring cards', 30, 'scrolls'),
];

/// Opened from the lock screen ("Unlock with a challenge"), or with [turnOffMode]
/// when the user wants to turn a lock OFF while it is active (returns true on success).
class ChallengeScreen extends StatefulWidget {
  final bool turnOffMode;
  const ChallengeScreen({super.key, this.turnOffMode = false});

  @override
  State<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends State<ChallengeScreen> {
  final storage = StorageService.instance;

  @override
  void initState() {
    super.initState();
    storage.syncWithNative();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: Text(widget.turnOffMode ? L('Turn off lock') : L('Unlock reels'),
            style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      ),
      body: SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: storage.strictMode,
          builder: (context, strict, _) {
            if (strict) {
              return _centerMessage(
                '🛡️',
                L('Strict mode is on'),
                L('No challenges in strict mode. Reels open when the timer ends.\nYou can turn strict mode off in Reel Locks when no lock is running.'),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Text(widget.turnOffMode ? L('To turn off, complete a challenge') : L('Choose a challenge to unlock'),
                    style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                const SizedBox(height: 6),
                if (!widget.turnOffMode) ...[
                  Text(L('How many reels do you want to watch?'),
                      style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<int>(
                    valueListenable: storage.challengeUnlockReels,
                    builder: (context, n, _) => Wrap(
                      spacing: 8,
                      children: [3, 5, 10, 15].map((v) {
                        final sel = v == n;
                        return ChoiceChip(
                          label: Text('$v reels'),
                          selected: sel,
                          onSelected: (_) => storage.setChallengeUnlockReels(v),
                          selectedColor: AppTheme.primaryPeach,
                          backgroundColor: AppTheme.surface,
                          labelStyle: GoogleFonts.inter(
                              fontWeight: FontWeight.w700, color: sel ? AppTheme.primaryPeachText : Colors.white),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(L('A running cooldown or quick lock ends completely.'),
                      style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textSubtle)),
                ],
                const SizedBox(height: 18),
                ...kChallenges.map((c) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: GestureDetector(
                        onTap: () async {
                          final ok = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ChallengeRunScreen(info: c, turnOffMode: widget.turnOffMode)),
                          );
                          if (ok == true && widget.turnOffMode && context.mounted) Navigator.pop(context, true);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppTheme.surfaceBorder),
                          ),
                          child: Row(
                            children: [
                              Text(c.emoji, style: const TextStyle(fontSize: 34)),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(L(c.title),
                                        style: GoogleFonts.inter(
                                            fontSize: 17, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
                                    const SizedBox(height: 2),
                                    Text(c.type == ChallengeType.nfc ? L(c.subtitle) : '${c.target} ${L(c.unit)} · ${L(c.subtitle)}',
                                        style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textGrey)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: AppTheme.textGrey),
                            ],
                          ),
                        ),
                      ),
                    )),
              ],
            );
          },
        ),
      ),
    );
  }
}

Widget _centerMessage(String emoji, String title, String body) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 64)),
          const SizedBox(height: 16),
          Text(title,
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
          const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
        ],
      ),
    ),
  );
}

/// Runs one challenge. Motion challenges use the accelerometer (no permission needed).
class ChallengeRunScreen extends StatefulWidget {
  final ChallengeInfo info;
  final bool turnOffMode;
  const ChallengeRunScreen({super.key, required this.info, this.turnOffMode = false});

  @override
  State<ChallengeRunScreen> createState() => _ChallengeRunScreenState();
}

class _ChallengeRunScreenState extends State<ChallengeRunScreen> with WidgetsBindingObserver {
  StreamSubscription<AccelerometerEvent>? _sub;
  Timer? _timer;

  double _progress = 0;
  bool _done = false;
  bool _active = false; // flip/forehead: right position; thumb: two fingers down
  String? _hint;

  // Step / jump detection
  double _baseline = 9.8;
  bool _aboveThreshold = false;
  DateTime _lastStep = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLow = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastJump = DateTime.fromMillisecondsSinceEpoch(0);

  // Thumb detox
  final Set<int> _pointers = {};

  // NFC
  bool _nfcSupported = true;
  bool _nfcEnabled = true;
  bool _showCardHelp = false;

  // Scroll
  final PageController _page = PageController();

  ChallengeType get _type => widget.info.type;
  bool get _isHold => _type == ChallengeType.flip || _type == ChallengeType.forehead || _type == ChallengeType.thumb;

  @override
  void initState() {
    super.initState();
    if (_type == ChallengeType.walk ||
        _type == ChallengeType.jump ||
        _type == ChallengeType.flip ||
        _type == ChallengeType.forehead) {
      _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        _onAccel,
        onError: (_) {
          if (mounted) setState(() => _hint = L('Motion sensor not available on this phone. Try another challenge.'));
        },
      );
    }
    if (_isHold) {
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tickHold());
    }
    if (_type == ChallengeType.nfc) {
      WidgetsBinding.instance.addObserver(this);
      _startNfc();
    }
  }

  bool _nfcListening = false;

  /// Coming back from NFC settings (or anywhere): check again and start reading.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _type == ChallengeType.nfc && !_done) _startNfc();
  }

  Future<void> _startNfc() async {
    final st = await NativeBridgeService.instance.nfcStatus();
    if (!mounted) return;
    setState(() {
      _nfcSupported = st['supported'] == true;
      _nfcEnabled = st['enabled'] == true;
    });
    if (_nfcSupported && _nfcEnabled) {
      if (!_nfcListening) {
        _nfcListening = true;
        NativeBridgeService.instance.nfcTag.addListener(_onNfcTag);
      }
      final ok = await NativeBridgeService.instance.startNfc();
      if (!ok && mounted) setState(() => _nfcEnabled = false);
    }
  }

  void _onNfcTag() {
    if (_done || !mounted) return;
    _add(1);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    _page.dispose();
    if (_type == ChallengeType.nfc) {
      WidgetsBinding.instance.removeObserver(this);
      NativeBridgeService.instance.nfcTag.removeListener(_onNfcTag);
      NativeBridgeService.instance.stopNfc();
    }
    super.dispose();
  }

  void _onAccel(AccelerometerEvent e) {
    if (_done) return;
    final now = DateTime.now();
    final m = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);

    switch (_type) {
      case ChallengeType.walk:
        _baseline = _baseline * 0.95 + m * 0.05;
        if (!_aboveThreshold && m > _baseline + 1.8) {
          _aboveThreshold = true;
          if (now.difference(_lastStep).inMilliseconds > 300) {
            _lastStep = now;
            _add(1);
          }
        } else if (_aboveThreshold && m < _baseline + 0.5) {
          _aboveThreshold = false;
        }
        break;
      case ChallengeType.jump:
        if (m < 4.5) _lastLow = now;
        if (m > 18 &&
            now.difference(_lastLow).inMilliseconds < 800 &&
            now.difference(_lastJump).inMilliseconds > 500) {
          _lastJump = now;
          _add(1);
        }
        break;
      case ChallengeType.flip:
        final faceDown = e.z < -8.0;
        if (faceDown != _active) setState(() => _active = faceDown);
        break;
      case ChallengeType.forehead:
        // Phone upright (top up), screen facing your face/forehead, held fairly still
        final upright = e.y > 7.0 && e.z.abs() < 5.0 && (m - 9.8).abs() < 2.5;
        if (upright != _active) setState(() => _active = upright);
        break;
      default:
        break;
    }
  }

  void _tickHold() {
    if (_done) return;
    if (_active) {
      _add(0.1);
      if (_hint != null) setState(() => _hint = null);
    } else if (_progress > 0) {
      final sec = _progress.floor();
      final msg = switch (_type) {
        ChallengeType.flip => Lf('Paused at {0} sec — flip the phone back down to continue', [sec]),
        ChallengeType.forehead => Lf('Paused at {0} sec — hold it back on your forehead to continue', [sec]),
        _ => Lf('Paused at {0} sec — keep both thumbs on the screen', [sec]),
      };
      if (_hint != msg) setState(() => _hint = msg);
    }
  }

  void _add(double amount) {
    if (_done) return;
    setState(() {
      _progress = math.min(widget.info.target.toDouble(), _progress + amount);
    });
    if (!_isHold) HapticFeedback.selectionClick();
    if (_progress >= widget.info.target) _complete();
  }

  Future<void> _complete() async {
    if (_done) return;
    setState(() => _done = true);
    _sub?.cancel();
    _timer?.cancel();
    HapticFeedback.heavyImpact();
    if (_type == ChallengeType.nfc) NativeBridgeService.instance.stopNfc();
    if (widget.turnOffMode) {
      if (mounted) Navigator.pop(context, true);
      return;
    }
    await NativeBridgeService.instance
        .grantChallengeUnlock(reels: StorageService.instance.challengeUnlockReels.value);
    await StorageService.instance.syncWithNative();
  }

  void _updateThumbs() {
    final holding = _pointers.length >= 2;
    if (holding != _active) setState(() => _active = holding);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    Widget body;
    if (_done) {
      body = _doneView();
    } else if (_type == ChallengeType.nfc) {
      body = _nfcView();
    } else if (_type == ChallengeType.scroll) {
      body = _scrollView();
    } else {
      body = _progressView(info);
    }

    final scaffold = Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: Text(L(info.title), style: GoogleFonts.outfit(fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
      ),
      body: SafeArea(child: body),
    );

    if (_type != ChallengeType.thumb || _done) return scaffold;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        _pointers.add(e.pointer);
        _updateThumbs();
      },
      onPointerUp: (e) {
        _pointers.remove(e.pointer);
        _updateThumbs();
      },
      onPointerCancel: (e) {
        _pointers.remove(e.pointer);
        _updateThumbs();
      },
      child: scaffold,
    );
  }

  Widget _progressView(ChallengeInfo info) {
    final fraction = (_progress / info.target).clamp(0.0, 1.0);
    final shown = _isHold ? _progress.floor() : _progress.toInt();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(info.emoji, style: const TextStyle(fontSize: 64)),
            const SizedBox(height: 12),
            Text(_instruction(info),
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.textWhite)),
            const SizedBox(height: 28),
            SizedBox(
              width: 180,
              height: 180,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 180,
                    height: 180,
                    child: CircularProgressIndicator(
                      value: fraction,
                      strokeWidth: 12,
                      backgroundColor: const Color(0xFF28251E),
                      valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryPeach),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$shown',
                          style: GoogleFonts.outfit(fontSize: 48, fontWeight: FontWeight.w900, color: AppTheme.textWhite)),
                      Text('/ ${info.target} ${info.unit}', style: GoogleFonts.inter(fontSize: 14, color: AppTheme.textGrey)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 44,
              child: Text(
                _hint ?? L(info.subtitle),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 14, color: _hint != null ? AppTheme.accentOrange : AppTheme.textGrey),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nfcView() {
    if (!_nfcSupported) {
      return _centerMessage('📵', L('No NFC on this phone'), L('Pick another challenge.'));
    }
    if (!_nfcEnabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📶', style: TextStyle(fontSize: 64)),
              const SizedBox(height: 12),
              Text(L('Enable NFC to use the Tap a card challenge'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 8),
              Text(L('This allows us to confirm whether you have tapped the card.'),
                  textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () async {
                  await NativeBridgeService.instance.openNfcSettings();
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryPeach, foregroundColor: AppTheme.primaryPeachText),
                child: Text(L('Enable')),
              ),
              TextButton(onPressed: _startNfc, child: Text(L('I turned it on'))),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(28),
      children: [
        const SizedBox(height: 20),
        const Center(child: Text('💳', style: TextStyle(fontSize: 72))),
        const SizedBox(height: 12),
        Text(L('Tap any card to\nwatch reels'),
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 8),
        Text(L('Hold a debit, credit, metro or office ID card to the back of your phone.'),
            textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.surfaceBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L('🔒 We never read your card details'),
                  style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 6),
              for (final line in [
                L('We never read card number or CVV'),
                L('We don\'t make any payment'),
                L('We only unlock your reels'),
              ])
                Text('• $line', style: GoogleFonts.inter(color: AppTheme.textGrey, fontSize: 13)),
            ],
          ),
        ),
        TextButton(
          onPressed: () => setState(() => _showCardHelp = !_showCardHelp),
          child: Text(L('What cards can I use?')),
        ),
        if (_showCardHelp)
          Text(L('Credit cards · Debit cards · Metro cards · Office ID cards · NFC tags & stickers'),
              textAlign: TextAlign.center, style: GoogleFonts.inter(color: AppTheme.textGrey)),
      ],
    );
  }

  Widget _scrollView() {
    final target = widget.info.target;
    final boring = [
      L('This card is intentionally boring.'),
      L('Nothing to see here.'),
      L('Still nothing. Keep going.'),
      L('Imagine this was a reel. Was it worth it?'),
      L('Your thumb is doing great.'),
      L('Almost as exciting as a spreadsheet.'),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Text(L('Scrolls left'), style: GoogleFonts.inter(color: AppTheme.textGrey)),
              const Spacer(),
              Text('${(target - _progress).toInt()}',
                  style: GoogleFonts.outfit(fontSize: 22, fontWeight: FontWeight.w900, color: AppTheme.cream)),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _page,
            scrollDirection: Axis.vertical,
            itemCount: target + 1,
            onPageChanged: (i) {
              if (i > _progress) _add(1);
            },
            itemBuilder: (context, i) => Container(
              margin: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.surfaceBorder),
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '#${i + 1}\n\n${boring[i % boring.length]}\n\nReelBreak',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textGrey),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _instruction(ChallengeInfo info) {
    switch (info.type) {
      case ChallengeType.walk:
        return Lf('Walk {0} steps\nto unlock', [info.target]);
      case ChallengeType.jump:
        return Lf('Jump {0} times\nto unlock', [info.target]);
      case ChallengeType.flip:
        return Lf('Keep your phone face\ndown for {0} sec', [info.target]);
      case ChallengeType.forehead:
        return Lf('Hold your phone on\nforehead for {0} sec', [info.target]);
      case ChallengeType.thumb:
        return Lf('Press both thumbs\non the screen for {0} sec', [info.target]);
      case ChallengeType.scroll:
        return Lf('Scroll {0} times\nto unlock', [info.target]);
      case ChallengeType.nfc:
        return L('Tap any card');
    }
  }

  Widget _doneView() {
    final n = StorageService.instance.challengeUnlockReels.value;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎉', style: TextStyle(fontSize: 72)),
            const SizedBox(height: 16),
            Text(L('Unlocked!'), style: GoogleFonts.outfit(fontSize: 30, fontWeight: FontWeight.w900, color: AppTheme.textWhite)),
            const SizedBox(height: 8),
            Text(Lf('You earned {0} more reels.\nUse them wisely 🧠', [n]),
                textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 15, color: AppTheme.textGrey)),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryPeach,
                  foregroundColor: AppTheme.primaryPeachText,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
                onPressed: () => SystemNavigator.pop(),
                child: Text(L('Back to reels'), style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
              child: Text(L('Done for now'), style: GoogleFonts.inter(color: AppTheme.textGrey, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper for settings screens: if a lock is running, turning it off needs a challenge.
/// Returns true if the change may go ahead.
Future<bool> confirmTurnOffWhileLocked(BuildContext context) async {
  final storage = StorageService.instance;
  await storage.syncWithNative();
  if (storage.lockState.value['locked'] != true) return true;
  if (!context.mounted) return false;
  if (storage.strictMode.value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L('Strict mode: wait for the timer to end before changing locks.'))),
    );
    return false;
  }
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => const ChallengeScreen(turnOffMode: true)),
  );
  return ok == true;
}
