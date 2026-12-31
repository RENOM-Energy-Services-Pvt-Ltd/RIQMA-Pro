import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/user_session_provider.dart';
import '../../services/activity_log_service.dart';
import '../../services/audit_nc_id_service.dart';
import '../../services/firestore_collection_cache.dart';
import '../../utils/canonical_schema.dart';
import 'manager_mis_sync_service.dart';

/// Feature-flag and rollout configuration for manager-only IS Severity
/// stored at `app_config/is_severity_config` (1:1 `riqma-webapp` parity).
class IsSeverityConfig {
  final bool enabled;
  final String rolloutMode; // 'all' | 'pilot'
  final List<String> pilotEmails;

  const IsSeverityConfig({
    this.enabled = true,
    this.rolloutMode = 'all',
    this.pilotEmails = const <String>[],
  });

  bool get isPilotMode => rolloutMode.trim().toLowerCase() == 'pilot';

  bool isEmailInPilot(String? email) {
    final normalized = (email ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return pilotEmails.any((e) => e.trim().toLowerCase() == normalized);
  }

  bool isAllowedForUser({required AppUserRole role, String? email}) {
    if (!ManagerAuditService.isManagerOrAdminRole(role)) return false;
    if (!enabled) return false;
    if (isPilotMode) return isEmailInPilot(email);
    return true;
  }

  factory IsSeverityConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) {
      return const IsSeverityConfig();
    }
    final rawMode = (data['rollout_mode'] ?? data['rolloutMode'] ?? 'all')
        .toString()
        .trim()
        .toLowerCase();
    final mode = rawMode == 'pilot' ? 'pilot' : 'all';
    final rawEmails =
        (data['pilot_emails'] ?? data['pilotEmails']) as List<dynamic>? ??
            const <dynamic>[];
    final emails = rawEmails
        .map((e) => e.toString().trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    return IsSeverityConfig(
      enabled: data['enabled'] is! bool || data['enabled'] as bool,
      rolloutMode: mode,
      pilotEmails: List<String>.unmodifiable(emails),
    );
  }
}

/// Option entry for the Manager Audit Review NC Category dropdown.
class NcCategoryOption {
  final String id;
  final String name;
  final bool isWorkmanPenalty;
  final int order;

  const NcCategoryOption({
    required this.id,
    required this.name,
    this.isWorkmanPenalty = false,
    this.order = 999,
  });
}

/// Option entry for the Manager Audit Review Root Cause dropdown.
class RootCauseOption {
  final String id;
  final String label;

  const RootCauseOption({
    required this.id,
    required this.label,
  });
}

/// Loaded dropdown option catalogs for Manager Audit Review.
class MasterReviewOptions {
  final List<NcCategoryOption> ncCategories;
  final List<RootCauseOption> rootCauses;

  const MasterReviewOptions({
    required this.ncCategories,
    required this.rootCauses,
  });

  Map<String, bool> get workmanPenaltyMap => <String, bool>{
        for (final cat in ncCategories) ...{
          if (cat.id.isNotEmpty) cat.id.toLowerCase(): cat.isWorkmanPenalty,
          if (cat.name.isNotEmpty) cat.name.toLowerCase(): cat.isWorkmanPenalty,
        },
      };
}

/// Editable task-level fields modified during Manager Audit Review.
class ManagerTaskEdit {
  final String? observation;
  final String? severity;
  final String? ncCategory;
  final String? ncCategoryId;
  final String? rootCause;
  final String? rootCauseId;

  const ManagerTaskEdit({
    this.observation,
    this.severity,
    this.ncCategory,
    this.ncCategoryId,
    this.rootCause,
    this.rootCauseId,
  });

