import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../utils/canonical_schema.dart';

/// Calculated quality scores and NC counts for a single audit submission.
class AuditScoreSummary {
  /// Overall 15-point score (0.1 - 15.0).
  final double overallScore;

  /// Workman-only 15-point score (0.1 - 15.0).
  final double workmanScore;

  /// Overall compliance percentage (0.0 - 100.0).
  final double overallCompliance;

  /// Workman compliance percentage (0.0 - 100.0).
  final double workmanCompliance;

  /// Total weighted overall penalty points after reference anti-inflation.
  final int totalOverallPenalty;

  /// Total weighted workman penalty points after reference anti-inflation.
  final int totalWorkmanPenalty;

  /// Number of Critical Findings (CF).
  final int cfCount;

  /// Number of Moderate Critical Findings (MCF).
  final int mcfCount;

  /// Number of Aobs findings.
  final int aobsCount;

  /// Number of open NCs (Not OK and not closed during audit).
  final int openNcCount;

  /// Number of NCs closed on the spot during the audit.
  final int onSpotClosedCount;

  /// Number of OK tasks.
  final int okCount;

  /// Number of N/A tasks.
  final int naCount;

  /// Total tasks in `audit_data`.
  final int totalTasks;

  /// Creates an [AuditScoreSummary].
  const AuditScoreSummary({
    required this.overallScore,
    required this.workmanScore,
    required this.overallCompliance,
    required this.workmanCompliance,
    required this.totalOverallPenalty,
    required this.totalWorkmanPenalty,
    required this.cfCount,
    required this.mcfCount,
    required this.aobsCount,
    required this.openNcCount,
    required this.onSpotClosedCount,
    required this.okCount,
    required this.naCount,
    required this.totalTasks,
  });

  /// Total NC count (`CF + MCF + Aobs` or all Not OK items).
  int get totalNcCount => openNcCount + onSpotClosedCount;
}

/// Computes 15-point assessment scores and synchronizes approved audits
/// into the flattened `SQA RIQMA MIS` Firestore collection (parity with `riqma-webapp`).
class ManagerMisSyncService {
  ManagerMisSyncService._();

  /// Shared singleton instance.
  static final ManagerMisSyncService instance = ManagerMisSyncService._();

  static const int _maxBatchOps = 400;

  /// Exact 15-point rating formula matching `riqma-webapp`'s `MISService`.
  static double getAssessmentScore(int penaltyPoints) {
    if (penaltyPoints <= 0) return 15.0;
    if (penaltyPoints <= 20) {
      return double.parse((15.0 - (penaltyPoints * 0.5)).toStringAsFixed(1));
    }
    if (penaltyPoints == 21) return 4.8;
    if (penaltyPoints == 22) return 4.5;
    if (penaltyPoints < 66) {
      return double.parse((4.4 - ((penaltyPoints - 23) * 0.1)).toStringAsFixed(1));
    }
    return 0.1;
  }

