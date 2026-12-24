import '../../utils/canonical_schema.dart';
import 'oms_user_profile.dart';

/// 4-stage NC closure workflow stages.
enum NcWorkflowStage {
  open,
  reworkEngineer,
  reworkIncharge,
  pendingSiteIncharge,
  pendingAuditor,
  pendingManager,
  closedApproved,
}

extension NcWorkflowStageX on NcWorkflowStage {
  String get key {
    switch (this) {
      case NcWorkflowStage.open:
        return 'open';
      case NcWorkflowStage.reworkEngineer:
        return 'rework_engineer';
      case NcWorkflowStage.reworkIncharge:
        return 'rework_incharge';
      case NcWorkflowStage.pendingSiteIncharge:
        return 'pending_site_incharge';
      case NcWorkflowStage.pendingAuditor:
        return 'pending_auditor';
      case NcWorkflowStage.pendingManager:
        return 'pending_manager';
      case NcWorkflowStage.closedApproved:
        return 'closed_approved';
    }
  }

  String get displayLabel {
    switch (this) {
      case NcWorkflowStage.open:
        return 'Open';
      case NcWorkflowStage.reworkEngineer:
        return 'Rework (Engineer)';
      case NcWorkflowStage.reworkIncharge:
        return 'Rework (Incharge)';
      case NcWorkflowStage.pendingSiteIncharge:
        return 'Incharge Review';
      case NcWorkflowStage.pendingAuditor:
        return 'Auditor Verify';
      case NcWorkflowStage.pendingManager:
        return 'Manager Approval';
      case NcWorkflowStage.closedApproved:
        return 'Approved & Closed';
    }
  }

  String get shortLabel {
    switch (this) {
      case NcWorkflowStage.open:
        return 'Open';
      case NcWorkflowStage.reworkEngineer:
        return 'Rework Eng';
      case NcWorkflowStage.reworkIncharge:
        return 'Rework L2';
      case NcWorkflowStage.pendingSiteIncharge:
        return 'L2 Review';
      case NcWorkflowStage.pendingAuditor:
        return 'Auditor';
      case NcWorkflowStage.pendingManager:
        return 'Manager';
      case NcWorkflowStage.closedApproved:
        return 'Closed';
    }
  }

  /// Step index 1..4 in the cycle stepper.
  int get stepIndex {
    switch (this) {
      case NcWorkflowStage.open:
      case NcWorkflowStage.reworkEngineer:
        return 1;
      case NcWorkflowStage.pendingSiteIncharge:
      case NcWorkflowStage.reworkIncharge:
        return 2;
      case NcWorkflowStage.pendingAuditor:
        return 3;
      case NcWorkflowStage.pendingManager:
      case NcWorkflowStage.closedApproved:
        return 4;
    }
  }

  bool get isRework =>
      this == NcWorkflowStage.reworkEngineer ||
      this == NcWorkflowStage.reworkIncharge;

  bool get canEngineerAct =>
      this == NcWorkflowStage.open || this == NcWorkflowStage.reworkEngineer;

  bool get canInchargeAct =>
      this == NcWorkflowStage.pendingSiteIncharge ||
      this == NcWorkflowStage.reworkIncharge;

  bool get canAuditorAct => this == NcWorkflowStage.pendingAuditor;

  bool get canManagerAct => this == NcWorkflowStage.pendingManager;

  bool get isClosed => this == NcWorkflowStage.closedApproved;

  bool get isInReview =>
      this == NcWorkflowStage.pendingSiteIncharge ||
      this == NcWorkflowStage.reworkIncharge ||
      this == NcWorkflowStage.pendingAuditor ||
      this == NcWorkflowStage.pendingManager;

  bool canRoleAct(OmsUserRole role) {
    switch (role) {
      case OmsUserRole.siteEngineer:
        return canEngineerAct;
      case OmsUserRole.siteIncharge:
        return canInchargeAct;
      case OmsUserRole.auditor:
        return canAuditorAct;
      case OmsUserRole.manager:
        return canManagerAct;
    }
  }

