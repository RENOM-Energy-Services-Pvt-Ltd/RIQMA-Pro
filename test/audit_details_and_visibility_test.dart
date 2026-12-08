import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/screens/audit_details_screen.dart';

void main() {
  testWidgets(
    'AuditDetailsScreen shows NC observation without checkpoint or NC ID pill',
    (WidgetTester tester) async {
      final auditData = <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'question': 'Check yaw brake hydraulic pressure gauge',
          'observation': 'Hydraulic pressure gauge glass is cracked',
          'sub_category_name': 'Yaw System',
          'nc_unique_id': 'NC-WTG01-1226-01-R01-M01-T001',
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: AuditDetailsScreen(
            auditData: auditData,
            siteName: 'Site Alpha',
            turbineName: 'WTG-01',
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text('Hydraulic pressure gauge glass is cracked'),
        findsOneWidget,
      );
      expect(
        find.text('Check yaw brake hydraulic pressure gauge'),
        findsNothing,
      );
      expect(
        find.text('NC-WTG01-1226-01-R01-M01-T001'),
        findsNothing,
      );
    },
  );
}
