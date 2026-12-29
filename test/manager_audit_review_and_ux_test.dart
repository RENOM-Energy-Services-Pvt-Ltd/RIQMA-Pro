import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/core/auth/user_session_provider.dart';
import 'package:riqma_pro/core/design/app_design_tokens.dart';
import 'package:riqma_pro/management/screens/manager_audit_review_screen.dart';
import 'package:riqma_pro/management/services/manager_audit_service.dart';
import 'package:riqma_pro/oms/models/oms_nc_item.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/screens/oms_nc_workspace_screen.dart';
import 'package:riqma_pro/oms/widgets/oms_electric_card.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';
import 'package:riqma_pro/widgets/renom_loading_indicator.dart';

OmsNcItem _makeNc({
  required String auditId,
  required String taskKey,
  required String checkpoint,
  NcWorkflowStage stage = NcWorkflowStage.open,
}) {
  return OmsNcItem(
    auditId: auditId,
    taskKey: taskKey,
    state: 'Madhya Pradesh',
    site: 'Ghatiya',
    turbine: 'WTG-01',
    turbineModel: 'G97',
    turbineMake: 'Gamesa',
    customerName: 'Acme',
    financialYear: '2026-27',
    auditDate: DateTime(2026, 12, 1),
    auditorId: 'aud-1',
    auditorName: 'Auditor One',
    overallScore: 13.0,
    workmanScore: 14.0,
    overallCompliance: 86.7,
    workmanCompliance: 93.3,
    checkpoint: checkpoint,
    checkpointHtml: '',
    mainCategory: 'Blade',
    subCategory: 'Fasteners',
    referenceName: 'OEM',
    severity: 'CF',
    observation: 'Bolt loose',
    auditPhotos: const <String>[],
    stage: stage,
    closureRemark: '',
    rootCause: 'Workmanship',
    closurePhotos: const <String>[],
    isMaterialRelated: false,
    piStatus: '',
    piNumber: '',
    assignedEngineerId: 'eng-1',
    assignedEngineerName: 'Eng One',
    engineerSubmittedBy: '',
    engineerSubmittedAt: null,
    inchargeReviewedBy: '',
    inchargeReviewedAt: null,
    inchargeRemark: '',
    auditorVerifiedBy: '',
    auditorVerifiedAt: null,
    auditorRemark: '',
    managerApprovedBy: '',
    managerApprovedAt: null,
    managerRemark: '',
    returnReason: '',
    returnedByName: '',
    returnedByRole: '',
    returnedAt: null,
    closureDate: null,
    workflowHistory: const <NcWorkflowHistoryEntry>[],
  );
}

