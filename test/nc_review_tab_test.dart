import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/screens/oms_review_queue_screen.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/widgets/flipkart_bottom_nav_bar.dart';

const _phoneSize = Size(412, 915);
const _navBarInset = 48.0;
const _statusBarInset = 28.0;

Widget _withAndroidNavBar(Widget child) {
  return MediaQuery(
    data: const MediaQueryData(
      size: _phoneSize,
      padding: EdgeInsets.only(top: _statusBarInset, bottom: _navBarInset),
      viewPadding: EdgeInsets.only(top: _statusBarInset, bottom: _navBarInset),
    ),
    child: MaterialApp(home: child),
  );
}

Future<FakeFirebaseFirestore> _seedFakeFirestore({
  required String stage,
}) async {
  final fakeDb = FakeFirebaseFirestore();
  await fakeDb.collection('audit_submissions').doc('audit-nc-1').set({
    'status': 'approved',
    'admin_status': 'approved',
    'state': 'Madhya Pradesh',
    'state_id': 'state-mp',
    'site': 'Ghatiya',
    'site_id': 'site-ghatiya',
    'turbine': 'WTG-GHA-01',
    'timestamp': DateTime.now().subtract(const Duration(days: 1)),
    'overall_score': 13.0,
    'workman_score': 14.0,
    'overall_compliance': 86.7,
    'workman_compliance': 93.3,
    'audit_data': {
      'task_1': {
        'status': 'Not OK',
        'severity': 'MCF',
        'observation': 'Missing bolt cap',
        'main_category': 'Tower',
        'sub_category': 'Mechanical',
        'closure_workflow_stage': stage,
      },
    },
  });
  return fakeDb;
}

void main() {
  testWidgets(
    'FlipkartBottomNavBar displays badge count, caps at 99+, hides at 0, and clears nav bar',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Widget buildShell(int badgeCount) {
        return _withAndroidNavBar(
          Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: FloatingNavDock(
              canvasColor: Colors.white,
              child: FlipkartBottomNavBar(
                currentIndex: 2,
                onTap: (_) {},
                items: [
                  const FlipkartNavItem(
                    icon: Icons.dashboard_outlined,
                    label: 'Dashboard',
                  ),
                  const FlipkartNavItem(
                    icon: Icons.verified_user_outlined,
                    label: 'Audit',
                  ),
                  FlipkartNavItem(
                    icon: Icons.rate_review_outlined,
                    activeIcon: Icons.rate_review_rounded,
                    label: 'Review',
                    badgeCount: badgeCount,
                  ),
                  const FlipkartNavItem(
                    icon: Icons.calendar_month_outlined,
                    label: 'Planning',
                  ),
                ],
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildShell(5));
      await tester.pump();
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      final navRect = tester.getRect(find.byType(FlipkartBottomNavBar));
      expect(
        navRect.bottom,
        lessThanOrEqualTo(_phoneSize.height - _navBarInset - 10),
      );

      await tester.pumpWidget(buildShell(120));
      await tester.pump();
      expect(find.text('99+'), findsOneWidget);

      await tester.pumpWidget(buildShell(0));
      await tester.pump();
      expect(find.text('99+'), findsNothing);
      expect(find.text('0'), findsNothing);
    },
  );

  testWidgets(
    'OmsReviewQueueScreen embedded auditor mode renders without AppBar and switches segments',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeDb = await _seedFakeFirestore(stage: 'pending_auditor');
      final repo = OmsNcRepository.withFirestore(fakeDb);
      const profile = OmsUserProfile(
        uid: 'aud-1',
        name: 'Field Auditor',
        email: 'auditor@renom.com',
        employeeId: 'A101',
        role: OmsUserRole.auditor,
        roleDisplay: 'Quality Auditor',
        teamType: 'auditor',
        assignedState: 'Madhya Pradesh',
        assignedStateId: 'state-mp',
        assignedSites: [],
      );

      await tester.pumpWidget(
        _withAndroidNavBar(
          Scaffold(
            body: OmsReviewQueueScreen(
              userProfile: profile,
              embedded: true,
              feedStreamOverride: repo.watchNcFeed(profile),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Pending Verify'), findsOneWidget);
      expect(find.text('Returned'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('WTG-GHA-01 (Ghatiya)'), findsOneWidget);

      await tester.tap(find.text('Returned'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No NCs in This Queue'), findsOneWidget);

      await tester.tap(find.text('Pending Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('WTG-GHA-01 (Ghatiya)'), findsOneWidget);
    },
  );

  testWidgets(
    'OmsReviewQueueScreen embedded manager mode switches across NC Queue, OMS Dashboard, and Scorecard',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeDb = await _seedFakeFirestore(stage: 'pending_manager');
      final repo = OmsNcRepository.withFirestore(fakeDb);
      const profile = OmsUserProfile(
        uid: 'mgr-1',
        name: 'Quality Manager',
        email: 'manager@renom.com',
        employeeId: 'M101',
        role: OmsUserRole.manager,
        roleDisplay: 'Quality Manager',
        teamType: 'management',
        assignedState: '',
        assignedSites: [],
      );

      await tester.pumpWidget(
        _withAndroidNavBar(
          Scaffold(
            body: OmsReviewQueueScreen(
              userProfile: profile,
              embedded: true,
              feedStreamOverride: repo.watchNcFeed(profile),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('NC Queue'), findsOneWidget);
      expect(find.text('OMS Dashboard'), findsOneWidget);
      expect(find.text('Scorecard'), findsOneWidget);
      expect(find.text('Madhya Pradesh'), findsOneWidget);
      await tester.tap(find.text('Madhya Pradesh'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Ghatiya'), findsOneWidget);
      await tester.tap(find.text('Ghatiya'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('WTG-GHA-01 (Ghatiya)'), findsOneWidget);

      await tester.tap(find.text('OMS Dashboard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Open NCs'), findsAtLeastNWidgets(1));

      await tester.ensureVisible(find.text('Scorecard'));
      await tester.pump();
      await tester.tap(find.text('Scorecard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Site Quality Summary'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'OmsReviewQueueScreen standalone mode renders Scaffold with Auditor NC Verification AppBar',
    (tester) async {
      final fakeDb = await _seedFakeFirestore(stage: 'pending_auditor');
      final repo = OmsNcRepository.withFirestore(fakeDb);
      const profile = OmsUserProfile(
        uid: 'aud-2',
        name: 'Field Auditor',
        email: 'auditor2@renom.com',
        employeeId: 'A102',
        role: OmsUserRole.auditor,
        roleDisplay: 'Quality Auditor',
        teamType: 'auditor',
        assignedState: 'Madhya Pradesh',
        assignedStateId: 'state-mp',
        assignedSites: [],
      );

      await tester.pumpWidget(
        _withAndroidNavBar(
          OmsReviewQueueScreen(
            userProfile: profile,
            feedStreamOverride: repo.watchNcFeed(profile),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Auditor NC Verification'), findsOneWidget);
    },
  );
}
