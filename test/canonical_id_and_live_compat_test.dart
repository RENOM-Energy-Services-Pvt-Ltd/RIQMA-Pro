import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/management/services/manager_mis_sync_service.dart';
import 'package:riqma_pro/oms/models/oms_nc_item.dart';
import 'package:riqma_pro/oms/models/oms_user_profile.dart';
import 'package:riqma_pro/oms/services/oms_nc_repository.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';

void main() {
  setUp(() {
    CanonicalSchema.clearMasterCacheForTesting();
  });

  tearDown(() {
    CanonicalSchema.clearMasterCacheForTesting();
  });

  group('CanonicalSchema ID-first resolution & legacy fallback', () {
    test(
      'preloadMasterLookups resolves IDs over stale names, falls back to legacy names, and readSubCategory excludes main_category_name',
      () async {
        final fakeDb = FakeFirebaseFirestore();

        await fakeDb.collection('states').doc('st_mh').set({
          'state_name': 'Maharashtra Renamed',
        });
        await fakeDb.collection('sites').doc('site_sat').set({
          'site_name': 'Satara Renamed',
        });
        await fakeDb.collection('customers').doc('cust_1').set({
          'customer_name': 'Renom Energy Ltd',
        });
        await fakeDb.collection('turbinemodel').doc('tm_s111').set({
          'turbine_model': 'S111-2.1',
        });
        await fakeDb.collection('turbinename').doc('turb_101').set({
          'turbine_name': 'WTG-101',
        });
        await fakeDb.collection('main_categories').doc('mc_elec').set({
          'name': 'Electrical',
        });
        await fakeDb.collection('sub_categories').doc('sc_cable').set({
          'name': 'Cable Termination',
        });
        await fakeDb.collection('references').doc('ref_sop9').set({
          'name': 'REN-SOP-09',
        });
        await fakeDb.collection('audit_configs').doc('nc_categories').set({
          'items': [
            {
              'id': 'nc_work',
              'name': 'Workmanship Error',
              'is_workman_penalty': true,
            },
          ],
        });
        await fakeDb.collection('audit_configs').doc('root_causes').set({
          'items': [
            {'id': 'rc_torque', 'label': 'Improper Torquing'},
          ],
        });
        await fakeDb.collection('audit_configs').doc('material_statuses').set({
          'items': [
            {'id': 'ms_indent', 'label': 'Indent Raised'},
          ],
        });

        await CanonicalSchema.preloadMasterLookups(
          firestore: fakeDb,
          forceRefresh: true,
        );

        // ID-first resolution must win over stale embedded name fields.
        expect(
          CanonicalSchema.readStateName({
            'state_id': 'st_mh',
            'state': 'Maharashtra Old',
          }),
          'Maharashtra Renamed',
        );
        expect(
          CanonicalSchema.readSiteName({
            'site_id': 'site_sat',
            'site_name': 'Satara Old',
          }),
          'Satara Renamed',
        );
        expect(
          CanonicalSchema.readCustomerName({
            'customer_id': 'cust_1',
            'customer': 'Old Customer',
          }),
          'Renom Energy Ltd',
        );
        expect(
          CanonicalSchema.readTurbineModel({
            'turbine_model_id': 'tm_s111',
            'turbine_model': 'Old Model',
          }),
          'S111-2.1',
        );
        expect(
          CanonicalSchema.readTurbineName({
            'turbine_id': 'turb_101',
            'turbine_name': 'Old WTG',
          }),
          'WTG-101',
        );
        expect(
          CanonicalSchema.readCategory({
            'main_category_id': 'mc_elec',
            'category': 'Old Category',
          }),
          'Electrical',
        );
        expect(
          CanonicalSchema.readSubCategory({
            'sub_category_id': 'sc_cable',
            'sub_category': 'Old SubCategory',
          }),
          'Cable Termination',
        );
        expect(
          CanonicalSchema.readReferenceName({
            'reference_id': 'ref_sop9',
            'reference_name': 'OLD-SOP',
          }),
          'REN-SOP-09',
        );
        expect(
          CanonicalSchema.readNcCategory({
            'nc_category_id': 'nc_work',
            'nc_category': 'Old NC Category',
          }),
          'Workmanship Error',
        );
        expect(
          CanonicalSchema.readRootCause({
            'root_cause_id': 'rc_torque',
            'root_cause': 'Old Root Cause',
          }),
          'Improper Torquing',
        );
        expect(
          CanonicalSchema.readMaterialStatus({
            'material_status_id': 'ms_indent',
            'material_status': 'Old Status',
          }),
          'Indent Raised',
        );

        // Legacy name fallback when IDs are absent or unknown.
        expect(
          CanonicalSchema.readSiteName({'site': 'Legacy Betul'}),
          'Legacy Betul',
        );
        expect(
          CanonicalSchema.readStateName({'state': 'Madhya Pradesh'}),
          'Madhya Pradesh',
        );
        expect(
          CanonicalSchema.readSubCategory({'sub_category_name': 'Legacy Sub'}),
          'Legacy Sub',
        );

        // readSubCategory must never return main_category_name.
        expect(
          CanonicalSchema.readSubCategory({
            'main_category_name': 'Electrical',
            'category': 'Electrical',
          }),
          '',
        );
      },
    );
  });

  group('ManagerMisSyncService dynamic SQA scoring & unified MIS schema', () {
    test(
      'syncAuditToMIS applies dynamic sqa_scoring_config and writes canonical + legacy mirror keys',
      () async {
        final fakeDb = FakeFirebaseFirestore();

        await fakeDb.collection('app_config').doc('sqa_scoring_config').set({
          'cf_weight': 4,
          'mcf_weight': 2,
          'aobs_weight': 1,
          'group_by_reference': true,
          'compliance_denominator': 80.0,
          'max_score': 15.0,
          'min_score': 0.1,
          'workmanship_categories': ['Workmanship Error'],
          'curve_breakpoints': [
            {'penalty': 0, 'score': 15.0},
            {'penalty': 20, 'score': 5.0},
            {'penalty': 66, 'score': 0.1},
          ],
        });

        await fakeDb.collection('audit_configs').doc('nc_categories').set({
          'items': [
            {
              'id': 'nc_work',
              'name': 'Workmanship Error',
              'is_workman_penalty': true,
            },
            {
              'id': 'nc_mat',
              'name': 'Material Aging',
              'is_workman_penalty': false,
            },
          ],
        });
        await fakeDb.collection('audit_configs').doc('root_causes').set({
          'items': [
            {'id': 'rc_mat', 'label': 'Material Defect', 'is_material': true},
          ],
        });
        await fakeDb.collection('states').doc('st_1').set({
          'state_name': 'Madhya Pradesh',
          'zone': 'Central',
        });
        await fakeDb.collection('sites').doc('site_1').set({
          'site_name': 'Betul',
          'district': 'Betul',
          'whs_code': 'WHS-01',
        });
        await fakeDb.collection('customers').doc('cust_1').set({
          'customer_name': 'Renom Customer',
        });
        await fakeDb.collection('turbinemodel').doc('tm_1').set({
          'turbine_model': 'S97-2.1',
          'turbine_make': 'Suzlon',
          'turbine_rating': '2.1 MW',
        });
        await fakeDb.collection('turbinename').doc('turb_1').set({
          'turbine_name': 'WTG-01',
          'wtg_category': 'Existing',
        });
        await fakeDb.collection('main_categories').doc('mc_1').set({
          'name': 'Mechanical',
        });
        await fakeDb.collection('sub_categories').doc('sc_1').set({
          'name': 'Gearbox',
        });
        await fakeDb.collection('references').doc('ref_1').set({
          'name': 'REN-SOP-01',
        });

        final auditDate = DateTime(2026, 6, 15);
        final auditDocData = <String, dynamic>{
          'state_id': 'st_1',
          'site_id': 'site_1',
          'customer_id': 'cust_1',
          'turbine_id': 'turb_1',
          'turbine_model_id': 'tm_1',
          'auditor_id': 'aud_1',
          'audit_unique_id': 'AUD-2026-001',
          'audit_date': Timestamp.fromDate(auditDate),
          'maintenance_type': 'PM-1',
          'audit_data': {
            't1': {
              'status': 'Not OK',
              'severity': 'CF',
              'reference_id': 'ref_1',
              'nc_category_id': 'nc_work',
              'main_category_id': 'mc_1',
              'sub_category_id': 'sc_1',
              'checkpoint': 'Check gearbox oil seal',
              'observation': 'Oil leakage observed',
              'action_plan': 'Replace oil seal',
              'closure_remark': 'Pending replacement',
              'closed_during_audit': false,
              'is_closed': false,
              'nc_unique_id': 'NC-001',
            },
            // Same reference_id with lower severity -> anti-inflation MAX keeps 4
            't2': {
              'status': 'Not OK',
              'severity': 'Aobs',
              'reference_id': 'ref_1',
              'nc_category_id': 'nc_work',
              'main_category_id': 'mc_1',
              'sub_category_id': 'sc_1',
              'checkpoint': 'Check breather',
              'observation': 'Dusty breather',
              'closed_during_audit': false,
              'is_closed': false,
            },
            // Distinct ungrouped material NC with MCF (weight 2) -> overall +2, workman +0
            't3': {
              'status': 'Not OK',
              'severity': 'MCF',
              'nc_category_id': 'nc_mat',
              'root_cause_id': 'rc_mat',
              'main_category_id': 'mc_1',
              'sub_category_id': 'sc_1',
              'checkpoint': 'Check cable gland',
              'observation': 'Damaged gland',
              'closed_during_audit': true,
              'is_closed': true,
            },
          },
        };

        final summary = await ManagerMisSyncService.instance.syncAuditToMIS(
          auditId: 'audit_dyn_1',
          auditDocData: auditDocData,
          approvedByName: 'Manager One',
          firestore: fakeDb,
          forceRefreshConfig: true,
        );

        // Dynamic weights: CF=4 (max for ref_1) + MCF=2 = 6 overall, 4 workman.
        expect(summary.totalOverallPenalty, 6);
        expect(summary.totalWorkmanPenalty, 4);
        // Curve (0->15, 20->5): penalty 6 => 15 - 6*0.5 = 12.0; penalty 4 => 13.0.
        expect(summary.overallScore, 12.0);
        expect(summary.workmanScore, 13.0);
        // Compliance denominator 80.0: 100 - (6 * 100 / 80) = 92.5
        expect(summary.overallCompliance, 92.5);

        final misDoc = await fakeDb
            .collection('SQA RIQMA MIS')
            .doc('audit_dyn_1_t1')
            .get();
        expect(misDoc.exists, isTrue);
        final mis = misDoc.data()!;

        // Canonical keys
        expect(mis['audit_id'], 'audit_dyn_1');
        expect(mis['state_id'], 'st_1');
        expect(mis['site_id'], 'site_1');
        expect(mis['state_name'], 'Madhya Pradesh');
        expect(mis['site_name'], 'Betul');
        expect(mis['turbine_name'], 'WTG-01');
        expect(mis['main_category'], 'Mechanical');
        expect(mis['sub_category'], 'Gearbox');
        expect(mis['reference_name'], 'REN-SOP-01');
        expect(mis['checkpoint'], 'Check gearbox oil seal');
        expect(mis['observation'], 'Oil leakage observed');
        expect(mis['severity'], 'CF');
        expect(mis['closed_during_audit'], isFalse);
        expect(mis['is_closed'], isFalse);
        expect(mis['overall_score'], 12.0);
        expect(mis['workman_score'], 13.0);

        // Legacy mirror keys
        expect(mis['fy'], 'FY 2026-27');
        expect(mis['state'], 'Madhya Pradesh');
        expect(mis['site'], 'Betul');
        expect(mis['turbine_no'], 'WTG-01');
        expect(mis['customer'], 'Renom Customer');
        expect(mis['main_head'], 'Mechanical');
        expect(mis['sub_component'], 'Gearbox');
        expect(mis['task_description'], 'Check gearbox oil seal');
        expect(mis['finding'], 'Oil leakage observed');
        expect(mis['observation_summary'], 'Oil leakage observed');
        expect(mis['criticality'], 'CF');
        expect(mis['severity_classification'], 'CF');
        expect(mis['sub_status'], 'CF');
        expect(mis['action_taken'], 'Pending replacement');
      },
    );
  });

  group('Post-audit OMS Stage 4 closure compatibility', () {
    test(
      'reviewByManager approval sets is_closed == true while keeping closed_during_audit == false',
      () async {
        final fakeDb = FakeFirebaseFirestore();
        final repo = OmsNcRepository.withFirestore(fakeDb);

        final taskMap = <String, dynamic>{
          'status': 'Not OK',
          'severity': 'CF',
          'checkpoint': 'Inspect yaw brake',
          'observation': 'Pad worn',
          'closure_workflow_stage': 'pending_manager',
          'closed_during_audit': false,
          'is_closed': false,
          'closure_remark': 'Replaced yaw brake pad',
          'closure_photos': ['https://example.com/photo1.jpg'],
          'root_cause': 'Component Wear & Tear',
        };
        final auditDoc = <String, dynamic>{
          'state': 'Madhya Pradesh',
          'site': 'Betul',
          'turbine_name': 'WTG-02',
          'audit_date': Timestamp.fromDate(DateTime(2026, 5, 1)),
          'admin_status': 'Approved',
          'audit_data': {'t1': taskMap},
        };

        await fakeDb
            .collection('audit_submissions')
            .doc('audit_stage4')
            .set(auditDoc);

        final item = OmsNcItem.fromTaskMap(
          auditId: 'audit_stage4',
          taskKey: 't1',
          auditDoc: auditDoc,
          taskMap: taskMap,
        );
        expect(item.closedDuringAudit, isFalse);

        const manager = OmsUserProfile(
          uid: 'mgr_1',
          name: 'Quality Manager',
          email: 'mgr@renom.com',
          employeeId: 'MGR01',
          role: OmsUserRole.manager,
          roleDisplay: 'Quality Manager',
          teamType: 'quality',
          assignedState: 'All',
          assignedSites: <String>[],
        );

        await repo.reviewByManager(
          item: item,
          actor: manager,
          approve: true,
          remark: 'Approved after verification',
        );

        final updatedAudit = await fakeDb
            .collection('audit_submissions')
            .doc('audit_stage4')
            .get();
        final updatedTask =
            (updatedAudit.data()!['audit_data'] as Map<String, dynamic>)['t1']
                as Map<String, dynamic>;
        expect(updatedTask[CanonicalSchema.isClosed], isTrue);
        expect(updatedTask[CanonicalSchema.closedDuringAudit], isFalse);
        expect(
          updatedTask[CanonicalSchema.closureWorkflowStage],
          'closed_approved',
        );

        final misDoc = await fakeDb
            .collection('SQA RIQMA MIS')
            .doc(item.compositeId)
            .get();
        expect(misDoc.exists, isTrue);
        expect(misDoc.data()![CanonicalSchema.closedDuringAudit], isFalse);
        expect(misDoc.data()!['status'], 'Close');
        expect(
          misDoc.data()![CanonicalSchema.closureWorkflowStage],
          'closed_approved',
        );

        final ncDoc =
            await fakeDb.collection('ncs').doc(item.compositeId).get();
        expect(ncDoc.exists, isTrue);
        expect(ncDoc.data()![CanonicalSchema.isClosed], isTrue);
        expect(ncDoc.data()![CanonicalSchema.closedDuringAudit], isFalse);
        expect(
          ncDoc.data()![CanonicalSchema.closureWorkflowStage],
          'closed_approved',
        );
      },
    );
  });

  group('OmsUserProfile.matchesScope ID-first resilience on rename', () {
    test(
      'matches by assignedSiteIds and assignedStateId even after Site/State rename',
      () async {
        final fakeDb = FakeFirebaseFirestore();
        await fakeDb.collection('sites').doc('site_betul').set({
          'site_name': 'Betul Renamed',
        });
        await fakeDb.collection('states').doc('state_mp').set({
          'state_name': 'MP Renamed',
        });

        await CanonicalSchema.preloadMasterLookups(
          firestore: fakeDb,
          forceRefresh: true,
        );

        const engineer = OmsUserProfile(
          uid: 'eng_1',
          name: 'Site Engineer',
          email: 'eng@renom.com',
          employeeId: 'ENG01',
          role: OmsUserRole.siteEngineer,
          roleDisplay: 'Site Engineer (L1)',
          teamType: 'site_oms',
          assignedState: 'Madhya Pradesh Old',
          assignedStateId: 'state_mp',
          assignedSites: ['Betul Old'],
          assignedSiteIds: ['site_betul'],
        );

        // Matches by ID even when siteName is the newly renamed label.
        expect(
          engineer.matchesScope(
            siteId: 'site_betul',
            siteName: 'Betul Renamed',
          ),
          isTrue,
        );
        expect(engineer.matchesScope(siteId: 'site_betul'), isTrue);
        expect(
          engineer.matchesScope(
            siteId: 'site_other',
            siteName: 'Other Site',
          ),
          isFalse,
        );

        const auditor = OmsUserProfile(
          uid: 'aud_1',
          name: 'Quality Auditor',
          email: 'aud@renom.com',
          employeeId: 'AUD01',
          role: OmsUserRole.auditor,
          roleDisplay: 'Quality Auditor',
          teamType: 'quality',
          assignedState: 'Madhya Pradesh Old',
          assignedStateId: 'state_mp',
          assignedSites: <String>[],
        );

        expect(
          auditor.matchesScope(
            stateId: 'state_mp',
            stateName: 'MP Renamed',
          ),
          isTrue,
        );
        expect(auditor.matchesScope(stateId: 'state_mp'), isTrue);
        expect(
          auditor.matchesScope(
            stateId: 'state_gj',
            stateName: 'Gujarat',
          ),
          isFalse,
        );
      },
    );
  });
}
