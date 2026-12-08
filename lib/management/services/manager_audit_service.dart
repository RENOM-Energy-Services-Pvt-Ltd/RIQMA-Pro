import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/user_session_provider.dart';
import '../../services/activity_log_service.dart';
import '../../services/audit_nc_id_service.dart';
import '../../utils/canonical_schema.dart';
import 'manager_mis_sync_service.dart';

/// Review queue buckets for submitted audits.
enum AuditReviewBucket {
  pendingReview,
  correction,
  approved,
  selfReview,
}

/// Typed task item extracted from `audit_submissions.audit_data`.
class AuditTaskEntry {
  /// Task map key inside `audit_data`.
  final String key;

  /// Raw task map.
  final Map<String, dynamic> raw;

  /// Checkpoint / question title.
  final String question;

  /// Main category name.
  final String mainCategory;

  /// Sub-category name.
  final String subCategory;

  /// Normalized status (`OK`, `Not OK`, `NA`, or raw string).
  final String status;

  /// Severity (`CF`, `MCF`, `Aobs`, or empty).
  final String severity;

  /// Observation text.
  final String observation;

  /// Auditor remarks text.
  final String remarks;

  /// Root cause string.
  final String rootCause;

  /// Remediation action plan.
  final String actionPlan;

  /// NC category label.
  final String ncCategory;

  /// Material PI status.
  final String piStatus;

  /// Material PI number.
  final String piNumber;

  /// Engineering SOP reference name.
  final String referenceName;

  /// Target date if specified.
  final DateTime? targetDate;

  /// Whether closed on the spot during the audit.
  final bool isCorrected;

  /// Closure remark if corrected during audit.
  final String closureRemark;

  /// Evidence photo URLs.
  final List<String> photos;

  /// Closure photo URLs.
  final List<String> closurePhotos;

  /// Task-level manager review decision (`Approved`, `Correction`, or null).
  final String? adminStatus;

  /// Task-level manager review comment.
  final String? adminRemarks;

  /// Standardized hierarchical NC Unique ID (only present on Not OK checkpoints).
  final String ncUniqueId;

  /// Creates an [AuditTaskEntry].
  const AuditTaskEntry({
    required this.key,
    required this.raw,
    required this.question,
    required this.mainCategory,
    required this.subCategory,
    required this.status,
    required this.severity,
    required this.observation,
    required this.remarks,
    required this.rootCause,
    required this.actionPlan,
    required this.ncCategory,
    required this.piStatus,
    required this.piNumber,
    required this.referenceName,
    required this.targetDate,
    required this.isCorrected,
    required this.closureRemark,
    required this.photos,
    required this.closurePhotos,
    required this.adminStatus,
    required this.adminRemarks,
    this.ncUniqueId = '',
  });

  /// True when checkpoint failed.
  bool get isNotOk => status.trim().toLowerCase() == 'not ok';

  /// True when checkpoint passed.
  bool get isOk => status.trim().toLowerCase() == 'ok';

  /// True when checkpoint is N/A.
  bool get isNa {
    final norm = status.trim().toLowerCase();
    return norm == 'na' || norm == 'n/a';
  }
}

/// Typed representation of a document in `audit_submissions`.
class AuditSubmissionItem {
  /// Firestore document ID.
  final String id;

  /// Raw Firestore data map.
  final Map<String, dynamic> raw;

  /// State name.
  final String state;

  /// Site name.
  final String site;

  /// Turbine display name/ID.
  final String turbine;

  /// Turbine model name.
  final String turbineModel;

  /// Turbine make.
  final String turbineMake;

  /// WTG rating (kW).
  final String ratingKw;

  /// Customer / IPP name.
  final String customerName;

  /// Auditor Firebase/Renom ID.
  final String auditorId;

  /// Auditor display name.
  final String auditorName;

  /// Linked planning_data document ID if planned.
  final String? planId;