  static NcWorkflowStage fromKey(String key) {
    switch (key.trim().toLowerCase()) {
      case 'rework_engineer':
        return NcWorkflowStage.reworkEngineer;
      case 'rework_incharge':
        return NcWorkflowStage.reworkIncharge;
      case 'pending_site_incharge':
        return NcWorkflowStage.pendingSiteIncharge;
      case 'pending_auditor':
        return NcWorkflowStage.pendingAuditor;
      case 'pending_manager':
        return NcWorkflowStage.pendingManager;
      case 'closed_approved':
        return NcWorkflowStage.closedApproved;
      case 'open':
      default:
        return NcWorkflowStage.open;
    }
  }
}

/// Target role when Auditor or Manager returns an NC for rework.
enum NcReworkTarget {
  engineer,
  incharge,
}

extension NcReworkTargetX on NcReworkTarget {
  String get key => this == NcReworkTarget.incharge ? 'incharge' : 'engineer';

  String get label =>
      this == NcReworkTarget.incharge ? 'Site Incharge' : 'Site Engineer';

  NcWorkflowStage get targetStage => this == NcReworkTarget.incharge
      ? NcWorkflowStage.reworkIncharge
      : NcWorkflowStage.reworkEngineer;
}

/// Single audit-trail step inside `workflow_history`.
class NcWorkflowHistoryEntry {
  final String stage;
  final String action;
  final String actorId;
  final String actorName;
  final String actorRole;
  final String remark;
  final String reworkTarget;
  final DateTime? timestamp;

  const NcWorkflowHistoryEntry({
    required this.stage,
    required this.action,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.remark,
    this.reworkTarget = '',
    this.timestamp,
  });

  factory NcWorkflowHistoryEntry.fromMap(Map<String, dynamic> map) {
    return NcWorkflowHistoryEntry(
      stage: map['stage']?.toString() ?? '',
      action: map['action']?.toString() ?? '',
      actorId: map['actor_id']?.toString() ?? '',
      actorName: map['actor_name']?.toString() ?? 'Unknown',
      actorRole: map['actor_role']?.toString() ?? '',
      remark: map['remark']?.toString() ?? '',
      reworkTarget: map['rework_target']?.toString() ?? '',
      timestamp: CanonicalSchema.parseDate(map['timestamp']),
    );
  }

  Map<String, dynamic> toMap() => {
        'stage': stage,
        'action': action,
        'actor_id': actorId,
        'actor_name': actorName,
        'actor_role': actorRole,
        'remark': remark,
        if (reworkTarget.isNotEmpty) 'rework_target': reworkTarget,
        'timestamp': (timestamp ?? DateTime.now()).toIso8601String(),
      };
}

/// Unified NC item extracted from `audit_submissions/{auditId}.audit_data.{taskKey}`.
class OmsNcItem {
  final String auditId;
  final String taskKey;
  final String auditUniqueId;
  final String ncUniqueId;
  final String ncSortKey;
  final String storageBasePath;
  final String stateId;
  final String siteId;
  final String customerId;
  final String turbineId;
  final String turbineModelId;
  final String mainCategoryId;
  final String subCategoryId;
  final String referenceId;
  final String ncCategoryId;
  final String rootCauseId;
  final bool closedDuringAudit;
  final String state;
  final String site;
  final String turbine;
  final String turbineModel;
  final String turbineMake;
  final String customerName;
  final String financialYear;
  final DateTime? auditDate;
  final String auditorId;
  final String auditorName;
  final double overallScore;
  final double workmanScore;
  final double overallCompliance;
  final double workmanCompliance;

  // Task / Finding fields
  final String checkpoint;
  final String checkpointHtml;
  final String mainCategory;
  final String subCategory;
  final String ncCategory;
  final String referenceName;
  final String severity; // 'CF', 'MCF', 'Aobs'
  final String observation;
  final List<String> auditPhotos;

  // Closure & 4-stage workflow fields
  final NcWorkflowStage stage;
  final String closureRemark;
  final String rootCause;
  final List<String> closurePhotos;
  final bool isMaterialRelated;
  final String piStatus;
  final String piNumber;
  final String assignedEngineerId;
  final String assignedEngineerName;
  final String engineerSubmittedBy;
  final DateTime? engineerSubmittedAt;
  final String inchargeReviewedBy;
  final DateTime? inchargeReviewedAt;
  final String inchargeRemark;
  final String auditorVerifiedBy;
  final DateTime? auditorVerifiedAt;
  final String auditorRemark;
  final String managerApprovedBy;
  final DateTime? managerApprovedAt;
  final String managerRemark;
  final String returnReason;
  final String returnedByName;
  final String returnedByRole;
  final DateTime? returnedAt;
  final DateTime? closureDate;
  final List<NcWorkflowHistoryEntry> workflowHistory;

