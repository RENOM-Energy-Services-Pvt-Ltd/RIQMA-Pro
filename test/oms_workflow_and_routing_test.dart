import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/core/auth/user_session_provider.dart';
import 'package:riqma_pro/oms/models/oms_nc_item.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/oms/tabs/oms_nc_queue_tab.dart';
import 'package:riqma_pro/oms/tabs/oms_score_tab.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';

const _phoneSize = Size(412, 915);

OmsNcItem _makeItem({
  required String auditId,
  required String taskKey,
  required String state,
  required String site,
  required String turbine,
  required String severity,
  required NcWorkflowStage stage,
  String returnedByRole = '',
  DateTime? closureDate,
}) {
  return OmsNcItem(
    auditId: auditId,
    taskKey: taskKey,
    state: state,
    site: site,
    turbine: turbine,
    turbineModel: 'G97',
    turbineMake: 'Gamesa',
    customerName: 'Acme',
    financialYear: '2026-27',
    auditDate: DateTime(2026, 12, 1),
    auditorId: 'ravi_old_uid',
    auditorName: 'Ravi (Former)',
    overallScore: 13.0,
    workmanScore: 14.0,
    overallCompliance: 86.7,
    workmanCompliance: 93.3,
    checkpoint: 'Check blade bolt',
    checkpointHtml: '',
    mainCategory: 'Blade',
    subCategory: 'Fasteners',
    referenceName: 'OEM Manual',
    severity: severity,
    observation: 'Loose bolt observed',
    auditPhotos: const <String>[],
    stage: stage,
    closureRemark: 'Fixed',
    rootCause: 'Workmanship',
    closurePhotos: const <String>[],
    isMaterialRelated: false,
    piStatus: '',
    piNumber: '',
    assignedEngineerId: 'eng-1',
    assignedEngineerName: 'Eng One',
    engineerSubmittedBy: 'Eng One',
    engineerSubmittedAt: DateTime(2026, 12, 5),
    inchargeReviewedBy: '',
    inchargeReviewedAt: null,
    inchargeRemark: '',
    auditorVerifiedBy: '',
    auditorVerifiedAt: null,
    auditorRemark: '',
    managerApprovedBy: '',
    managerApprovedAt: null,
    managerRemark: '',
    returnReason: returnedByRole.isNotEmpty ? 'Retake photo' : '',
    returnedByName: returnedByRole,
    returnedByRole: returnedByRole,
    returnedAt: returnedByRole.isNotEmpty ? DateTime(2026, 12, 6) : null,
    closureDate: closureDate,
    workflowHistory: const <NcWorkflowHistoryEntry>[],
  );
}

