import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:riqma_pro/providers/app_settings_provider.dart';
import 'package:riqma_pro/screens/audit_task_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'TaskPageItem hides Root Cause and NC Category UI and never writes their keys even with legacy answer data',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeDb = FakeFirebaseFirestore();
      final modelRef = fakeDb.collection('turbine_models').doc('m1');
      final recordedUpdates = <String, dynamic>{};

      await tester.pumpWidget(
        ChangeNotifierProvider<AppSettingsProvider>(
          create: (_) => AppSettingsProvider(),
          child: MaterialApp(
            home: Scaffold(
              body: TaskPageItem(
                taskId: 'task_1',
                taskData: const {
                  'question': 'Check hub bolt torque',
                  'description': 'Inspect torque markings',
                },
                referenceName: 'OEM Manual',
                initialAnswer: const {
                  'status': 'Not OK',
                  'severity': 'MCF',
                  'closure_remark': 'Tightened bolt',
                  'root_cause': 'Legacy RC',
                  'root_cause_id': 'rc_1',
                  'nc_category': 'Legacy NC Cat',
                  'nc_category_id': 'nc_1',
                },
                onAnswerChanged: (key, value, {bool shouldSetState = true}) {
                  recordedUpdates[key] = value;
                },
                onCapturePhoto: () {},
                onRemovePhoto: (_) {},
                turbineModelRef: modelRef,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Root Cause'), findsNothing);
      expect(find.text('Select Root Cause'), findsNothing);
      expect(find.text('NC Category'), findsNothing);
      expect(find.text('Select NC Category (Optional)'), findsNothing);
      expect(find.text('None / Select later'), findsNothing);

      final closureField = find.widgetWithText(TextField, 'How was it fixed?');
      expect(closureField, findsOneWidget);
      await tester.ensureVisible(closureField);
      await tester.pump();
      await tester.enterText(closureField, 'Re-torqued bolt to spec');
      await tester.pump();

      expect(recordedUpdates['closure_remark'], 'Re-torqued bolt to spec');
      expect(recordedUpdates.containsKey('root_cause'), isFalse);
      expect(recordedUpdates.containsKey('root_cause_id'), isFalse);
      expect(recordedUpdates.containsKey('nc_category'), isFalse);
      expect(recordedUpdates.containsKey('nc_category_id'), isFalse);
    },
  );
}
