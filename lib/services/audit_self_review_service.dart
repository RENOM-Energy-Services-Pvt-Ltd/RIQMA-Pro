import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../utils/audit_storage_path_helper.dart';
import '../utils/canonical_schema.dart';
import 'activity_log_service.dart';
import 'audit_nc_id_service.dart';
import 'firestore_collection_cache.dart';

/// Audit submission validation rules stored at `audit_configs/submission_rules`.
/// 1-to-1 parity with `riqma-webapp/lib/services/feature_flag_service.dart`.
class SubmissionRulesConfig {
  static const List<String> orderedKeys = <String>[
    'mandatory_nc_category',
    'mandatory_action_plan',
    'mandatory_root_cause',
    'mandatory_plan_date',
    'mandatory_pi_status',
    'mandatory_observation',
    'mandatory_sub_status',
    'mandatory_reference',
    'mandatory_photos',
    'force_date_takeover_less_than_plan',
    'force_date_actual_greater_than_takeover',
  ];

  final Map<String, bool> rules;

  const SubmissionRulesConfig({required this.rules});

  factory SubmissionRulesConfig.defaults() {
    return SubmissionRulesConfig(
      rules: Map<String, bool>.unmodifiable(<String, bool>{
        for (final key in orderedKeys) key: true,
      }),
    );
  }

  factory SubmissionRulesConfig.fromMap(Map<String, dynamic>? data) {
    final map = <String, bool>{};
    for (final key in orderedKeys) {
      final raw = data?[key];
      map[key] = raw is! bool || raw;
    }
    return SubmissionRulesConfig(rules: Map<String, bool>.unmodifiable(map));
  }

  bool isEnabled(String key) => rules[key] ?? true;
}

/// Loaded reference and config collections used by the Portal Audit Review flow.
class AuditSelfReviewConfigs {
  static const List<Map<String, dynamic>> fallbackStages = <Map<String, dynamic>>[
    {'id': 'STAGE_AFTER', 'label': 'After Maintenance'},
    {'id': 'STAGE_BEFORE', 'label': 'Before Maintenance'},
    {'id': 'STAGE_DURING', 'label': 'During Maintenance'},
  ];

  static const List<Map<String, dynamic>> fallbackTypes = <Map<String, dynamic>>[
    {'id': 'EYPM', 'label': 'Electrical Maintenance Yearly'},
    {'id': 'MYPM', 'label': 'Mechanical Maintenance Yearly'},
    {'id': 'HYPM', 'label': 'Half Yearly Maintenance'},
    {'id': 'VYPM', 'label': 'Visual And Grease Maintenance'},
  ];

  final List<Map<String, dynamic>> ncCategories;
  final List<Map<String, dynamic>> rootCauses;
  final List<Map<String, dynamic>> materialStatuses;
  final List<Map<String, dynamic>> assessmentStages;
  final List<Map<String, dynamic>> maintenanceTypes;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> references;
  final SubmissionRulesConfig rulesConfig;

  const AuditSelfReviewConfigs({
    required this.rulesConfig,
    this.ncCategories = const <Map<String, dynamic>>[],
    this.rootCauses = const <Map<String, dynamic>>[],
    this.materialStatuses = const <Map<String, dynamic>>[],
    this.assessmentStages = fallbackStages,
    this.maintenanceTypes = fallbackTypes,
    this.customers = const <Map<String, dynamic>>[],
    this.references = const <Map<String, dynamic>>[],
  });

  factory AuditSelfReviewConfigs.empty() => AuditSelfReviewConfigs(
        rulesConfig: SubmissionRulesConfig.defaults(),
      );

  Map<String, String> get refIdToName => <String, String>{
        for (final r in references)
          if ((r['id'] ?? '').toString().trim().isNotEmpty)
            (r['id'] ?? '').toString().trim(): (r['name'] ?? '').toString(),
      };

  Set<String> get knownReferenceIds => references
      .map((r) => (r['id'] ?? '').toString().trim())
      .where((id) => id.isNotEmpty)
      .toSet();

