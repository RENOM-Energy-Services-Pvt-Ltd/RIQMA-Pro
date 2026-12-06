import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/core/auth/user_session_provider.dart';
import 'package:riqma_pro/oms/models/oms_nc_item.dart';
import 'package:riqma_pro/oms/models/oms_score_summary.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';

void main() {
  group('OmsUserProfile role & site parsing', () {
    test('parses Site Incharge (L2) Firestore document', () {
      final profile = OmsUserProfile.fromFirestoreMap({
        'uid': 'VBlMfmOXrfNkJ75NWp1wXlIUYYG2',
        'name': 'Mahesh Kaushik',
        'email': 'mahesh.k@renom.com',
        'employee_id': 'mahesh.k',
        'role': 'incharge',
        'role_display': 'Site Incharge (L2)',
        'team_type': 'site_oms',
        'assigned_site': 'Betul',
        'assigned_state': 'Madhya Pradesh',
      });

      expect(profile.isOmsUser, isTrue);
      expect(profile.isSiteIncharge, isTrue);
      expect(profile.isSiteEngineer, isFalse);
      expect(profile.roleDisplay, 'Site Incharge (L2)');
      expect(profile.assignedSites, ['Betul']);
      expect(profile.assignedState, 'Madhya Pradesh');
    });

    test('parses Site Engineer (L1) Firestore document', () {
      final profile = OmsUserProfile.fromFirestoreMap({
        'uid': 'wcyI1I3nSRhxxFN1311aNnfDeTQ2',
        'name': 'Shubham Patankar',
        'email': '2419@renom.com',
        'employee_id': '2419',
        'role': 'engineer',
        'role_display': 'Site Engineer (L1)',
        'team_type': 'site_oms',
        'assigned_site': 'Fatanpur',
        'assigned_state': 'Madhya Pradesh',
      });

      expect(profile.isOmsUser, isTrue);
      expect(profile.isSiteEngineer, isTrue);
      expect(profile.isSiteIncharge, isFalse);
      expect(profile.assignedSites, ['Fatanpur']);
    });
  });

  group('CanonicalSchema & 4-stage NC workflow', () {
    test('maps legacy closed and open NC items cleanly', () {
      expect(CanonicalSchema.readWorkflowStage({'status': 'Not OK'}), 'open');
      expect(
        CanonicalSchema.readWorkflowStage({'is_corrected': true}),
        'closed_approved',
      );
      expect(
        CanonicalSchema.readWorkflowStage({'closure_status': 'Closed'}),
        'closed_approved',
      );
      expect(
        CanonicalSchema.readWorkflowStage({
          'closure_workflow_stage': 'rework_required',
          'rework_target': 'incharge',
        }),
        'rework_incharge',
      );
    });

    test('enforces role action permissions across all stages & rework targets', () {
      expect(NcWorkflowStage.open.canRoleAct(OmsUserRole.siteEngineer), isTrue);
      expect(NcWorkflowStage.open.canRoleAct(OmsUserRole.siteIncharge), isFalse);

      expect(
        NcWorkflowStage.pendingSiteIncharge.canRoleAct(OmsUserRole.siteIncharge),
        isTrue,
      );
      expect(
        NcWorkflowStage.pendingSiteIncharge.canRoleAct(OmsUserRole.auditor),
        isFalse,
      );

      expect(
        NcWorkflowStage.pendingAuditor.canRoleAct(OmsUserRole.auditor),
        isTrue,
      );
      expect(
        NcWorkflowStage.pendingManager.canRoleAct(OmsUserRole.manager),
        isTrue,
      );

      // Dual rework targets
      expect(
        NcReworkTarget.engineer.targetStage.canRoleAct(OmsUserRole.siteEngineer),
        isTrue,
      );
      expect(
        NcReworkTarget.incharge.targetStage.canRoleAct(OmsUserRole.siteIncharge),
        isTrue,
      );
      expect(
        NcReworkTarget.incharge.targetStage.canRoleAct(OmsUserRole.siteEngineer),
        isFalse,
      );
    });

    test('OmsNcItem parses audit_data map & computes score summary', () {
      final auditDoc = <String, dynamic>{
        'site': 'Fatanpur',
        'state': 'Madhya Pradesh',
        'turbine': 'WTG-FAT-012',
        'overall_score': 12.5,
        'workman_score': 13.0,
        'overall_compliance': 83.3,
        'workman_compliance': 86.7,
        'timestamp': DateTime.now().subtract(const Duration(days: 5)),
      };

      final closedTask = <String, dynamic>{
        'question': 'Check yaw gear teeth',
        'main_category_name': 'Yaw System',
        'sub_category_name': 'Pinion Gears',
        'status': 'Not OK',
        'sub_status': 'CF',
        'observation': 'Excessive wear observed',
        'closure_workflow_stage': 'closed_approved',
        'closure_remark': 'Replaced worn pinion gear',
        'root_cause': 'Component Wear & Tear',
        'closure_photos': ['https://example.com/proof.jpg'],
        'closure_date': DateTime.now(),
        'engineer_submitted_by': 'Shubham Patankar',
      };

      final openTask = <String, dynamic>{
        'question': 'Check tower flange bolts',
        'main_category_name': 'Tower',
        'sub_category_name': 'Tower Flanges',
        'status': 'Not OK',
        'sub_status': 'MCF',
        'observation': 'Loose torque mark',
        'closure_workflow_stage': 'pending_auditor',
      };

      final item1 = OmsNcItem.fromTaskMap(
        auditId: 'AUD-1',
        taskKey: 't1',
        auditDoc: auditDoc,
        taskMap: closedTask,
      );
      final item2 = OmsNcItem.fromTaskMap(
        auditId: 'AUD-1',
        taskKey: 't2',
        auditDoc: auditDoc,
        taskMap: openTask,
      );

      expect(item1.severity, 'CF');
      expect(item1.stage, NcWorkflowStage.closedApproved);
      expect(item2.stage, NcWorkflowStage.pendingAuditor);

      final summary = OmsScoreSummary.compute(
        auditDocs: [auditDoc],
        ncItems: [item1, item2],
      );

      expect(summary.totalNcs, 2);
      expect(summary.closedNcs, 1);
      expect(summary.inReviewNcs, 1);
      expect(summary.avgOverallScore, 12.5);
      expect(summary.onTimeClosurePct, 100.0);
      expect(summary.firstTimeApprovalPct, 100.0);
    });

    test('UserSession recognizes OMS roles', () {
      const session = UserSession(
        uid: 'u1',
        docId: 'u1',
        name: 'Shubham Patankar',
        email: '2419@renom.com',
        username: '2419',
        role: AppUserRole.siteEngineer,
        assignedState: 'Madhya Pradesh',
        assignedSites: ['Fatanpur'],
        teamType: 'site_oms',
        roleDisplay: 'Site Engineer (L1)',
        workspaceMode: AppWorkspaceMode.oms,
      );

      expect(session.isOmsRole, isTrue);
      expect(session.roleLabel, 'ENGINEER');
    });
  });
}
