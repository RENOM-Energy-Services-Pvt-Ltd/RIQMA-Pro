import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/screens/oms_dashboard_screen.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/screens/audit_details_screen.dart';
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

void main() {
  testWidgets(
    'FloatingNavDock and Scaffold FAB clear Android 3-button navigation bar',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _withAndroidNavBar(
          Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () {},
              icon: const Icon(Icons.add_task),
              label: const Text('Unplanned Audit'),
            ),
            bottomNavigationBar: FloatingNavDock(
              canvasColor: Colors.white,
              child: FlipkartBottomNavBar(
                currentIndex: 1,
                onTap: (_) {},
                items: const [
                  FlipkartNavItem(
                    icon: Icons.dashboard_outlined,
                    label: 'Dashboard',
                  ),
                  FlipkartNavItem(
                    icon: Icons.verified_user_outlined,
                    label: 'Audit',
                  ),
                  FlipkartNavItem(
                    icon: Icons.fact_check_outlined,
                    label: 'NC Review',
                    badgeCount: 3,
                  ),
                  FlipkartNavItem(
                    icon: Icons.calendar_month_outlined,
                    label: 'Planning',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final navRect = tester.getRect(find.byType(FlipkartBottomNavBar));
      final fabRect = tester.getRect(find.byType(FloatingActionButton));

      expect(navRect.bottom, lessThanOrEqualTo(_phoneSize.height - _navBarInset - 10));
      expect(fabRect.bottom, lessThanOrEqualTo(navRect.top - 12));
    },
  );

  testWidgets(
    'PhotoViewerScreen bottom indicator clears Android 3-button navigation bar',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _withAndroidNavBar(
          const PhotoViewerScreen(
            photos: ['/nonexistent/a.jpg', '/nonexistent/b.jpg'],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pump();

      final indicatorRow = find.descendant(
        of: find.byType(SafeArea),
        matching: find.byType(Row),
      );
      expect(indicatorRow, findsAtLeastNWidgets(1));
      final rowBottom = tester.getBottomLeft(indicatorRow.last).dy;
      expect(rowBottom, lessThanOrEqualTo(_phoneSize.height - _navBarInset));
    },
  );

  testWidgets(
    'OmsDashboardScreen keeps FloatingNavDock above Android 3-button navigation bar',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeDb = FakeFirebaseFirestore();
      await fakeDb.collection('audit_submissions').doc('audit-1').set({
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
            'closure_workflow_stage': 'open',
          },
        },
      });

      const profile = OmsUserProfile(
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
      final repo = OmsNcRepository.withFirestore(fakeDb);

      await tester.pumpWidget(
        _withAndroidNavBar(
          OmsDashboardScreen(
            userProfile: profile,
            feedStreamOverride: repo.watchNcFeed(profile),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final navRect = tester.getRect(find.byType(FlipkartBottomNavBar));
      expect(navRect.bottom, lessThanOrEqualTo(_phoneSize.height - _navBarInset - 10));

      await tester.tap(find.text('QMS Tools'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Coming Soon'), findsOneWidget);

      await tester.tap(find.text('Dashboard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Open NCs'), findsAtLeastNWidgets(1));
    },
  );
}