  ManagerTaskEdit copyWith({
    String? observation,
    String? severity,
    String? ncCategory,
    String? ncCategoryId,
    String? rootCause,
    String? rootCauseId,
  }) {
    return ManagerTaskEdit(
      observation: observation ?? this.observation,
      severity: severity ?? this.severity,
      ncCategory: ncCategory ?? this.ncCategory,
      ncCategoryId: ncCategoryId ?? this.ncCategoryId,
      rootCause: rootCause ?? this.rootCause,
      rootCauseId: rootCauseId ?? this.rootCauseId,
    );
  }
}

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

  /// Manager-only IS severity flag.
  final bool isMarked;

  /// Optional internal note recorded when marking IS severity.
  final String isNote;

  /// Display name of the manager who marked IS severity.
  final String isMarkedBy;

  /// Timestamp when IS severity was marked.
  final DateTime? isMarkedAt;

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
    this.isMarked = false,
    this.isNote = '',
    this.isMarkedBy = '',
    this.isMarkedAt,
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
    Map<String, bool>? workmanPenaltyByNcCategory,
    MisScoringConfig? scoringConfig,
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
          adminRemarks: CanonicalSchema.readManagerRemark(t),
          ncUniqueId: CanonicalSchema.readNcUniqueId(t),
          isMarked: t['is_marked'] == true,
          isNote: (t['is_note'] ?? '').toString().trim(),
          isMarkedBy: (t['is_marked_by'] ?? '').toString().trim(),
          isMarkedAt: CanonicalSchema.parseDate(t['is_marked_at']),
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
      workmanPenaltyByNcCategory:
          workmanPenaltyByNcCategory ?? const <String, bool>{},
      scoringConfig: scoringConfig,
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
      managerComment: () {
        final direct = CanonicalSchema.readManagerRemark(data);
        if (direct.isNotEmpty) return direct;
        final rawRemarks = data['master_remarks'];
        if (rawRemarks is List) {
          for (var i = rawRemarks.length - 1; i >= 0; i--) {
            final entry = rawRemarks[i];
            if (entry is Map &&
                (entry['authorRole'] ?? '').toString().trim().toLowerCase() ==
                    'manager') {
              final text = (entry['text'] ?? entry['remark'] ?? '')
                  .toString()
                  .trim();
              if (text.isNotEmpty) return text;
            }
          }
        }
        return '';
      }(),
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
  static const List<String> _defaultRootCauses = <String>[
    'Workmanship',
    'Material Defect',
    'Process Gap',
    'Lack of Supervision',
    'Training Gap',
    'Design Issue',
    'Environmental',
    'Aging / Wear & Tear',
    'Other',
  ];

  final Map<String, String> _siteToStateFallback = <String, String>{};
  IsSeverityConfig? _isSeverityConfigCache;

  /// Returns true for roles allowed to manage IS severity.
  static bool isManagerOrAdminRole(AppUserRole role) {
    return role == AppUserRole.manager ||
        role == AppUserRole.admin ||
        role == AppUserRole.superadmin;
  }

  /// Loads `app_config/is_severity_config` with offline default fallback.
  Future<IsSeverityConfig> getIsSeverityConfig({
    FirebaseFirestore? firestore,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _isSeverityConfigCache != null) {
      return _isSeverityConfigCache!;
    }
    final db = firestore ?? FirebaseFirestore.instance;
    try {
      final doc = await db
          .collection('app_config')
          .doc('is_severity_config')
          .get()
          .timeout(const Duration(seconds: 6));
      final config = IsSeverityConfig.fromMap(doc.data());
      _isSeverityConfigCache = config;
      return config;
    } catch (e) {
      debugPrint('ManagerAuditService: is_severity_config load notice: $e');
      return _isSeverityConfigCache ?? const IsSeverityConfig();
    }
  }

  /// Checks whether [role]/[email] may toggle manager-only IS severity.
  Future<bool> canUserAccessIsSeverity({
    required AppUserRole role,
    String? email,
    FirebaseFirestore? firestore,
  }) async {
    if (!isManagerOrAdminRole(role)) return false;
    final config = await getIsSeverityConfig(firestore: firestore);
    return config.isAllowedForUser(role: role, email: email);
  }

  /// Loads `nc_categories` and `audit_configs/root_causes` catalogs for dropdown editing.
  Future<MasterReviewOptions> loadMasterReviewOptions({
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final ncCategories = <NcCategoryOption>[];
    final rootCauses = <RootCauseOption>[];

    try {
      final cfgDoc = await db
          .collection('audit_configs')
          .doc('nc_categories')
          .get()
          .timeout(const Duration(seconds: 8));
      final items = cfgDoc.data()?['items'];
      if (items is List) {
        for (var i = 0; i < items.length; i++) {
          final raw = items[i];
          if (raw is! Map) continue;
          final d = Map<String, dynamic>.from(raw);
          final name = CanonicalSchema.firstNonEmpty([
            d['name'],
            d['label'],
            d['title'],
            d['nc_category'],
          ], ignorePlaceholder: false);
          if (name.isEmpty) continue;
          final id = CanonicalSchema.firstNonEmpty([
            d['id'],
            d['nc_category_id'],
          ], ignorePlaceholder: false);
          final isPenalty = d['is_workman_penalty'] == true ||
              d['workman_penalty'] == true ||
              d['affects_workman'] == true ||
              d['affects_workman_score'] == true ||
              d['deduct_workman'] == true;
          final orderVal = d['order'] ?? d['sort_order'] ?? i;
          final order = orderVal is num
              ? orderVal.toInt()
              : int.tryParse(orderVal.toString()) ?? i;
          ncCategories.add(
            NcCategoryOption(
              id: id,
              name: name,
              isWorkmanPenalty: isPenalty,
              order: order,
            ),
          );
          if (id.isNotEmpty) {
            CanonicalSchema.registerMasterLabel('nc_category', id, name);
          }
        }
      }
      if (ncCategories.isEmpty) {
        final catSnap = await db
            .collection('nc_categories')
            .get()
            .timeout(const Duration(seconds: 8));
        for (final doc in catSnap.docs) {
          final d = doc.data();
          final name = CanonicalSchema.firstNonEmpty([
            d['name'],
            d['label'],
            d['nc_category'],
          ], ignorePlaceholder: false);
          if (name.isEmpty) continue;
          final isPenalty = d['is_workman_penalty'] == true ||
              d['workman_penalty'] == true ||
              d['affects_workman'] == true ||
              d['affects_workman_score'] == true ||
              d['deduct_workman'] == true;
          final orderVal = d['order'] ?? d['sort_order'] ?? 999;
          final order = orderVal is num
              ? orderVal.toInt()
              : int.tryParse(orderVal.toString()) ?? 999;
          ncCategories.add(
            NcCategoryOption(
              id: doc.id,
              name: name,
              isWorkmanPenalty: isPenalty,
              order: order,
            ),
          );
          CanonicalSchema.registerMasterLabel('nc_category', doc.id, name);
        }
      }
      ncCategories.sort((a, b) {
        final ordCmp = a.order.compareTo(b.order);
        if (ordCmp != 0) return ordCmp;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    } catch (e) {
      debugPrint('ManagerAuditService: nc_categories load notice: $e');
    }

    try {
      final rcDoc = await db
          .collection('audit_configs')
          .doc('root_causes')
          .get()
          .timeout(const Duration(seconds: 6));
      final data = rcDoc.data();
      if (data != null) {
        final items = data['items'];
        if (items is Iterable) {
          for (final entry in items) {
            if (entry is Map) {
              final id = (entry['id'] ?? '').toString().trim();
              final label =
                  (entry['label'] ?? entry['name'] ?? '').toString().trim();
              if (label.isNotEmpty) {
                rootCauses.add(RootCauseOption(id: id, label: label));
                if (id.isNotEmpty) {
                  CanonicalSchema.registerMasterLabel('root_cause', id, label);
                }
              }
            } else {
              final label = entry?.toString().trim() ?? '';
              if (label.isNotEmpty) {
                rootCauses.add(RootCauseOption(id: '', label: label));
              }
            }
          }
        }
        if (rootCauses.isEmpty && data['values'] is Iterable) {
          for (final v in data['values'] as Iterable) {
            final label = v?.toString().trim() ?? '';
            if (label.isNotEmpty) {
              rootCauses.add(RootCauseOption(id: '', label: label));
            }
          }
        }
      }
    } catch (e) {
      debugPrint('ManagerAuditService: root_causes load notice: $e');
    }

    if (rootCauses.isEmpty) {
      for (final label in _defaultRootCauses) {
        rootCauses.add(RootCauseOption(id: '', label: label));
      }
    }

    return MasterReviewOptions(
      ncCategories: ncCategories,
      rootCauses: rootCauses,
    );
  }

  /// Persists Manager edits (`observation`, `severity`, `nc_category`, `root_cause`)
  /// using `FieldPath` (safe for dotted task keys) and mirrors to `ncs/{auditId}_{taskKey}`
  /// when present or when [alsoSyncApprovedNc] is true.
  Future<void> updateTaskDetails({
    required String auditId,
    required String taskKey,
    String? observation,
    String? severity,
    String? ncCategory,
    String? ncCategoryId,
    String? rootCause,
    String? rootCauseId,
    bool alsoSyncApprovedNc = false,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final auditUpdates = <Object, Object?>{};
    final ncUpdates = <String, dynamic>{};

    if (observation != null) {
      final cleanObs = observation.trim();
      auditUpdates[FieldPath(['audit_data', taskKey, 'observation'])] = cleanObs;
      ncUpdates[CanonicalSchema.observation] = cleanObs;
    }

    if (severity != null) {
      final normSev = ManagerMisSyncService.normalizeSeverity(severity);
      auditUpdates[FieldPath(['audit_data', taskKey, 'severity'])] = normSev;
      auditUpdates[FieldPath(['audit_data', taskKey, 'sub_status'])] = normSev;
      auditUpdates[FieldPath(['audit_data', taskKey, 'rating_category'])] =
          normSev;
      ncUpdates[CanonicalSchema.severity] = normSev;
      ncUpdates['sub_status'] = normSev;
      ncUpdates['rating_category'] = normSev;
    }

    if (ncCategory != null) {
      final cleanCat = ncCategory.trim();
      final cleanCatId = (ncCategoryId ?? '').trim();
      auditUpdates[FieldPath(['audit_data', taskKey, 'nc_category'])] = cleanCat;
      auditUpdates[
        FieldPath(['audit_data', taskKey, CanonicalSchema.ncCategoryId])
      ] = cleanCatId.isNotEmpty ? cleanCatId : FieldValue.delete();
      ncUpdates[CanonicalSchema.ncCategory] = cleanCat;
      ncUpdates[CanonicalSchema.ncCategoryId] =
          cleanCatId.isNotEmpty ? cleanCatId : FieldValue.delete();
    }

    if (rootCause != null) {
      final cleanRc = rootCause.trim();
      final cleanRcId = (rootCauseId ?? '').trim();
      auditUpdates[FieldPath(['audit_data', taskKey, 'root_cause'])] = cleanRc;
      auditUpdates[
        FieldPath(['audit_data', taskKey, CanonicalSchema.rootCauseId])
      ] = cleanRcId.isNotEmpty ? cleanRcId : FieldValue.delete();
      ncUpdates[CanonicalSchema.rootCause] = cleanRc;
      ncUpdates[CanonicalSchema.rootCauseId] =
          cleanRcId.isNotEmpty ? cleanRcId : FieldValue.delete();
    }

    if (auditUpdates.isEmpty) return;

    await db.collection('audit_submissions').doc(auditId).update(auditUpdates);

    final ncRef = db.collection('ncs').doc('${auditId}_$taskKey');
    if (ncUpdates.isNotEmpty) {
      try {
        final ncSnap = await ncRef.get();
        if (ncSnap.exists || alsoSyncApprovedNc) {
          ncUpdates['updated_at'] = FieldValue.serverTimestamp();
          await ncRef.set(ncUpdates, SetOptions(merge: true));
        }
      } catch (e) {
        debugPrint('ManagerAuditService: nc mirror notice ($auditId/$taskKey): $e');
      }
    }
  }

  /// Toggles manager-only IS severity on a task with exact `riqma-webapp` parity:
  /// updates `audit_submissions`, `ncs/{auditId}_{taskKey}` (if present),
  /// `SQA RIQMA MIS/{auditId}_{taskKey}` (if present), and writes a
  /// `manager_only: true` activity log entry.
  Future<void> toggleTaskIsSeverity({
    required String auditId,
    required String taskKey,
    required bool isMarked,
    required UserSession actor,
    String? isNote,
    FirebaseFirestore? firestore,
  }) async {
    if (!isManagerOrAdminRole(actor.role)) {
      throw StateError('Only managers or admins can update IS severity.');
    }
    final db = firestore ?? FirebaseFirestore.instance;
    final allowed = await canUserAccessIsSeverity(
      role: actor.role,
      email: actor.email,
      firestore: db,
    );
    if (!allowed) {
      throw StateError('IS severity feature is not enabled for this user.');
    }

    final trimmedNote = (isNote ?? '').trim();
    final actorDisplay = actor.name.trim().isNotEmpty
        ? actor.name.trim()
        : (actor.email.trim().isNotEmpty ? actor.email.trim() : actor.actorId);

    final ncId = '${auditId}_$taskKey';
    final auditRef = db.collection('audit_submissions').doc(auditId);
    final ncRef = db.collection('ncs').doc(ncId);

    final auditFields = CanonicalSchema.buildAuditTaskIsSeverityFields(
      taskKey: taskKey,
      isMarked: isMarked,
      isNote: trimmedNote,
      actorDisplay: actorDisplay,
    );
    await auditRef.update(Map<Object, Object?>.from(auditFields));

    try {
      final ncSnap = await ncRef.get();
      if (ncSnap.exists) {
        await ncRef.update(
          CanonicalSchema.buildIsSeverityUpdates(
            isMarked: isMarked,
            isNote: trimmedNote,
            actorDisplay: actorDisplay,
            updatedBy: actor.actorId,
          ),
        );
      }
    } catch (e) {
      debugPrint('ManagerAuditService: IS ncs update notice ($ncId): $e');
    }

    await ManagerMisSyncService.instance.syncIsSeverityToMis(
      auditId: auditId,
      taskKey: taskKey,
      isMarked: isMarked,
      isNote: trimmedNote,
      actorDisplay: actorDisplay,
      firestore: db,
    );

    if (firestore == null) {
      await ActivityLogService.instance.logActivity(
        actionType: 'IS_SEVERITY',
        description: isMarked
            ? 'Manager $actorDisplay marked NC #$ncId as IS severity'
            : 'Manager $actorDisplay unmarked IS severity on NC #$ncId',
        metadata: <String, dynamic>{
          'action': isMarked ? 'is_severity_marked' : 'is_severity_unmarked',
          'manager_only': true,
          'ncId': ncId,
          'auditId': auditId,
          'taskId': taskKey,
          'isMarked': isMarked,
          if (isMarked && trimmedNote.isNotEmpty) 'isNote': trimmedNote,
          'actorUid': actor.actorId,
          'actorEmail': actor.email,
        },
      );
    }
  }

  Future<void> _ensureLookupsLoaded() async {
    await Future.wait([
      CanonicalSchema.preloadMasterLookups(),
      ManagerMisSyncService.instance.loadScoringConfig(),
      ManagerMisSyncService.instance.loadWorkmanPenaltyMap(),
    ]);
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
    var lastScoringGen = -1;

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
      final currentScoringGen =
          ManagerMisSyncService.instance.scoringCacheGeneration;
      final activeScoringConfig =
          ManagerMisSyncService.instance.cachedScoringConfig;
      final activeWorkmanMap =
          ManagerMisSyncService.instance.cachedWorkmanPenaltyMap;

      if (!initialized ||
          lastLookupGen != currentLookupGen ||
          lastScoringGen != currentScoringGen ||
          snapshot.docChanges.isEmpty) {
        parsedById.clear();
        for (final doc in snapshot.docs) {
          try {
            final item = AuditSubmissionItem.fromMap(
              doc.id,
              doc.data(),
              siteToStateFallback: _siteToStateFallback,
              workmanPenaltyByNcCategory: activeWorkmanMap,
              scoringConfig: activeScoringConfig,
            );
            if (matchesScope(item)) {
              parsedById[doc.id] = item;
            }
          } catch (e) {
            debugPrint(
              'ManagerAuditService: skipping malformed audit ${doc.id}: $e',
            );
          }
        }
        initialized = true;
        lastLookupGen = currentLookupGen;
        lastScoringGen = currentScoringGen;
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
              try {
                final item = AuditSubmissionItem.fromMap(
                  docId,
                  data,
                  siteToStateFallback: _siteToStateFallback,
                  workmanPenaltyByNcCategory: activeWorkmanMap,
                  scoringConfig: activeScoringConfig,
                );
                if (matchesScope(item)) {
                  parsedById[docId] = item;
                } else {
                  parsedById.remove(docId);
                }
              } catch (e) {
                debugPrint(
                  'ManagerAuditService: skipping malformed audit change $docId: $e',
                );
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
      final trimmed = adminRemarks.trim();
      updates['audit_data.$taskKey.admin_remarks'] = trimmed;
      updates['audit_data.$taskKey.manager_comment'] = trimmed;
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
    Map<String, ManagerTaskEdit>? taskFieldEdits,
    FirebaseFirestore? firestoreOverride,
  }) async {
    final firestore = firestoreOverride ?? FirebaseFirestore.instance;
    await CanonicalSchema.preloadMasterLookups(firestore: firestore);
    final docRef = firestore.collection('audit_submissions').doc(item.id);

    // Prepare updated in-memory audit_data copy for accurate MIS & NC sync
    final updatedRaw = Map<String, dynamic>.from(item.raw);
    final rawAuditData = updatedRaw['audit_data'];
    final auditDataCopy = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final firestoreUpdates = <Object, Object?>{};
    if (taskFieldEdits != null) {
      for (final entry in taskFieldEdits.entries) {
        final taskKey = entry.key;
        final edit = entry.value;
        final taskCopy = auditDataCopy[taskKey] is Map
            ? Map<String, dynamic>.from(auditDataCopy[taskKey] as Map)
            : <String, dynamic>{};
        if (edit.observation != null) {
          final obs = edit.observation!.trim();
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'observation'])] = obs;
          taskCopy['observation'] = obs;
        }
        if (edit.severity != null) {
          final sev = ManagerMisSyncService.normalizeSeverity(edit.severity!);
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'severity'])] = sev;
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'sub_status'])] = sev;
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'rating_category'])] = sev;
          taskCopy['severity'] = sev;
          taskCopy['sub_status'] = sev;
          taskCopy['rating_category'] = sev;
        }
        if (edit.ncCategory != null) {
          final cat = edit.ncCategory!.trim();
          final catId = (edit.ncCategoryId ?? '').trim();
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'nc_category'])] = cat;
          firestoreUpdates[FieldPath(['audit_data', taskKey, CanonicalSchema.ncCategoryId])] =
              catId.isNotEmpty ? catId : FieldValue.delete();
          taskCopy['nc_category'] = cat;
          if (catId.isNotEmpty) {
            taskCopy[CanonicalSchema.ncCategoryId] = catId;
          } else {
            taskCopy.remove(CanonicalSchema.ncCategoryId);
          }
        }
        if (edit.rootCause != null) {
          final rc = edit.rootCause!.trim();
          final rcId = (edit.rootCauseId ?? '').trim();
          firestoreUpdates[FieldPath(['audit_data', taskKey, 'root_cause'])] = rc;
          firestoreUpdates[FieldPath(['audit_data', taskKey, CanonicalSchema.rootCauseId])] =
              rcId.isNotEmpty ? rcId : FieldValue.delete();
          taskCopy['root_cause'] = rc;
          if (rcId.isNotEmpty) {
            taskCopy[CanonicalSchema.rootCauseId] = rcId;
          } else {
            taskCopy.remove(CanonicalSchema.rootCauseId);
          }
        }
        auditDataCopy[taskKey] = taskCopy;
      }
    }
    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        final normStatus = entry.value.status.trim().toLowerCase();
        firestoreUpdates[FieldPath(['audit_data', entry.key, 'admin_status'])] =
            normStatus;
        firestoreUpdates[FieldPath(['audit_data', entry.key, 'admin_remarks'])] =
            entry.value.remarks;
        firestoreUpdates[FieldPath(['audit_data', entry.key, 'manager_comment'])] =
            entry.value.remarks;
        if (auditDataCopy[entry.key] is Map) {
          final taskCopy =
              Map<String, dynamic>.from(auditDataCopy[entry.key] as Map);
          taskCopy['admin_status'] = normStatus;
          taskCopy['admin_remarks'] = entry.value.remarks;
          taskCopy['manager_comment'] = entry.value.remarks;
          auditDataCopy[entry.key] = taskCopy;
        }
      }
    }
    updatedRaw['audit_data'] = auditDataCopy;

    final summary = await ManagerMisSyncService.instance.syncAuditToMIS(
      auditId: item.id,
      auditDocData: updatedRaw,
      approvedByName: reviewer.name,
      firestore: firestore,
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
      if (trimmedComment.isNotEmpty) ...<String, dynamic>{
        'master_remarks': FieldValue.arrayUnion(<Map<String, dynamic>>[
          <String, dynamic>{
            'remark': trimmedComment,
            'text': trimmedComment,
            'authorName': reviewer.name,
            'authorRole': 'manager',
            'timestamp': DateTime.now().toIso8601String(),
            'stage': 'approved',
          },
        ]),
        'auditor_remark_seen': false,
      },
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
        if (task['is_marked'] == true) ...<String, dynamic>{
          'is_marked': true,
          if ((task['is_note'] ?? '').toString().trim().isNotEmpty)
            'is_note': task['is_note'].toString().trim(),
          if ((task['is_marked_by'] ?? '').toString().trim().isNotEmpty)
            'is_marked_by': task['is_marked_by'].toString().trim(),
          if (task['is_marked_at'] != null)
            'is_marked_at': task['is_marked_at'],
        },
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
    Map<String, ManagerTaskEdit>? taskFieldEdits,
    FirebaseFirestore? firestoreOverride,
  }) async {
    final firestore = firestoreOverride ?? FirebaseFirestore.instance;
    final docRef = firestore.collection('audit_submissions').doc(item.id);
    final trimmedComment = managerComment.trim();

    final updates = <Object, Object?>{
      'status': 'correction',
      'admin_status': 'correction',
      'manager_status': 'correction',
      'manager_review_status': 'correction',
      'manager_comment': trimmedComment,
      if (trimmedComment.isNotEmpty) ...<String, dynamic>{
        'master_remarks': FieldValue.arrayUnion(<Map<String, dynamic>>[
          <String, dynamic>{
            'remark': trimmedComment,
            'text': trimmedComment,
            'authorName': reviewer.name,
            'authorRole': 'manager',
            'timestamp': DateTime.now().toIso8601String(),
            'stage': 'correction',
          },
        ]),
        'auditor_remark_seen': false,
      },
      'reviewed_by': reviewer.actorId,
      'reviewed_by_name': reviewer.name,
      'reviewed_at': FieldValue.serverTimestamp(),
    };

    if (taskFieldEdits != null) {
      for (final entry in taskFieldEdits.entries) {
        final taskKey = entry.key;
        final edit = entry.value;
        if (edit.observation != null) {
          updates[FieldPath(['audit_data', taskKey, 'observation'])] =
              edit.observation!.trim();
        }
        if (edit.severity != null) {
          final sev = ManagerMisSyncService.normalizeSeverity(edit.severity!);
          updates[FieldPath(['audit_data', taskKey, 'severity'])] = sev;
          updates[FieldPath(['audit_data', taskKey, 'sub_status'])] = sev;
          updates[FieldPath(['audit_data', taskKey, 'rating_category'])] = sev;
        }
        if (edit.ncCategory != null) {
          final cat = edit.ncCategory!.trim();
          final catId = (edit.ncCategoryId ?? '').trim();
          updates[FieldPath(['audit_data', taskKey, 'nc_category'])] = cat;
          updates[FieldPath(['audit_data', taskKey, CanonicalSchema.ncCategoryId])] =
              catId.isNotEmpty ? catId : FieldValue.delete();
        }
        if (edit.rootCause != null) {
          final rc = edit.rootCause!.trim();
          final rcId = (edit.rootCauseId ?? '').trim();
          updates[FieldPath(['audit_data', taskKey, 'root_cause'])] = rc;
          updates[FieldPath(['audit_data', taskKey, CanonicalSchema.rootCauseId])] =
              rcId.isNotEmpty ? rcId : FieldValue.delete();
        }
      }
    }

    if (taskReviewUpdates != null) {
      for (final entry in taskReviewUpdates.entries) {
        updates[FieldPath(['audit_data', entry.key, 'admin_status'])] =
            entry.value.status.trim().toLowerCase();
        updates[FieldPath(['audit_data', entry.key, 'admin_remarks'])] =
            entry.value.remarks;
        updates[FieldPath(['audit_data', entry.key, 'manager_comment'])] =
            entry.value.remarks;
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