  const OmsNcItem({
    required this.auditId,
    required this.taskKey,
    required this.state,
    required this.site,
    required this.turbine,
    required this.turbineModel,
    required this.turbineMake,
    required this.customerName,
    required this.financialYear,
    required this.auditDate,
    required this.auditorId,
    required this.auditorName,
    required this.overallScore,
    required this.workmanScore,
    required this.overallCompliance,
    required this.workmanCompliance,
    required this.checkpoint,
    required this.checkpointHtml,
    required this.mainCategory,
    required this.subCategory,
    required this.referenceName,
    required this.severity,
    required this.observation,
    required this.auditPhotos,
    required this.stage,
    required this.closureRemark,
    required this.rootCause,
    required this.closurePhotos,
    required this.isMaterialRelated,
    required this.piStatus,
    required this.piNumber,
    required this.assignedEngineerId,
    required this.assignedEngineerName,
    required this.engineerSubmittedBy,
    required this.engineerSubmittedAt,
    required this.inchargeReviewedBy,
    required this.inchargeReviewedAt,
    required this.inchargeRemark,
    required this.auditorVerifiedBy,
    required this.auditorVerifiedAt,
    required this.auditorRemark,
    required this.managerApprovedBy,
    required this.managerApprovedAt,
    required this.managerRemark,
    required this.returnReason,
    required this.returnedByName,
    required this.returnedByRole,
    required this.returnedAt,
    required this.closureDate,
    required this.workflowHistory,
    this.auditUniqueId = '',
    this.ncUniqueId = '',
    this.ncSortKey = '',
    this.storageBasePath = '',
    this.ncCategory = '',
    this.stateId = '',
    this.siteId = '',
    this.customerId = '',
    this.turbineId = '',
    this.turbineModelId = '',
    this.mainCategoryId = '',
    this.subCategoryId = '',
    this.referenceId = '',
    this.ncCategoryId = '',
    this.rootCauseId = '',
    this.closedDuringAudit = false,
  });

  OmsNcItem copyWithStage(NcWorkflowStage newStage) {
    return OmsNcItem(
      auditId: auditId,
      taskKey: taskKey,
      auditUniqueId: auditUniqueId,
      ncUniqueId: ncUniqueId,
      ncSortKey: ncSortKey,
      storageBasePath: storageBasePath,
      stateId: stateId,
      siteId: siteId,
      customerId: customerId,
      turbineId: turbineId,
      turbineModelId: turbineModelId,
      mainCategoryId: mainCategoryId,
      subCategoryId: subCategoryId,
      referenceId: referenceId,
      ncCategoryId: ncCategoryId,
      rootCauseId: rootCauseId,
      closedDuringAudit: closedDuringAudit,
      state: state,
      site: site,
      turbine: turbine,
      turbineModel: turbineModel,
      turbineMake: turbineMake,
      customerName: customerName,
      financialYear: financialYear,
      auditDate: auditDate,
      auditorId: auditorId,
      auditorName: auditorName,
      overallScore: overallScore,
      workmanScore: workmanScore,
      overallCompliance: overallCompliance,
      workmanCompliance: workmanCompliance,
      checkpoint: checkpoint,
      checkpointHtml: checkpointHtml,
      mainCategory: mainCategory,
      subCategory: subCategory,
      ncCategory: ncCategory,
      referenceName: referenceName,
      severity: severity,
      observation: observation,
      auditPhotos: auditPhotos,
      stage: newStage,
      closureRemark: closureRemark,
      rootCause: rootCause,
      closurePhotos: closurePhotos,
      isMaterialRelated: isMaterialRelated,
      piStatus: piStatus,
      piNumber: piNumber,
      assignedEngineerId: assignedEngineerId,
      assignedEngineerName: assignedEngineerName,
      engineerSubmittedBy: engineerSubmittedBy,
      engineerSubmittedAt: engineerSubmittedAt,
      inchargeReviewedBy: inchargeReviewedBy,
      inchargeReviewedAt: inchargeReviewedAt,
      inchargeRemark: inchargeRemark,
      auditorVerifiedBy: auditorVerifiedBy,
      auditorVerifiedAt: auditorVerifiedAt,
      auditorRemark: auditorRemark,
      managerApprovedBy: managerApprovedBy,
      managerApprovedAt: managerApprovedAt,
      managerRemark: managerRemark,
      returnReason: returnReason,
      returnedByName: returnedByName,
      returnedByRole: returnedByRole,
      returnedAt: returnedAt,
      closureDate: closureDate,
      workflowHistory: workflowHistory,
    );
  }