  /// Normalizes a raw severity value to `CF`, `MCF`, or `Aobs`.
  static String normalizeSeverity(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm == 'cf' || norm == 'critical' || norm == 'critical finding') {
      return 'CF';
    }
    if (norm == 'mcf' ||
        norm == 'major' ||
        norm == 'moderate critical' ||
        norm == 'moderate critical finding' ||
        norm == 'major critical' ||
        norm == 'major critical finding') {
      return 'MCF';
    }
    if (norm == 'aobs' || norm == 'minor' || norm == 'observation') {
      return 'Aobs';
    }
    return 'Aobs';
  }

  /// Penalty weight for a normalized severity label.
  static int severityWeight(String normalizedSeverity) {
    switch (normalizedSeverity) {
      case 'CF':
        return 3;
      case 'MCF':
        return 2;
      case 'Aobs':
        return 1;
      default:
        return 0;
    }
  }

  /// Indian Financial Year label (1 April - 31 March), e.g. `FY 2026-27`.
  static String getFinancialYearLabel(DateTime date) {
    final startYear = date.month >= 4 ? date.year : date.year - 1;
    final endYearShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return 'FY $startYear-$endYearShort';
  }

  /// Computes scores and counts purely from `audit_data` and workman penalty flags.
  static AuditScoreSummary computeScoreSummary({
    required Map<String, dynamic> auditData,
    Map<String, bool> workmanPenaltyByNcCategory = const <String, bool>{},
  }) {
    var cfCount = 0;
    var mcfCount = 0;
    var aobsCount = 0;
    var openNcCount = 0;
    var onSpotClosedCount = 0;
    var okCount = 0;
    var naCount = 0;

    // Anti-inflation grouping by normalized reference_name
    final maxOverallByRef = <String, int>{};
    final maxWorkmanByRef = <String, int>{};

    for (final entry in auditData.entries) {
      if (entry.value is! Map) continue;
      final task = Map<String, dynamic>.from(entry.value as Map);
      final status = (task['status'] ?? '').toString().trim().toLowerCase();

      if (status == 'ok') {
        okCount++;
        continue;
      }
      if (status == 'na' || status == 'n/a') {
        naCount++;
        continue;
      }
      if (status != 'not ok') {
        continue;
      }

      final isCorrected = task['is_corrected'] == true;
      if (isCorrected) {
        onSpotClosedCount++;
      } else {
        openNcCount++;
      }

      final rawSev = CanonicalSchema.readSeverity(task);
      final sev = normalizeSeverity(rawSev);
      if (sev == 'CF') {
        cfCount++;
      } else if (sev == 'MCF') {
        mcfCount++;
      } else {
        aobsCount++;
      }

      final penalty = severityWeight(sev);
      final ncCategory = (task[CanonicalSchema.ncCategory] ??
              task['nc_category_name'] ??
              '')
          .toString()
          .trim()
          .toLowerCase();
      final rootCause = (task[CanonicalSchema.rootCause] ?? '')
          .toString()
          .trim()
          .toLowerCase();

      var isWorkmanPenalty = false;
      if (ncCategory.isNotEmpty &&
          workmanPenaltyByNcCategory.containsKey(ncCategory)) {
        isWorkmanPenalty = workmanPenaltyByNcCategory[ncCategory] == true;
      } else if (rootCause.contains('workman')) {
        isWorkmanPenalty = true;
      }
      final workmanPenalty = isWorkmanPenalty ? penalty : 0;

      final rawRef = (task[CanonicalSchema.referenceName] ??
              task['reference_id'] ??
              '')
          .toString()
          .trim();
      final groupKey = (rawRef.isEmpty ||
              rawRef.toLowerCase() == 'n/a' ||
              rawRef.toLowerCase() == 'loading...')
          ? 'task_${entry.key}'
          : rawRef.toLowerCase();

      final prevOverall = maxOverallByRef[groupKey] ?? 0;
      if (penalty > prevOverall) {
        maxOverallByRef[groupKey] = penalty;
      }
      final prevWorkman = maxWorkmanByRef[groupKey] ?? 0;
      if (workmanPenalty > prevWorkman) {
        maxWorkmanByRef[groupKey] = workmanPenalty;
      }
    }

    var totalOverallPenalty = 0;
    for (final p in maxOverallByRef.values) {
      totalOverallPenalty += p;
    }

    var totalWorkmanPenalty = 0;
    for (final p in maxWorkmanByRef.values) {
      totalWorkmanPenalty += p;
    }

    final overallScore = getAssessmentScore(totalOverallPenalty);
    final workmanScore = getAssessmentScore(totalWorkmanPenalty);
    final overallCompliance = double.parse(
      (100.0 - (totalOverallPenalty * 100.0 / 75.0))
          .clamp(0.0, 100.0)
          .toStringAsFixed(1),
    );
    final workmanCompliance = double.parse(
      (100.0 - (totalWorkmanPenalty * 100.0 / 75.0))
          .clamp(0.0, 100.0)
          .toStringAsFixed(1),
    );

    return AuditScoreSummary(
      overallScore: overallScore,
      workmanScore: workmanScore,
      overallCompliance: overallCompliance,
      workmanCompliance: workmanCompliance,
      totalOverallPenalty: totalOverallPenalty,
      totalWorkmanPenalty: totalWorkmanPenalty,
      cfCount: cfCount,
      mcfCount: mcfCount,
      aobsCount: aobsCount,
      openNcCount: openNcCount,
      onSpotClosedCount: onSpotClosedCount,
      okCount: okCount,
      naCount: naCount,
      totalTasks: auditData.length,
    );
  }

  /// Fetches NC Category workman-penalty configuration from `audit_configs/nc_categories`.
  Future<Map<String, bool>> loadWorkmanPenaltyMap() async {
    final result = <String, bool>{};
    try {
      final doc = await FirebaseFirestore.instance
          .collection('audit_configs')
          .doc('nc_categories')
          .get()
          .timeout(const Duration(seconds: 6));
      final data = doc.data();
      if (data == null) return result;
      final items = data['items'];
      if (items is List) {
        for (final rawItem in items) {
          if (rawItem is Map) {
            final name = (rawItem['name'] ?? rawItem['label'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
            if (name.isNotEmpty) {
              result[name] = rawItem['is_workman_penalty'] == true;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('ManagerMisSyncService: nc_categories load notice: $e');
    }
    return result;
  }

  /// Flattens and syncs all Not OK findings of an approved audit to `SQA RIQMA MIS`.
  Future<AuditScoreSummary> syncAuditToMIS({
    required String auditId,
    required Map<String, dynamic> auditDocData,
    required String approvedByName,
  }) async {
    final rawAuditData = auditDocData['audit_data'];
    final auditData = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final workmanMap = await loadWorkmanPenaltyMap();
    final summary = computeScoreSummary(
      auditData: auditData,
      workmanPenaltyByNcCategory: workmanMap,
    );

    final firestore = FirebaseFirestore.instance;
    final misCollection = firestore.collection('SQA RIQMA MIS');

    // Best-effort site metadata lookup (district, warehouse_code)
    var district = (auditDocData['district'] ?? '').toString().trim();
    var warehouseCode = (auditDocData['warehouse_code'] ??
            auditDocData['whs_code'] ??
            '')
        .toString()
        .trim();

    final siteId = (auditDocData['site_id'] ?? '').toString().trim();
    if ((district.isEmpty || warehouseCode.isEmpty) && siteId.isNotEmpty) {
      try {
        final siteDoc = await firestore
            .collection('sites')
            .doc(siteId)
            .get()
            .timeout(const Duration(seconds: 5));
        final siteData = siteDoc.data();
        if (siteData != null) {
          if (district.isEmpty) {
            district = (siteData['district'] ?? '').toString().trim();
          }
          if (warehouseCode.isEmpty) {
            warehouseCode =
                (siteData['whs_code'] ?? siteData['warehouse_code'] ?? '')
                    .toString()
                    .trim();
          }
        }
      } catch (_) {}
    }

    final auditDt = CanonicalSchema.parseDate(auditDocData['timestamp']) ??
        CanonicalSchema.parseDate(auditDocData['actual_date_maintenance']) ??
        CanonicalSchema.parseDate(auditDocData['created_at']) ??
        DateTime.now();

    final financialYear =
        (auditDocData['financial_year'] ?? '').toString().trim().isNotEmpty
            ? auditDocData['financial_year'].toString().trim()
            : getFinancialYearLabel(auditDt);
    final auditDateStr = DateFormat('dd.MM.yyyy').format(auditDt);

    final stateName = CanonicalSchema.firstNonEmpty([
      auditDocData['state'],
      auditDocData['state_name'],
    ]);
    final siteName = CanonicalSchema.firstNonEmpty([
      auditDocData['site'],
      auditDocData['site_name'],
    ]);
    final turbineNo = CanonicalSchema.firstNonEmpty([
      auditDocData['turbine'],
      auditDocData['turbine_name'],
      auditDocData['turbine_id'],
    ]);
    final turbineModel = CanonicalSchema.firstNonEmpty([
      auditDocData['turbine_model'],
      auditDocData['turbine_model_name'],
    ]);
    final turbineMake = (auditDocData['turbine_make'] ?? '').toString().trim();
    final turbineRating = CanonicalSchema.firstNonEmpty([
      auditDocData['rating_kw'],
      auditDocData['wtg_rating'],
    ]);
    final customer = (auditDocData['customer_name'] ?? '').toString().trim();
    final pmType = (auditDocData['maintenance_type'] ?? '').toString().trim();
    final pmLead = (auditDocData['pm_lead'] ?? '').toString().trim();
    final rawPmTeam = auditDocData['pm_team'];
    final pmTeam = rawPmTeam is List
        ? rawPmTeam.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).join(', ')
        : (rawPmTeam?.toString().trim() ?? '');

    final pmPlanDateDt = CanonicalSchema.parseDate(auditDocData['plan_date_maintenance']);
    final pmDoneDateDt = CanonicalSchema.parseDate(auditDocData['actual_date_maintenance']);
    final pmPlanDateStr = pmPlanDateDt != null ? DateFormat('dd.MM.yyyy').format(pmPlanDateDt) : '';
    final pmDoneDateStr = pmDoneDateDt != null ? DateFormat('dd.MM.yyyy').format(pmDoneDateDt) : '';

    // Prepare desired MIS records for all Not OK tasks
    final targetMisDocs = <String, Map<String, dynamic>>{};

    for (final entry in auditData.entries) {
      if (entry.value is! Map) continue;
      final task = Map<String, dynamic>.from(entry.value as Map);
      final status = (task['status'] ?? '').toString().trim().toLowerCase();
      if (status != 'not ok') continue;

      final taskKey = entry.key;
      final docId = '${auditId}_$taskKey';

      final sev = normalizeSeverity(CanonicalSchema.readSeverity(task));
      final penalty = severityWeight(sev);
      final ncCategory = (task[CanonicalSchema.ncCategory] ??
              task['nc_category_name'] ??
              '')
          .toString()
          .trim();
      final rootCause =
          (task[CanonicalSchema.rootCause] ?? '').toString().trim();

      var isWorkman = false;
      if (ncCategory.isNotEmpty &&
          workmanMap.containsKey(ncCategory.toLowerCase())) {
        isWorkman = workmanMap[ncCategory.toLowerCase()] == true;
      } else if (rootCause.toLowerCase().contains('workman')) {
        isWorkman = true;
      }

      final isCorrected = task['is_corrected'] == true;
      final targetDt = CanonicalSchema.parseDate(task['target_date']);
      final closureDt =
          CanonicalSchema.parseDate(task[CanonicalSchema.closureDate]) ??
              (isCorrected ? auditDt : null);

      var daysTaken = 0;
      if (closureDt != null) {
        final diff = closureDt.difference(auditDt).inDays;
        daysTaken = diff < 0 ? 0 : diff;
      }

      final findingPhotos = CanonicalSchema.readAuditPhotos(task);
      final closurePhotos = CanonicalSchema.readClosurePhotos(task);

      targetMisDocs[docId] = <String, dynamic>{
        'doc_id': docId,
        'audit_id': auditId,
        'audit_unique_id': CanonicalSchema.readAuditUniqueId(auditDocData),
        'nc_unique_id': CanonicalSchema.readNcUniqueId(task),
        'task_key': taskKey,
        'financial_year': financialYear,
        'audit_date': auditDateStr,
        'state': stateName,
        'site': siteName,
        'district': district,
        'warehouse_code': warehouseCode,
        'turbine_no': turbineNo,
        'turbine_make': turbineMake,
        'turbine_model': turbineModel,
        'turbine_rating': turbineRating,
        'customer': customer,
        'main_category': (task['main_category_name'] ??
                task[CanonicalSchema.category] ??
                '')
            .toString()
            .trim(),
        'sub_category': CanonicalSchema.readSubCategory(task),
        'task_description': CanonicalSchema.readCheckpoint(task),
        'observation_summary': CanonicalSchema.readObservation(task),
        'severity_classification': sev,
        'nc_category': ncCategory,
        'root_cause': rootCause,
        'is_material_related': rootCause.toLowerCase().contains('material'),
        'pi_number': (task['pi_number'] ?? '').toString().trim(),
        'pi_status': (task['pi_status'] ?? '').toString().trim(),
        'status': isCorrected ? 'Close' : 'Open',
        'action_plan':
            (task[CanonicalSchema.actionPlan] ?? '').toString().trim(),
        'plan_date':
            targetDt != null ? DateFormat('dd.MM.yyyy').format(targetDt) : '',
        'date_of_closure':
            closureDt != null ? DateFormat('dd.MM.yyyy').format(closureDt) : '',
        'action_taken': CanonicalSchema.readClosureRemark(task),
        'days_taken': daysTaken,
        'finding_photos': findingPhotos,
        'closure_photo': closurePhotos.isNotEmpty ? closurePhotos.first : '',
        'pm_type': pmType,
        'pm_lead': pmLead,
        'pm_team': pmTeam,
        'pm_plan_date': pmPlanDateStr,
        'pm_done_date': pmDoneDateStr,
        'overall_score': summary.overallScore,
        'overall_compliance_pct': summary.overallCompliance,
        'workman_score': summary.workmanScore,
        'workman_compliance_pct': summary.workmanCompliance,
        'workman_penalty_applied': isWorkman ? penalty : 0,
        'approved_by_manager': approvedByName,
        'approval_timestamp': FieldValue.serverTimestamp(),
      };
    }

    // Identify stale MIS records for this audit that should be deleted
    final staleRefs = <DocumentReference<Map<String, dynamic>>>[];
    try {
      final existingSnap = await misCollection
          .where('audit_id', isEqualTo: auditId)
          .get()
          .timeout(const Duration(seconds: 8));
      for (final doc in existingSnap.docs) {
        if (!targetMisDocs.containsKey(doc.id)) {
          staleRefs.add(doc.reference);
        }
      }
    } catch (e) {
      debugPrint('ManagerMisSyncService: existing MIS lookup notice: $e');
    }

    // Commit deletions and upserts in chunked WriteBatches
    final ops = <_MisBatchOp>[
      for (final ref in staleRefs) _MisBatchOp.delete(ref),
      for (final entry in targetMisDocs.entries)
        _MisBatchOp.set(misCollection.doc(entry.key), entry.value),
    ];

    for (var i = 0; i < ops.length; i += _maxBatchOps) {
      final end = (i + _maxBatchOps < ops.length) ? i + _maxBatchOps : ops.length;
      final batch = firestore.batch();
      for (var j = i; j < end; j++) {
        final op = ops[j];
        if (op.isDelete) {
          batch.delete(op.ref);
        } else {
          batch.set(op.ref, op.data!);
        }
      }
      await batch.commit();
    }

    return summary;
  }
}

class _MisBatchOp {
  final DocumentReference<Map<String, dynamic>> ref;
  final Map<String, dynamic>? data;
  final bool isDelete;

  const _MisBatchOp.set(this.ref, this.data) : isDelete = false;
  const _MisBatchOp.delete(this.ref)
      : data = null,
        isDelete = true;
}
