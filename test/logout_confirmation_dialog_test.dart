import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/widgets/logout_confirmation_dialog.dart';

void main() {
  testWidgets(
    'LogoutConfirmationDialog displays user details and resolves Cancel/Log Out',
    (tester) async {
      bool? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await LogoutConfirmationDialog.show(
                    context,
                    userName: 'Ankit Sharma',
                    roleLabel: 'MANAGER',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Log Out'), findsNWidgets(2));
      expect(find.text('Ankit Sharma'), findsOneWidget);
      expect(find.text('MANAGER'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Log Out'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    },
  );
}
