import 'package:flutter_test/flutter_test.dart';
import 'package:brainpal/main.dart';

void main() {
  testWidgets('BrainPal app launches correctly', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const BrainPalApp());
    // Verify app launches with BRAINPAL text visible
    expect(find.text('BRAINPAL'), findsOneWidget);
  });
}
