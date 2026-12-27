import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/screens/oms_dashboard_screen.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';

OmsUserProfile _testProfile() {
  return const OmsUserProfile(
    uid: 'eng-1',
    name: 'Ghatiya Site',
    email: 'ghatiya@renom.com',
    employeeId: 'E101',
    role: OmsUserRole.siteEngineer,
    roleDisplay: 'Site Engineer (L1)',
    teamType: 'site_oms',
    assignedState: 'Madhya Pradesh',
    assignedStateId: 'state-mp',
    assignedSites: ['Ghatiya'],
    assignedSiteIds: ['site-ghatiya'],
  );
}

Future<FakeFirebaseFirestore> _seedFakeDb() async {
  final fakeDb = FakeFirebaseFirestore();
  await fakeDb.collection('audit_submissions').doc('audit-1').set({
    'status': 'approved',
    'admin_status': 'approved',
    'state': 'Madhya Pradesh',
    'state_id': 'state-mp',
    'site': 'Ghatiya',
    'site_id': 'site-ghatiya',
    'turbine': 'WTG-GHA-01',
    'timestamp': DateTime.now().subtract(const Duration(days: 2)),
    'overall_score': 12.0,
    'workman_score': 13.0,
    'overall_compliance': 80.0,
    'workman_compliance': 86.7,
    'audit_data': {
      'task_1': {
        'status': 'Not OK',
        'severity': 'CF',
        'observation': 'Loose cable gland in nacelle',
        'main_category': 'Nacelle',
        'sub_category': 'Electrical',
        'closure_workflow_stage': 'open',
      },
    },
  });
  return fakeDb;
}

void main() {
  testWidgets(
    'OmsDashboardScreen switches to QMS Tools and back without blank screen',
    (tester) async {
      final fakeDb = await _seedFakeDb();
      final repo = OmsNcRepository.withFirestore(fakeDb);
      final profile = _testProfile();
      final feedStream = repo.watchNcFeed(profile);

      await tester.pumpWidget(
        MaterialApp(
          home: OmsDashboardScreen(
            userProfile: profile,
            feedStreamOverride: feedStream,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Verify initial Dashboard renders real KPIs
      expect(find.text('Open NCs'), findsAtLeastNWidgets(1));
      expect(find.text('Turbine NC Progress'), findsOneWidget);
      expect(find.text('1 Turbines'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -400));
      await tester.pump();
      expect(find.text('WTG-GHA-01'), findsOneWidget);

      // Switch to QMS Tools tab
      await tester.tap(find.text('QMS Tools'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Coming Soon'), findsOneWidget);

      // Switch back to Dashboard tab -> must render real content, never blank
      await tester.tap(find.text('Dashboard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Open NCs'), findsAtLeastNWidgets(1));
      expect(find.text('WTG-GHA-01'), findsOneWidget);

      // Switch to NC Closure tab
      await tester.tap(find.text('NC Closure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Open NC'), findsOneWidget);

      // Switch back to QMS Tools then to Score
      await tester.tap(find.text('QMS Tools'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Coming Soon'), findsOneWidget);

      await tester.tap(find.text('Score'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Quality Score'), findsOneWidget);
    },
  );

  test(
    'OmsNcRepository.watchNcFeed returns replayable broadcast stream',
    () async {
      final fakeDb = await _seedFakeDb();
      final repo = OmsNcRepository.withFirestore(fakeDb);
      final profile = _testProfile();

      final stream = repo.watchNcFeed(profile);
      final first = await stream.first;
      expect(first.items.length, 1);

      // Re-listening to the exact same stream must never throw
      final second = await stream.first;
      expect(second.items.length, 1);
      expect(second.items.first.turbine, 'WTG-GHA-01');
    },
  );
}
