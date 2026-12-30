import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/oms/models/oms_nc_item.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/oms/tabs/oms_dashboard_tab.dart';
import 'package:riqma_pro/tabs/home_tab.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';
import 'package:riqma_pro/widgets/renom_loading_indicator.dart';

void main() {
  setUp(() {
    CanonicalSchema.clearMasterCacheForTesting();
  });

  tearDown(() {
    CanonicalSchema.clearMasterCacheForTesting();
  });

  test('HomeTab.getAuditDate parses Timestamp, ISO String, int epoch, and invalid values safely', () {
    final now = DateTime(2026, 6, 15, 10, 30);

    expect(
      HomeTab.getAuditDate({'timestamp': Timestamp.fromDate(now)}),
      now,
    );
    expect(
      HomeTab.getAuditDate({'timestamp': '2026-06-15T10:30:00.000'}),
      now,
    );
    expect(
      HomeTab.getAuditDate({'actual_date_maintenance': now.millisecondsSinceEpoch}),
      now,
    );
    expect(
      HomeTab.getAuditDate({'actual_date_of_maintenance': '2026-06-15'}),
      DateTime(2026, 6, 15),
    );
    expect(
      HomeTab.getAuditDate({'timestamp': {'bad': true}, 'created_at': 'not-a-date'}),
      isNull,
    );
  });

  test('CanonicalSchema siteIdsForState/siteNamesForState and OmsUserProfile.resolveMasterLabels work accurately', () async {
    final fakeDb = FakeFirebaseFirestore();
    await fakeDb.collection('states').doc('st_mp').set({
      'state_name': 'Madhya Pradesh',
    });
    await fakeDb.collection('states').doc('st_gj').set({
      'state_name': 'Gujarat',
    });
    await fakeDb.collection('sites').doc('site_dws').set({
      'site_name': 'Dewas Site',
      'state_id': 'st_mp',
    });
    await fakeDb.collection('sites').doc('site_rtm').set({
      'site_name': 'Ratlam Site',
      'state_name': 'madhya pradesh',
    });
    await fakeDb.collection('sites').doc('site_kch').set({
      'site_name': 'Kutch Site',
      'state_id': 'st_gj',
    });

    await CanonicalSchema.preloadMasterLookups(
      firestore: fakeDb,
      forceRefresh: true,
    );

    expect(
      CanonicalSchema.siteIdsForState(stateId: 'st_mp').toSet(),
      equals({'site_dws', 'site_rtm'}),
    );
    expect(
      CanonicalSchema.siteNamesForState(stateName: 'madhya pradesh').toSet(),
      equals({'Dewas Site', 'Ratlam Site'}),
    );
    expect(
      CanonicalSchema.siteNamesForState(stateId: 'st_gj'),
      equals(['Kutch Site']),
    );

    const unresolved = OmsUserProfile(
      uid: 'u1',
      name: 'Ravi',
      email: 'ravi@renom.com',
      employeeId: 'E1',
      role: OmsUserRole.siteEngineer,
      roleDisplay: 'Site Engineer (L1)',
      teamType: 'site_oms',
      assignedState: '',
      assignedStateId: 'st_mp',
      assignedSites: <String>[],
      assignedSiteIds: <String>['site_dws'],
    );
    final resolved = unresolved.resolveMasterLabels();
    expect(resolved.assignedState, 'Madhya Pradesh');
    expect(resolved.assignedSites, equals(['Dewas Site']));

    CanonicalSchema.clearMasterCacheForTesting();
    expect(CanonicalSchema.siteIdsForState(stateId: 'st_mp'), isEmpty);
  });

  test('OmsNcRepository isolates malformed docs without breaking feed stream', () async {
    final fakeDb = FakeFirebaseFirestore();
    await fakeDb.collection('audit_submissions').doc('good_1').set({
      'status': 'approved',
      'state': 'Madhya Pradesh',
      'site': 'Dewas',
      'turbine': 'WTG-01',
      'timestamp': '2026-07-01T00:00:00.000Z',
      'audit_data': {
        't1': {
          'status': 'Not OK',
          'severity': 'CF',
          'observation': 'Valid finding',
        },
        't_bad': 'not_a_map',
      },
    });
    await fakeDb.collection('audit_submissions').doc('weird_1').set({
      'status': 'approved',
      'state': 'Madhya Pradesh',
      'site': 'Dewas',
      'turbine_id': 12345,
      'timestamp': 1751328000000,
      'audit_data': {
        't2': {
          'status': 'Not OK',
          'severity': 99,
          'observation': 'Numeric fields finding',
          'workflow_history': 'not_a_list',
        },
      },
    });
    await fakeDb.collection('ncs').doc('hist_ok').set({
      'is_historical_import': true,
      'state': 'Madhya Pradesh',
      'site': 'Dewas',
      'turbine': 'WTG-02',
      'status': 'open',
      'severity': 'MCF',
      'observation': 'Legacy finding',
    });

    final repo = OmsNcRepository.withFirestore(fakeDb);
    const manager = OmsUserProfile(
      uid: 'mgr-1',
      name: 'Manager',
      email: 'mgr@renom.com',
      employeeId: 'M1',
      role: OmsUserRole.manager,
      roleDisplay: 'Quality Manager',
      teamType: 'management',
      assignedState: '',
      assignedSites: <String>[],
    );

    final feed = await repo.watchNcFeed(manager).first;
    expect(feed.items.length, 3);
    expect(feed.items.any((e) => e.observation == 'Valid finding'), isTrue);
    expect(
      feed.items.any((e) => e.observation == 'Numeric fields finding'),
      isTrue,
    );
    expect(feed.items.any((e) => e.observation == 'Legacy finding'), isTrue);
  });

  testWidgets('CustomPainters render cleanly at zero and normal sizes without crashing', (tester) async {
    const profile = OmsUserProfile(
      uid: 'eng-1',
      name: 'Engineer',
      email: 'eng@renom.com',
      employeeId: 'E1',
      role: OmsUserRole.siteEngineer,
      roleDisplay: 'Site Engineer (L1)',
      teamType: 'site_oms',
      assignedState: 'MP',
      assignedSites: <String>['Dewas'],
    );
    final feed = OmsNcFeedSnapshot(
      items: [
        OmsNcItem.fromTaskMap(
          auditId: 'a1',
          taskKey: 't1',
          auditDoc: {'site': 'Dewas', 'turbine': 'WTG-1'},
          taskMap: {
            'status': 'Not OK',
            'severity': 'CF',
            'observation': 'Check bolt',
          },
        ),
      ],
      approvedAuditDocs: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const SizedBox(width: 0, height: 0, child: RenomLoadingIndicator(size: 0)),
              const RenomLoadingIndicator(size: 36),
              Expanded(
                child: OmsDashboardTab(
                  userProfile: profile,
                  feed: feed,
                  onNavigateToQueue: (_) {},
                  onOpenTurbineNcs: (_, _) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(OmsDashboardTab), findsOneWidget);
  });
}