void main() {
  test('tryParseRole resolves OMS strictly and never silently defaults to auditor', () {
    expect(
      UserSessionProvider.tryParseRole(firestoreRole: 'site_engineer'),
      AppUserRole.siteEngineer,
    );
    expect(
      UserSessionProvider.tryParseRole(
        firestoreRole: 'auditor',
        teamType: 'site_oms',
        roleDisplay: 'Site Incharge (L2)',
      ),
      AppUserRole.siteIncharge,
    );
    expect(
      UserSessionProvider.tryParseRole(
        firestoreRole: '',
        teamType: 'site_oms',
      ),
      AppUserRole.siteEngineer,
    );
    expect(
      UserSessionProvider.tryParseRole(
        roleDisplay: 'Site Engineer (L1)',
      ),
      AppUserRole.siteEngineer,
    );
    expect(
      UserSessionProvider.tryParseRole(
        firestoreRole: 'manager',
      ),
      AppUserRole.manager,
    );
    // Unresolved role MUST return null (never silent auditor fallback)
    expect(
      UserSessionProvider.tryParseRole(
        firestoreRole: '',
        renomRole: '',
        renomRawRole: '',
        teamType: '',
        roleDisplay: '',
      ),
      isNull,
    );
  });

  test('reviewByAuditor self-closes Aobs/MCF and forwards CF to Manager', () async {
    final fakeDb = FakeFirebaseFirestore();
    final repo = OmsNcRepository.withFirestore(fakeDb);
    const auditor = OmsUserProfile(
      uid: 'aud-active-mp',
      name: 'Active MP Auditor',
      email: 'mp@renom.com',
      employeeId: 'A200',
      role: OmsUserRole.auditor,
      roleDisplay: 'Quality Auditor',
      teamType: 'auditor',
      assignedState: 'Madhya Pradesh',
      assignedStateId: 'st-mp',
      assignedSites: <String>[],
    );

    await fakeDb.collection('audit_submissions').doc('a1').set({
      'status': 'approved',
      'state': 'Madhya Pradesh',
      'state_id': 'st-mp',
      'site': 'Ghatiya',
      'site_id': 'site-ghatiya',
      'turbine': 'WTG-01',
      'auditor_id': 'ravi_old_uid',
      'audit_data': {
        't_mcf': {
          'status': 'Not OK',
          'severity': 'MCF',
          'closure_workflow_stage': 'pending_auditor',
          'observation': 'MCF issue',
        },
        't_aobs': {
          'status': 'Not OK',
          'severity': 'Aobs',
          'closure_workflow_stage': 'pending_auditor',
          'observation': 'Aobs issue',
        },
        't_cf': {
          'status': 'Not OK',
          'severity': 'CF',
          'closure_workflow_stage': 'pending_auditor',
          'observation': 'CF issue',
        },
      },
    });

    final docData = (await fakeDb.collection('audit_submissions').doc('a1').get()).data()!;
    final auditData = docData['audit_data'] as Map<String, dynamic>;

    final mcfItem = OmsNcItem.fromTaskMap(
      auditId: 'a1',
      taskKey: 't_mcf',
      auditDoc: docData,
      taskMap: auditData['t_mcf'] as Map<String, dynamic>,
    );
    final aobsItem = OmsNcItem.fromTaskMap(
      auditId: 'a1',
      taskKey: 't_aobs',
      auditDoc: docData,
      taskMap: auditData['t_aobs'] as Map<String, dynamic>,
    );
    final cfItem = OmsNcItem.fromTaskMap(
      auditId: 'a1',
      taskKey: 't_cf',
      auditDoc: docData,
      taskMap: auditData['t_cf'] as Map<String, dynamic>,
    );

    await repo.reviewByAuditor(
      item: mcfItem,
      actor: auditor,
      approve: true,
      remark: 'Verified MCF',
    );
    await repo.reviewByAuditor(
      item: aobsItem,
      actor: auditor,
      approve: true,
      remark: 'Verified Aobs',
    );
    await repo.reviewByAuditor(
      item: cfItem,
      actor: auditor,
      approve: true,
      remark: 'Verified CF',
    );

    final updated = (await fakeDb.collection('audit_submissions').doc('a1').get()).data()!;
    final tasks = updated['audit_data'] as Map<String, dynamic>;

    expect((tasks['t_mcf'] as Map)['closure_workflow_stage'], 'closed_approved');
    expect((tasks['t_mcf'] as Map)['is_closed'], isTrue);
    expect((tasks['t_mcf'] as Map)['closure_date'], isNotNull);

    expect((tasks['t_aobs'] as Map)['closure_workflow_stage'], 'closed_approved');
    expect((tasks['t_aobs'] as Map)['is_closed'], isTrue);

    expect((tasks['t_cf'] as Map)['closure_workflow_stage'], 'pending_manager');
    expect((tasks['t_cf'] as Map)['is_closed'], isNot(true));
  });

  test('watchNcFeed merges historical ncs using site-to-state mapping for active MP auditor', () async {
    CanonicalSchema.registerSiteStateMappingForTest(
      siteId: 'site-dewas',
      siteName: 'Dewas',
      stateId: 'st-mp',
      stateName: 'Madhya Pradesh',
    );

    final fakeDb = FakeFirebaseFirestore();
    final repo = OmsNcRepository.withFirestore(fakeDb);
    await fakeDb.collection('ncs').doc('hist-nc-1').set({
      'is_historical_import': true,
      'source': 'legacy_excel_import',
      'site': 'Dewas',
      'site_id': 'site-dewas',
      // Deliberately missing state / state_id to verify site -> state fallback!
      'turbine': 'WTG-DEW-07',
      'severity': 'MCF',
      'status': 'open',
      'observation': 'Historical Excel NC',
      'auditor_id': 'ravi_old_uid',
      'audit_date': Timestamp.fromDate(DateTime(2025, 8, 10)),
    });

    const activeMpAuditor = OmsUserProfile(
      uid: 'aud-new-mp',
      name: 'New MP Auditor',
      email: 'newmp@renom.com',
      employeeId: 'A201',
      role: OmsUserRole.auditor,
      roleDisplay: 'Quality Auditor',
      teamType: 'auditor',
      assignedState: 'Madhya Pradesh',
      assignedStateId: 'st-mp',
      assignedSites: <String>[],
    );

    final feed = await repo.watchNcFeed(activeMpAuditor).first;
    expect(feed.items.any((i) => i.ncDocId == 'hist-nc-1'), isTrue);
  });

  testWidgets('OmsNcQueueTab resets rework filter on tab switch and shows State -> Site -> Turbine for Manager', (tester) async {
    tester.view.physicalSize = _phoneSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final items = <OmsNcItem>[
      _makeItem(
        auditId: 'a1',
        taskKey: 't1',
        state: 'Madhya Pradesh',
        site: 'Ghatiya',
        turbine: 'WTG-GHA-01',
        severity: 'CF',
        stage: NcWorkflowStage.pendingManager,
      ),
      _makeItem(
        auditId: 'a1',
        taskKey: 't2',
        state: 'Madhya Pradesh',
        site: 'Ghatiya',
        turbine: 'WTG-GHA-01',
        severity: 'MCF',
        stage: NcWorkflowStage.reworkEngineer,
        returnedByRole: 'Auditor',
      ),
      _makeItem(
        auditId: 'a2',
        taskKey: 't3',
        state: 'Gujarat',
        site: 'Bhuj',
        turbine: 'WTG-BHJ-02',
        severity: 'CF',
        stage: NcWorkflowStage.reworkEngineer,
        returnedByRole: 'Manager',
      ),
      _makeItem(
        auditId: 'a3',
        taskKey: 't4',
        state: 'Madhya Pradesh',
        site: 'Dewas',
        turbine: 'WTG-DEW-03',
        severity: 'Aobs',
        stage: NcWorkflowStage.closedApproved,
        closureDate: DateTime(2026, 12, 20),
      ),
    ];

    const managerProfile = OmsUserProfile(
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

    final feed = OmsNcFeedSnapshot(items: items, approvedAuditDocs: const []);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OmsNcQueueTab(
            userProfile: managerProfile,
            feed: feed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Level 1: State card for Madhya Pradesh
    expect(find.text('Madhya Pradesh'), findsOneWidget);
    await tester.tap(find.text('Madhya Pradesh'));
    await tester.pumpAndSettle();

    // Level 2: Site card for Ghatiya
    expect(find.text('Ghatiya'), findsOneWidget);
    await tester.tap(find.text('Ghatiya'));
    await tester.pumpAndSettle();

    // Level 3: Turbine card
    expect(find.text('WTG-GHA-01 (Ghatiya)'), findsOneWidget);

    // Manager Returned tab MUST hide Auditor-returned NC (only Gujarat Manager-returned shows!)
    await tester.tap(find.text('Returned'));
    await tester.pumpAndSettle();
    expect(find.text('Gujarat'), findsOneWidget);
    expect(find.text('Madhya Pradesh'), findsNothing);

    // Approved tab displays Closure Date when drilled into Dewas -> WTG-DEW-03
    await tester.tap(find.text('Approved'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Madhya Pradesh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dewas'));
    await tester.pumpAndSettle();
    expect(find.text('Closed: 20 Dec 2026'), findsOneWidget);
  });

  testWidgets('OmsScoreTab omits Avg Days Close, On-Time, and First-Time Pass row', (tester) async {
    tester.view.physicalSize = _phoneSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const profile = OmsUserProfile(
      uid: 'eng-1',
      name: 'Eng',
      email: 'eng@renom.com',
      employeeId: 'E1',
      role: OmsUserRole.siteEngineer,
      roleDisplay: 'Site Engineer',
      teamType: 'site_oms',
      assignedState: 'Madhya Pradesh',
      assignedSites: <String>['Ghatiya'],
    );
    final feed = OmsNcFeedSnapshot(
      items: <OmsNcItem>[
        _makeItem(
          auditId: 'a1',
          taskKey: 't1',
          state: 'Madhya Pradesh',
          site: 'Ghatiya',
          turbine: 'WTG-GHA-01',
          severity: 'MCF',
          stage: NcWorkflowStage.closedApproved,
          closureDate: DateTime(2026, 12, 10),
        ),
      ],
      approvedAuditDocs: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OmsScoreTab(userProfile: profile, feed: feed),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('On-Time (<=15d)'), findsNothing);
    expect(find.text('Avg Days Close'), findsNothing);
    expect(find.text('First-Time Pass'), findsNothing);
  });

  test('watchNcFeed handles rapid concurrent audit and ncs updates without ConcurrentModificationError', () async {
    final fakeDb = FakeFirebaseFirestore();
    final repo = OmsNcRepository.withFirestore(fakeDb);
    const manager = OmsUserProfile(
      uid: 'mgr-conc',
      name: 'Manager',
      email: 'mgr@renom.com',
      employeeId: 'M2',
      role: OmsUserRole.manager,
      roleDisplay: 'Quality Manager',
      teamType: 'management',
      assignedState: '',
      assignedSites: <String>[],
    );

    final emissions = <OmsNcFeedSnapshot>[];
    final errors = <Object>[];
    final sub = repo.watchNcFeed(manager).listen(
      emissions.add,
      onError: errors.add,
    );

    for (var i = 0; i < 8; i++) {
      await fakeDb.collection('audit_submissions').doc('a_$i').set({
        'status': 'approved',
        'state': 'Madhya Pradesh',
        'site': 'Dewas',
        'turbine': 'WTG-$i',
        'audit_data': {
          't_$i': {
            'status': 'Not OK',
            'severity': 'MCF',
            'observation': 'Issue $i',
          },
        },
      });
      await fakeDb.collection('ncs').doc('hist_$i').set({
        'is_historical_import': true,
        'state': 'Madhya Pradesh',
        'site': 'Dewas',
        'turbine': 'WTG-H$i',
        'severity': 'Aobs',
        'status': 'open',
        'observation': 'Hist $i',
      });
    }

    await Future<void>.delayed(const Duration(milliseconds: 250));
    await sub.cancel();

    expect(errors, isEmpty);
    expect(emissions, isNotEmpty);
    expect(emissions.last.items.length, 16);
  });
}
