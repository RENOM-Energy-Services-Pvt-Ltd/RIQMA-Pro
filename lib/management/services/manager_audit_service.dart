import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/user_session_provider.dart';
import '../../services/activity_log_service.dart';
import '../../services/audit_nc_id_service.dart';
import '../../services/firestore_collection_cache.dart';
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
          mainCategory: CanonicalSchema.readCategory(t).isNotEmpty
              ? CanonicalSchema.readCategory(t)
              : 'General',
          subCategory: CanonicalSchema.readSubCategory(t),
          status: status.isNotEmpty ? status : 'Pending',
          severity: isNotOk && rawSev.isNotEmpty
              ? ManagerMisSyncService.normalizeSeverity(rawSev)
              : (isNotOk ? 'Aobs' : ''),
          observation: CanonicalSchema.readObservation(t),
          remarks: (t['remarks'] ?? '').toString().trim(),
          rootCause: CanonicalSchema.readRootCause(t),
          actionPlan: CanonicalSchema.readActionPlan(t),
          ncCategory: CanonicalSchema.readNcCategory(t),
          piStatus: CanonicalSchema.readMaterialStatus(t),
          piNumber: (t['pi_number'] ?? '').toString().trim(),
          referenceName: CanonicalSchema.readReferenceName(t),
          targetDate: CanonicalSchema.parseDate(t['target_date']),
          isCorrected: CanonicalSchema.isClosedDuringAudit(t),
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

    final auditDate = CanonicalSchema.readAuditDate(
          data,
          extraKeys: const [
            'actual_date_of_maintenance',
            'actual_date_maintenance',
            'completed_at',
          ],
          preferTimestampFirst: true,
        ) ??
        DateTime.now();

    final rawPmTeam = data['pm_team_members'] ?? data['pm_team'];
    final pmTeam = rawPmTeam is List
        ? rawPmTeam
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : (rawPmTeam?.toString().trim() ?? '');

    final rawPlanId = data['plan_id']?.toString().trim();
    final rawSite = CanonicalSchema.readSiteName(data);
    final resolvedSite = rawSite.isNotEmpty ? rawSite : 'Unknown Site';
    final directState = CanonicalSchema.readStateName(data);
    final resolvedState = directState.isNotEmpty
        ? directState
        : (siteToStateFallback[resolvedSite.toLowerCase()] ?? '');

    final rawTurbine = CanonicalSchema.readTurbineName(data);
    final resolvedTurbine =
        rawTurbine.isNotEmpty ? rawTurbine : 'Unknown Turbine';

    return AuditSubmissionItem(
      id: id,
      auditUniqueId: CanonicalSchema.readAuditUniqueId(data),
      raw: data,
      state: resolvedState,
      site: resolvedSite,
      turbine: resolvedTurbine,
      turbineModel: CanonicalSchema.readTurbineModel(data),
      turbineMake: (data['turbine_make'] ?? '').toString().trim(),
      ratingKw: CanonicalSchema.firstNonEmpty([
        data['wtg_rating'],
        data['rating_kw'],
        data['turbine_rating'],
      ]),
      customerName: CanonicalSchema.readCustomerName(data),
      auditorId: CanonicalSchema.readAuditorId(data),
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

  static const int _maxBatchOps = 400;

  final Map<String, String> _siteToStateFallback = <String, String>{};

  Future<void> _ensureLookupsLoaded() async {
    await CanonicalSchema.preloadMasterLookups();
    if (_siteToStateFallback.isNotEmpty) return;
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
        final stName = CanonicalSchema.readStateName(sData);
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
    final parsedById = <String, AuditSubmissionItem>{};
    var initialized = false;
    var lastLookupGen = -1;

    bool matchesScope(AuditSubmissionItem item) {
      if (!hasStateFilter) return true;
      final docState = item.state.trim().toLowerCase();
      return docState.isEmpty || docState == targetState;
    }

    return FirestoreCollectionCache.instance
        .watchAuditSubmissions()
        .asyncMap((snapshot) async {
      await _ensureLookupsLoaded();
      final currentLookupGen = CanonicalSchema.masterLookupsGeneration;

      if (!initialized ||
          lastLookupGen != currentLookupGen ||
          snapshot.docChanges.isEmpty) {
        parsedById.clear();
        for (final doc in snapshot.docs) {
          final item = AuditSubmissionItem.fromMap(
            doc.id,
            doc.data(),
            siteToStateFallback: _siteToStateFallback,
          );
          if (matchesScope(item)) {
            parsedById[doc.id] = item;
          }
        }
        initialized = true;
        lastLookupGen = currentLookupGen;
      } else {
        for (final change in snapshot.docChanges) {
          final docId = change.doc.id;
          if (change.type == DocumentChangeType.removed) {
            parsedById.remove(docId);
          } else {
            final data = change.doc.data();
            if (data == null) {
              parsedById.remove(docId);
            } else {
              final item = AuditSubmissionItem.fromMap(
                docId,
                data,
                siteToStateFallback: _siteToStateFallback,
              );
              if (matchesScope(item)) {
                parsedById[docId] = item;
              } else {
                parsedById.remove(docId);
              }
            }
          }
        }
      }

      final items = parsedById.values.toList()
        ..sort((a, b) => b.auditDate.compareTo(a.auditDate));
      return items;
    });
  }

  /// Updates a single task's `admin_status` (`approved` / `correction`) and `admin_remarks`.
  Future<void> updateTaskReviewMark({
    required String auditId,
    required String taskKey,
    required String adminStatus,
    String? adminRemarks,
  }) async {
    final updates = <String, dynamic>{
      'audit_data.$taskKey.admin_status': adminStatus.trim().toLowerCase(),
    };
    if (adminRemarks != null) {
      updates['audit_data.$taskKey.admin_remarks'] = adminRemarks.trim();
    }
    await FirebaseFirestore.instance
        .collection('audit_submissions')
        .doc(auditId)
        .update(updates);
  }

  /// Approves an audit submission, syncs flattened NC records to `SQA RIQMA MIS`
  /// and `ncs`, updates any linked `planning_data` record, logs activity, and notifies auditor.
  Future<AuditScoreSummary> approveAudit({
    required AuditSubmissionItem item,
    required UserSession reviewer,
    String? managerComment,
    Map<String, ({String status, String remarks})>? taskReviewUpdates,
  }) async {
    final firestore = FirebaseFirestore.instance;
    await CanonicalSchema.preloadMasterLookups(firestore: firestore);
    final docRef = firestore.collection('audit_submissions').doc(item.id);

    // Prepare updated in-memory audit_data copy for accurate MIS & NC sync
    final updatedRaw = Map<String, dynamic>.from(item.raw);
    final rawAuditData = updatedRaw['audit_data'];
    final auditDataCopy = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final firestoreUpdates = <String, dynamic>{};
    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        final normStatus = entry.value.status.trim().toLowerCase();
        firestoreUpdates['audit_data.${entry.key}.admin_status'] = normStatus;
        firestoreUpdates['audit_data.${entry.key}.admin_remarks'] =
            entry.value.remarks;
        if (auditDataCopy[entry.key] is Map) {
          final taskCopy =
              Map<String, dynamic>.from(auditDataCopy[entry.key] as Map);
          taskCopy['admin_status'] = normStatus;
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
      'admin_status': 'approved',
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

    await _syncNcsCollectionForAudit(
      firestore: firestore,
      auditDocRef: docRef,
      item: item,
      auditDocData: updatedRaw,
      auditData: auditDataCopy,
    );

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
      final msg =
          '${reviewer.name} approved your audit for ${item.turbine} (${item.site}).';
      try {
        await firestore.collection('notifications').add({
          'targetUserId': item.auditorId,
          'recipient_id': item.auditorId,
          'title': 'Audit Approved',
          'message': msg,
          'body': msg,
          'type': 'audit_approved',
          'auditId': item.id,
          'link': item.id,
          'isRead': false,
          'is_read': false,
          'timestamp': FieldValue.serverTimestamp(),
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }

    return summary;
  }

  /// Upserts deterministic `ncs/{auditId}_{taskKey}` records for genuine `Not OK`
  /// tasks and deletes stale `ncs/{auditId}_*` records changed to `OK`/`NA`.
  Future<void> _syncNcsCollectionForAudit({
    required FirebaseFirestore firestore,
    required DocumentReference<Map<String, dynamic>> auditDocRef,
    required AuditSubmissionItem item,
    required Map<String, dynamic> auditDocData,
    required Map<String, dynamic> auditData,
  }) async {
    final ncsCollection = firestore.collection('ncs');
    final auditDt = CanonicalSchema.readAuditDate(
          auditDocData,
          extraKeys: const [
            'actual_date_of_maintenance',
            'actual_date_maintenance',
            'completed_at',
          ],
          preferTimestampFirst: true,
        ) ??
        item.auditDate;

    final stateId = CanonicalSchema.readStateId(auditDocData);
    final siteId = CanonicalSchema.readSiteId(auditDocData);
    final customerId = CanonicalSchema.readCustomerId(auditDocData);
    final turbineId = CanonicalSchema.readTurbineRawId(auditDocData);
    final turbineModelId = CanonicalSchema.readTurbineModelId(auditDocData);
    final auditUniqueId = CanonicalSchema.readAuditUniqueId(auditDocData);
    final storageBasePath = CanonicalSchema.readStorageBasePath(auditDocData);

    final auditorId = CanonicalSchema.readAuditorId(auditDocData).isNotEmpty
        ? CanonicalSchema.readAuditorId(auditDocData)
        : item.auditorId;
    final auditorEmail = CanonicalSchema.firstNonEmpty([
      auditDocData['auditor_email'],
    ]);
    final auditorName = CanonicalSchema.firstNonEmpty([
      auditDocData['auditor_name'],
      auditorEmail,
      item.auditorName,
    ]);

    final resolvedSite = CanonicalSchema.readSiteName(auditDocData);
    final siteName = resolvedSite.isNotEmpty ? resolvedSite : item.site;
    final resolvedState = CanonicalSchema.readStateName(auditDocData);
    final stateName = resolvedState.isNotEmpty
        ? resolvedState
        : (item.state.isNotEmpty
            ? item.state
            : (_siteToStateFallback[siteName.toLowerCase()] ?? ''));
    final resolvedTurbine = CanonicalSchema.readTurbineName(auditDocData);
    final turbineName =
        resolvedTurbine.isNotEmpty ? resolvedTurbine : item.turbine;
    final resolvedModel = CanonicalSchema.readTurbineModel(auditDocData);
    final turbineModel =
        resolvedModel.isNotEmpty ? resolvedModel : item.turbineModel;

    final targetNcDocs = <String, Map<String, dynamic>>{};

    for (final entry in auditData.entries) {
      if (entry.value is! Map) continue;
      final task = Map<String, dynamic>.from(entry.value as Map);
      if (!CanonicalSchema.isGenuineNcTask(task)) continue;

      final taskKey = entry.key;
      final docId = '${item.id}_$taskKey';

      final isCda = CanonicalSchema.isClosedDuringAudit(task);
      final workflowStage = CanonicalSchema.readWorkflowStage(task);

      late final bool isClosed;
      late final bool isCorrected;
      late final String ncStatus;
      late final String ncClosureStatus;
      late final String ncWorkflowStage;

      if (isCda) {
        isClosed = true;
        isCorrected = true;
        ncStatus = 'closed';
        ncClosureStatus = 'approved';
        ncWorkflowStage = 'closed_approved';
      } else if (workflowStage == 'closed_approved' ||
          CanonicalSchema.isNcClosed(task)) {
        isClosed = true;
        isCorrected = true;
        ncStatus = 'closed';
        ncClosureStatus = 'approved';
        ncWorkflowStage = 'closed_approved';
      } else if (workflowStage == 'pending_site_incharge' ||
          workflowStage == 'pending_auditor' ||
          workflowStage == 'pending_manager') {
        isClosed = false;
        isCorrected = false;
        ncStatus = 'pending_review';
        ncClosureStatus = 'pending_review';
        ncWorkflowStage = workflowStage;
      } else {
        isClosed = false;
        isCorrected = false;
        ncStatus = 'open';
        ncClosureStatus = (workflowStage == 'rework_engineer' ||
                workflowStage == 'rework_incharge')
            ? 'rejected'
            : 'open';
        ncWorkflowStage = workflowStage;
      }

      final severity = ManagerMisSyncService.normalizeSeverity(
        CanonicalSchema.readSeverity(task),
      );
      final category = CanonicalSchema.readCategory(task);
      final resolvedCategory = category.isNotEmpty ? category : 'General';
      final checkpoint = CanonicalSchema.readCheckpoint(task);
      final closureDt = CanonicalSchema.readClosureDate(task) ??
          (isCda ? auditDt : null);
      final ncSortKey =
          (task[CanonicalSchema.ncSortKey] ?? '').toString().trim();

      targetNcDocs[docId] = <String, dynamic>{
        'id': docId,
        'audit_id': item.id,
        'audit_ref': auditDocRef,
        'audit_status': 'approved',
        'task_key': taskKey,
        CanonicalSchema.taskId: CanonicalSchema.readTaskId(task),
        CanonicalSchema.auditUniqueId: auditUniqueId,
        CanonicalSchema.ncUniqueId: CanonicalSchema.readNcUniqueId(task),
        if (ncSortKey.isNotEmpty) CanonicalSchema.ncSortKey: ncSortKey,
        if (storageBasePath.isNotEmpty)
          CanonicalSchema.storageBasePath: storageBasePath,
        CanonicalSchema.stateId: stateId,
        CanonicalSchema.siteId: siteId,
        CanonicalSchema.customerId: customerId,
        CanonicalSchema.turbineId: turbineId,
        CanonicalSchema.turbineModelId: turbineModelId,
        CanonicalSchema.mainCategoryId: CanonicalSchema.readMainCategoryId(task),
        CanonicalSchema.subCategoryId: CanonicalSchema.readSubCategoryId(task),
        CanonicalSchema.referenceId: CanonicalSchema.readReferenceId(task),
        CanonicalSchema.ncCategoryId: CanonicalSchema.readNcCategoryId(task),
        CanonicalSchema.rootCauseId: CanonicalSchema.readRootCauseId(task),
        CanonicalSchema.auditorId: auditorId,
        'auditor_name': auditorName,
        'auditor_email': auditorEmail,
        CanonicalSchema.siteName: siteName,
        CanonicalSchema.stateName: stateName,
        CanonicalSchema.turbineName: turbineName,
        CanonicalSchema.turbineModel: turbineModel,
        CanonicalSchema.category: resolvedCategory,
        CanonicalSchema.subCategory: CanonicalSchema.readSubCategory(task),
        CanonicalSchema.ncCategory: CanonicalSchema.readNcCategory(task),
        CanonicalSchema.referenceName: CanonicalSchema.readReferenceName(task),
        CanonicalSchema.checkpoint:
            checkpoint.isNotEmpty ? checkpoint : 'Checkpoint',
        CanonicalSchema.observation: CanonicalSchema.readObservation(task),
        CanonicalSchema.severity: severity,
        'sub_status': severity,
        CanonicalSchema.rootCause: CanonicalSchema.readRootCause(task),
        CanonicalSchema.actionPlan: CanonicalSchema.readActionPlan(task),
        CanonicalSchema.photos: CanonicalSchema.readAuditPhotos(task),
        CanonicalSchema.closurePhotos: CanonicalSchema.readClosurePhotos(task),
        CanonicalSchema.closureRemark: CanonicalSchema.readClosureRemark(task),
        CanonicalSchema.closedDuringAudit: isCda,
        CanonicalSchema.isClosed: isClosed,
        'is_corrected': isCorrected,
        'status': ncStatus,
        'closure_status': ncClosureStatus,
        CanonicalSchema.closureWorkflowStage: ncWorkflowStage,
        CanonicalSchema.auditDate: Timestamp.fromDate(auditDt),
        CanonicalSchema.closureDate:
            closureDt != null ? Timestamp.fromDate(closureDt) : null,
        'updated_at': FieldValue.serverTimestamp(),
      };
    }

    final staleRefs = <DocumentReference<Map<String, dynamic>>>[];
    try {
      final snaps = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
        ncsCollection.where('audit_id', isEqualTo: item.id).get(),
        ncsCollection.where('audit_ref', isEqualTo: auditDocRef).get(),
      ]).timeout(const Duration(seconds: 8));
      final seenIds = <String>{};
      for (final snap in snaps) {
        for (final doc in snap.docs) {
          if (!seenIds.add(doc.id)) continue;
          if (!targetNcDocs.containsKey(doc.id)) {
            staleRefs.add(doc.reference);
          }
        }
      }
    } catch (e) {
      debugPrint('ManagerAuditService: existing ncs lookup notice: $e');
    }

    final ops = <_NcBatchOp>[
      for (final ref in staleRefs) _NcBatchOp.delete(ref),
      for (final entry in targetNcDocs.entries)
        _NcBatchOp.set(ncsCollection.doc(entry.key), entry.value),
    ];

    for (var i = 0; i < ops.length; i += _maxBatchOps) {
      final end = (i + _maxBatchOps < ops.length) ? i + _maxBatchOps : ops.length;
      final batch = firestore.batch();
      for (var j = i; j < end; j++) {
        final op = ops[j];
        if (op.isDelete) {
          batch.delete(op.ref);
        } else {
          batch.set(op.ref, op.data!, SetOptions(merge: true));
        }
      }
      await batch.commit();
    }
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
      'admin_status': 'correction',
      'manager_status': 'correction',
      'manager_review_status': 'correction',
      'manager_comment': trimmedComment,
      'reviewed_by': reviewer.actorId,
      'reviewed_by_name': reviewer.name,
      'reviewed_at': FieldValue.serverTimestamp(),
    };

    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        updates['audit_data.${entry.key}.admin_status'] =
            entry.value.status.trim().toLowerCase();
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
      final msg =
          '${reviewer.name} requested corrections on ${item.turbine} (${item.site}): $trimmedComment';
      try {
        await firestore.collection('notifications').add({
          'targetUserId': item.auditorId,
          'recipient_id': item.auditorId,
          'title': 'Audit Returned for Correction',
          'message': msg,
          'body': msg,
          'type': 'audit_correction',
          'auditId': item.id,
          'link': item.id,
          'isRead': false,
          'is_read': false,
          'timestamp': FieldValue.serverTimestamp(),
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }
}

class _NcBatchOp {
  final DocumentReference<Map<String, dynamic>> ref;
  final Map<String, dynamic>? data;
  final bool isDelete;

  const _NcBatchOp.set(this.ref, this.data) : isDelete = false;
  const _NcBatchOp.delete(this.ref)
      : data = null,
        isDelete = true;
}