  String get compositeId => '${auditId}_$taskKey';

  int get daysOpen {
    if (auditDate == null) return 0;
    final end = stage.isClosed ? (closureDate ?? managerApprovedAt ?? DateTime.now()) : DateTime.now();
    final diff = end.difference(auditDate!).inDays;
    return diff < 0 ? 0 : diff;
  }

  bool get isOverdue => !stage.isClosed && daysOpen > 15;

  bool get wasEverReturned =>
      stage.isRework ||
      returnReason.isNotEmpty ||
      workflowHistory.any((h) => h.action == 'RETURNED');

  static String normalizeSeverity(String raw) =>
      CanonicalSchema.normalizeSeverityCode(raw);

  static double _readDouble(dynamic val) {
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val.trim()) ?? 0.0;
    return 0.0;
  }

  factory OmsNcItem.fromTaskMap({
    required String auditId,
    required String taskKey,
    required Map<String, dynamic> auditDoc,
    required Map<String, dynamic> taskMap,
  }) {
    final stageStr = CanonicalSchema.readWorkflowStage(taskMap);
    final stage = NcWorkflowStageX.fromKey(stageStr);

    final rawHistory = taskMap[CanonicalSchema.workflowHistory];
    final history = <NcWorkflowHistoryEntry>[];
    if (rawHistory is Iterable) {
      for (final entry in rawHistory) {
        if (entry is Map) {
          history.add(
            NcWorkflowHistoryEntry.fromMap(Map<String, dynamic>.from(entry)),
          );
        }
      }
    }

    final site = CanonicalSchema.readSiteName(auditDoc);
    final state = CanonicalSchema.readStateName(auditDoc);
    final turbine = CanonicalSchema.readTurbineName(auditDoc);

    final auditDate = CanonicalSchema.readAuditDate(
      auditDoc,
      extraKeys: const ['actual_date_maintenance', 'completed_at'],
      preferTimestampFirst: true,
    );

    final checkpoint = CanonicalSchema.readCheckpoint(taskMap);
    final checkpointHtml = CanonicalSchema.firstNonEmpty([
      taskMap['title_html'],
      taskMap['question_html'],
    ]);
    final rawMainCategory = CanonicalSchema.readCategory(taskMap);
    final mainCategory = rawMainCategory.isEmpty ? 'General' : rawMainCategory;
    final subCategory = CanonicalSchema.readSubCategory(taskMap);

    final piStatusVal = CanonicalSchema.firstNonEmpty([
      taskMap[CanonicalSchema.piStatus],
    ]);
    final piNumberVal = CanonicalSchema.firstNonEmpty([
      taskMap[CanonicalSchema.piNumber],
    ]);
    final isMaterial = taskMap[CanonicalSchema.isMaterialRelated] == true ||
        piStatusVal.isNotEmpty ||
        piNumberVal.isNotEmpty;

    return OmsNcItem(
      auditId: auditId,
      taskKey: taskKey,
      auditUniqueId: CanonicalSchema.readAuditUniqueId(auditDoc),
      ncUniqueId: CanonicalSchema.readNcUniqueId(taskMap),
      ncSortKey: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.ncSortKey],
      ]),
      storageBasePath: CanonicalSchema.readStorageBasePath(auditDoc),
      stateId: CanonicalSchema.readStateId(auditDoc),
      siteId: CanonicalSchema.readSiteId(auditDoc),
      customerId: CanonicalSchema.readCustomerId(auditDoc),
      turbineId: CanonicalSchema.readTurbineRawId(auditDoc),
      turbineModelId: CanonicalSchema.readTurbineModelId(auditDoc),
      mainCategoryId: CanonicalSchema.readMainCategoryId(taskMap),
      subCategoryId: CanonicalSchema.readSubCategoryId(taskMap),
      referenceId: CanonicalSchema.readReferenceId(taskMap),
      ncCategoryId: CanonicalSchema.readNcCategoryId(taskMap),
      rootCauseId: CanonicalSchema.readRootCauseId(taskMap),
      closedDuringAudit: CanonicalSchema.isClosedDuringAudit(taskMap),
      state: state,
      site: site.isEmpty ? 'Unknown Site' : site,
      turbine: turbine.isEmpty ? 'Unknown Turbine' : turbine,
      turbineModel: CanonicalSchema.readTurbineModel(auditDoc),
      turbineMake: CanonicalSchema.firstNonEmpty([
        auditDoc['turbine_make'],
        auditDoc['make'],
      ]),
      customerName: CanonicalSchema.readCustomerName(auditDoc),
      financialYear: CanonicalSchema.firstNonEmpty([
        auditDoc['financial_year'],
        auditDoc['fy'],
      ]),
      auditDate: auditDate,
      auditorId: CanonicalSchema.readAuditorId(auditDoc),
      auditorName: CanonicalSchema.firstNonEmpty([
        auditDoc['auditor_name'],
        auditDoc['auditor_email'],
      ]),
      overallScore: _readDouble(auditDoc['overall_score']),
      workmanScore: _readDouble(auditDoc['workman_score']),
      overallCompliance: _readDouble(auditDoc['overall_compliance']),
      workmanCompliance: _readDouble(auditDoc['workman_compliance']),
      checkpoint: checkpoint.isEmpty ? 'Non-Conformance Item' : checkpoint,
      checkpointHtml: checkpointHtml,
      mainCategory: mainCategory,
      subCategory: subCategory.isEmpty ? mainCategory : subCategory,
      ncCategory: CanonicalSchema.readNcCategory(taskMap),
      referenceName: CanonicalSchema.readReferenceName(taskMap),
      severity: normalizeSeverity(CanonicalSchema.readSeverity(taskMap)),
      observation: CanonicalSchema.readObservation(taskMap),
      auditPhotos: CanonicalSchema.readAuditPhotos(taskMap),
      stage: stage,
      closureRemark: CanonicalSchema.readClosureRemark(taskMap),
      rootCause: CanonicalSchema.readRootCause(taskMap),
      closurePhotos: CanonicalSchema.readClosurePhotos(taskMap),
      isMaterialRelated: isMaterial,
      piStatus: piStatusVal,
      piNumber: piNumberVal,
      assignedEngineerId: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.assignedEngineerId],
      ]),
      assignedEngineerName: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.assignedEngineerName],
      ]),
      engineerSubmittedBy: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.engineerSubmittedBy],
      ]),
      engineerSubmittedAt: CanonicalSchema.parseDate(
        taskMap[CanonicalSchema.engineerSubmittedAt],
      ),
      inchargeReviewedBy: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.inchargeReviewedBy],
      ]),
      inchargeReviewedAt: CanonicalSchema.parseDate(
        taskMap[CanonicalSchema.inchargeReviewedAt],
      ),
      inchargeRemark: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.inchargeRemark],
      ]),
      auditorVerifiedBy: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.auditorVerifiedBy],
      ]),
      auditorVerifiedAt: CanonicalSchema.parseDate(
        taskMap[CanonicalSchema.auditorVerifiedAt],
      ),
      auditorRemark: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.auditorRemark],
      ]),
      managerApprovedBy: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.managerApprovedBy],
      ]),
      managerApprovedAt: CanonicalSchema.parseDate(
        taskMap[CanonicalSchema.managerApprovedAt],
      ),
      managerRemark: CanonicalSchema.readManagerRemark(taskMap),
      returnReason: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.returnReason],
      ]),
      returnedByName: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.returnedByName],
      ]),
      returnedByRole: CanonicalSchema.firstNonEmpty([
        taskMap[CanonicalSchema.returnedByRole],
      ]),
      returnedAt: CanonicalSchema.parseDate(
        taskMap[CanonicalSchema.returnedAt],
      ),
      closureDate: CanonicalSchema.readClosureDate(taskMap),
      workflowHistory: history,
    );
  }
}
