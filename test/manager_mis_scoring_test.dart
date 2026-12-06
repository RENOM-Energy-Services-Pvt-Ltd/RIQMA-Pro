import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/management/services/manager_audit_service.dart';
import 'package:riqma_pro/management/services/manager_mis_sync_service.dart';
import 'package:riqma_pro/management/services/manager_planning_service.dart';

void main() {
  group('ManagerMisSyncService.getAssessmentScore', () {
    test('evaluates all penalty brackets accurately', () {
      expect(ManagerMisSyncService.getAssessmentScore(0), 15.0);
      expect(ManagerMisSyncService.getAssessmentScore(-2), 15.0);
      expect(ManagerMisSyncService.getAssessmentScore(10), 10.0);
      expect(ManagerMisSyncService.getAssessmentScore(20), 5.0);
      expect(ManagerMisSyncService.getAssessmentScore(21), 4.8);
      expect(ManagerMisSyncService.getAssessmentScore(22), 4.5);
      expect(ManagerMisSyncService.getAssessmentScore(23), 4.4);
      expect(ManagerMisSyncService.getAssessmentScore(40), 2.7);
      expect(ManagerMisSyncService.getAssessmentScore(66), 0.1);
      expect(ManagerMisSyncService.getAssessmentScore(100), 0.1);
    });
  });

  group('ManagerMisSyncService.computeScoreSummary', () {
    test('applies reference anti-inflation MAX grouping and workman penalty', () {
      final auditData = <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'sub_status': 'CF',
          'reference_name': 'REN-SOP-01',
          'nc_category': 'Workmanship Error',
        },
        // Same reference_name with lower severity should NOT add penalty
        't2': <String, dynamic>{
          'status': 'Not OK',
          'sub_status': 'Aobs',
          'reference_name': 'REN-SOP-01',
          'nc_category': 'Workmanship Error',
        },
        // Distinct reference_name with material category (no workman penalty)
        't3': <String, dynamic>{
          'status': 'Not OK',
          'sub_status': 'MCF',
          'reference_name': 'REN-SOP-02',
          'nc_category': 'Material Aging',
          'is_corrected': true,
        },
        't4': <String, dynamic>{
          'status': 'OK',
        },
        't5': <String, dynamic>{
          'status': 'NA',
        },
      };

      final summary = ManagerMisSyncService.computeScoreSummary(
        auditData: auditData,
        workmanPenaltyByNcCategory: const <String, bool>{
          'workmanship error': true,
          'material aging': false,
        },
      );

      // Overall penalty: max(3, 1) for REN-SOP-01 + 2 for REN-SOP-02 = 5
      expect(summary.totalOverallPenalty, 5);
      expect(summary.overallScore, 12.5);

      // Workman penalty: only REN-SOP-01 = 3
      expect(summary.totalWorkmanPenalty, 3);
      expect(summary.workmanScore, 13.5);

      expect(summary.cfCount, 1);
      expect(summary.mcfCount, 1);
      expect(summary.aobsCount, 1);
      expect(summary.openNcCount, 2);
      expect(summary.onSpotClosedCount, 1);
      expect(summary.okCount, 1);
      expect(summary.naCount, 1);
      expect(summary.totalTasks, 5);
    });
  });

  group('Status classification', () {
    test('classifies audit_submissions across canonical & legacy states', () {
      expect(
        ManagerAuditService.classifyAuditStatus(
          <String, dynamic>{'status': 'pending_manager_approval'},
        ),
        AuditReviewBucket.pendingReview,
      );
      expect(
        ManagerAuditService.classifyAuditStatus(
          <String, dynamic>{'status': 'correction'},
        ),
        AuditReviewBucket.correction,
      );
      expect(
        ManagerAuditService.classifyAuditStatus(
          <String, dynamic>{'admin_status': 'Approved'},
        ),
        AuditReviewBucket.approved,
      );
      expect(
        ManagerAuditService.classifyAuditStatus(
          <String, dynamic>{'status': 'pending_self_review'},
        ),
        AuditReviewBucket.selfReview,
      );
    });

    test('classifies planning_data across canonical & legacy states', () {
      expect(
        ManagerPlanningService.classifyPlanStatus(
          <String, dynamic>{'status': 'pending_approval'},
        ),
        PlanStatusBucket.pending,
      );
      expect(
        ManagerPlanningService.classifyPlanStatus(
          <String, dynamic>{'status': 'Planned'},
        ),
        PlanStatusBucket.approved,
      );
      expect(
        ManagerPlanningService.classifyPlanStatus(
          <String, dynamic>{'status': 'completed'},
        ),
        PlanStatusBucket.completed,
      );
      expect(
        ManagerPlanningService.classifyPlanStatus(
          <String, dynamic>{'status': 'rejected'},
        ),
        PlanStatusBucket.rejected,
      );
    });
  });
}