  /// Effective audit date.
  final DateTime auditDate;

  /// Raw status string.
  final String rawStatus;

  /// Normalized review bucket.
  final AuditReviewBucket bucket;

  /// Manager review comment on the submission.
  final String managerComment;

  /// Name of manager who approved the audit.
  final String approvedByName;

  /// Approval timestamp.
  final DateTime? approvedAt;

  /// Maintenance type.
  final String maintenanceType;

  /// Assessment stage.
  final String assessmentStage;

  /// PM lead name.
  final String pmLead;

  /// PM team members.
  final String pmTeam;

  /// Planned maintenance date.
  final DateTime? planMaintenanceDate;

  /// Actual maintenance date.
  final DateTime? actualMaintenanceDate;

  /// Parsed list of tasks from `audit_data`.
  final List<AuditTaskEntry> tasks;

  /// Computed 15-point score & NC summary.
  final AuditScoreSummary scoreSummary;

  /// Standardized Audit Unique ID (`AUD-...`), read at data/service level.
  final String auditUniqueId;

  /// Creates an [AuditSubmissionItem].
  const AuditSubmissionItem({
    required this.id,
    required this.raw,
    required this.state,
    required this.site,
    required this.turbine,
    required this.turbineModel,
    required this.turbineMake,
    required this.ratingKw,
    required this.customerName,
    required this.auditorId,
    required this.auditorName,
    required this.planId,
    required this.auditDate,
    required this.rawStatus,
    required this.bucket,
    required this.managerComment,
    required this.approvedByName,
    required this.approvedAt,
    required this.maintenanceType,
    required this.assessmentStage,
    required this.pmLead,
    required this.pmTeam,
    required this.planMaintenanceDate,
    required this.actualMaintenanceDate,
    required this.tasks,
    required this.scoreSummary,
    this.auditUniqueId = '',
  });

