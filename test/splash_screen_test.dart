import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/screens/splash_screen.dart';

void main() {
  testWidgets('WindFarmSplash shows Renom logo directly without text or card', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WindFarmSplash(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('RiQMA Pro'), findsNothing);
    expect(find.text('Wind Quality & Asset Assurance'), findsNothing);

    // Advance past the 3.5s splash minimum timer so no pending timers remain.
    await tester.pump(const Duration(seconds: 4));
  });
}
