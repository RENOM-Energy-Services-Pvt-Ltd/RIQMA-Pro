import 'package:cloud_firestore/cloud_firestore.dart';

/// Canonical Firestore schema helper shared between RIQMA-Pro mobile and web.
class CanonicalSchema {
  CanonicalSchema._();

  static const String closureRemark = 'closure_remark';
  static const String closureDate = 'closure_date';
  static const String closurePhotos = 'closure_photos';
  static const String photos = 'photos';
  static const String severity = 'severity';
  static const String auditDate = 'audit_date';
  static const String checkpoint = 'checkpoint';
  static const String observation = 'observation';
  static const String rootCause = 'root_cause';
  static const String actionPlan = 'action_plan';
  static const String category = 'category';
  static const String subCategory = 'sub_category';
  static const String ncCategory = 'nc_category';
  static const String referenceName = 'reference_name';
  static const String auditUniqueId = 'audit_unique_id';
  static const String auditSeq = 'audit_seq';
  static const String auditPeriodKey = 'audit_period_key';
  static const String storageBasePath = 'storage_base_path';
  static const String ncUniqueId = 'nc_unique_id';
  static const String ncSortKey = 'nc_sort_key';

  // 4-stage OMS NC Closure workflow fields
  static const String closureWorkflowStage = 'closure_workflow_stage';
  static const String workflowHistory = 'workflow_history';
  static const String reworkTarget = 'rework_target';
  static const String returnReason = 'return_reason';
  static const String returnedByName = 'returned_by_name';
  static const String returnedByRole = 'returned_by_role';
  static const String returnedAt = 'returned_at';
  static const String assignedEngineerId = 'assigned_engineer_id';
  static const String assignedEngineerName = 'assigned_engineer_name';
  static const String engineerSubmittedBy = 'engineer_submitted_by';
  static const String engineerSubmittedById = 'engineer_submitted_by_id';
  static const String engineerSubmittedAt = 'engineer_submitted_at';
  static const String inchargeReviewedBy = 'incharge_reviewed_by';
  static const String inchargeReviewedById = 'incharge_reviewed_by_id';
  static const String inchargeReviewedAt = 'incharge_reviewed_at';
  static const String inchargeRemark = 'incharge_remark';
  static const String auditorVerifiedBy = 'auditor_verified_by';
  static const String auditorVerifiedById = 'auditor_verified_by_id';
  static const String auditorVerifiedAt = 'auditor_verified_at';
  static const String auditorRemark = 'auditor_remark';
  static const String managerApprovedBy = 'manager_approved_by';
  static const String managerApprovedById = 'manager_approved_by_id';
  static const String managerApprovedAt = 'manager_approved_at';
  static const String managerRemark = 'manager_remark';
  static const String piStatus = 'pi_status';
  static const String piNumber = 'pi_number';
  static const String isMaterialRelated = 'is_material_related';

  static String readWorkflowStage(Map<String, dynamic> map) {
    final raw = firstNonEmpty([
      map[closureWorkflowStage],
      map['workflow_stage'],
    ]).toLowerCase();

    switch (raw) {
      case 'open':
      case 'rework_engineer':
      case 'rework_incharge':
      case 'pending_site_incharge':
      case 'pending_auditor':
      case 'pending_manager':
      case 'closed_approved':
        return raw;
      case 'rework_required':
        final target = firstNonEmpty([map[reworkTarget]]).toLowerCase();
        return target == 'incharge' ? 'rework_incharge' : 'rework_engineer';
      case 'closed':
      case 'approved':
        return 'closed_approved';
    }

    final legacyStatus = firstNonEmpty([map['closure_status']]).toLowerCase();
    if (map['is_corrected'] == true || legacyStatus == 'closed') {
      return 'closed_approved';
    }
    return 'open';
  }

  static String firstNonEmpty(Iterable<dynamic> values) {
    for (final v in values) {
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') continue;
      return s;
    }
    return '';
  }