  /// Constructs an [AuditSubmissionItem] from a raw map and document ID.
  factory AuditSubmissionItem.fromMap(
    String id,
    Map<String, dynamic> data, {
    Map<String, String> siteToStateFallback = const <String, String>{},
  }) {
    final rawAuditData = data['audit_data'];
    final auditDataMap = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final tasks = <AuditTaskEntry>[];
    for (final entry in auditDataMap.entries) {
      if (entry.value is! Map) continue;
      final t = Map<String, dynamic>.from(entry.value as Map);
      final rawSev = CanonicalSchema.readSeverity(t);
      final status = (t['status'] ?? '').toString().trim();
      final isNotOk = CanonicalSchema.isNotOkStatus(status);

      tasks.add(
        AuditTaskEntry(
          key: entry.key,
          raw: t,
          question: CanonicalSchema.readCheckpoint(t).isNotEmpty
              ? CanonicalSchema.readCheckpoint(t)
              : 'Checkpoint',
          mainCategory: CanonicalSchema.firstNonEmpty([
            t['main_category_name'],
            t[CanonicalSchema.category],
            'General',
          ]),
          subCategory: CanonicalSchema.readSubCategory(t),
          status: status.isNotEmpty ? status : 'Pending',
          severity: isNotOk && rawSev.isNotEmpty
              ? ManagerMisSyncService.normalizeSeverity(rawSev)
              : (isNotOk ? 'Aobs' : ''),
          observation: CanonicalSchema.readObservation(t),
          remarks: (t['remarks'] ?? '').toString().trim(),
          rootCause: (t[CanonicalSchema.rootCause] ?? '').toString().trim(),
          actionPlan: (t[CanonicalSchema.actionPlan] ?? '').toString().trim(),
          ncCategory: CanonicalSchema.readNcCategory(t),
          piStatus: (t['pi_status'] ?? '').toString().trim(),
          piNumber: (t['pi_number'] ?? '').toString().trim(),
          referenceName: '',
          targetDate: CanonicalSchema.parseDate(t['target_date']),
          isCorrected: t['is_corrected'] == true,
          closureRemark: CanonicalSchema.readClosureRemark(t),
          photos: CanonicalSchema.readAuditPhotos(t),
          closurePhotos: CanonicalSchema.readClosurePhotos(t),
          adminStatus: t['admin_status']?.toString().trim(),
          adminRemarks: t['admin_remarks']?.toString().trim(),
          ncUniqueId: CanonicalSchema.readNcUniqueId(t),
        ),
      );
    }

    tasks.sort((a, b) {
      if (a.isNotOk != b.isNotOk) return a.isNotOk ? -1 : 1;
      if (a.isNotOk && b.isNotOk) {
        final cmp = AuditNcIdService.compareNcIdsForAudit(
          a.ncUniqueId,
          b.ncUniqueId,
        );
        if (cmp != 0) return cmp;
      }
      return a.key.compareTo(b.key);
    });

    final summary = ManagerMisSyncService.computeScoreSummary(
      auditData: auditDataMap,
    );

    final auditDate = CanonicalSchema.parseDate(data['timestamp']) ??
        CanonicalSchema.parseDate(data['audit_date']) ??
        CanonicalSchema.parseDate(data['actual_date_of_maintenance']) ??
        CanonicalSchema.parseDate(data['actual_date_maintenance']) ??
        CanonicalSchema.parseDate(data['completed_at']) ??
        CanonicalSchema.parseDate(data['created_at']) ??
        DateTime.now();

    final rawPmTeam = data['pm_team_members'] ?? data['pm_team'];
    final pmTeam = rawPmTeam is List
        ? rawPmTeam
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : (rawPmTeam?.toString().trim() ?? '');

    final rawPlanId = data['plan_id']?.toString().trim();
    final resolvedSite = CanonicalSchema.firstNonEmpty([
      data['site_name'],
      data['site'],
      'Unknown Site',
    ]);
    final directState =
        CanonicalSchema.firstNonEmpty([data['state_name'], data['state']]);
    final resolvedState = directState.isNotEmpty
        ? directState
        : (siteToStateFallback[resolvedSite.toLowerCase()] ?? '');

    final rawTurbine = CanonicalSchema.firstNonEmpty([
      data['turbine_name'],
      data['turbine'],
      data['turbine_id'],
      data['turbineId'],
      'Unknown Turbine',
    ]);
    final resolvedTurbine = CanonicalSchema.resolveTurbineLabel(rawTurbine);

    return AuditSubmissionItem(
      id: id,
      auditUniqueId: CanonicalSchema.readAuditUniqueId(data),
      raw: data,
      state: resolvedState,
      site: resolvedSite,
      turbine: resolvedTurbine.isNotEmpty ? resolvedTurbine : rawTurbine,
      turbineModel: CanonicalSchema.firstNonEmpty([
        data['turbine_model'],
        data['turbine_model_name'],
        data['model'],
        data['model_name'],
      ]),
      turbineMake: (data['turbine_make'] ?? '').toString().trim(),
      ratingKw: CanonicalSchema.firstNonEmpty([
        data['wtg_rating'],
        data['rating_kw'],
        data['turbine_rating'],
      ]),
      customerName: (data['customer_name'] ?? '').toString().trim(),
      auditorId: (data['auditor_id'] ?? '').toString().trim(),
      auditorName: CanonicalSchema.firstNonEmpty([
        data['auditor_name'],
        data['auditor_email'],
        'Auditor',
      ]),
      planId: (rawPlanId != null &&
              rawPlanId.isNotEmpty &&
              rawPlanId.toLowerCase() != 'unplanned')
          ? rawPlanId
          : null,
      auditDate: auditDate,
      rawStatus: (data['status'] ?? '').toString().trim(),
      bucket: ManagerAuditService.classifyAuditStatus(data),
      managerComment: (data['manager_comment'] ?? '').toString().trim(),
      approvedByName: CanonicalSchema.firstNonEmpty([
        data['approved_by_name'],
        data['reviewed_by_name'],
      ]),
      approvedAt: CanonicalSchema.parseDate(data['approved_at']) ??
          CanonicalSchema.parseDate(data['reviewed_at']),
      maintenanceType: (data['maintenance_type'] ?? '').toString().trim(),
      assessmentStage: (data['assessment_stage'] ?? '').toString().trim(),
      pmLead: CanonicalSchema.firstNonEmpty([
        data['pm_team_leader'],
        data['pm_lead'],
      ]),
      pmTeam: pmTeam,
      planMaintenanceDate: CanonicalSchema.parseDate(
        data['plan_date_of_maintenance'] ?? data['plan_date_maintenance'],
      ),
      actualMaintenanceDate: CanonicalSchema.parseDate(
        data['actual_date_of_maintenance'] ?? data['actual_date_maintenance'],
      ),
      tasks: tasks,
      scoreSummary: summary,
    );
  }
}