  Map<String, bool> get workmanPenaltyByNcCategory {
    final map = <String, bool>{};
    for (final c in ncCategories) {
      final id = (c['id'] ?? c['nc_category_id'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final label = (c['name'] ?? c['label'] ?? c['title'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (id.isEmpty && label.isEmpty) continue;
      final isPenalty = c['is_workman_penalty'] is bool
          ? c['is_workman_penalty'] as bool
          : (c['affects_workman_score'] is bool
              ? c['affects_workman_score'] as bool
              : (c['is_workman'] is bool ? c['is_workman'] as bool : null));
      if (isPenalty != null) {
        if (id.isNotEmpty) map[id] = isPenalty;
        if (label.isNotEmpty) map[label] = isPenalty;
      }
    }
    return map;
  }
}

/// Categories for incomplete fields blocking manager submission.
enum AuditMissingDetailCategory {
  metadata,
  pmTeam,
  classification,
  task,
}

/// Canonical task field keys checked prior to sending an audit to Manager.
enum AuditReviewTaskFieldKey {
  status('Status', false),
  ncCategory('NC Category', false),
  actionPlan('Action Plan', true),
  rootCause('Root Cause', true),
  targetDate('Plan Date', true),
  materialStatus('Material Status', true),
  piNumber('PI Number', true),
  observation('Observation', false),
  severity('Severity', false),
  reference('Reference', false),
  photos('Photos', false),
  closureDetails('Closure Details', false);

  final String label;
  final bool opensActionPlan;
  const AuditReviewTaskFieldKey(this.label, this.opensActionPlan);
}

/// Single missing or invalid field discovered during submission validation.
class AuditMissingDetail {
  final AuditMissingDetailCategory category;
  final String title;
  final String description;
  final String badgeText;
  final String? taskKey;
  final AuditReviewTaskFieldKey? fieldKey;
  final String? metadataField;

  const AuditMissingDetail({
    required this.category,
    required this.title,
    required this.description,
    required this.badgeText,
    this.taskKey,
    this.fieldKey,
    this.metadataField,
  });
}

/// Aggregated validation result for an entire `audit_submissions` document.
class AuditSelfReviewValidationReport {
  final int totalTasks;
  final int totalNcTasks;
  final int readyNcTasks;
  final List<AuditMissingDetail> missingDetails;

  const AuditSelfReviewValidationReport({
    required this.totalTasks,
    required this.totalNcTasks,
    required this.readyNcTasks,
    required this.missingDetails,
  });

  bool get isComplete => missingDetails.isEmpty;

  Set<String> get incompleteTaskKeys => missingDetails
      .where((m) => m.category == AuditMissingDetailCategory.task && m.taskKey != null)
      .map((m) => m.taskKey!)
      .toSet();
}

/// Typed wrapper around an `audit_submissions` document for the Auditor Review list.
class AuditorSubmissionRecord {
  final String docId;
  final Map<String, dynamic> data;
  final DateTime? effectiveDate;

  const AuditorSubmissionRecord({
    required this.docId,
    required this.data,
    required this.effectiveDate,
  });

  factory AuditorSubmissionRecord.fromMap(String docId, Map<String, dynamic> data) {
    final date = CanonicalSchema.readAuditDate(
      data,
      preferTimestampFirst: true,
      extraKeys: const <String>[
        'self_reviewed_at',
        'actual_date_of_maintenance',
      ],
    );
    return AuditorSubmissionRecord(
      docId: docId,
      data: data,
      effectiveDate: date,
    );
  }

  String get status => (data['status'] ?? '').toString().trim().toLowerCase();

  String get siteName {
    final s = CanonicalSchema.readSiteName(data);
    return s.isNotEmpty ? s : 'Unknown Site';
  }

  String get turbineName {
    final t = CanonicalSchema.readTurbineId(data);
    return t.isNotEmpty ? t : 'Unknown Turbine';
  }

  String get auditUniqueId {
    final id = CanonicalSchema.readAuditUniqueId(data);
    return id.isNotEmpty ? id : docId;
  }

  bool get isPendingSelfReview => status == 'pending_self_review';
  bool get isCorrection => status == 'correction';
  bool get isApproved => status == 'approved';

  bool get isActionNeeded => isPendingSelfReview || isCorrection;

  bool get isUnderReview =>
      (status.startsWith('pending') && status != 'pending_self_review') ||
      status == 'pending_manager_approval' ||
      status == 'pending_review';

  bool get hasWebEdits => AuditSelfReviewService.hasWebSelfReviewEdits(data);

  int get ncCount {
    final raw = data['audit_data'];
    if (raw is! Map) return 0;
    var count = 0;
    for (final v in raw.values) {
      if (v is Map && CanonicalSchema.isGenuineNcTask(v)) count++;
    }
    return count;
  }

  int get readyNcCount {
    final raw = data['audit_data'];
    if (raw is! Map) return 0;
    var ready = 0;
    for (final v in raw.values) {
      if (v is Map && CanonicalSchema.isGenuineNcTask(v)) {
        final hasCat = AuditSelfReviewService.isMeaningfulText(
          CanonicalSchema.readNcCategory(v),
        );
        final hasRc = AuditSelfReviewService.isMeaningfulText(
          CanonicalSchema.readRootCause(v),
        );
        final hasPlan = AuditSelfReviewService.isMeaningfulText(
          CanonicalSchema.readActionPlan(v),
        );
        final isClosed = CanonicalSchema.isClosedDuringAudit(v) &&
            AuditSelfReviewService.isMeaningfulText(
              CanonicalSchema.readClosureRemark(v),
            ) &&
            CanonicalSchema.readClosurePhotos(v)
                .any(AuditSelfReviewService.isValidUploadedPhotoUrl);
        if (hasCat && hasRc && (hasPlan || isClosed)) {
          ready++;
        }
      }
    }
    return ready;
  }

  String? get latestManagerRemark {
    final raw = data['master_remarks'];
    if (raw is! List || raw.isEmpty) return null;
    for (var i = raw.length - 1; i >= 0; i--) {
      final entry = raw[i];
      if (entry is Map &&
          (entry['authorRole'] ?? '').toString().trim().toLowerCase() ==
              'manager') {
        final text = (entry['remark'] ?? '').toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    final fallback = CanonicalSchema.readManagerRemark(data);
    return fallback.isNotEmpty ? fallback : null;
  }

  bool get hasUnseenManagerRemark =>
      data['manager_remark_seen'] == false && latestManagerRemark != null;
}

/// Service implementing 1-to-1 parity with `riqma-webapp`'s Pending Audit
/// Review (`AuditorDashboardScreen` + `AuditorSelfReviewScreen`) workflow.
class AuditSelfReviewService {
  AuditSelfReviewService._()
      : _firestoreOverride = null,
        _useSharedCache = true;

  /// Injectable constructor for widget/unit tests using `FakeFirebaseFirestore`.
  AuditSelfReviewService.withFirestore(FirebaseFirestore firestore)
      : _firestoreOverride = firestore,
        _useSharedCache = false;

  /// Shared singleton instance.
  static final AuditSelfReviewService instance = AuditSelfReviewService._();

  final FirebaseFirestore? _firestoreOverride;
  final bool _useSharedCache;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static const Set<String> _validSeverities = <String>{'aobs', 'mcf', 'cf'};

  static const List<String> legacyObservationPhotoKeys = <String>[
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
    'finding_photo',
    'evidence_photo',
    'nc_photo',
    'observation_photos',
    'observation_photo',
    'task_photos',
    'task_photo',
    'pictures',
    'picture',
  ];

  static const List<String> legacyClosurePhotoKeys = <String>[
    'closure_photo_url',
    'closure_photo_urls',
    'closing_photo',
    'closing_photos',
    'closure_evidence',
    'closure_evidences',
    'action_photo',
    'action_photos',
  ];

  // ── Pure helpers (100% aligned with riqma-webapp) ───────────────────────────

  static Map<String, dynamic> deepCopyDoc(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    copy['audit_data'] = deepCopyAuditData(raw['audit_data']);
    if (raw['pm_team_members'] is List) {
      copy['pm_team_members'] = List<String>.from(
        (raw['pm_team_members'] as List).map((e) => e.toString()),
      );
    }
    if (raw['master_remarks'] is List) {
      copy['master_remarks'] = (raw['master_remarks'] as List)
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return copy;
  }

  static Map<String, dynamic> deepCopyAuditData(dynamic rawAuditData) {
    if (rawAuditData is! Map) return <String, dynamic>{};
    final result = <String, dynamic>{};
    rawAuditData.forEach((key, value) {
      final k = key?.toString() ?? '';
      if (k.isEmpty) return;
      result[k] = value is Map ? Map<String, dynamic>.from(value) : value;
    });
    return result;
  }

  static Map<String, dynamic>? writableTaskMap(
    Map<String, dynamic> localAuditData,
    String taskKey,
  ) {
    final rawAuditData = localAuditData['audit_data'];
    if (rawAuditData is! Map) return null;
    final rawTask = rawAuditData[taskKey];
    if (rawTask is Map<String, dynamic>) return rawTask;
    if (rawTask is Map) {
      final converted = Map<String, dynamic>.from(rawTask);
      rawAuditData[taskKey] = converted;
      return converted;
    }
    return null;
  }

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Exact chronological date sequence rules from `riqma-webapp`.
  static String? firstDateSequenceError({
    DateTime? commissioning,
    DateTime? takeover,
    DateTime? plan,
    DateTime? actual,
    DateTime? audit,
  }) {
    final c = commissioning != null ? dateOnly(commissioning) : null;
    final t = takeover != null ? dateOnly(takeover) : null;
    final p = plan != null ? dateOnly(plan) : null;
    final a = actual != null ? dateOnly(actual) : null;
    final au = audit != null ? dateOnly(audit) : null;

    if (t != null && c != null && t.isBefore(c)) {
      return 'Take Over date cannot be earlier than Commissioning date.';
    }
    if (p != null && t != null && p.isBefore(t)) {
      return 'Plan Maintenance date cannot be earlier than Take Over date.';
    }
    if (p != null && c != null && p.isBefore(c)) {
      return 'Plan Maintenance date cannot be earlier than Commissioning date.';
    }
    if (a != null && t != null && a.isBefore(t)) {
      return 'Actual Maintenance date cannot be earlier than Take Over date.';
    }
    if (a != null && c != null && a.isBefore(c)) {
      return 'Actual Maintenance date cannot be earlier than Commissioning date.';
    }
    if (au != null && c != null && au.isBefore(c)) {
      return 'Audit date cannot be earlier than Commissioning date.';
    }
    if (au != null && t != null && au.isBefore(t)) {
      return 'Audit date cannot be earlier than Take Over date.';
    }
    if (au != null && p != null && au.isBefore(p)) {
      return 'Audit date cannot be earlier than Plan Maintenance date.';
    }
    if (au != null && a != null && au.isBefore(a)) {
      return 'Audit date cannot be earlier than Actual Maintenance date.';
    }
    return null;
  }

  static bool isMeaningfulText(dynamic raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return false;
    final lower = text.toLowerCase();
    return lower != 'null' &&
        lower != 'n/a' &&
        lower != 'na' &&
        lower != 'none' &&
        lower != '-' &&
        lower != '--' &&
        lower != 'loading...' &&
        lower != 'unknown' &&
        !lower.startsWith('select ');
  }

  static bool isValidUploadedPhotoUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!isMeaningfulText(trimmed)) return false;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('/data/') ||
        lower.startsWith('/storage/') ||
        lower.startsWith('file://') ||
        RegExp(r'^[a-z]:\\').hasMatch(lower)) {
      return false;
    }
    return lower.startsWith('https://') ||
        lower.startsWith('http://') ||
        lower.startsWith('gs://') ||
        lower.startsWith('data:') ||
        lower.startsWith('blob:');
  }

  static bool hasValidSeverity(Map<String, dynamic> task) {
    final raw = CanonicalSchema.readSeverityRaw(task).trim().toLowerCase();
    return _validSeverities.contains(raw);
  }

  static bool hasValidReference(
    Map<String, dynamic> task, {
    Set<String> knownReferenceIds = const <String>{},
    Map<String, String> refIdToName = const <String, String>{},
  }) {
    final refId = (task['reference_id'] ?? task['ref_id'] ?? '').toString().trim();
    if (isMeaningfulText(refId)) {
      if (knownReferenceIds.isEmpty || knownReferenceIds.contains(refId)) {
        return true;
      }
    }
    final resolvedFromId = isMeaningfulText(refId) ? refIdToName[refId] : null;
    if (isMeaningfulText(resolvedFromId)) return true;
    return isMeaningfulText(CanonicalSchema.readReferenceName(task));
  }

  static bool hasWebSelfReviewEdits(Map<String, dynamic> data) {
    bool nonEmpty(dynamic v) => v != null && v.toString().trim().isNotEmpty;
    if (nonEmpty(data['customer_name']) ||
        nonEmpty(data['wtg_rating']) ||
        nonEmpty(data['turbine_make']) ||
        nonEmpty(data['maintenance_type']) ||
        nonEmpty(data['pm_team_leader']) ||
        data['commissioning_date'] != null ||
        data['date_of_take_over'] != null ||
        data['plan_date_of_maintenance'] != null ||
        data['actual_date_of_maintenance'] != null) {
      return true;
    }
    final pmMembers = data['pm_team_members'];
    if (pmMembers is List && pmMembers.isNotEmpty) return true;
    final auditData = data['audit_data'];
    if (auditData is Map) {
      for (final val in auditData.values) {
        if (val is Map) {
          if (nonEmpty(val['action_plan']) ||
              nonEmpty(val['root_cause']) ||
              nonEmpty(val['nc_category']) ||
              val['target_date'] != null) {
            return true;
          }
        }
      }
    }
    return false;
  }

  static bool isSameAuditTarget(
    Map<String, dynamic> a,
    DateTime? dateA,
    Map<String, dynamic> b,
    DateTime? dateB,
  ) {
    final siteA = CanonicalSchema.readSiteName(a).trim().toLowerCase();
    final siteB = CanonicalSchema.readSiteName(b).trim().toLowerCase();
    final turbineA = CanonicalSchema.readTurbineId(a).trim().toLowerCase();
    final turbineB = CanonicalSchema.readTurbineId(b).trim().toLowerCase();
    if (turbineA.isEmpty || turbineB.isEmpty || turbineA != turbineB) {
      return false;
    }
    if (siteA.isNotEmpty && siteB.isNotEmpty && siteA != siteB) {
      return false;
    }
    final planA = (a['plan_id'] ?? '').toString().trim();
    final planB = (b['plan_id'] ?? '').toString().trim();
    final hasPlanA = planA.isNotEmpty && planA.toLowerCase() != 'unplanned';
    final hasPlanB = planB.isNotEmpty && planB.toLowerCase() != 'unplanned';
    if (hasPlanA && hasPlanB && planA == planB) return true;
    if (dateA != null && dateB != null) {
      return dateA.year == dateB.year &&
          dateA.month == dateB.month &&
          dateA.day == dateB.day;
    }
    return false;
  }

  /// Exact submission status progression matching `riqma-webapp`:
  /// - `pending_self_review` -> `'pending'`
  /// - `correction` -> `'pending_${managerRemarksCount + 1}'` (min `'pending_2'`)
  static String computeNextSubmissionStatus(Map<String, dynamic> auditDoc) {
    final currentStatus =
        (auditDoc['status'] ?? '').toString().trim().toLowerCase();
    if (currentStatus == 'correction') {
      final remarks = auditDoc['master_remarks'] as List? ?? const <dynamic>[];
      final managerRemarksCount = remarks.where((r) {
        if (r is Map) {
          return (r['authorRole'] ?? '').toString().trim().toLowerCase() ==
              'manager';
        }
        return false;
      }).length;
      return managerRemarksCount >= 1
          ? 'pending_${managerRemarksCount + 1}'
          : 'pending_2';
    }
    return 'pending';
  }

  /// Resolves the canonical `auditor_id` matching `audit_main_categories_screen.dart`
  /// and `riqma-webapp` (`FirebaseAuth.currentUser?.uid` preferred, falling back
  /// to profile UID when Firebase Auth UID is unavailable).
  static String resolveEffectiveAuditorId({String? fallbackUid}) {
    try {
      final fbUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (fbUid.isNotEmpty) return fbUid;
    } catch (_) {
      // Safe fallback in unit tests where Firebase.initializeApp wasn't called.
    }
    return (fallbackUid ?? '').trim();
  }

  /// Reads numeric-sorted task entries from `audit_data`.
  static List<MapEntry<String, Map<String, dynamic>>> sortedTaskEntries(
    Map<String, dynamic> auditDoc,
  ) {
    final raw = auditDoc['audit_data'];
    if (raw is! Map) return const <MapEntry<String, Map<String, dynamic>>>[];
    final entries = <MapEntry<String, Map<String, dynamic>>>[];
    raw.forEach((k, v) {
      if (v is Map) {
        entries.add(MapEntry(k.toString(), Map<String, dynamic>.from(v)));
      }
    });
    entries.sort((a, b) {
      final ia = int.tryParse(a.key);
      final ib = int.tryParse(b.key);
      if (ia != null && ib != null) return ia.compareTo(ib);
      return a.key.compareTo(b.key);
    });
    return entries;
  }

  /// Strict validation matching `riqma-webapp`'s `AuditorSelfReviewScreen` +
  /// `AuditSubmissionValidator`.
  static AuditSelfReviewValidationReport validateSubmission({
    required Map<String, dynamic> auditDoc,
    required AuditSelfReviewConfigs configs,
    DateTime? auditDate,
  }) {
    final missing = <AuditMissingDetail>[];
    final rules = configs.rulesConfig;

    // 1. Metadata & Dates
    bool isBlank(dynamic v) => (v ?? '').toString().trim().isEmpty;

    if (isBlank(auditDoc['wtg_rating'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'WTG Rating Missing',
        description: 'WTG Rating is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'WTG Rating',
      ));
    }
    if (isBlank(auditDoc['customer_name'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Customer Name Missing',
        description: 'Customer Name is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Customer Name',
      ));
    }
    if (isBlank(auditDoc['turbine_make'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Turbine Make Missing',
        description: 'Turbine Make is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Turbine Make',
      ));
    }

    final commissioning = CanonicalSchema.parseDate(auditDoc['commissioning_date']);
    final takeover = CanonicalSchema.parseDate(auditDoc['date_of_take_over']);
    final plan = CanonicalSchema.parseDate(
      auditDoc['plan_date_of_maintenance'] ?? auditDoc['plan_date_maintenance'],
    );
    final actual = CanonicalSchema.parseDate(
      auditDoc['actual_date_of_maintenance'] ?? auditDoc['actual_date_maintenance'],
    );
    final effectiveAuditDate =
        auditDate ?? CanonicalSchema.readAuditDate(auditDoc);

    if (commissioning == null) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Commissioning Date Missing',
        description: 'Commissioning Date is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Commissioning Date',
      ));
    }
    if (takeover == null) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Date of Take Over Missing',
        description: 'Date of Take Over is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Date of Take Over',
      ));
    }
    if (plan == null) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Plan Date of Maintenance Missing',
        description: 'Plan Date of Maintenance is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Plan Date of Maintenance',
      ));
    }
    if (actual == null) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Actual Date of Maintenance Missing',
        description: 'Actual Date of Maintenance is required in Audit Metadata.',
        badgeText: 'Metadata',
        metadataField: 'Actual Date of Maintenance',
      ));
    }

    final dateErr = firstDateSequenceError(
      commissioning: commissioning,
      takeover: takeover,
      plan: plan,
      actual: actual,
      audit: effectiveAuditDate,
    );
    if (dateErr != null) {
      missing.add(AuditMissingDetail(
        category: AuditMissingDetailCategory.metadata,
        title: 'Invalid Date Sequence',
        description: dateErr,
        badgeText: 'Metadata',
        metadataField: 'Date Sequence',
      ));
    } else {
      if (rules.isEnabled('force_date_takeover_less_than_plan') &&
          takeover != null &&
          plan != null &&
          dateOnly(takeover).isAfter(dateOnly(plan))) {
        missing.add(const AuditMissingDetail(
          category: AuditMissingDetailCategory.metadata,
          title: 'Invalid Date Sequence',
          description:
              'Date of Take Over must be earlier than Plan Date of Maintenance.',
          badgeText: 'Metadata',
          metadataField: 'Date Sequence',
        ));
      }
      if (rules.isEnabled('force_date_actual_greater_than_takeover') &&
          actual != null &&
          takeover != null &&
          dateOnly(actual).isBefore(dateOnly(takeover))) {
        missing.add(const AuditMissingDetail(
          category: AuditMissingDetailCategory.metadata,
          title: 'Invalid Date Sequence',
          description:
              'Actual Date of Maintenance must be later than Date of Take Over.',
          badgeText: 'Metadata',
          metadataField: 'Date Sequence',
        ));
      }
    }

    // 2. PM Team & Maintenance Classification
    if (isBlank(auditDoc['pm_team_leader'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.pmTeam,
        title: 'PM Team Leader Missing',
        description: 'Please add PM Team details (Team Leader).',
        badgeText: 'PM Team',
      ));
    }
    if (isBlank(auditDoc['maintenance_type'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.classification,
        title: 'Maintenance Type Missing',
        description: 'Please select Maintenance Type.',
        badgeText: 'Classification',
      ));
    }
    if (isBlank(auditDoc['assessment_stage'])) {
      missing.add(const AuditMissingDetail(
        category: AuditMissingDetailCategory.classification,
        title: 'Assessment Stage Missing',
        description: 'Please select Assessment Stage.',
        badgeText: 'Classification',
      ));
    }

    // 3. Task-level validation
    final entries = sortedTaskEntries(auditDoc);
    final knownRefIds = configs.knownReferenceIds;
    final refIdToName = configs.refIdToName;
    var totalNcTasks = 0;
    var readyNcTasks = 0;

    for (var i = 0; i < entries.length; i++) {
      final taskKey = entries[i].key;
      final task = entries[i].value;
      final status = (task['status'] ?? '').toString().trim().toLowerCase();
      final checkpoint = CanonicalSchema.readCheckpoint(task).isNotEmpty
          ? CanonicalSchema.readCheckpoint(task)
          : 'Task #${i + 1}';

      if (status.isEmpty) {
        missing.add(AuditMissingDetail(
          category: AuditMissingDetailCategory.task,
          title: 'Task #${i + 1}: Status Not Selected',
          description: '$checkpoint - Please mark as OK, Not OK, or NA.',
          badgeText: 'Task #${i + 1}',
          taskKey: taskKey,
          fieldKey: AuditReviewTaskFieldKey.status,
        ));
        continue;
      }

      if (!CanonicalSchema.isGenuineNcTask(task)) continue;

      totalNcTasks++;
      final displayNum = totalNcTasks;
      final issueCountBefore = missing.length;

      final isMarkedCorrected = CanonicalSchema.isClosedDuringAudit(task);
      final closureRemarkOk =
          isMeaningfulText(CanonicalSchema.readClosureRemark(task));
      final closurePhotoOk =
          CanonicalSchema.readClosurePhotos(task).any(isValidUploadedPhotoUrl);
      final isValidOnSiteClosure =
          isMarkedCorrected && closureRemarkOk && closurePhotoOk;

      void addTaskIssue(AuditReviewTaskFieldKey field, String title, String desc) {
        missing.add(AuditMissingDetail(
          category: AuditMissingDetailCategory.task,
          title: 'NC #$displayNum: $title',
          description: '$checkpoint - $desc',
          badgeText: 'NC #$displayNum',
          taskKey: taskKey,
          fieldKey: field,
        ));
      }

      if (isMarkedCorrected && (!closureRemarkOk || !closurePhotoOk)) {
        addTaskIssue(
          AuditReviewTaskFieldKey.closureDetails,
          'Closure During Audit Incomplete',
          'Closed NC requires both Closure Remark and Closure Photo.',
        );
      }

      if (!isMeaningfulText(CanonicalSchema.readNcCategory(task))) {
        addTaskIssue(
          AuditReviewTaskFieldKey.ncCategory,
          'NC Category Missing',
          'NC Category selection is mandatory.',
        );
      }

      if (!isValidOnSiteClosure &&
          !isMeaningfulText(CanonicalSchema.readActionPlan(task))) {
        addTaskIssue(
          AuditReviewTaskFieldKey.actionPlan,
          'Action Plan Missing',
          'Action Plan Remark is mandatory.',
        );
      }

      if (!isMeaningfulText(CanonicalSchema.readRootCause(task))) {
        addTaskIssue(
          AuditReviewTaskFieldKey.rootCause,
          'Root Cause Missing',
          'Root Cause selection is mandatory.',
        );
      }

      if (!isValidOnSiteClosure &&
          CanonicalSchema.parseDate(task['target_date']) == null) {
        addTaskIssue(
          AuditReviewTaskFieldKey.targetDate,
          'Plan / Target Date Missing',
          'Target Date (Plan Date) is mandatory.',
        );
      }

      if (rules.isEnabled('mandatory_pi_status')) {
        final ms = (task['material_status'] ?? '').toString().trim();
        final pin = (task['pi_number'] ?? '').toString().trim();
        if (!isMeaningfulText(ms)) {
          addTaskIssue(
            AuditReviewTaskFieldKey.materialStatus,
            'Material Status Missing',
            'Material Status is mandatory.',
          );
        } else {
          final requiresPi = configs.materialStatuses.any(
            (item) =>
                (item['label'] ?? item['name'] ?? '').toString().trim() == ms &&
                item['requires_pi_number'] == true,
          );
          if (requiresPi && !isMeaningfulText(pin)) {
            addTaskIssue(
              AuditReviewTaskFieldKey.piNumber,
              'PI Number Missing',
              'PI Number is mandatory for "$ms".',
            );
          }
        }
      }

      if (!isMeaningfulText(CanonicalSchema.readObservation(task))) {
        addTaskIssue(
          AuditReviewTaskFieldKey.observation,
          'Observation Missing',
          'Observation / NC Summary must not be blank.',
        );
      }

      if (!hasValidSeverity(task)) {
        addTaskIssue(
          AuditReviewTaskFieldKey.severity,
          'Severity Missing',
          'Select Severity (Aobs, MCF, or CF).',
        );
      }

      if (!hasValidReference(
        task,
        knownReferenceIds: knownRefIds,
        refIdToName: refIdToName,
      )) {
        addTaskIssue(
          AuditReviewTaskFieldKey.reference,
          'Reference Missing',
          'Reference selection is mandatory.',
        );
      }

      final hasValidPhoto =
          CanonicalSchema.readAuditPhotos(task).any(isValidUploadedPhotoUrl);
      if (!hasValidPhoto) {
        addTaskIssue(
          AuditReviewTaskFieldKey.photos,
          'Audit Photo Missing',
          'At least one uploaded photo is mandatory.',
        );
      }

      if (missing.length == issueCountBefore) {
        readyNcTasks++;
      }
    }

    return AuditSelfReviewValidationReport(
      totalTasks: entries.length,
      totalNcTasks: totalNcTasks,
      readyNcTasks: readyNcTasks,
      missingDetails: missing,
    );
  }

  // ── Firestore streams & operations ──────────────────────────────────────────

  /// Watches all `audit_submissions` belonging to [auditorId] OR matching the
  /// active auditor's territorial [assignedState]/[assignedStateId]/[assignedSites]/[assignedSiteIds]
  /// so legacy audits from former auditors remain mapped state/site-wise.
  Stream<List<AuditorSubmissionRecord>> watchAuditorSubmissions({
    required String auditorId,
    String assignedState = '',
    String assignedStateId = '',
    List<String> assignedSites = const <String>[],
    List<String> assignedSiteIds = const <String>[],
  }) {
    final cleanId = auditorId.trim();
    final hasTerritorialScope = assignedState.trim().isNotEmpty ||
        assignedStateId.trim().isNotEmpty ||
        assignedSites.isNotEmpty ||
        assignedSiteIds.isNotEmpty;

    if (cleanId.isEmpty && !hasTerritorialScope) {
      return Stream<List<AuditorSubmissionRecord>>.value(
        const <AuditorSubmissionRecord>[],
      );
    }

    final sourceStream = (_useSharedCache && hasTerritorialScope)
        ? FirestoreCollectionCache.instance.watchAuditSubmissions()
        : (hasTerritorialScope
                ? _firestore.collection('audit_submissions')
                : _firestore
                    .collection('audit_submissions')
                    .where('auditor_id', isEqualTo: cleanId))
            .snapshots();

    return sourceStream.map((snap) {
      final records = <AuditorSubmissionRecord>[];
      for (final doc in snap.docs) {
        try {
          final data = doc.data();
          if (hasTerritorialScope) {
            final docAuditorId = CanonicalSchema.readAuditorId(data);
            final isOwn = cleanId.isNotEmpty && docAuditorId == cleanId;
            final inScope = _matchesAuditorTerritorialScope(
              data,
              assignedState: assignedState,
              assignedStateId: assignedStateId,
              assignedSites: assignedSites,
              assignedSiteIds: assignedSiteIds,
            );
            if (!isOwn && !inScope) continue;
          }
          records.add(AuditorSubmissionRecord.fromMap(doc.id, data));
        } catch (e) {
          debugPrint(
            'AuditSelfReviewService: skipping malformed submission ${doc.id}: $e',
          );
        }
      }
      records.sort((a, b) {
        if (a.effectiveDate == null && b.effectiveDate == null) return 0;
        if (a.effectiveDate == null) return 1;
        if (b.effectiveDate == null) return -1;
        return b.effectiveDate!.compareTo(a.effectiveDate!);
      });
      return records;
    });
  }

  static bool _matchesAuditorTerritorialScope(
    Map<String, dynamic> doc, {
    required String assignedState,
    required String assignedStateId,
    required List<String> assignedSites,
    required List<String> assignedSiteIds,
  }) {
    final docSiteId = CanonicalSchema.readSiteId(doc).trim();
    final docSiteName = CanonicalSchema.readSiteName(doc).trim().toLowerCase();
    final docStateIdRaw = CanonicalSchema.readStateId(doc).trim();
    final docStateNameRaw = CanonicalSchema.readStateName(doc).trim();

    final docStateId = docStateIdRaw.isNotEmpty
        ? docStateIdRaw
        : CanonicalSchema.resolveStateIdForSite(
            siteId: docSiteId,
            siteName: docSiteName,
          );
    final docStateName = (docStateNameRaw.isNotEmpty
            ? docStateNameRaw
            : CanonicalSchema.resolveStateNameForSite(
                siteId: docSiteId,
                siteName: docSiteName,
              ))
        .trim();

    if (assignedSiteIds.isNotEmpty &&
        docSiteId.isNotEmpty &&
        assignedSiteIds.contains(docSiteId)) {
      return true;
    }
    if (assignedSites.isNotEmpty &&
        docSiteName.isNotEmpty &&
        assignedSites.any((s) => s.trim().toLowerCase() == docSiteName)) {
      return true;
    }
    if (assignedStateId.trim().isNotEmpty && docStateId.isNotEmpty) {
      return assignedStateId.trim() == docStateId;
    }
    final cleanTargetState = assignedState.trim();
    if (cleanTargetState.isNotEmpty &&
        cleanTargetState.toLowerCase() != 'all' &&
        docStateName.isNotEmpty) {
      return CanonicalSchema.normalizeStateName(docStateName).toLowerCase() ==
          CanonicalSchema.normalizeStateName(cleanTargetState).toLowerCase();
    }
    return false;
  }

  /// Watches the count of `pending_self_review` and `correction` audits for badges.
  /// Fast-filters by status before constructing records to reduce startup RAM/CPU.
  Stream<int> watchActionNeededCount({
    required String auditorId,
    String assignedState = '',
    String assignedStateId = '',
    List<String> assignedSites = const <String>[],
    List<String> assignedSiteIds = const <String>[],
  }) {
    final cleanId = auditorId.trim();
    final hasTerritorialScope = assignedState.trim().isNotEmpty ||
        assignedStateId.trim().isNotEmpty ||
        assignedSites.isNotEmpty ||
        assignedSiteIds.isNotEmpty;

    if (cleanId.isEmpty && !hasTerritorialScope) {
      return Stream<int>.value(0);
    }

    final sourceStream = (_useSharedCache && hasTerritorialScope)
        ? FirestoreCollectionCache.instance.watchAuditSubmissions()
        : (hasTerritorialScope
                ? _firestore.collection('audit_submissions')
                : _firestore
                    .collection('audit_submissions')
                    .where('auditor_id', isEqualTo: cleanId))
            .snapshots();

    return sourceStream.map((snap) {
      var count = 0;
      for (final doc in snap.docs) {
        try {
          final data = doc.data();
          final status = (data['status'] ?? '').toString().trim().toLowerCase();
          if (status != 'pending_self_review' && status != 'correction') continue;
          if (hasTerritorialScope) {
            final docAuditorId = CanonicalSchema.readAuditorId(data);
            final isOwn = cleanId.isNotEmpty && docAuditorId == cleanId;
            final inScope = _matchesAuditorTerritorialScope(
              data,
              assignedState: assignedState,
              assignedStateId: assignedStateId,
              assignedSites: assignedSites,
              assignedSiteIds: assignedSiteIds,
            );
            if (!isOwn && !inScope) continue;
          }
          count++;
        } catch (e) {
          debugPrint(
            'AuditSelfReviewService: skipping malformed badge doc ${doc.id}: $e',
          );
        }
      }
      return count;
    }).distinct();
  }

  List<Map<String, dynamic>> _extractItemsList(
    DocumentSnapshot<Map<String, dynamic>>? snap,
  ) {
    if (snap == null || !snap.exists || snap.data() == null) {
      return const <Map<String, dynamic>>[];
    }
    final raw = snap.data()!['items'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>?> _safeDoc(
    String col,
    String docId,
  ) async {
    try {
      return await _firestore
          .collection(col)
          .doc(docId)
          .get()
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  Future<QuerySnapshot<Map<String, dynamic>>?> _safeQuery(
    Query<Map<String, dynamic>> query,
  ) async {
    try {
      return await query.get().timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  /// Loads all `audit_configs/*`, `customers`, and `references` in parallel.
  Future<AuditSelfReviewConfigs> fetchConfigs() async {
    final docResults = await Future.wait<DocumentSnapshot<Map<String, dynamic>>?>([
      _safeDoc('audit_configs', 'nc_categories'),
      _safeDoc('audit_configs', 'root_causes'),
      _safeDoc('audit_configs', 'submission_rules'),
      _safeDoc('audit_configs', 'material_statuses'),
      _safeDoc('audit_configs', 'assessment_stages'),
      _safeDoc('audit_configs', 'maintenance_types'),
    ]);

    final queryResults = await Future.wait<QuerySnapshot<Map<String, dynamic>>?>([
      _safeQuery(_firestore.collection('customers').orderBy('customer_name')),
      _safeQuery(_firestore.collection('references')),
    ]);

    final ncCategories = _extractItemsList(docResults[0]);
    final rootCauses = _extractItemsList(docResults[1]);
    final rulesSnap = docResults[2];
    final materialStatuses = _extractItemsList(docResults[3]);
    final loadedStages = _extractItemsList(docResults[4]);
    final loadedTypes = _extractItemsList(docResults[5]);

    final custSnap = queryResults[0];
    final customers = custSnap == null
        ? const <Map<String, dynamic>>[]
        : custSnap.docs.map((doc) {
            final d = doc.data();
            return <String, dynamic>{
              'id': doc.id,
              'name': (d['customer_name'] ?? d['name'] ?? 'Unknown').toString(),
            };
          }).toList();

    final refSnap = queryResults[1];
    final references = refSnap == null
        ? const <Map<String, dynamic>>[]
        : refSnap.docs.map((doc) {
            final d = doc.data();
            return <String, dynamic>{
              'id': doc.id,
              'name': (d['name'] ?? '').toString(),
              'code': (d['code'] ?? '').toString(),
              'ref': doc.reference,
            };
          }).toList()
      ..sort((a, b) => (a['name'] as String)
          .toLowerCase()
          .compareTo((b['name'] as String).toLowerCase()));

    return AuditSelfReviewConfigs(
      ncCategories: ncCategories,
      rootCauses: rootCauses,
      materialStatuses: materialStatuses,
      assessmentStages: loadedStages.isNotEmpty
          ? loadedStages
          : AuditSelfReviewConfigs.fallbackStages,
      maintenanceTypes: loadedTypes.isNotEmpty
          ? loadedTypes
          : AuditSelfReviewConfigs.fallbackTypes,
      customers: customers,
      references: references,
      rulesConfig: SubmissionRulesConfig.fromMap(
        rulesSnap != null && rulesSnap.exists ? rulesSnap.data() : null,
      ),
    );
  }

  /// Fetches default `turbine_make` and `turbine_rating` from `turbinemodel`.
  Future<({String make, String rating})> fetchModelDefaults(
    Map<String, dynamic> auditDoc,
  ) async {
    var modelId = (auditDoc['turbine_model_id'] ?? '').toString().trim();
    if (modelId.isEmpty && auditDoc['turbinemodel_ref'] is DocumentReference) {
      modelId = (auditDoc['turbinemodel_ref'] as DocumentReference).id;
    }
    if (modelId.isEmpty) {
      modelId = (auditDoc['turbine_model'] ?? '').toString().trim();
    }
    if (modelId.isEmpty) return (make: '', rating: '');
    try {
      final snap = await _firestore
          .collection('turbinemodel')
          .doc(modelId)
          .get()
          .timeout(const Duration(seconds: 6));
      if (!snap.exists || snap.data() == null) return (make: '', rating: '');
      final data = snap.data()!;
      return (
        make: (data['turbine_make'] ?? '').toString().trim(),
        rating: (data['turbine_rating'] ?? '').toString().trim(),
      );
    } catch (_) {
      return (make: '', rating: '');
    }
  }

  /// Loads `MasterOrderingCatalog` for deterministic NC Unique ID generation.
  Future<MasterOrderingCatalog?> loadMasterCatalog(
    Map<String, dynamic> auditDoc,
  ) async {
    try {
      final ref = auditDoc['turbinemodel_ref'] is DocumentReference
          ? auditDoc['turbinemodel_ref'] as DocumentReference
          : null;
      final modelId = auditDoc['turbine_model_id']?.toString();
      return await MasterOrderingCatalog.loadFromFirestore(
        firestore: _firestore,
        turbineModelRef: ref,
        turbineModelId: modelId,
      );
    } catch (e) {
      debugPrint('AuditSelfReviewService: catalog load skipped: $e');
      return null;
    }
  }

  /// Reconciles `audit_unique_id`, `audit_seq`, `audit_period_key`,
  /// `storage_base_path`, and `nc_unique_id` values in place on [localAuditData].
  Future<({String basePath, String auditUniqueId})> ensureStorageAndIds(
    Map<String, dynamic> localAuditData, {
    DateTime? auditDate,
    MasterOrderingCatalog? catalog,
  }) async {
    var stateName = CanonicalSchema.readStateName(localAuditData);
    if (stateName.isEmpty ||
        stateName.toLowerCase() == 'unknown' ||
        stateName.toLowerCase() == 'unknown state') {
      final siteId = localAuditData['site_id']?.toString().trim();
      final siteRef = localAuditData['site_ref'] is DocumentReference
          ? localAuditData['site_ref'] as DocumentReference
          : null;
      stateName = await AuditStoragePathHelper.resolveStateNameFromFirestore(
        firestore: _firestore,
        currentStateName: stateName,
        siteId: siteId,
        siteRef: siteRef,
        siteName: CanonicalSchema.readSiteName(localAuditData),
      );
      localAuditData[CanonicalSchema.stateName] = stateName;
      localAuditData['state'] = stateName;
    }

    final siteName = CanonicalSchema.readSiteName(localAuditData);
    final turbineName = CanonicalSchema.readTurbineId(localAuditData);
    final effectiveDate = auditDate ??
        CanonicalSchema.readAuditDate(localAuditData) ??
        DateTime.now();

    final rawSeq = localAuditData[CanonicalSchema.auditSeq];
    final auditSeq = (rawSeq is num && rawSeq.toInt() > 0) ? rawSeq.toInt() : 1;
    localAuditData[CanonicalSchema.auditSeq] = auditSeq;

    var auditUniqueId = CanonicalSchema.readAuditUniqueId(localAuditData);
    if (auditUniqueId.isEmpty) {
      auditUniqueId = AuditNcIdService.buildAuditUniqueId(
        turbineName: turbineName,
        auditDate: effectiveDate,
        auditSeq: auditSeq,
      );
      localAuditData[CanonicalSchema.auditUniqueId] = auditUniqueId;
    }
    localAuditData[CanonicalSchema.auditPeriodKey] =
        AuditNcIdService.buildPeriodKey(turbineName, effectiveDate);

    var basePath = CanonicalSchema.readStorageBasePath(localAuditData);
    if (basePath.isEmpty ||
        !basePath.startsWith('${AuditStoragePathHelper.rootFolder}/')) {
      basePath = AuditStoragePathHelper.buildAuditBasePath(
        stateName: stateName,
        siteName: siteName,
        turbineName: turbineName,
        auditDate: effectiveDate,
      );
      localAuditData[CanonicalSchema.storageBasePath] = basePath;
    }

    final rawAuditData = localAuditData['audit_data'];
    if (rawAuditData is Map && catalog != null) {
      final cloned = deepCopyAuditData(rawAuditData);
      localAuditData['audit_data'] = AuditNcIdService.assignAndSyncNcUniqueIds(
        auditDataMap: cloned,
        turbineName: turbineName,
        auditDate: effectiveDate,
        auditSeq: auditSeq,
        catalog: catalog,
      );
    }

    return (basePath: basePath, auditUniqueId: auditUniqueId);
  }

  /// Persists all edits to `audit_submissions/{documentId}` WITHOUT changing `status`.
  Future<void> saveDraft({
    required String documentId,
    required Map<String, dynamic> localAuditData,
    DateTime? auditDate,
    MasterOrderingCatalog? catalog,
  }) async {
    final ctx = await ensureStorageAndIds(
      localAuditData,
      auditDate: auditDate,
      catalog: catalog,
    );

    final updates = <String, dynamic>{
      'audit_data': CanonicalSchema.sanitizeAuditDataForSave(
        localAuditData['audit_data'],
        excludeNa: true,
      ),
      CanonicalSchema.auditUniqueId: ctx.auditUniqueId,
      CanonicalSchema.auditSeq: localAuditData[CanonicalSchema.auditSeq],
      CanonicalSchema.auditPeriodKey:
          localAuditData[CanonicalSchema.auditPeriodKey],
      CanonicalSchema.storageBasePath: ctx.basePath,
      if (CanonicalSchema.readStateName(localAuditData).isNotEmpty)
        CanonicalSchema.stateName:
            CanonicalSchema.readStateName(localAuditData),
      if (auditDate != null) ...{
        'timestamp': Timestamp.fromDate(auditDate),
        'audit_date': Timestamp.fromDate(auditDate),
      },
      'wtg_rating': localAuditData['wtg_rating'],
      'turbine_make': localAuditData['turbine_make'],
      'customer_name': localAuditData['customer_name'],
      'commissioning_date': _toTimestampOrNull(localAuditData['commissioning_date']),
      'date_of_take_over': _toTimestampOrNull(localAuditData['date_of_take_over']),
      'plan_date_of_maintenance':
          _toTimestampOrNull(localAuditData['plan_date_of_maintenance']),
      'actual_date_of_maintenance':
          _toTimestampOrNull(localAuditData['actual_date_of_maintenance']),
      'maintenance_type': localAuditData['maintenance_type'],
      'maintenance_type_id': localAuditData['maintenance_type_id'],
      'assessment_stage': localAuditData['assessment_stage'],
      'assessment_stage_id': localAuditData['assessment_stage_id'],
      'pm_team_leader': localAuditData['pm_team_leader'],
      'pm_team_members': localAuditData['pm_team_members'],
    };

    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update(updates)
        .timeout(const Duration(seconds: 25));
  }

  /// Sends a completed audit to Manager Review with 1-to-1 `riqma-webapp` parity.
  /// Never creates `ncs` documents (those are created authoritatively on Manager approval).
  Future<String> submitToManager({
    required String documentId,
    required Map<String, dynamic> localAuditData,
    required String remark,
    required String actorName,
    DateTime? auditDate,
    MasterOrderingCatalog? catalog,
  }) async {
    final prevStatus =
        (localAuditData['status'] ?? '').toString().trim().toLowerCase();
    final newStatus = computeNextSubmissionStatus(localAuditData);
    final isResubmit = prevStatus == 'correction' || prevStatus == 'rejected';

    final ctx = await ensureStorageAndIds(
      localAuditData,
      auditDate: auditDate,
      catalog: catalog,
    );

    final guaranteedTimestamp = auditDate != null
        ? Timestamp.fromDate(auditDate)
        : (_toTimestampOrNull(localAuditData['timestamp']) ??
            _toTimestampOrNull(localAuditData['audit_date']) ??
            Timestamp.now());

    final newRemarkEntry = <String, dynamic>{
      'authorRole': 'auditor',
      'remark': remark.trim(),
      'timestamp': Timestamp.now(),
      'authorName': actorName.trim().isNotEmpty ? actorName.trim() : 'Auditor',
    };

    CanonicalSchema.sanitizeAuditData(localAuditData['audit_data']);

    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'status': newStatus,
          'self_reviewed_at': FieldValue.serverTimestamp(),
          'timestamp': guaranteedTimestamp,
          'audit_date': guaranteedTimestamp,
          'audit_data': CanonicalSchema.sanitizeAuditDataForSave(
            localAuditData['audit_data'],
            excludeNa: true,
          ),
          CanonicalSchema.auditUniqueId: ctx.auditUniqueId,
          CanonicalSchema.auditSeq: localAuditData[CanonicalSchema.auditSeq],
          CanonicalSchema.auditPeriodKey:
              localAuditData[CanonicalSchema.auditPeriodKey],
          CanonicalSchema.storageBasePath: ctx.basePath,
          if (CanonicalSchema.readStateName(localAuditData).isNotEmpty)
            CanonicalSchema.stateName:
                CanonicalSchema.readStateName(localAuditData),
          'wtg_rating': localAuditData['wtg_rating'],
          'turbine_make': localAuditData['turbine_make'],
          'customer_name': localAuditData['customer_name'],
          'commissioning_date':
              _toTimestampOrNull(localAuditData['commissioning_date']),
          'date_of_take_over':
              _toTimestampOrNull(localAuditData['date_of_take_over']),
          'plan_date_of_maintenance':
              _toTimestampOrNull(localAuditData['plan_date_of_maintenance']),
          'actual_date_of_maintenance':
              _toTimestampOrNull(localAuditData['actual_date_of_maintenance']),
          'maintenance_type': localAuditData['maintenance_type'],
          'maintenance_type_id': localAuditData['maintenance_type_id'],
          'assessment_stage': localAuditData['assessment_stage'],
          'assessment_stage_id': localAuditData['assessment_stage_id'],
          'pm_team_leader': localAuditData['pm_team_leader'],
          'pm_team_members': localAuditData['pm_team_members'],
          'master_remarks': FieldValue.arrayUnion(<dynamic>[newRemarkEntry]),
          'manager_remark_seen': false,
        })
        .timeout(const Duration(seconds: 25));

    // Mirror notification to Manager queue
    try {
      final turbine = CanonicalSchema.readTurbineId(localAuditData);
      final managerId = (localAuditData['manager_id'] ?? '').toString().trim();
      await _firestore.collection('notifications').add({
        if (managerId.isNotEmpty)
          'targetUserId': managerId
        else
          'target_role': 'manager',
        'title':
            isResubmit ? 'Audit Resubmitted' : 'Audit Submitted for Review',
        'message':
            'Auditor ${isResubmit ? 'resubmitted' : 'submitted'} ${turbine.isNotEmpty ? turbine : 'Turbine'} with remark: ${remark.trim()}',
        'timestamp': FieldValue.serverTimestamp(),
        'isRead': false,
        'type': isResubmit ? 'audit_resubmission' : 'audit_submission',
        'auditId': documentId,
      });
    } catch (e) {
      debugPrint('AuditSelfReviewService: notification send warning: $e');
    }

    // Activity log (non-blocking)
    try {
      final turbine = CanonicalSchema.readTurbineId(localAuditData);
      unawaited(ActivityLogService.instance.logActivity(
        actionType: 'AUDIT_SUBMIT',
        description:
            'Submitted audit for manager review: ${turbine.isNotEmpty ? turbine : documentId}',
        metadata: <String, dynamic>{
          'auditId': documentId,
          'status': newStatus,
          'turbineId': turbine,
        },
      ));
    } catch (_) {}

    return newStatus;
  }

  /// Marks unseen manager remarks as read for this audit submission.
  Future<void> markManagerRemarksSeen(String documentId) async {
    try {
      await _firestore
          .collection('audit_submissions')
          .doc(documentId)
          .update({'manager_remark_seen': true});
    } catch (e) {
      debugPrint('AuditSelfReviewService: markManagerRemarksSeen warning: $e');
    }
  }

  /// Updates maintenance classification fields immediately (matches webapp dialog).
  Future<void> updateMaintenanceDetails({
    required String documentId,
    required String stageId,
    required String stageLabel,
    required String typeId,
    required String typeLabel,
  }) async {
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'assessment_stage': stageLabel,
          'assessment_stage_id': stageId,
          'maintenance_type': typeLabel,
          'maintenance_type_id': typeId,
        })
        .timeout(const Duration(seconds: 25));
  }

  /// Updates PM Team fields immediately (matches webapp dialog).
  Future<void> updatePmTeam({
    required String documentId,
    required String leader,
    required List<String> members,
  }) async {
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'pm_team_leader': leader,
          'pm_team_members': members,
        })
        .timeout(const Duration(seconds: 25));
  }

  /// Updates a single task's Action Plan, Root Cause, Target Date, and Material/PI fields.
  Future<void> updateTaskActionPlan({
    required String documentId,
    required String taskKey,
    required String actionPlan,
    required String? rootCause,
    required String rootCauseId,
    required Timestamp? targetDate,
    required String? materialStatus,
    required String materialStatusId,
    required String piNumber,
    required Timestamp? piDate,
  }) async {
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'audit_data.$taskKey.action_plan': actionPlan,
          'audit_data.$taskKey.root_cause': rootCause,
          'audit_data.$taskKey.${CanonicalSchema.rootCauseId}':
              rootCauseId.isNotEmpty ? rootCauseId : FieldValue.delete(),
          'audit_data.$taskKey.target_date': targetDate,
          'audit_data.$taskKey.material_status': materialStatus,
          'audit_data.$taskKey.${CanonicalSchema.materialStatusId}':
              materialStatusId.isNotEmpty
                  ? materialStatusId
                  : FieldValue.delete(),
          'audit_data.$taskKey.pi_number': piNumber,
          'audit_data.$taskKey.pi_date': piDate,
        })
        .timeout(const Duration(seconds: 25));
  }

  /// Deletes a task's Action Plan, Root Cause, Target Date, and Material/PI fields.
  Future<void> deleteTaskActionPlan({
    required String documentId,
    required String taskKey,
  }) async {
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'audit_data.$taskKey.action_plan': FieldValue.delete(),
          'audit_data.$taskKey.actionPlan': FieldValue.delete(),
          'audit_data.$taskKey.root_cause': FieldValue.delete(),
          'audit_data.$taskKey.root_cause_id': FieldValue.delete(),
          'audit_data.$taskKey.target_date': FieldValue.delete(),
          'audit_data.$taskKey.material_status': FieldValue.delete(),
          'audit_data.$taskKey.material_status_id': FieldValue.delete(),
          'audit_data.$taskKey.pi_number': FieldValue.delete(),
          'audit_data.$taskKey.pi_date': FieldValue.delete(),
        })
        .timeout(const Duration(seconds: 25));
  }

  /// Uploads raw JPEG bytes to Firebase Storage (cross-platform: Android, iOS, Web).
  Future<String> uploadAuditPhoto({
    required Uint8List bytes,
    required String storagePath,
  }) async {
    final ref = FirebaseStorage.instance.ref(storagePath);
    final task = await ref.putData(
      bytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return task.ref.getDownloadURL();
  }

  /// Persists observation photo list updates and clears legacy keys.
  Future<void> updateTaskObservationPhotos({
    required String documentId,
    required String taskKey,
    required List<String> photos,
    required String storageBasePath,
    required String auditUniqueId,
    required Map<String, dynamic> taskMap,
  }) async {
    final updates = <String, dynamic>{
      'audit_data.$taskKey.photos': photos,
      CanonicalSchema.storageBasePath: storageBasePath,
      CanonicalSchema.auditUniqueId: auditUniqueId,
    };
    for (final legacy in legacyObservationPhotoKeys) {
      if (taskMap.containsKey(legacy)) {
        taskMap.remove(legacy);
        updates['audit_data.$taskKey.$legacy'] = FieldValue.delete();
      }
    }
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update(updates)
        .timeout(const Duration(seconds: 25));
    await _syncNcDocPhotosIfPresent(
      documentId: documentId,
      taskKey: taskKey,
      taskMap: taskMap,
      storageBasePath: storageBasePath,
    );
  }

  /// Persists closure photo URL update and clears legacy keys.
  Future<void> updateTaskClosurePhoto({
    required String documentId,
    required String taskKey,
    required String? downloadUrl,
    required String storageBasePath,
    required String auditUniqueId,
    required Map<String, dynamic> taskMap,
  }) async {
    final updates = <String, dynamic>{
      CanonicalSchema.storageBasePath: storageBasePath,
      CanonicalSchema.auditUniqueId: auditUniqueId,
    };
    if (downloadUrl != null && downloadUrl.isNotEmpty) {
      updates['audit_data.$taskKey.closure_photos'] = <String>[downloadUrl];
      updates['audit_data.$taskKey.closure_photo'] = downloadUrl;
    } else {
      updates['audit_data.$taskKey.closure_photos'] = FieldValue.delete();
      updates['audit_data.$taskKey.closure_photo'] = FieldValue.delete();
    }
    for (final legacy in legacyClosurePhotoKeys) {
      if (taskMap.containsKey(legacy)) {
        taskMap.remove(legacy);
        updates['audit_data.$taskKey.$legacy'] = FieldValue.delete();
      }
    }
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update(updates)
        .timeout(const Duration(seconds: 25));
    await _syncNcDocPhotosIfPresent(
      documentId: documentId,
      taskKey: taskKey,
      taskMap: taskMap,
      storageBasePath: storageBasePath,
    );
  }

  Future<void> _syncNcDocPhotosIfPresent({
    required String documentId,
    required String taskKey,
    required Map<String, dynamic> taskMap,
    required String storageBasePath,
  }) async {
    try {
      final ncRef = _firestore.collection('ncs').doc('${documentId}_$taskKey');
      final snap = await ncRef.get();
      if (!snap.exists) return;
      await ncRef.update({
        'evidence_photos': CanonicalSchema.readAuditPhotos(taskMap),
        'closure_photos': CanonicalSchema.readClosurePhotos(taskMap),
        CanonicalSchema.ncUniqueId: CanonicalSchema.readNcUniqueId(taskMap),
        CanonicalSchema.storageBasePath: storageBasePath,
      });
    } catch (e) {
      debugPrint('AuditSelfReviewService: NC photo mirror notice: $e');
    }
  }

  /// Marks an NC closed (or updates closure details) matching `riqma-webapp`.
  Future<void> saveTaskClosure({
    required String documentId,
    required String taskKey,
    required String remark,
    required String photoUrl,
    required DateTime closureDate,
  }) async {
    final ts = Timestamp.fromDate(closureDate);
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'audit_data.$taskKey.${CanonicalSchema.closedDuringAudit}': false,
          'audit_data.$taskKey.${CanonicalSchema.isClosed}': true,
          'audit_data.$taskKey.is_corrected': FieldValue.delete(),
          'audit_data.$taskKey.closure_status': 'Closed',
          'audit_data.$taskKey.${CanonicalSchema.closureWorkflowStage}':
              'closed_approved',
          'audit_data.$taskKey.closure_remark': remark,
          'audit_data.$taskKey.closure_date': ts,
          'audit_data.$taskKey.closing_date': ts,
          if (photoUrl.isNotEmpty) ...{
            'audit_data.$taskKey.closure_photo': photoUrl,
            'audit_data.$taskKey.closure_photos': <String>[photoUrl],
          },
        })
        .timeout(const Duration(seconds: 25));

    try {
      final ncRef = _firestore.collection('ncs').doc('${documentId}_$taskKey');
      final ncSnap = await ncRef.get();
      if (ncSnap.exists) {
        await ncRef.update({
          'status': 'closed',
          'closure_status': 'Closed',
          CanonicalSchema.closedDuringAudit: false,
          CanonicalSchema.isClosed: true,
          'is_corrected': FieldValue.delete(),
          CanonicalSchema.closureWorkflowStage: 'closed_approved',
          'closure_remark': remark,
          'closure_date': ts,
          if (photoUrl.isNotEmpty) 'closure_photos': <String>[photoUrl],
        });
      }
    } catch (e) {
      debugPrint('AuditSelfReviewService: NC closure mirror notice: $e');
    }
  }

  /// Clears closure details from a task and reopens the mirrored NC if present.
  Future<void> deleteTaskClosure({
    required String documentId,
    required String taskKey,
  }) async {
    await _firestore
        .collection('audit_submissions')
        .doc(documentId)
        .update({
          'audit_data.$taskKey.${CanonicalSchema.closedDuringAudit}': false,
          'audit_data.$taskKey.${CanonicalSchema.isClosed}': false,
          'audit_data.$taskKey.is_corrected': false,
          'audit_data.$taskKey.closure_status': FieldValue.delete(),
          'audit_data.$taskKey.${CanonicalSchema.closureWorkflowStage}':
              FieldValue.delete(),
          'audit_data.$taskKey.closure_remark': FieldValue.delete(),
          'audit_data.$taskKey.closure_photo': FieldValue.delete(),
          'audit_data.$taskKey.closure_photos': FieldValue.delete(),
          'audit_data.$taskKey.closure_date': FieldValue.delete(),
          'audit_data.$taskKey.closing_date': FieldValue.delete(),
          'audit_data.$taskKey.closure_submitted_at': FieldValue.delete(),
        })
        .timeout(const Duration(seconds: 25));

    try {
      final ncRef = _firestore.collection('ncs').doc('${documentId}_$taskKey');
      final ncSnap = await ncRef.get();
      if (ncSnap.exists) {
        await ncRef.update({
          'status': 'open',
          'closure_status': 'open',
          CanonicalSchema.closedDuringAudit: false,
          CanonicalSchema.isClosed: false,
          'auto_closed': false,
          'is_corrected': false,
          CanonicalSchema.closureWorkflowStage: 'open',
          'closure_remark': FieldValue.delete(),
          'action_remark': FieldValue.delete(),
          'closure_photo_url': FieldValue.delete(),
          'closure_photo_urls': FieldValue.delete(),
          'closure_photos': FieldValue.delete(),
          'closure_date': FieldValue.delete(),
          'final_closure_date': FieldValue.delete(),
          'closure_submitted_at': FieldValue.delete(),
        });
      }
    } catch (e) {
      debugPrint('AuditSelfReviewService: NC reopen mirror notice: $e');
    }
  }

  /// Finds duplicate audit submissions for the same turbine + date/plan.
  Future<({
    List<AuditorSubmissionRecord> alreadySubmittedPeers,
    List<AuditorSubmissionRecord> extraPendingDuplicates,
  })> findDuplicatePeers({
    required String auditorId,
    required String documentId,
    required Map<String, dynamic> localAuditData,
    DateTime? auditDate,
  }) async {
    final alreadySubmitted = <AuditorSubmissionRecord>[];
    final extraPending = <AuditorSubmissionRecord>[];
    if (auditorId.trim().isEmpty) {
      return (
        alreadySubmittedPeers: alreadySubmitted,
        extraPendingDuplicates: extraPending,
      );
    }

    final snap = await _firestore
        .collection('audit_submissions')
        .where('auditor_id', isEqualTo: auditorId.trim())
        .get()
        .timeout(const Duration(seconds: 10));

    final currentDate = auditDate ?? CanonicalSchema.readAuditDate(localAuditData);
    for (final doc in snap.docs) {
      if (doc.id == documentId) continue;
      final rec = AuditorSubmissionRecord.fromMap(doc.id, doc.data());
      if (!isSameAuditTarget(localAuditData, currentDate, rec.data, rec.effectiveDate)) {
        continue;
      }
      if (rec.isPendingSelfReview) {
        extraPending.add(rec);
      } else {
        alreadySubmitted.add(rec);
      }
    }
    return (
      alreadySubmittedPeers: alreadySubmitted,
      extraPendingDuplicates: extraPending,
    );
  }

  /// Photo-safe deletion of a `pending_self_review` audit submission matching
  /// `riqma-webapp`'s `AuditDeletionService.deleteAuditSubmission`.
  /// Never deletes Firebase Storage blobs (shared deterministic paths).
  Future<void> deletePendingAuditSubmission({
    required String auditId,
    required Map<String, dynamic> auditData,
    String? reason,
  }) async {
    final auditRef = _firestore.collection('audit_submissions').doc(auditId);

    final ncsToDelete = <String, DocumentReference<Map<String, dynamic>>>{};
    Future<void> collect(Query<Map<String, dynamic>> query) async {
      try {
        final snap = await query.get();
        for (final doc in snap.docs) {
          ncsToDelete[doc.id] = doc.reference;
        }
      } catch (e) {
        debugPrint('AuditSelfReviewService: NC lookup warning: $e');
      }
    }

    await Future.wait(<Future<void>>[
      collect(_firestore.collection('ncs').where('audit_id', isEqualTo: auditId)),
      collect(_firestore.collection('ncs').where('audit_ref', isEqualTo: auditId)),
      collect(_firestore.collection('ncs').where('audit_ref', isEqualTo: auditRef)),
    ]);

    var batch = _firestore.batch();
    var ops = 0;
    Future<void> commitIfNeeded({bool force = false}) async {
      if (ops >= 400 || (force && ops > 0)) {
        await batch.commit();
        batch = _firestore.batch();
        ops = 0;
      }
    }

    for (final ncRef in ncsToDelete.values) {
      batch.delete(ncRef);
      ops++;
      await commitIfNeeded();
    }
    batch.delete(auditRef);
    ops++;
    await commitIfNeeded(force: true);

    // Smart planning_data link repair
    try {
      final linkedPlansSnap = await _firestore
          .collection('planning_data')
          .where('linked_audit_id', isEqualTo: auditId)
          .get();
      if (linkedPlansSnap.docs.isNotEmpty) {
        final auditorId = CanonicalSchema.readAuditorId(auditData).isNotEmpty
            ? CanonicalSchema.readAuditorId(auditData)
            : resolveEffectiveAuditorId();
        final targetDate = CanonicalSchema.readAuditDate(auditData);
        String? survivorId;
        var survivorRank = -1;

        if (auditorId.isNotEmpty) {
          final auditorAudits = await _firestore
              .collection('audit_submissions')
              .where('auditor_id', isEqualTo: auditorId)
              .get();
          for (final doc in auditorAudits.docs) {
            if (doc.id == auditId) continue;
            final other = AuditorSubmissionRecord.fromMap(doc.id, doc.data());
            if (!isSameAuditTarget(auditData, targetDate, other.data, other.effectiveDate)) {
              continue;
            }
            final rank = other.isApproved
                ? 4
                : other.isUnderReview
                    ? 3
                    : other.isCorrection
                        ? 2
                        : 1;
            if (rank > survivorRank) {
              survivorRank = rank;
              survivorId = doc.id;
            }
          }
        }

        for (final planDoc in linkedPlansSnap.docs) {
          if (survivorId != null) {
            await planDoc.reference.update({
              'linked_audit_id': survivorId,
              'status': 'completed',
            });
          } else {
            await planDoc.reference.update({
              'status': 'approved',
              'linked_audit_id': FieldValue.delete(),
              'completed_at': FieldValue.delete(),
            });
          }
        }
      }
    } catch (e) {
      debugPrint('AuditSelfReviewService: plan link repair warning: $e');
    }

    try {
      final site = CanonicalSchema.readSiteName(auditData);
      final turbine = CanonicalSchema.readTurbineId(auditData);
      unawaited(ActivityLogService.instance.logActivity(
        actionType: 'DELETE_AUDIT',
        description:
            'Deleted pending audit submission $site - $turbine${reason != null ? ' ($reason)' : ''}',
        metadata: <String, dynamic>{
          'auditId': auditId,
          'siteName': site,
          'turbineId': turbine,
          'deletedNcCount': ncsToDelete.length,
        },
      ));
    } catch (_) {}
  }

  static Timestamp? _toTimestampOrNull(dynamic val) {
    if (val is Timestamp) return val;
    final parsed = CanonicalSchema.parseDate(val);
    return parsed != null ? Timestamp.fromDate(parsed) : null;
  }
}
