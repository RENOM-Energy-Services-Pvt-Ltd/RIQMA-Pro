import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/screens/review/auditor_audit_review_list_screen.dart';
import 'package:riqma_pro/screens/review/auditor_review_hub_screen.dart';
import 'package:riqma_pro/services/audit_self_review_service.dart';

const _phoneSize = Size(412, 915);

const _testProfile = OmsUserProfile(
  uid: 'aud-1',
  name: 'Field Auditor',
  email: 'auditor@renom.com',
  employeeId: 'A101',
  role: OmsUserRole.auditor,
  roleDisplay: 'Quality Auditor',
  teamType: 'auditor',
  assignedState: 'Madhya Pradesh',
  assignedStateId: 'state-mp',
  assignedSites: <String>[],
);

AuditSelfReviewConfigs _sampleConfigs() {
  return AuditSelfReviewConfigs(
    ncCategories: const <Map<String, dynamic>>[
      {'id': 'cat_1', 'name': 'Workmanship'},
    ],
    rootCauses: const <Map<String, dynamic>>[
      {'id': 'rc_1', 'label': 'Lack of Skill'},
      {'id': 'rc_mat', 'label': 'Material Shortage', 'is_material': true},
    ],
    materialStatuses: const <Map<String, dynamic>>[
      {'id': 'ms_ok', 'label': 'Not Required', 'requires_pi_number': false},
      {'id': 'ms_pi', 'label': 'PI Raised', 'requires_pi_number': true},
    ],
    references: const <Map<String, dynamic>>[
      {'id': 'ref_1', 'name': 'OEM Manual'},
    ],
    rulesConfig: SubmissionRulesConfig.defaults(),
  );
}

Map<String, dynamic> _completeAuditDoc({
  String status = 'pending_self_review',
  List<Map<String, dynamic>>? masterRemarks,
}) {
  return <String, dynamic>{
    'status': status,
    'state_name': 'Madhya Pradesh',
    'site_name': 'Ghatiya',
    'site': 'Ghatiya',
    'turbine': 'WTG-GHA-01',
    'turbine_id': 'WTG-GHA-01',
    'auditor_id': 'aud-1',
    'turbine_make': 'Gamesa',
    'wtg_rating': '2 MW',
    'customer_name': 'Acme Wind',
    'commissioning_date': Timestamp.fromDate(DateTime(2020, 1, 10)),
    'date_of_take_over': Timestamp.fromDate(DateTime(2021, 1, 10)),
    'plan_date_of_maintenance': Timestamp.fromDate(DateTime(2026, 12, 1)),
    'actual_date_of_maintenance': Timestamp.fromDate(DateTime(2026, 12, 5)),
    'audit_date': Timestamp.fromDate(DateTime(2026, 12, 10)),
    'timestamp': Timestamp.fromDate(DateTime(2026, 12, 10)),
    'maintenance_type': 'Electrical Maintenance Yearly',
    'maintenance_type_id': 'EYPM',
    'assessment_stage': 'After Maintenance',
    'assessment_stage_id': 'STAGE_AFTER',
    'pm_team_leader': 'Mr. Rajesh',
    'pm_team_members': <String>['Mr. Sunil'],
    'master_remarks': ?masterRemarks,
    'audit_data': <String, dynamic>{
      'task_1': <String, dynamic>{
        'checkpoint': 'Check hub bolt torque',
        'status': 'Not OK',
        'severity': 'MCF',
        'observation': 'Loose bolt cap',
        'nc_category': 'Workmanship',
        'nc_category_id': 'cat_1',
        'action_plan': 'Re-torque to spec',
        'root_cause': 'Lack of Skill',
        'root_cause_id': 'rc_1',
        'target_date': Timestamp.fromDate(DateTime(2026, 12, 20)),
        'material_status': 'Not Required',
        'material_status_id': 'ms_ok',
        'reference_id': 'ref_1',
        'reference_name': 'OEM Manual',
        'photos': <String>['https://example.com/obs1.jpg'],
      },
    },
  };
}