void main() {
  test('sanitizeAuditDataForSave excludes NA/N/A when excludeNa is true', () {
    final raw = <String, dynamic>{
      't_ok': {'status': 'OK', 'question': 'Check 1'},
      't_not_ok': {
        'status': 'Not OK',
        'severity': 'CF',
        'question': 'Check 2',
      },
      't_na': {'status': 'NA', 'question': 'Check 3'},
      't_na_slash': {'status': 'N/A', 'question': 'Check 4'},
    };

    final saved = CanonicalSchema.sanitizeAuditDataForSave(raw, excludeNa: true);
    expect(saved.containsKey('t_ok'), isTrue);
    expect(saved.containsKey('t_not_ok'), isTrue);
    expect(saved.containsKey('t_na'), isFalse);
    expect(saved.containsKey('t_na_slash'), isFalse);

    final kept = CanonicalSchema.sanitizeAuditDataForSave(raw);
    expect(kept.containsKey('t_na'), isTrue);
  });

  testWidgets('Severity colors match CF=Red, MCF=Blue, Aobs=Black', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Builder(
          builder: (context) {
            final cf = AppDesignTokens.badgeColors(context, CleanBadgeTone.cf);
            final mcf =
                AppDesignTokens.badgeColors(context, CleanBadgeTone.mcf);
            final aobs =
                AppDesignTokens.badgeColors(context, CleanBadgeTone.aobs);
            expect(cf.fg, const Color(0xFFDC2626));
            expect(mcf.fg, const Color(0xFF1D4ED8));
            expect(aobs.fg, const Color(0xFF000000));
            return const Column(
              children: [
                OmsSeverityBadge(severity: 'CF'),
                OmsSeverityBadge(severity: 'MCF'),
                OmsSeverityBadge(severity: 'Aobs'),
              ],
            );
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.text('CF'), findsOneWidget);
    expect(find.text('MCF'), findsOneWidget);
    expect(find.text('Aobs'), findsOneWidget);
  });

  testWidgets('RenomLoadingOverlay shows immediately and closes after duration', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                RenomLoadingOverlay.showFor(
                  context,
                  message: 'Loading sub-categories...',
                  duration: const Duration(milliseconds: 250),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(find.byType(RenomLoadingIndicator), findsOneWidget);
    expect(find.text('Loading sub-categories...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(RenomLoadingIndicator), findsNothing);
  });

  testWidgets('OmsNcWorkspaceScreen shows Previous, Submit (not Submit Closure), and Next', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const eng = OmsUserProfile(
      uid: 'eng-1',
      name: 'Engineer One',
      email: 'eng@renom.com',
      employeeId: 'E1',
      role: OmsUserRole.siteEngineer,
      roleDisplay: 'Site Engineer',
      teamType: 'site_oms',
      assignedState: 'Madhya Pradesh',
      assignedSites: <String>['Ghatiya'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OmsNcWorkspaceScreen(
          userProfile: eng,
          items: <OmsNcItem>[
            _makeNc(auditId: 'a1', taskKey: 't1', checkpoint: 'First CP'),
            _makeNc(auditId: 'a1', taskKey: 't2', checkpoint: 'Second CP'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Previous'), findsOneWidget);
    expect(find.text('Submit'), findsOneWidget);
    expect(find.text('Submit Closure'), findsNothing);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('01/02'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('02/02'), findsOneWidget);

    await tester.tap(find.text('Previous'));
    await tester.pumpAndSettle();
    expect(find.text('01/02'), findsOneWidget);
  });

  testWidgets('ManagerAuditReviewScreen hides Total/OK/kW/OK-NA tasks, supports edits and IS toggle parity', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fakeDb = FakeFirebaseFirestore();
    await fakeDb.collection('app_config').doc('is_severity_config').set({
      'enabled': true,
      'rollout_mode': 'all',
    });
    await fakeDb.collection('audit_submissions').doc('aud1').set({
      'status': 'pending_manager_approval',
      'state': 'Madhya Pradesh',
      'site': 'Ghatiya',
      'turbine': 'WTG-01',
      'turbine_model': 'G97',
      'wtg_rating': '2000',
      'auditor_name': 'Ravi',
      'audit_date': Timestamp.fromDate(DateTime(2026, 12, 1)),
      'audit_data': {
        't_nc': {
          'status': 'Not OK',
          'severity': 'MCF',
          'question': 'Check yaw brake bolt',
          'main_category_name': 'Nacelle',
          'sub_category_name': 'Yaw',
          'observation': 'Loose yaw bolt found',
          'nc_category': 'Workmanship',
          'root_cause': 'Workmanship',
        },
        't_ok': {
          'status': 'OK',
          'question': 'OK checkpoint must stay hidden',
          'main_category_name': 'Nacelle',
        },
        't_na': {
          'status': 'NA',
          'question': 'NA checkpoint must stay hidden',
          'main_category_name': 'Nacelle',
        },
      },
    });
    await fakeDb.collection('ncs').doc('aud1_t_nc').set({
      'audit_id': 'aud1',
      'task_key': 't_nc',
      'status': 'open',
    });
    await fakeDb.collection('SQA RIQMA MIS').doc('aud1_t_nc').set({
      'audit_id': 'aud1',
      'task_key': 't_nc',
    });

    final docData =
        (await fakeDb.collection('audit_submissions').doc('aud1').get()).data()!;
    final item = AuditSubmissionItem.fromMap('aud1', docData);
    const manager = UserSession(
      uid: 'mgr-1',
      docId: 'mgr-1',
      email: 'mgr@renom.com',
      username: 'mgr1',
      name: 'Manager One',
      assignedState: 'All',
      role: AppUserRole.manager,
      workspaceMode: AppWorkspaceMode.management,
    );

    const options = MasterReviewOptions(
      ncCategories: [
        NcCategoryOption(id: 'nc-1', name: 'Workmanship', isWorkmanPenalty: true),
        NcCategoryOption(id: 'nc-2', name: 'Material', isWorkmanPenalty: false),
      ],
      rootCauses: [
        RootCauseOption(id: 'rc-1', label: 'Workmanship'),
        RootCauseOption(id: 'rc-2', label: 'Material Defect'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ManagerAuditReviewScreen(
          item: item,
          session: manager,
          firestoreOverride: fakeDb,
          canAccessIsSeverityOverride: true,
          masterOptionsOverride: options,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Total and OK pills must NOT appear
    expect(find.textContaining('Total '), findsNothing);
    expect(find.textContaining('OK '), findsNothing);

    // OK and NA tasks must NOT appear
    expect(find.text('OK checkpoint must stay hidden'), findsNothing);
    expect(find.text('NA checkpoint must stay hidden'), findsNothing);
    expect(find.text('Check yaw brake bolt'), findsOneWidget);

    // Expand metadata -> no hardcoded "kW" suffix
    await tester.tap(find.text('View audit metadata'));
    await tester.pumpAndSettle();
    expect(find.text('2000'), findsOneWidget);
    expect(find.text('2000 kW'), findsNothing);

    // Flag button text has "Correction" removed
    expect(find.text('Flag'), findsOneWidget);
    expect(find.text('Flag Correction'), findsNothing);

    // Verify IS button sits to the LEFT of Severity dropdown
    final isRect = tester.getRect(find.byKey(const ValueKey('is_btn_t_nc')));
    final sevRect = tester.getRect(find.byKey(const ValueKey('sev_dd_t_nc')));
    expect(isRect.right, lessThanOrEqualTo(sevRect.left));

    // Toggle IS and save with internal note -> writes exact fields across all 3 collections
    await tester.tap(find.byKey(const ValueKey('is_btn_t_nc')));
    await tester.pumpAndSettle();
    expect(find.text('Mark as IS'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Comment (Optional)'),
      'Critical safety escalation',
    );
    await tester.tap(find.text('Mark IS'));
    await tester.pumpAndSettle();

    final updatedAudit =
        (await fakeDb.collection('audit_submissions').doc('aud1').get()).data()!;
    final updatedTask =
        (updatedAudit['audit_data'] as Map)['t_nc'] as Map<String, dynamic>;
    expect(updatedTask['is_marked'], isTrue);
    expect(updatedTask['is_note'], 'Critical safety escalation');
    expect(updatedTask['is_marked_by'], 'Manager One');
    expect(updatedTask['is_marked_at'], isNotNull);

    final updatedNc =
        (await fakeDb.collection('ncs').doc('aud1_t_nc').get()).data()!;
    expect(updatedNc['is_marked'], isTrue);
    expect(updatedNc['is_note'], 'Critical safety escalation');
    expect(updatedNc['is_marked_by'], 'Manager One');

    final updatedMis =
        (await fakeDb.collection('SQA RIQMA MIS').doc('aud1_t_nc').get()).data()!;
    expect(updatedMis['is_marked'], isTrue);
    expect(updatedMis['is_note'], 'Critical safety escalation');
    expect(updatedMis['is_marked_by'], 'Manager One');

    // Change Severity from MCF to CF -> persists immediately
    await tester.tap(find.byKey(const ValueKey('sev_dd_t_nc')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CF').last);
    await tester.pumpAndSettle();

    final afterSev =
        (await fakeDb.collection('audit_submissions').doc('aud1').get()).data()!;
    expect(((afterSev['audit_data'] as Map)['t_nc'] as Map)['severity'], 'CF');

    // Edit observation -> flushes and persists to Firestore
    await tester.enterText(
      find.byKey(const ValueKey('obs_t_nc')),
      'Updated loose yaw bolt observation',
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    final afterObs =
        (await fakeDb.collection('audit_submissions').doc('aud1').get()).data()!;
    expect(
      ((afterObs['audit_data'] as Map)['t_nc'] as Map)['observation'],
      'Updated loose yaw bolt observation',
    );
  });
}
