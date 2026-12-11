import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class CustomSpeechBubble extends StatelessWidget {
  final String text;

  const CustomSpeechBubble({
    super.key,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BubblePainter(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        constraints: const BoxConstraints(minWidth: 200, maxWidth: 260),
        child: Text(
          text,
          style: GoogleFonts.inter(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    const radius = 24.0;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      const Radius.circular(radius),
    );

    // Draw main bubble body
    canvas.drawRRect(rrect, paint);

    // Draw triangle pointer on the left pointing towards mascot
    final path = Path()
      ..moveTo(0, size.height * 0.45)
      ..lineTo(-12, size.height * 0.55)
      ..lineTo(0, size.height * 0.65)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