void main() {
  test('validateSubmission flags missing fields and passes complete doc', () {
    final configs = _sampleConfigs();

    // Missing metadata + task details
    final incomplete = AuditSelfReviewService.validateSubmission(
      auditDoc: <String, dynamic>{
        'status': 'pending_self_review',
        'audit_data': <String, dynamic>{
          'task_1': <String, dynamic>{
            'checkpoint': 'Check bolt',
            'status': 'Not OK',
          },
        },
      },
      configs: configs,
    );
    expect(incomplete.isComplete, isFalse);
    expect(
      incomplete.missingDetails.any((m) => m.metadataField == 'WTG Rating'),
      isTrue,
    );
    expect(
      incomplete.missingDetails.any((m) => m.fieldKey == AuditReviewTaskFieldKey.ncCategory),
      isTrue,
    );
    expect(
      incomplete.missingDetails.any((m) => m.fieldKey == AuditReviewTaskFieldKey.actionPlan),
      isTrue,
    );
    expect(
      incomplete.missingDetails.any((m) => m.fieldKey == AuditReviewTaskFieldKey.photos),
      isTrue,
    );

    // Complete doc passes
    final complete = AuditSelfReviewService.validateSubmission(
      auditDoc: _completeAuditDoc(),
      configs: configs,
    );
    expect(complete.isComplete, isTrue);
    expect(complete.readyNcTasks, 1);
    expect(complete.totalNcTasks, 1);

    // Valid closure during audit exempts action_plan and target_date
    final cdaDoc = _completeAuditDoc();
    ((cdaDoc['audit_data'] as Map<String, dynamic>)['task_1']
        as Map<String, dynamic>)
      ..remove('action_plan')
      ..remove('target_date')
      ..['closed_during_audit'] = true
      ..['closure_remark'] = 'Fixed on site'
      ..['closure_photos'] = <String>['https://example.com/close1.jpg'];
    final cdaReport = AuditSelfReviewService.validateSubmission(
      auditDoc: cdaDoc,
      configs: configs,
    );
    expect(cdaReport.isComplete, isTrue);
  });

  test('saveDraft preserves status and submitToManager matches portal workflow', () async {
    final fakeDb = FakeFirebaseFirestore();
    final service = AuditSelfReviewService.withFirestore(fakeDb);
    final docData = _completeAuditDoc();
    await fakeDb.collection('audit_submissions').doc('audit-1').set(docData);

    // 1. saveDraft must NOT change status
    final draftCopy = AuditSelfReviewService.deepCopyDoc(docData);
    draftCopy['wtg_rating'] = '2.1 MW';
    await service.saveDraft(
      documentId: 'audit-1',
      localAuditData: draftCopy,
    );
    final afterDraft =
        (await fakeDb.collection('audit_submissions').doc('audit-1').get()).data()!;
    expect(afterDraft['status'], 'pending_self_review');
    expect(afterDraft['wtg_rating'], '2.1 MW');

    // 2. submitToManager transitions pending_self_review -> pending, adds remark & notification
    final next1 = await service.submitToManager(
      documentId: 'audit-1',
      localAuditData: draftCopy,
      remark: 'All details verified',
      actorName: 'Field Auditor',
    );
    expect(next1, 'pending');
    final afterSubmit =
        (await fakeDb.collection('audit_submissions').doc('audit-1').get()).data()!;
    expect(afterSubmit['status'], 'pending');
    expect(afterSubmit['manager_remark_seen'], isFalse);
    expect((afterSubmit['master_remarks'] as List).length, 1);

    // No premature ncs docs created
    final ncsSnap = await fakeDb.collection('ncs').get();
    expect(ncsSnap.docs, isEmpty);

    // Notification created for manager
    final notifSnap = await fakeDb.collection('notifications').get();
    expect(notifSnap.docs.length, 1);
    expect(notifSnap.docs.first.data()['type'], 'audit_submission');
    expect(notifSnap.docs.first.data()['target_role'], 'manager');

    // 3. Resubmit from correction -> pending_2
    final correctionDoc = _completeAuditDoc(
      status: 'correction',
      masterRemarks: <Map<String, dynamic>>[
        {
          'authorRole': 'manager',
          'remark': 'Clarify observation',
          'authorName': 'Manager',
        },
      ],
    );
    await fakeDb.collection('audit_submissions').doc('audit-2').set(correctionDoc);
    final next2 = await service.submitToManager(
      documentId: 'audit-2',
      localAuditData: correctionDoc,
      remark: 'Updated observation',
      actorName: 'Field Auditor',
    );
    expect(next2, 'pending_2');
  });

  testWidgets(
    'AuditorReviewHubScreen displays NC Review and Audit Review options with badges and navigates cleanly',
    (tester) async {
      tester.view.physicalSize = _phoneSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeDb = FakeFirebaseFirestore();
      await fakeDb
          .collection('audit_submissions')
          .doc('audit-pending-1')
          .set(_completeAuditDoc());
      final ncRepo = OmsNcRepository.withFirestore(fakeDb);
      final reviewService = AuditSelfReviewService.withFirestore(fakeDb);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuditorReviewHubScreen(
              userProfile: _testProfile,
              pendingNcCount: 4,
              pendingAuditCount: 2,
              ncFeedStreamOverride: ncRepo.watchNcFeed(_testProfile),
              auditSubmissionsStreamOverride:
                  reviewService.watchAuditorSubmissions(auditorId: 'aud-1'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Review Center'), findsOneWidget);
      expect(find.text('NC Review'), findsOneWidget);
      expect(find.text('Audit Review'), findsOneWidget);
      expect(find.text('4 Pending Verify'), findsOneWidget);
      expect(find.text('2 Action Needed'), findsOneWidget);

      // Tap Audit Review -> opens AuditorAuditReviewListScreen
      await tester.tap(find.text('Open Audit Review'));
      await tester.pumpAndSettle();

      expect(find.byType(AuditorAuditReviewListScreen), findsOneWidget);
      expect(find.text('Action Needed'), findsOneWidget);
      expect(find.text('Under Review'), findsOneWidget);
      expect(find.text('All My Audits'), findsOneWidget);
      expect(find.text('WTG-GHA-01 • Ghatiya'), findsOneWidget);
    },
  );
}
