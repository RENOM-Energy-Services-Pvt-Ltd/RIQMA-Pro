import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/management/services/manager_audit_service.dart';
import 'package:riqma_pro/management/services/manager_mis_sync_service.dart';
import 'package:riqma_pro/management/services/manager_planning_service.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';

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

    test('merges main NC with reference_id and custom NC with same reference_name', () {
      CanonicalSchema.clearMasterCacheForTesting();
      CanonicalSchema.registerMasterLabel('reference', 'ref_01', 'Bolt Torque Spec');

      final auditData = <String, dynamic>{
        'main_task': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'MCF',
          'reference_id': 'ref_01',
          'reference_name': 'Bolt Torque Spec',
          'nc_category': 'Material',
        },
        // Custom NC omitting reference_id with extra spacing/case difference
        'custom_task': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'reference_name': '  bolt   torque\u00A0spec ',
          'nc_category': 'Material',
        },
      };

      final summary = ManagerMisSyncService.computeScoreSummary(
        auditData: auditData,
      );

      // Must merge into 1 group: max(2, 1) = 2 -> 15.0 - 1.0 = 14.0 (NOT 13.5)
      expect(summary.totalOverallPenalty, 2);
      expect(summary.overallScore, 14.0);
    });

    test('merges reference name stored inside reference_id and normalizes duplicate IDs', () {
      CanonicalSchema.clearMasterCacheForTesting();
      CanonicalSchema.registerMasterLabel('reference', 'ref_canonical', 'Earthing SOP');

      final auditData = <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'CF',
          'reference_id': 'ref_canonical',
          'reference_name': 'Earthing SOP',
        },
        't2': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'reference_id': 'Earthing SOP',
        },
        't3': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'refId': 'ref_dup_legacy',
          'reference_of_task': 'earthing sop',
        },
      };

      final summary = ManagerMisSyncService.computeScoreSummary(
        auditData: auditData,
      );

      expect(summary.totalOverallPenalty, 3);
      expect(summary.overallScore, 13.5);
    });

    test('does not merge placeholder references together', () {
      CanonicalSchema.clearMasterCacheForTesting();

      final auditData = <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'reference_name': 'NA',
        },
        't2': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'reference_name': 'Unassigned Reference',
        },
        't3': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'reference_name': 'null',
        },
      };

      final summary = ManagerMisSyncService.computeScoreSummary(
        auditData: auditData,
      );

      expect(summary.totalOverallPenalty, 3);
      expect(summary.overallScore, 13.5);
    });

    test('does not fall back to root_cause text for workman penalty', () {
      final auditData = <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'severity': 'Aobs',
          'nc_category': 'Design Issue',
          'root_cause': 'Workmanship gap',
        },
      };

      final summary = ManagerMisSyncService.computeScoreSummary(
        auditData: auditData,
        workmanPenaltyByNcCategory: const <String, bool>{
          'service': true,
        },
      );

      expect(summary.totalOverallPenalty, 1);
      expect(summary.overallScore, 14.5);
      expect(summary.totalWorkmanPenalty, 0);
      expect(summary.workmanScore, 15.0);
    });

    test('normalizes webapp severity aliases consistently', () {
      expect(ManagerMisSyncService.normalizeSeverity('A-obs'), 'Aobs');
      expect(ManagerMisSyncService.normalizeSeverity('obs'), 'Aobs');
      expect(
        ManagerMisSyncService.normalizeSeverity('Moderate Critical Finding'),
        'MCF',
      );
      expect(ManagerMisSyncService.normalizeSeverity('Major NC'), 'MCF');
      expect(ManagerMisSyncService.normalizeSeverity('Critical Issue'), 'CF');
    });

    test('AuditSubmissionItem.fromMap respects passed scoringConfig and workman map', () {
      CanonicalSchema.clearMasterCacheForTesting();
      final item = AuditSubmissionItem.fromMap(
        'aud_cfg',
        <String, dynamic>{
          'status': 'approved',
          'audit_data': <String, dynamic>{
            't1': <String, dynamic>{
              'status': 'Not OK',
              'severity': 'Aobs',
              'nc_category': 'Custom Penalty Cat',
            },
          },
        },
        workmanPenaltyByNcCategory: const <String, bool>{
          'custom penalty cat': true,
        },
        scoringConfig: const MisScoringConfig(aobsWeight: 2),
      );

      expect(item.scoreSummary.totalOverallPenalty, 2);
      expect(item.scoreSummary.overallScore, 14.0);
      expect(item.scoreSummary.totalWorkmanPenalty, 2);
      expect(item.scoreSummary.workmanScore, 14.0);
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
