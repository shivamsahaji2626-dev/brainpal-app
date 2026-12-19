import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/native_bridge_service.dart';
import '../services/auto_tr.dart';

const _appNames = {
  'instagram': 'Instagram Reels',
  'youtube': 'YouTube Shorts',
  'facebook': 'Facebook Reels',
  'snapchat': 'Snapchat Spotlight',
  'tiktok': 'TikTok',
};

/// Shows [card] in a dialog with a "Share" button that shares it as a PNG.
Future<void> showShareCardDialog(BuildContext context, Widget card, {String text = ''}) {
  final key = GlobalKey();
  return showDialog(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: FittedBox(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(width: 360, height: 640, child: card),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(L('Close'), style: GoogleFonts.inter(color: Colors.white70, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryPeach,
                  foregroundColor: AppTheme.primaryPeachText,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                ),
                onPressed: () async {
                  final ok = await _captureAndShare(key, text);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(L('Could not share the image.'))),
                    );
                  }
                },
                icon: const Icon(Icons.share_rounded),
                label: Text(L('Share'), style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

Future<bool> _captureAndShare(GlobalKey key, String text) async {
  try {
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return false;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return false;
    return NativeBridgeService.instance.shareImage(data.buffer.asUint8List(), text: text);
  } catch (_) {
    return false;
  }
}

/// "Today's bill" receipt: reels per app, total, "CERTIFIED BRAINROT, NO REFUNDS".
class ReelReceiptCard extends StatelessWidget {
  const ReelReceiptCard({super.key});

  @override
  Widget build(BuildContext context) {
    final storage = StorageService.instance;
    final now = storage.dayNow();
    final apps = storage.getAppCountsForDate(now);
    final total = storage.todayReelsCount.value;
    final seconds = storage.todaySecondsSpent.value;
    final mono = GoogleFonts.robotoMono(color: const Color(0xFF1B1B1B), fontSize: 15);
    final monoBold = GoogleFonts.robotoMono(color: const Color(0xFF1B1B1B), fontSize: 15, fontWeight: FontWeight.w800);
    final months = [L('Jan'), L('Feb'), L('Mar'), L('Apr'), L('May'), L('Jun'), L('Jul'), L('Aug'), L('Sep'), L('Oct'), L('Nov'), L('Dec')];

    Widget dashed() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('- ' * 22, maxLines: 1, overflow: TextOverflow.clip, style: mono.copyWith(color: Colors.black38)),
        );

    return Container(
      color: AppTheme.background,
      padding: const EdgeInsets.all(28),
      child: Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
          decoration: BoxDecoration(color: const Color(0xFFFFFBF2), borderRadius: BorderRadius.circular(6)),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('REELBREAK', textAlign: TextAlign.center, style: monoBold.copyWith(fontSize: 24, letterSpacing: 4)),
                  const SizedBox(height: 4),
                  Text(Lf('{0} {1} {2} · Today\'s bill', [now.day, months[now.month - 1], now.year]),
                      textAlign: TextAlign.center, style: mono.copyWith(fontSize: 12)),
                  dashed(),
                  if (apps.isEmpty)
                    Row(children: [Expanded(child: Text(L('Reels'), style: mono)), Text('$total', style: mono)]),
                  ...apps.entries.map((e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(child: Text(_appNames[e.key] ?? e.key, style: mono)),
                            Text('x${e.value}', style: mono),
                          ],
                        ),
                      )),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(child: Text(L('Time lost'), style: mono)),
                      Text(storage.formatDuration(seconds), style: mono),
                    ]),
                  ),
                  dashed(),
                  Row(children: [
                    Expanded(child: Text(L('TOTAL'), style: monoBold.copyWith(fontSize: 20))),
                    Text('$total reels', style: monoBold.copyWith(fontSize: 20)),
                  ]),
                  dashed(),
                  Text(L('NO REFUNDS.'), textAlign: TextAlign.center, style: monoBold),
                  const SizedBox(height: 6),
                  Text(L('Lock reels from tomorrow'), textAlign: TextAlign.center, style: mono.copyWith(fontSize: 12)),
                  const SizedBox(height: 10),
                  Text('|||| ||| | |||| || ||| | ||', textAlign: TextAlign.center, style: monoBold.copyWith(fontSize: 22)),
                ],
              ),
              Positioned(
                right: 0,
                top: 110,
                child: Transform.rotate(
                  angle: -0.35,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xCCD32F2F), width: 3),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(L('CERTIFIED\nBRAINROT'),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.robotoMono(
                            color: const Color(0xCCD32F2F), fontWeight: FontWeight.w900, fontSize: 14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "This week I scrolled …" story card.
class WeeklyStoryCard extends StatelessWidget {
  final WrappedData data;
  const WeeklyStoryCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final diff = data.total - data.lastWeekTotal;
    final maxDay = math.max(1, data.daily.fold<int>(0, math.max));
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2B1600), Color(0xFF0A0907)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('🧠 REELBREAK',
              style: GoogleFonts.fredoka(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.primaryPeach)),
          const Spacer(),
          Text(L('This week I scrolled'), style: GoogleFonts.inter(fontSize: 20, color: AppTheme.textGrey)),
          Text('${data.total}',
              style: GoogleFonts.outfit(fontSize: 96, fontWeight: FontWeight.w900, color: Colors.white, height: 1)),
          Text(Lf('reels ({0} min)', [data.seconds ~/ 60]), style: GoogleFonts.inter(fontSize: 18, color: AppTheme.textGrey)),
          const SizedBox(height: 12),
          if (data.lastWeekTotal > 0)
            Text(
              diff <= 0 ? Lf('▼ {0} fewer than last week', [-diff]) : Lf('▲ {0} more than last week', [diff]),
              style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: diff <= 0 ? AppTheme.accentGreen : AppTheme.accentRed),
            ),
          const SizedBox(height: 28),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(7, (i) {
                final h = 100.0 * data.daily[i] / maxDay;
                return Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: math.max(4.0, h),
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryPeach,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(days[i], style: GoogleFonts.inter(fontSize: 12, color: AppTheme.textGrey)),
                    ],
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 28),
          Text('${data.personalityEmoji} ${data.personality}',
              style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.cream)),
          const Spacer(),
          Center(
            child: Text(L('Beat my week? · ReelBreak'),
                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white70)),
          ),
        ],
      ),
    );
  }
}
