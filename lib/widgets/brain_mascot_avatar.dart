import 'package:flutter/material.dart';

/// Moods of our own peach brain mascot.
/// happy / okay / tired / panic follow the day's reel count.
/// waving, lock and sad are kept so older screens keep working.
enum BrainMood { happy, okay, tired, panic, waving, lock, sad }

/// Picks the mood from today's count and limit:
/// under 40% happy, under 70% okay, under 100% tired, at/over the limit panic.
BrainMood moodForCount(int count, int limit) {
  if (limit <= 0) return BrainMood.happy;
  final f = count / limit;
  if (f >= 1.0) return BrainMood.panic;
  if (f >= 0.7) return BrainMood.tired;
  if (f >= 0.4) return BrainMood.okay;
  return BrainMood.happy;
}

class BrainMascotAvatar extends StatefulWidget {
  final double size;
  final BrainMood mood;
  final bool animate;
  final bool? isTired;

  const BrainMascotAvatar({
    super.key,
    this.size = 140,
    this.mood = BrainMood.happy,
    this.animate = true,
    this.isTired,
  });

  @override
  State<BrainMascotAvatar> createState() => _BrainMascotAvatarState();
}

class _BrainMascotAvatarState extends State<BrainMascotAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final Animation<double> _bounce = Tween<double>(begin: 0, end: -6).animate(
    CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  BrainMood get _mood {
    if (widget.isTired == true) return BrainMood.tired;
    switch (widget.mood) {
      case BrainMood.waving:
        return BrainMood.happy;
      case BrainMood.lock:
        return BrainMood.okay;
      case BrainMood.sad:
        return BrainMood.panic;
      default:
        return widget.mood;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mascot = SizedBox(
      width: widget.size,
      height: widget.size * 0.84,
      child: CustomPaint(painter: BrainMascotPainter(_mood)),
    );
    final framed = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Center(child: mascot),
    );
    if (!widget.animate) return framed;
    return AnimatedBuilder(
      animation: _bounce,
      builder: (context, child) => Transform.translate(offset: Offset(0, _bounce.value), child: child),
      child: framed,
    );
  }
}

/// Small mascot with no frame/animation, for pills and list rows.
class MiniMascot extends StatelessWidget {
  final double size;
  final BrainMood mood;
  const MiniMascot({super.key, this.size = 28, this.mood = BrainMood.happy});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size * 0.84,
        child: CustomPaint(painter: BrainMascotPainter(mood)),
      );
}

/// Draws the mascot in a 100 x 84 design box scaled to the canvas.
class BrainMascotPainter extends CustomPainter {
  final BrainMood mood;
  BrainMascotPainter(this.mood);

  static const _body = Color(0xFFF7B79B);
  static const _outline = Color(0xFFC9714F);
  static const _fold = Color(0xFFD98A68);
  static const _ink = Color(0xFF2B1608);
  static const _cheek = Color(0xFFEE8C7A);
  static const _drop = Color(0xFF9FD3F0);

  @override
  void paint(Canvas canvas, Size size) {
    final s = (size.width / 100) < (size.height / 84) ? size.width / 100 : size.height / 84;
    canvas.save();
    canvas.translate((size.width - 100 * s) / 2, (size.height - 84 * s) / 2);
    canvas.scale(s);

    final body = Path()
      ..moveTo(22, 70)
      ..cubicTo(6, 68, 4, 48, 14, 42)
      ..cubicTo(6, 30, 16, 14, 30, 18)
      ..cubicTo(34, 6, 52, 4, 58, 14)
      ..cubicTo(68, 6, 86, 12, 84, 28)
      ..cubicTo(98, 32, 98, 54, 86, 60)
      ..cubicTo(88, 74, 72, 80, 62, 74)
      ..cubicTo(56, 82, 36, 82, 30, 74)
      ..cubicTo(27, 72, 24, 71, 22, 70)
      ..close();
    canvas.drawPath(body, Paint()..color = _body);
    canvas.drawPath(
      body,
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );

    final fold = Paint()
      ..color = _fold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(Path()..moveTo(50, 16)..cubicTo(46, 26, 54, 30, 50, 40), fold);
    canvas.drawPath(Path()..moveTo(28, 30)..cubicTo(34, 32, 34, 38, 30, 42), fold);
    canvas.drawPath(Path()..moveTo(74, 30)..cubicTo(68, 32, 68, 38, 72, 42), fold);

    final ink = Paint()..color = _ink;
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final white = Paint()..color = Colors.white;

    void drop(double x, double y) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(x + 4, y + 6, x, y + 8)
          ..quadraticBezierTo(x - 4, y + 6, x, y)
          ..close(),
        Paint()..color = _drop,
      );
    }

    switch (mood) {
      case BrainMood.okay:
        canvas.drawCircle(const Offset(38, 50), 5, ink);
        canvas.drawCircle(const Offset(62, 50), 5, ink);
        canvas.drawCircle(const Offset(40, 48), 1.6, white);
        canvas.drawCircle(const Offset(64, 48), 1.6, white);
        canvas.drawLine(const Offset(43, 63), const Offset(57, 63), line);
        break;
      case BrainMood.tired:
        canvas.drawLine(const Offset(32, 50), const Offset(44, 50), line);
        canvas.drawLine(const Offset(56, 50), const Offset(68, 50), line);
        final brow = Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(Path()..moveTo(33, 47)..quadraticBezierTo(38, 43, 43, 46), brow);
        canvas.drawPath(Path()..moveTo(57, 46)..quadraticBezierTo(62, 43, 67, 47), brow);
        canvas.drawOval(Rect.fromCenter(center: const Offset(50, 63), width: 8, height: 6), ink);
        drop(80, 22);
        break;
      case BrainMood.panic:
        final eyeRim = Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        for (final x in [38.0, 62.0]) {
          canvas.drawCircle(Offset(x, 50), 7, white);
          canvas.drawCircle(Offset(x, 50), 7, eyeRim);
          canvas.drawCircle(Offset(x, 51), 3, ink);
        }
        canvas.drawPath(
          Path()
            ..moveTo(40, 66)
            ..quadraticBezierTo(45, 61, 50, 66)
            ..quadraticBezierTo(55, 71, 60, 66),
          line,
        );
        drop(14, 26);
        drop(86, 26);
        break;
      default: // happy
        canvas.drawCircle(const Offset(38, 50), 5, ink);
        canvas.drawCircle(const Offset(62, 50), 5, ink);
        canvas.drawCircle(const Offset(40, 48), 1.6, white);
        canvas.drawCircle(const Offset(64, 48), 1.6, white);
        canvas.drawOval(Rect.fromCenter(center: const Offset(29, 60), width: 10, height: 6), Paint()..color = _cheek);
        canvas.drawOval(Rect.fromCenter(center: const Offset(71, 60), width: 10, height: 6), Paint()..color = _cheek);
        canvas.drawPath(Path()..moveTo(42, 60)..quadraticBezierTo(50, 68, 58, 60), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BrainMascotPainter old) => old.mood != mood;
}