/// Service for streaming and executing Manager/Admin/SuperAdmin audit reviews.
class ManagerAuditService {
  ManagerAuditService._();

  /// Shared singleton instance.
  static final ManagerAuditService instance = ManagerAuditService._();

  final Map<String, String> _siteToStateFallback = <String, String>{};
  bool _lookupsLoaded = false;

  Future<void> _ensureLookupsLoaded() async {
    if (_lookupsLoaded) return;
    _lookupsLoaded = true;
    await CanonicalSchema.preloadTurbineNames();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('sites')
          .get()
          .timeout(const Duration(seconds: 6));
      for (final d in snap.docs) {
        final sData = d.data();
        final sName = CanonicalSchema.firstNonEmpty([
          sData['site_name'],
          sData['name'],
          sData['site'],
        ]);
        final stName = CanonicalSchema.firstNonEmpty([
          sData['state_name'],
          sData['state'],
        ]);
        if (sName.isNotEmpty && stName.isNotEmpty) {
          _siteToStateFallback[sName.toLowerCase()] = stName;
        }
      }
    } catch (_) {}
  }

  /// Canonical status classifier handling legacy and web/mobile status fields.
  static AuditReviewBucket classifyAuditStatus(Map<String, dynamic> data) {
    final docStatus = (data['status'] ?? '').toString().trim().toLowerCase();
    final adminStatus =
        (data['admin_status'] ?? '').toString().trim().toLowerCase();
    final managerStatus =
        (data['manager_status'] ?? '').toString().trim().toLowerCase();
    final reviewStatus =
        (data['manager_review_status'] ?? '').toString().trim().toLowerCase();

    if (docStatus == 'approved' ||
        docStatus == 'manager_approved' ||
        docStatus == 'completed_approved' ||
        adminStatus == 'approved' ||
        managerStatus == 'approved' ||
        reviewStatus == 'approved') {
      return AuditReviewBucket.approved;
    }

    if (docStatus == 'correction' ||
        docStatus == 'returned' ||
        docStatus == 'rejected' ||
        docStatus == 'needs_correction' ||
        adminStatus == 'correction' ||
        managerStatus == 'correction' ||
        reviewStatus == 'correction') {
      return AuditReviewBucket.correction;
    }

    if (docStatus == 'pending_self_review' || docStatus == 'draft') {
      return AuditReviewBucket.selfReview;
    }

    if (docStatus == 'pending' ||
        docStatus == 'pending_manager_approval' ||
        docStatus == 'pending_approval' ||
        docStatus == 'submitted' ||
        docStatus == 'pending_review' ||
        docStatus == 'pending_2' ||
        docStatus == 'pending_3' ||
        docStatus == 'pending_4' ||
        docStatus.startsWith('pending_')) {
      return AuditReviewBucket.pendingReview;
    }

    // Fallback: inspect task-level admin_status
    final auditData = data['audit_data'];
    if (auditData is Map && auditData.isNotEmpty) {
      var hasDecision = false;
      var hasCorrection = false;
      var allApproved = true;

      for (final rawTask in auditData.values) {
        if (rawTask is Map) {
          final tStatus =
              (rawTask['admin_status'] ?? '').toString().trim().toLowerCase();
          if (tStatus.isNotEmpty) {
            hasDecision = true;
            if (tStatus == 'correction') {
              hasCorrection = true;
              allApproved = false;
            } else if (tStatus != 'approved') {
              allApproved = false;
            }
          }
        }
      }

      if (hasCorrection) return AuditReviewBucket.correction;
      if (hasDecision && allApproved) return AuditReviewBucket.approved;
    }

    return AuditReviewBucket.pendingReview;
  }

  /// Watches all `audit_submissions` filtered by optional [assignedState].
  Stream<List<AuditSubmissionItem>> watchAudits({String? assignedState}) {
    final hasStateFilter =
        !UserSessionProvider.isNonTerritorialState(assignedState);
    final targetState = assignedState?.trim().toLowerCase() ?? '';

    return FirebaseFirestore.instance
        .collection('audit_submissions')
        .snapshots()
        .asyncMap((snapshot) async {
      await _ensureLookupsLoaded();
      final items = <AuditSubmissionItem>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final item = AuditSubmissionItem.fromMap(
          doc.id,
          data,
          siteToStateFallback: _siteToStateFallback,
        );
        if (hasStateFilter) {
          final docState = item.state.trim().toLowerCase();
          if (docState.isNotEmpty && docState != targetState) {
            continue;
          }
        }
        items.add(item);
      }
      items.sort((a, b) => b.auditDate.compareTo(a.auditDate));
      return items;
    });
  }

  /// Updates a single task's `admin_status` (`Approved` / `Correction`) and `admin_remarks`.
  Future<void> updateTaskReviewMark({
    required String auditId,
    required String taskKey,
    required String adminStatus,
    String? adminRemarks,
  }) async {
    final updates = <String, dynamic>{
      'audit_data.$taskKey.admin_status': adminStatus,
    };
    if (adminRemarks != null) {
      updates['audit_data.$taskKey.admin_remarks'] = adminRemarks.trim();
    }
    await FirebaseFirestore.instance
        .collection('audit_submissions')
        .doc(auditId)
        .update(updates);
  }

  /// Approves an audit submission, syncs flattened NC records to `SQA RIQMA MIS`,
  /// updates any linked `planning_data` record, logs activity, and notifies auditor.
  Future<AuditScoreSummary> approveAudit({
    required AuditSubmissionItem item,
    required UserSession reviewer,
    String? managerComment,
    Map<String, ({String status, String remarks})>? taskReviewUpdates,
  }) async {
    final firestore = FirebaseFirestore.instance;
    final docRef = firestore.collection('audit_submissions').doc(item.id);

    // Prepare updated in-memory audit_data copy for accurate MIS sync
    final updatedRaw = Map<String, dynamic>.from(item.raw);
    final rawAuditData = updatedRaw['audit_data'];
    final auditDataCopy = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final firestoreUpdates = <String, dynamic>{};
    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        firestoreUpdates['audit_data.${entry.key}.admin_status'] =
            entry.value.status;
        firestoreUpdates['audit_data.${entry.key}.admin_remarks'] =
            entry.value.remarks;
        if (auditDataCopy[entry.key] is Map) {
          final taskCopy =
              Map<String, dynamic>.from(auditDataCopy[entry.key] as Map);
          taskCopy['admin_status'] = entry.value.status;
          taskCopy['admin_remarks'] = entry.value.remarks;
          auditDataCopy[entry.key] = taskCopy;
        }
      }
    }
    updatedRaw['audit_data'] = auditDataCopy;

    final summary = await ManagerMisSyncService.instance.syncAuditToMIS(
      auditId: item.id,
      auditDocData: updatedRaw,
      approvedByName: reviewer.name,
    );

    final trimmedComment = (managerComment ?? '').trim();
    firestoreUpdates.addAll(<String, dynamic>{
      'status': 'approved',
      'admin_status': 'Approved',
      'manager_status': 'approved',
      'manager_review_status': 'approved',
      'approved_by': reviewer.actorId,
      'approved_by_name': reviewer.name,
      'approved_at': FieldValue.serverTimestamp(),
      'reviewed_by': reviewer.actorId,
      'reviewed_by_name': reviewer.name,
      'reviewed_at': FieldValue.serverTimestamp(),
      'manager_comment': trimmedComment,
      'overall_score': summary.overallScore,
      'workman_score': summary.workmanScore,
      'overall_compliance': summary.overallCompliance,
      'workman_compliance': summary.workmanCompliance,
    });

    await docRef.update(firestoreUpdates);

    if (item.planId != null && item.planId!.isNotEmpty) {
      try {
        await firestore.collection('planning_data').doc(item.planId).update({
          'status': 'completed',
          'admin_status': 'approved',
          'manager_status': 'approved',
          'linked_audit_id': item.id,
        });
      } catch (e) {
        debugPrint('ManagerAuditService: Linked plan update notice: $e');
      }
    }

    await ActivityLogService.instance.logActivity(
      actionType: 'REPORT_APPROVE',
      description:
          'Approved audit for ${item.turbine} (${item.site}) with score ${summary.overallScore}/15',
      metadata: <String, dynamic>{
        'auditId': item.id,
        'siteName': item.site,
        'turbineName': item.turbine,
        'stateName': item.state,
        'overallScore': summary.overallScore,
      },
    );

    if (item.auditorId.isNotEmpty) {
      try {
        await firestore.collection('notifications').add({
          'recipient_id': item.auditorId,
          'title': 'Audit Approved',
          'body':
              '${reviewer.name} approved your audit for ${item.turbine} (${item.site}).',
          'is_read': false,
          'link': item.id,
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }

    return summary;
  }

  /// Sends an audit back to the auditor for correction with mandatory directive.
  Future<void> sendForCorrection({
    required AuditSubmissionItem item,
    required UserSession reviewer,
    required String managerComment,
    Map<String, ({String status, String remarks})>? taskReviewUpdates,
  }) async {
    final firestore = FirebaseFirestore.instance;
    final docRef = firestore.collection('audit_submissions').doc(item.id);
    final trimmedComment = managerComment.trim();

    final updates = <String, dynamic>{
      'status': 'correction',
      'admin_status': 'Correction',
      'manager_status': 'correction',
      'manager_review_status': 'correction',
      'manager_comment': trimmedComment,
      'reviewed_by': reviewer.actorId,
      'reviewed_by_name': reviewer.name,
      'reviewed_at': FieldValue.serverTimestamp(),
    };

    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        updates['audit_data.${entry.key}.admin_status'] = entry.value.status;
        updates['audit_data.${entry.key}.admin_remarks'] = entry.value.remarks;
      }
    }

    await docRef.update(updates);

    await ActivityLogService.instance.logActivity(
      actionType: 'REPORT_CORRECTION',
      description:
          'Returned audit for ${item.turbine} (${item.site}) for correction',
      metadata: <String, dynamic>{
        'auditId': item.id,
        'siteName': item.site,
        'turbineName': item.turbine,
        'stateName': item.state,
        'comment': trimmedComment,
      },
    );

    if (item.auditorId.isNotEmpty) {
      try {
        await firestore.collection('notifications').add({
          'recipient_id': item.auditorId,
          'title': 'Audit Returned for Correction',
          'body':
              '${reviewer.name} requested corrections on ${item.turbine} (${item.site}): $trimmedComment',
          'is_read': false,
          'link': item.id,
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }
}
