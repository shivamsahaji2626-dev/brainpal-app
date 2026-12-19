import 'package:flutter/widgets.dart';

/// Draws the whole app smaller (or bigger) by [scale], like Android's "Display size":
/// the app is laid out on a screen 1/scale as big, then shrunk to fit. Touches, the
/// keyboard and the system bars still line up, because the screen size and the
/// paddings are scaled the same way.
class UiScale extends StatelessWidget {
  final double scale;
  final Widget child;
  const UiScale({super.key, required this.scale, required this.child});

  @override
  Widget build(BuildContext context) {
    if (scale == 1.0 || scale <= 0) return child;
    final mq = MediaQuery.of(context);
    final size = Size(mq.size.width / scale, mq.size.height / scale);
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: MediaQuery(
            data: mq.copyWith(
              size: size,
              padding: mq.padding / scale,
              viewPadding: mq.viewPadding / scale,
              viewInsets: mq.viewInsets / scale,
              systemGestureInsets: mq.systemGestureInsets / scale,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