  static List<String> _extractUrls(Map<String, dynamic> map, List<String> keys) {
    final out = <String>[];
    void add(dynamic val) {
      if (val == null) return;
      if (val is String) {
        final t = val.trim();
        if (t.isNotEmpty && !out.contains(t)) out.add(t);
      } else if (val is Iterable) {
        for (final item in val) {
          add(item);
        }
      }
    }

    for (final k in keys) {
      add(map[k]);
    }
    return out;
  }

  static List<String> readAuditPhotos(Map<String, dynamic> map) => _extractUrls(
        map,
        const [
          photos,
          'audit_photos',
          'evidence_photos',
          'photo_urls',
          'finding_photos',
          'images',
          'image_urls',
          'nc_photos',
          'photo',
          'photo_url',
          'evidence_photo_url',
        ],
      );

  static List<String> readClosurePhotos(Map<String, dynamic> map) =>
      _extractUrls(
        map,
        const [
          closurePhotos,
          'closure_photo',
          'closure_photo_url',
          'closure_photo_urls',
          'closing_photo',
          'closing_photos',
          'closure_evidence',
          'action_photo',
          'action_photos',
        ],
      );

  static String readClosureRemark(Map<String, dynamic> map) => firstNonEmpty([
        map[closureRemark],
        map['action_remark'],
        map['action_taken'],
        map['closure_remarks'],
        map['closing_remark'],
      ]);

  static String readCheckpoint(Map<String, dynamic> map) => firstNonEmpty([
        map[checkpoint],
        map['checkpoint_title'],
        map['task_name'],
        map['title'],
        map['question'],
        map['checkpoint_name'],
        map['task'],
      ]);

  static String readObservation(Map<String, dynamic> map) => firstNonEmpty([
        map[observation],
        map['problem_description'],
        map['finding'],
        map['description'],
        map['comment'],
        map['remarks'],
      ]);

  static String readSubCategory(Map<String, dynamic> map) => firstNonEmpty([
        map[subCategory],
        map['sub_category_name'],
        map['subCategory'],
        map['subcategory'],
        map[category],
        map['main_category_name'],
      ]);

  static String readSeverity(Map<String, dynamic> map) => firstNonEmpty([
        map[severity],
        map['sub_status'],
        map['nc_criticality'],
        map['level'],
      ]);

  static DateTime? parseDate(dynamic val) {
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is String) return DateTime.tryParse(val.trim());
    return null;
  }

  static String readReferenceName(Map<String, dynamic> map) => firstNonEmpty([
        map[referenceName],
        map['ref_name'],
        map['referenceoftask'],
      ]);

  static String readCategory(Map<String, dynamic> map) => firstNonEmpty([
        map[category],
        map['main_category_name'],
        map['main_category'],
      ]);

  static String readAuditUniqueId(Map<String, dynamic> map) => firstNonEmpty([
        map[auditUniqueId],
      ]);

  static String readNcUniqueId(Map<String, dynamic> map) => firstNonEmpty([
        map[ncUniqueId],
      ]);

  static String readStorageBasePath(Map<String, dynamic> map) => firstNonEmpty([
        map[storageBasePath],
      ]);

  static bool isNotOkStatus(dynamic rawStatus) {
    final s = (rawStatus ?? '').toString().trim().toLowerCase();
    return s == 'not ok' || s == 'not_ok' || s == 'notok';
  }

  static bool isOkStatus(dynamic rawStatus) =>
      (rawStatus ?? '').toString().trim().toLowerCase() == 'ok';

  static bool isNaStatus(dynamic rawStatus) {
    final s = (rawStatus ?? '').toString().trim().toLowerCase();
    return s == 'na' || s == 'n/a' || s == 'not applicable';
  }

  static bool isGenuineNcTask(Map<dynamic, dynamic> task) =>
      isNotOkStatus(task['status']);

  static void clearNcFieldsFromTask(Map<String, dynamic> task) {
    const keysToRemove = <String>[
      ncUniqueId,
      ncSortKey,
      'ref_order',
      'main_cat_order',
      'task_seq',
      ncCategory,
      severity,
      actionPlan,
      rootCause,
      closureRemark,
      closureDate,
      closurePhotos,
    ];
    for (final k in keysToRemove) {
      task.remove(k);
    }
  }
}
