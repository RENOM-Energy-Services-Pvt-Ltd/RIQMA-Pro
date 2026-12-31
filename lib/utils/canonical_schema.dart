import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

/// Canonical Firestore schema helper shared between RIQMA-Pro mobile and web.
class CanonicalSchema {
  CanonicalSchema._();

  // Canonical field keys (used for all writes).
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

  // Canonical ID & hierarchy keys.
  static const String stateId = 'state_id';
  static const String zoneId = 'zone_id';
  static const String siteId = 'site_id';
  static const String siteName = 'site_name';
  static const String stateName = 'state_name';
  static const String turbineName = 'turbine_name';
  static const String turbineId = 'turbine_id';
  static const String turbineModel = 'turbine_model';
  static const String turbineModelId = 'turbine_model_id';
  static const String customerId = 'customer_id';
  static const String customerName = 'customer_name';
  static const String mainCategoryId = 'main_category_id';
  static const String subCategoryId = 'sub_category_id';
  static const String taskId = 'task_id';
  static const String referenceId = 'reference_id';
  static const String ncCategoryId = 'nc_category_id';
  static const String rootCauseId = 'root_cause_id';
  static const String materialStatusId = 'material_status_id';
  static const String maintenanceTypeId = 'maintenance_type_id';
  static const String assessmentStageId = 'assessment_stage_id';
  static const String auditorId = 'auditor_id';
  static const String closedDuringAudit = 'closed_during_audit';
  static const String isClosed = 'is_closed';
  static const String rejectionRemark = 'rejection_remark';
  static const String rejectedAt = 'rejected_at';
  static const String reviewedBy = 'reviewed_by';
  static const String reviewedAt = 'reviewed_at';
  static const String assignedStateId = 'assigned_state_id';
  static const String assignedSiteId = 'assigned_site_id';
  static const String assignedSiteIds = 'assigned_site_ids';
  static const String auditorUids = 'auditor_uids';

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

  // ── Master Lookup Caches (10-minute TTL) ──────────────────────────────────

  static const Duration _masterCacheTtl = Duration(minutes: 10);
  static DateTime? _masterCacheLoadedAt;
  static Future<void>? _masterPreloadInFlight;
  static bool _turbinesPreloaded = false;
  static int _masterLookupsGeneration = 0;

  /// Monotonically increasing counter incremented whenever master lookups reload
  /// or a label mapping changes.
  static int get masterLookupsGeneration => _masterLookupsGeneration;

  static final Map<String, String> _stateIdToName = <String, String>{};
  static final Map<String, String> _zoneIdToName = <String, String>{};
  static final Map<String, String> _siteIdToName = <String, String>{};
  static final Map<String, String> _customerIdToName = <String, String>{};
  static final Map<String, String> _turbineModelIdToName = <String, String>{};
  static final Map<String, String> _mainCategoryIdToName = <String, String>{};
  static final Map<String, String> _subCategoryIdToName = <String, String>{};
  static final Map<String, String> _referenceIdToName = <String, String>{};
  static final Map<String, String> _referenceNameNormToId = <String, String>{};
  static final Map<String, String> _ncCategoryIdToName = <String, String>{};
  static final Map<String, String> _rootCauseIdToName = <String, String>{};
  static final Map<String, String> _materialStatusIdToName = <String, String>{};
  static final Map<String, String> _turbineIdToName = <String, String>{};
  static final Map<String, String> _siteIdToStateId = <String, String>{};
  static final Map<String, String> _siteIdToStateName = <String, String>{};
  static final Map<String, String> _siteNameLowerToStateId = <String, String>{};
  static final Map<String, String> _siteNameLowerToStateName =
      <String, String>{};

  static Future<QuerySnapshot<Map<String, dynamic>>?> _safeGetCollection(
    FirebaseFirestore db,
    String collection,
  ) async {
    try {
      return await db
          .collection(collection)
          .get()
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    }
  }

  static Future<DocumentSnapshot<Map<String, dynamic>>?> _safeGetDoc(
    FirebaseFirestore db,
    String collection,
    String docId,
  ) async {
    try {
      return await db
          .collection(collection)
          .doc(docId)
          .get()
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    }
  }

  /// Preloads master collections and `audit_configs` lookup maps into memory
  /// with a 10-minute TTL so ID-first readers can resolve IDs to current labels.
  static Future<void> preloadMasterLookups({
    FirebaseFirestore? firestore,
    bool forceRefresh = false,
  }) async {
    final loadedAt = _masterCacheLoadedAt;
    if (!forceRefresh &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) < _masterCacheTtl) {
      return;
    }
    if (!forceRefresh && _masterPreloadInFlight != null) {
      return _masterPreloadInFlight!;
    }

    final future = _doPreloadMasterLookups(
      firestore: firestore,
      forceRefresh: forceRefresh,
    );
    _masterPreloadInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_masterPreloadInFlight, future)) {
        _masterPreloadInFlight = null;
      }
    }
  }

  static Future<void> _doPreloadMasterLookups({
    required bool forceRefresh,
    FirebaseFirestore? firestore,
  }) async {
    try {
      final db = firestore ?? FirebaseFirestore.instance;
      // Stagger master reads into 3 small sequential batches so startup does
      // not stampede the Android platform channel with 12 simultaneous queries.
      final batch1 = await Future.wait<QuerySnapshot<Map<String, dynamic>>?>([
        _safeGetCollection(db, 'states'),
        _safeGetCollection(db, 'zones'),
        _safeGetCollection(db, 'sites'),
        _safeGetCollection(db, 'customers'),
      ]);
      final batch2Cols =
          await Future.wait<QuerySnapshot<Map<String, dynamic>>?>([
        _safeGetCollection(db, 'turbinemodel'),
        _safeGetCollection(db, 'main_categories'),
        _safeGetCollection(db, 'sub_categories'),
        _safeGetCollection(db, 'references'),
      ]);
      final docs = await Future.wait<DocumentSnapshot<Map<String, dynamic>>?>([
        _safeGetDoc(db, 'audit_configs', 'nc_categories'),
        _safeGetDoc(db, 'audit_configs', 'root_causes'),
        _safeGetDoc(db, 'audit_configs', 'material_statuses'),
      ]);
      final turbineSnap = await _safeGetCollection(db, 'turbinename');

      final cols = <QuerySnapshot<Map<String, dynamic>>?>[
        batch1[0], // states
        batch1[1], // zones
        batch1[2], // sites
        batch1[3], // customers
        batch2Cols[0], // turbinemodel
        turbineSnap, // turbinename
        batch2Cols[1], // main_categories
        batch2Cols[2], // sub_categories
        batch2Cols[3], // references
      ];

      void populateCol(
        QuerySnapshot<Map<String, dynamic>>? snap,
        Map<String, String> target,
        List<String> keys,
      ) {
        if (snap == null) return;
        if (forceRefresh) target.clear();
        for (final doc in snap.docs) {
          final data = doc.data();
          final label = firstNonEmpty(
            keys.map((k) => data[k]),
            ignorePlaceholder: false,
          );
          if (label.isNotEmpty) {
            target[doc.id] = label;
          }
        }
      }

      populateCol(cols[0], _stateIdToName, const ['state_name', 'state', 'name']);
      populateCol(cols[1], _zoneIdToName, const ['zone_name', 'zone', 'name']);
      populateCol(cols[2], _siteIdToName, const ['site_name', 'site', 'name']);
      if (cols[2] != null) {
        if (forceRefresh) {
          _siteIdToStateId.clear();
          _siteIdToStateName.clear();
          _siteNameLowerToStateId.clear();
          _siteNameLowerToStateName.clear();
        }
        for (final doc in cols[2]!.docs) {
          final data = doc.data();
          final siteName = firstNonEmpty(
            [data['site_name'], data['site'], data['name']],
            ignorePlaceholder: false,
          );
          final stateRefId = data['state_ref'] is DocumentReference
              ? (data['state_ref'] as DocumentReference).id.trim()
              : '';
          final stId = firstNonEmpty(
            [data['state_id'], stateRefId],
            ignorePlaceholder: false,
          );
          var stName = firstNonEmpty(
            [data['state_name'], data['state']],
            ignorePlaceholder: false,
          );
          if (stName.isEmpty && stId.isNotEmpty) {
            stName = _stateIdToName[stId] ?? '';
          }
          if (stId.isNotEmpty) {
            _siteIdToStateId[doc.id] = stId;
            if (siteName.isNotEmpty) {
              _siteNameLowerToStateId[siteName.toLowerCase()] = stId;
            }
          }
          if (stName.isNotEmpty) {
            _siteIdToStateName[doc.id] = stName;
            if (siteName.isNotEmpty) {
              _siteNameLowerToStateName[siteName.toLowerCase()] = stName;
            }
          }
        }
      }
      populateCol(
        cols[3],
        _customerIdToName,
        const ['customer_name', 'customer', 'name'],
      );
      populateCol(
        cols[4],
        _turbineModelIdToName,
        const ['turbine_model', 'model_name', 'name', 'model'],
      );
      if (cols[5] != null) {
        populateCol(
          cols[5],
          _turbineIdToName,
          const ['turbine_name', 'turbine_id', 'name'],
        );
        _turbinesPreloaded = true;
      }
      populateCol(
        cols[6],
        _mainCategoryIdToName,
        const ['name', 'main_category_name', 'category'],
      );
      populateCol(
        cols[7],
        _subCategoryIdToName,
        const ['name', 'sub_category_name', 'sub_category'],
      );
      populateCol(
        cols[8],
        _referenceIdToName,
        const ['name', 'reference_name', 'ref_name'],
      );
      if (forceRefresh) {
        _referenceNameNormToId.clear();
      }
      for (final entry in _referenceIdToName.entries) {
        final norm = normalizeReferenceLabel(entry.value);
        if (norm.isNotEmpty) {
          _referenceNameNormToId.putIfAbsent(norm, () => entry.key);
        }
      }

      void populateConfigItems(
        DocumentSnapshot<Map<String, dynamic>>? doc,
        Map<String, String> target,
        List<String> idKeys,
        List<String> labelKeys,
      ) {
        if (doc == null || !doc.exists) return;
        final data = doc.data();
        if (data == null) return;
        if (forceRefresh) target.clear();
        final items = data['items'];
        if (items is! Iterable) return;
        for (final raw in items) {
          if (raw is! Map) continue;
          final id = firstNonEmpty(
            idKeys.map((k) => raw[k]),
            ignorePlaceholder: false,
          );
          final label = firstNonEmpty(
            labelKeys.map((k) => raw[k]),
            ignorePlaceholder: false,
          );
          if (id.isNotEmpty && label.isNotEmpty) {
            target[id] = label;
          }
        }
      }

      populateConfigItems(
        docs[0],
        _ncCategoryIdToName,
        const ['id', 'nc_category_id'],
        const ['name', 'label'],
      );
      populateConfigItems(
        docs[1],
        _rootCauseIdToName,
        const ['id', 'root_cause_id'],
        const ['label', 'name'],
      );
      populateConfigItems(
        docs[2],
        _materialStatusIdToName,
        const ['id', 'material_status_id'],
        const ['label', 'name'],
      );

      _masterCacheLoadedAt = DateTime.now();
      _masterLookupsGeneration++;
    } catch (_) {
      // Ignore offline/test errors; callers fall back to raw fields.
    }
  }

  /// Registers a single master ID -> label mapping in memory (useful for
  /// incremental updates or unit tests).
  static void registerMasterLabel(String kind, String id, String label) {
    final cleanId = id.trim();
    final cleanLabel = label.trim();
    if (cleanId.isEmpty || cleanLabel.isEmpty) return;

    Map<String, String>? target;
    switch (kind.trim().toLowerCase()) {
      case 'state':
      case 'states':
      case 'state_id':
        target = _stateIdToName;
        break;
      case 'zone':
      case 'zones':
      case 'zone_id':
        target = _zoneIdToName;
        break;
      case 'site':
      case 'sites':
      case 'site_id':
        target = _siteIdToName;
        break;
      case 'customer':
      case 'customers':
      case 'customer_id':
        target = _customerIdToName;
        break;
      case 'turbine':
      case 'turbines':
      case 'turbinename':
      case 'turbine_id':
        target = _turbineIdToName;
        break;
      case 'turbine_model':
      case 'turbinemodel':
      case 'turbine_models':
      case 'turbinemodels':
      case 'turbine_model_id':
      case 'model':
        target = _turbineModelIdToName;
        break;
      case 'main_category':
      case 'main_categories':
      case 'category':
      case 'main_category_id':
        target = _mainCategoryIdToName;
        break;
      case 'sub_category':
      case 'sub_categories':
      case 'sub_category_id':
        target = _subCategoryIdToName;
        break;
      case 'reference':
      case 'references':
      case 'reference_id':
        target = _referenceIdToName;
        final normRef = normalizeReferenceLabel(cleanLabel);
        if (normRef.isNotEmpty) {
          _referenceNameNormToId.putIfAbsent(normRef, () => cleanId);
        }
        break;
      case 'nc_category':
      case 'nc_categories':
      case 'nc_category_id':
        target = _ncCategoryIdToName;
        break;
      case 'root_cause':
      case 'root_causes':
      case 'root_cause_id':
        target = _rootCauseIdToName;
        break;
      case 'material_status':
      case 'material_statuses':
      case 'material_status_id':
        target = _materialStatusIdToName;
        break;
    }

    if (target != null && target[cleanId] != cleanLabel) {
      target[cleanId] = cleanLabel;
      _masterLookupsGeneration++;
    }
  }

  /// Clears all in-memory master lookup caches (intended for unit tests).
  static void clearMasterCacheForTesting() {
    _stateIdToName.clear();
    _zoneIdToName.clear();
    _siteIdToName.clear();
    _customerIdToName.clear();
    _turbineModelIdToName.clear();
    _mainCategoryIdToName.clear();
    _subCategoryIdToName.clear();
    _referenceIdToName.clear();
    _referenceNameNormToId.clear();
    _ncCategoryIdToName.clear();
    _rootCauseIdToName.clear();
    _materialStatusIdToName.clear();
    _turbineIdToName.clear();
    _siteIdToStateId.clear();
    _siteIdToStateName.clear();
    _siteNameLowerToStateId.clear();
    _siteNameLowerToStateName.clear();
    _turbinesPreloaded = false;
    _masterCacheLoadedAt = null;
    _masterPreloadInFlight = null;
  }

  /// Returns master site IDs belonging to the given state ID or normalized state name.
  static List<String> siteIdsForState({String? stateId, String? stateName}) {
    final cleanStateId = (stateId ?? '').trim();
    final rawStateName = (stateName ?? '').trim();
    final normTarget = (rawStateName.isNotEmpty &&
            rawStateName.toLowerCase() != 'all')
        ? normalizeStateName(rawStateName).toLowerCase()
        : (cleanStateId.isNotEmpty && _stateIdToName.containsKey(cleanStateId)
            ? normalizeStateName(_stateIdToName[cleanStateId]!).toLowerCase()
            : '');

    if (cleanStateId.isEmpty && normTarget.isEmpty) return const <String>[];

    final out = <String>[];
    final seen = <String>{};
    void addSiteId(String id) {
      if (id.isNotEmpty && seen.add(id)) out.add(id);
    }

    if (cleanStateId.isNotEmpty) {
      for (final entry in _siteIdToStateId.entries) {
        if (entry.value == cleanStateId) {
          addSiteId(entry.key);
        }
      }
    }
    if (normTarget.isNotEmpty) {
      for (final entry in _siteIdToStateName.entries) {
        if (normalizeStateName(entry.value).toLowerCase() == normTarget) {
          addSiteId(entry.key);
        }
      }
    }
    return out;
  }

  /// Returns case-preserved master site names belonging to the given state ID or name.
  static List<String> siteNamesForState({String? stateId, String? stateName}) {
    final ids = siteIdsForState(stateId: stateId, stateName: stateName);
    final out = <String>[];
    final seenLower = <String>{};
    for (final id in ids) {
      final name = _siteIdToName[id]?.trim() ?? '';
      if (name.isNotEmpty && seenLower.add(name.toLowerCase())) {
        out.add(name);
      }
    }
    return out;
  }

  /// Loads `turbinename` master collection once so any document storing a
  /// Firestore turbine doc ID in `turbine_id` resolves to a human-readable label.
  static Future<void> preloadTurbineNames({
    FirebaseFirestore? firestore,
    bool forceRefresh = false,
  }) async {
    if (_turbinesPreloaded && !forceRefresh) return;
    try {
      final db = firestore ?? FirebaseFirestore.instance;
      final snap = await db
          .collection('turbinename')
          .get()
          .timeout(const Duration(seconds: 6));
      for (final doc in snap.docs) {
        final data = doc.data();
        final name = firstNonEmpty([
          data['turbine_name'],
          data['name'],
        ], ignorePlaceholder: false);
        if (name.isNotEmpty) {
          _turbineIdToName[doc.id] = name;
        }
      }
      _turbinesPreloaded = true;
    } catch (_) {
      // Ignore lookup errors; callers fall back to raw turbine fields.
    }
  }

  /// Resolves a raw turbine value via cached `turbinename` lookup when needed.
  static String resolveTurbineLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return _turbineIdToName[trimmed] ?? trimmed;
  }

  // ── Core Value & ID Helpers ───────────────────────────────────────────────

  static String firstNonEmpty(
    Iterable<dynamic> values, {
    bool ignorePlaceholder = true,
  }) {
    for (final v in values) {
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isEmpty) continue;
      final lower = s.toLowerCase();
      if (lower == 'null' || lower == 'n/a' || lower == 'loading...') {
        continue;
      }
      if (ignorePlaceholder &&
          (lower.startsWith('item ') || lower.startsWith('checkpoint '))) {
        continue;
      }
      return s;
    }
    return '';
  }

  static String _extractId(Iterable<dynamic> candidates) {
    for (final val in candidates) {
      if (val == null) continue;
      if (val is DocumentReference) {
        final id = val.id.trim();
        if (id.isNotEmpty) return id;
        continue;
      }
      if (val is Map) {
        final nested = firstNonEmpty([
          val['id'],
          val['docid'],
          val['doc_id'],
        ], ignorePlaceholder: false);
        if (nested.isNotEmpty) return nested;
        continue;
      }
      final s = val.toString().trim();
      if (s.isEmpty) continue;
      final lower = s.toLowerCase();
      if (lower == 'null' || lower == 'n/a' || lower == 'loading...') continue;
      return s;
    }
    return '';
  }

  // ── ID Readers ────────────────────────────────────────────────────────────

  static String readStateId(Map<dynamic, dynamic> map) => _extractId([
        map[stateId],
        map['stateId'],
        map['state_ref'],
        map['stateRef'],
      ]);

  static String readZoneId(Map<dynamic, dynamic> map) => _extractId([
        map[zoneId],
        map['zoneId'],
        map['zone_ref'],
        map['zoneRef'],
      ]);

  static String readSiteId(Map<dynamic, dynamic> map) => _extractId([
        map[siteId],
        map['siteId'],
        map['site_ref'],
        map['siteRef'],
      ]);

  static String readCustomerId(Map<dynamic, dynamic> map) => _extractId([
        map[customerId],
        map['customerId'],
        map['customer_ref'],
        map['customerRef'],
      ]);

  static String readTurbineRawId(Map<dynamic, dynamic> map) => _extractId([
        map[turbineId],
        map['turbineId'],
        map['turbine_ref'],
        map['turbineRef'],
        map['wtg_id'],
      ]);

  static String readTurbineModelId(Map<dynamic, dynamic> map) => _extractId([
        map[turbineModelId],
        map['turbineModelId'],
        map['turbinemodel_ref'],
        map['turbine_model_ref'],
        map['model_ref'],
        map['model_id'],
      ]);

  static String readMainCategoryId(Map<dynamic, dynamic> map) => _extractId([
        map[mainCategoryId],
        map['mainCategoryId'],
        map['category_id'],
        map['main_categories_ref'],
        map['main_category_ref'],
        map['category_ref'],
      ]);

  static String readSubCategoryId(Map<dynamic, dynamic> map) => _extractId([
        map[subCategoryId],
        map['subCategoryId'],
        map['sub_categories_ref'],
        map['sub_category_ref'],
      ]);

  static String readTaskId(Map<dynamic, dynamic> map) => _extractId([
        map[taskId],
        map['taskId'],
        map['checkpoint_id'],
        map['task_ref'],
      ]);

  static const Set<String> _referencePlaceholders = <String>{
    '-',
    'none',
    'null',
    'n/a',
    'na',
    'loading...',
    'uncategorized',
    'unassigned reference',
    'unknown',
  };

  /// Normalizes a reference label for reliable comparison and grouping.
  /// Collapses repeated whitespace/NBSP, trims, lowercases, and clears placeholders.
  static String normalizeReferenceLabel(String? raw) {
    if (raw == null) return '';
    final normalized = raw
        .replaceAll(RegExp(r'[\s\u00A0]+'), ' ')
        .trim()
        .toLowerCase();
    if (normalized.isEmpty || _referencePlaceholders.contains(normalized)) {
      return '';
    }
    return normalized;
  }

  static String _cleanReferenceDisplay(String? raw) {
    if (raw == null) return '';
    final cleaned = raw.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim();
    if (normalizeReferenceLabel(cleaned).isEmpty) return '';
    return cleaned;
  }

  static String _cleanReferenceIdToken(dynamic raw) {
    if (raw == null) return '';
    if (raw is DocumentReference) {
      final docId = raw.id.trim();
      return normalizeReferenceLabel(docId).isEmpty ? '' : docId;
    }
    var s = raw.toString().trim();
    if (s.isEmpty || normalizeReferenceLabel(s).isEmpty) return '';
    if (s.contains('/')) {
      s = s.split('/').last.trim();
      if (s.isEmpty || normalizeReferenceLabel(s).isEmpty) return '';
    }
    return s;
  }

  static String _readRawReferenceName(Map<dynamic, dynamic> map) {
    final candidates = <dynamic>[
      map[referenceName],
      map['referenceName'],
      map['ref_name'],
      map['refName'],
      map['referenceoftask'],
      map['reference_of_task'],
      map['reference'],
      map['ref'],
    ];
    for (final v in candidates) {
      if (v == null) continue;
      final cleaned = _cleanReferenceDisplay(v.toString());
      if (cleaned.isNotEmpty) return cleaned;
    }
    return '';
  }

  static String readReferenceId(Map<dynamic, dynamic> map) {
    final candidates = <dynamic>[
      map[referenceId],
      map['referenceId'],
      map['ref_id'],
      map['refId'],
      map['reference_ref'],
      map['referenceRef'],
    ];
    var rawId = '';
    for (final v in candidates) {
      final cleaned = _cleanReferenceIdToken(v);
      if (cleaned.isNotEmpty) {
        rawId = cleaned;
        break;
      }
    }

    if (rawId.isNotEmpty) {
      if (_referenceIdToName.containsKey(rawId)) return rawId;
      final idAsNormName = normalizeReferenceLabel(rawId);
      if (idAsNormName.isNotEmpty) {
        final byIdAsName = _referenceNameNormToId[idAsNormName];
        if (byIdAsName != null && byIdAsName.isNotEmpty) {
          return byIdAsName;
        }
      }
      final rawName = _readRawReferenceName(map);
      if (rawName.isNotEmpty) {
        final byName =
            _referenceNameNormToId[normalizeReferenceLabel(rawName)];
        if (byName != null && byName.isNotEmpty) {
          return byName;
        }
      }
      return rawId;
    }

    final rawName = _readRawReferenceName(map);
    if (rawName.isNotEmpty) {
      return _referenceNameNormToId[normalizeReferenceLabel(rawName)] ?? '';
    }
    return '';
  }

  static String readNcCategoryId(Map<dynamic, dynamic> map) => _extractId([
        map[ncCategoryId],
        map['ncCategoryId'],
      ]);

  static String readRootCauseId(Map<dynamic, dynamic> map) => _extractId([
        map[rootCauseId],
        map['rootCauseId'],
      ]);

  static String readMaterialStatusId(Map<dynamic, dynamic> map) => _extractId([
        map[materialStatusId],
        map['materialStatusId'],
      ]);

  static String readAuditorId(Map<dynamic, dynamic> map) => _extractId([
        map[auditorId],
        map['auditorId'],
        map['userId'],
        map['user_id'],
        map['auditor_ref'],
      ]);

  // ── ID-First Name & Field Readers ─────────────────────────────────────────

  static String readSiteName(Map<dynamic, dynamic> map) {
    final id = readSiteId(map);
    if (id.isNotEmpty) {
      final cached = _siteIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[siteName],
      map['site'],
      map['siteName'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _siteIdToName[explicit] ?? explicit;
  }

  static String readStateName(Map<dynamic, dynamic> map) {
    final id = readStateId(map);
    if (id.isNotEmpty) {
      final cached = _stateIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[stateName],
      map['state'],
      map['stateName'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _stateIdToName[explicit] ?? explicit;
  }

  static String readCustomerName(Map<dynamic, dynamic> map) {
    final id = readCustomerId(map);
    if (id.isNotEmpty) {
      final cached = _customerIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[customerName],
      map['customer'],
      map['customerName'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _customerIdToName[explicit] ?? explicit;
  }

  /// Returns the human-readable turbine name (ID-first via `turbinename` master
  /// cache, then falling back to `turbine_name`, `turbine`, and `turbine_id`).
  static String readTurbineId(Map<dynamic, dynamic> map) {
    final rawId = readTurbineRawId(map);
    if (rawId.isNotEmpty) {
      final cached = _turbineIdToName[rawId];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicitName = firstNonEmpty([
      map[turbineName],
      map['turbine'],
      map['turbineName'],
    ], ignorePlaceholder: false);
    if (explicitName.isNotEmpty) {
      return resolveTurbineLabel(explicitName);
    }
    if (rawId.isNotEmpty) {
      return resolveTurbineLabel(rawId);
    }
    return '';
  }

  static String readTurbineName(Map<dynamic, dynamic> map) =>
      readTurbineId(map);

  static String readTurbineModel(Map<dynamic, dynamic> map) {
    final id = readTurbineModelId(map);
    if (id.isNotEmpty) {
      final cached = _turbineModelIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[turbineModel],
      map['turbine_model_name'],
      map['model_name'],
      map['wtg_model'],
      map['model'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _turbineModelIdToName[explicit] ?? explicit;
  }

  static String readCategory(Map<dynamic, dynamic> map) {
    final id = readMainCategoryId(map);
    if (id.isNotEmpty) {
      final cached = _mainCategoryIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[category],
      map['main_category_name'],
      map['main_category'],
      map['mainCategory'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _mainCategoryIdToName[explicit] ?? explicit;
  }

  static String readSubCategory(Map<dynamic, dynamic> map) {
    final id = readSubCategoryId(map);
    if (id.isNotEmpty) {
      final cached = _subCategoryIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[subCategory],
      map['sub_category_name'],
      map['subCategory'],
      map['subcategory'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _subCategoryIdToName[explicit] ?? explicit;
  }

  static String readReferenceName(Map<dynamic, dynamic> map) {
    final id = readReferenceId(map);
    if (id.isNotEmpty) {
      final cached = _cleanReferenceDisplay(_referenceIdToName[id]);
      if (cached.isNotEmpty) return cached;
    }
    return _readRawReferenceName(map);
  }

  /// Resolves a unified `(groupKey, refId, displayName)` tuple for every task
  /// in [tasks] so Main Checklist NCs and Custom NCs referencing the same
  /// reference always merge into a single group (1:1 parity with `riqma-webapp`).
  static List<({String groupKey, String refId, String displayName})>
      resolveReferenceGroups(Iterable<Map<String, dynamic>> tasks) {
    final taskList = tasks.toList(growable: false);
    if (taskList.isEmpty) {
      return const <({String groupKey, String refId, String displayName})>[];
    }

    final batchIdToName = <String, String>{};
    final batchNormNameToId = <String, String>{};

    // Pass 1a: prefer true ID -> name pairs (known master IDs or ID != name)
    for (final task in taskList) {
      final rawId = readReferenceId(task);
      final rawName = readReferenceName(task);
      final normName = normalizeReferenceLabel(rawName);
      if (rawId.isNotEmpty &&
          normName.isNotEmpty &&
          (_referenceIdToName.containsKey(rawId) ||
              normalizeReferenceLabel(rawId) != normName)) {
        batchIdToName.putIfAbsent(rawId, () => rawName);
        batchNormNameToId.putIfAbsent(normName, () => rawId);
      }
    }

    // Pass 1b: fallback for tasks where only name-as-ID existed
    for (final task in taskList) {
      final rawId = readReferenceId(task);
      final rawName = readReferenceName(task);
      final normName = normalizeReferenceLabel(rawName);
      if (rawId.isNotEmpty && normName.isNotEmpty) {
        batchIdToName.putIfAbsent(rawId, () => rawName);
        batchNormNameToId.putIfAbsent(normName, () => rawId);
      }
    }

    // Pass 2: assign unified canonical groupKey, refId, and displayName
    final resolved = <({String groupKey, String refId, String displayName})>[];
    for (final task in taskList) {
      final id = readReferenceId(task);
      var name = readReferenceName(task);
      if (name.isEmpty && id.isNotEmpty) {
        name = batchIdToName[id] ?? '';
      }

      final normName = normalizeReferenceLabel(name);
      final normIdAsName = normalizeReferenceLabel(id);

      final String canonicalId;
      if (normName.isNotEmpty) {
        canonicalId = _referenceNameNormToId[normName] ??
            batchNormNameToId[normName] ??
            id;
      } else if (normIdAsName.isNotEmpty) {
        canonicalId = _referenceNameNormToId[normIdAsName] ??
            batchNormNameToId[normIdAsName] ??
            id;
      } else {
        canonicalId = '';
      }

      final masterDisplay = canonicalId.isNotEmpty
          ? _cleanReferenceDisplay(_referenceIdToName[canonicalId])
          : '';
      final batchDisplay = canonicalId.isNotEmpty
          ? _cleanReferenceDisplay(batchIdToName[canonicalId])
          : '';
      final displayName = masterDisplay.isNotEmpty
          ? masterDisplay
          : (batchDisplay.isNotEmpty ? batchDisplay : name);

      final String groupKey;
      if (canonicalId.isNotEmpty) {
        groupKey = 'id:$canonicalId';
      } else if (normName.isNotEmpty) {
        groupKey = 'name:$normName';
      } else {
        final taskKey = firstNonEmpty([
          task['task_key'],
          readTaskId(task),
          task['id'],
          readCheckpoint(task),
        ], ignorePlaceholder: false).trim();
        groupKey = taskKey.isNotEmpty ? 'task:$taskKey' : '-';
      }

      resolved.add((
        groupKey: groupKey,
        refId: canonicalId,
        displayName: displayName,
      ));
    }

    return resolved;
  }

  static String readNcCategory(Map<dynamic, dynamic> map) {
    final id = readNcCategoryId(map);
    if (id.isNotEmpty) {
      final cached = _ncCategoryIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[ncCategory],
      map['nc_category_name'],
      map['ncCategory'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _ncCategoryIdToName[explicit] ?? explicit;
  }

  static String readRootCause(Map<dynamic, dynamic> map) {
    final id = readRootCauseId(map);
    if (id.isNotEmpty) {
      final cached = _rootCauseIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[rootCause],
      map['cause_of_nc'],
    ]);
    if (explicit.isEmpty) return '';
    return _rootCauseIdToName[explicit] ?? explicit;
  }

  static String readMaterialStatus(Map<dynamic, dynamic> map) {
    final id = readMaterialStatusId(map);
    if (id.isNotEmpty) {
      final cached = _materialStatusIdToName[id];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final explicit = firstNonEmpty([
      map[piStatus],
      map['material_status'],
      map['material_status_name'],
    ], ignorePlaceholder: false);
    if (explicit.isEmpty) return '';
    return _materialStatusIdToName[explicit] ?? explicit;
  }

  static String readActionPlan(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[actionPlan],
        map['plan_of_action'],
      ]);

  static DateTime? readClosureDate(Map<dynamic, dynamic> map) =>
      parseDate(map[closureDate]) ??
      parseDate(map['closing_date']) ??
      parseDate(map['final_closure_date']);

  static DateTime? readAuditDate(
    Map<dynamic, dynamic> map, {
    List<String> extraKeys = const <String>[],
    bool preferTimestampFirst = false,
  }) {
    final baseOrder = preferTimestampFirst
        ? <String>['timestamp', auditDate, 'date', 'created_at']
        : <String>[auditDate, 'timestamp', 'date', 'created_at'];
    for (final key in <String>[...baseOrder, ...extraKeys]) {
      final parsed = parseDate(map[key]);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static String readManagerRemark(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[managerRemark],
        map['manager_comment'],
        map['admin_remarks'],
      ]);

  static String readRejectionRemark(Map<dynamic, dynamic> map) =>
      firstNonEmpty([
        map[rejectionRemark],
        map['closure_rejection_reason'],
        map['previous_rejection_remark'],
      ]);

  /// Normalizes state labels consistently across analytics, reports, and
  /// master data lookups.
  static String normalizeStateName(dynamic raw) {
    final clean = (raw ?? '').toString().trim();
    if (clean.isEmpty) return '';
    final lower = clean.toLowerCase();
    if (lower == 'null' ||
        lower == 'n/a' ||
        lower == 'unknown' ||
        lower == '-') {
      return '';
    }
    return clean;
  }

  // ── Workflow & Severity Helpers ───────────────────────────────────────────

  static String normalizeSeverityCode(
    String? raw, {
    String fallback = 'Aobs',
  }) {
    final clean = (raw ?? '').trim().toLowerCase();
    if (clean.isEmpty) return fallback;
    switch (clean) {
      case 'cf':
      case 'critical':
      case 'critical finding':
        return 'CF';
      case 'mcf':
      case 'major':
      case 'moderate critical':
      case 'moderate critical finding':
      case 'major critical':
      case 'major critical finding':
        return 'MCF';
      case 'aobs':
      case 'a-obs':
      case 'obs':
      case 'minor':
      case 'observation':
      case 'audit observation':
        return 'Aobs';
      default:
        return fallback;
    }
  }

  /// Returns `true` when the NC was closed on-spot during the audit itself
  /// (as opposed to closed via the 4-stage OMS closure workflow).
  static bool isClosedDuringAudit(Map<dynamic, dynamic> map) {
    if (map[closedDuringAudit] is bool) {
      return map[closedDuringAudit] == true;
    }
    final closureStatus =
        (map['closure_status'] ?? '').toString().trim().toLowerCase();
    final workflowStage =
        (map[closureWorkflowStage] ?? '').toString().trim().toLowerCase();
    return map['is_corrected'] == true &&
        map['auto_closed'] != true &&
        !(const {
          'auto_approved',
          'pending_review',
          'in review',
          'rework',
        }.contains(closureStatus)) &&
        map['closure_submitted_at'] == null &&
        (map[engineerSubmittedAt] ?? '').toString().trim().isEmpty &&
        !(const {
          'pending_site_incharge',
          'pending_auditor',
          'pending_manager',
          'rework_engineer',
          'rework_incharge',
        }.contains(workflowStage));
  }

  /// Returns `true` when an NC task or document is in any closed state
  /// (approved in workflow, closed during audit, auto-closed, or legacy closed).
  static bool isNcClosed(Map<dynamic, dynamic> map) {
    final workflowStage = firstNonEmpty([
      map[closureWorkflowStage],
      map['workflow_stage'],
    ], ignorePlaceholder: false).toLowerCase();
    switch (workflowStage) {
      case 'closed_approved':
      case 'closed':
      case 'approved':
        return true;
      case 'pending_site_incharge':
      case 'pending_auditor':
      case 'pending_manager':
      case 'rework_engineer':
      case 'rework_incharge':
      case 'rework_required':
        return false;
    }

    if (map[isClosed] == true) return true;
    if (isClosedDuringAudit(map)) return true;
    if (map['auto_closed'] == true) return true;

    final legacyClosure = firstNonEmpty([
      map['closure_status'],
    ], ignorePlaceholder: false).toLowerCase();
    if (legacyClosure == 'closed' ||
        legacyClosure == 'approved' ||
        legacyClosure == 'auto_approved') {
      return true;
    }

    final ncStatus = firstNonEmpty([
      map['nc_status'],
    ], ignorePlaceholder: false).toLowerCase();
    if (ncStatus == 'closed' || ncStatus == 'auto_closed') {
      return true;
    }

    if (map['is_corrected'] == true &&
        map[isClosed] != false &&
        legacyClosure != 'pending_review' &&
        legacyClosure != 'in review' &&
        legacyClosure != 'rework' &&
        legacyClosure != 'rejected') {
      return true;
    }
    return false;
  }

  static String readWorkflowStage(Map<dynamic, dynamic> map) {
    final raw = firstNonEmpty([
      map[closureWorkflowStage],
      map['workflow_stage'],
    ], ignorePlaceholder: false).toLowerCase();

    switch (raw) {
      case 'rework_engineer':
      case 'rework_incharge':
      case 'pending_site_incharge':
      case 'pending_auditor':
      case 'pending_manager':
      case 'closed_approved':
        return raw;
      case 'rework_required':
        final target = firstNonEmpty(
          [map[reworkTarget]],
          ignorePlaceholder: false,
        ).toLowerCase();
        return target == 'incharge' ? 'rework_incharge' : 'rework_engineer';
      case 'closed':
      case 'approved':
        return 'closed_approved';
      case 'open':
        if (isClosedDuringAudit(map) || isNcClosed(map)) {
          return 'closed_approved';
        }
        return 'open';
    }

    if (isClosedDuringAudit(map) || isNcClosed(map)) {
      return 'closed_approved';
    }
    return 'open';
  }

  // ── Media & Task Content Readers ──────────────────────────────────────────

  static List<String> _extractUrls(
    Map<dynamic, dynamic> map,
    List<String> keys,
  ) {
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

  static List<String> readAuditPhotos(Map<dynamic, dynamic> map) =>
      _extractUrls(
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

  static List<String> readClosurePhotos(Map<dynamic, dynamic> map) =>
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

  static String readClosureRemark(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[closureRemark],
        map['action_remark'],
        map['action_taken'],
        map['closure_remarks'],
        map['closing_remark'],
        map['closing_remarks'],
        map['closure_comment'],
        map['closure_note'],
      ]);

  static String readCheckpoint(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[checkpoint],
        map['checkpoint_title'],
        map['task_name'],
        map['title'],
        map['question'],
        map['checkpoint_name'],
        map['task'],
      ]);

  static String readObservation(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[observation],
        map['problem_description'],
        map['finding'],
        map['description'],
        map['comment'],
        map['remarks'],
      ]);

  static String readSeverity(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[severity],
        map['sub_status'],
        map['nc_criticality'],
        map['level'],
      ]);

  static String readSeverityRaw(Map<dynamic, dynamic> map) =>
      readSeverity(map);

  static DateTime? parseDate(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is String) {
      final trimmed = val.trim();
      if (trimmed.isEmpty) return null;
      final iso = DateTime.tryParse(trimmed);
      if (iso != null) return iso;
      final slashOrDash = RegExp(r'^(\d{1,4})[/-](\d{1,2})[/-](\d{1,4})$')
          .firstMatch(trimmed);
      if (slashOrDash != null) {
        final p1 = int.tryParse(slashOrDash.group(1)!);
        final p2 = int.tryParse(slashOrDash.group(2)!);
        final p3 = int.tryParse(slashOrDash.group(3)!);
        if (p1 != null && p2 != null && p3 != null) {
          if (slashOrDash.group(3)!.length == 4) {
            return DateTime(p3, p2, p1);
          } else if (slashOrDash.group(1)!.length == 4) {
            return DateTime(p1, p2, p3);
          }
        }
      }
      final dotMatch =
          RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(trimmed);
      if (dotMatch != null) {
        final d = int.tryParse(dotMatch.group(1)!);
        final m = int.tryParse(dotMatch.group(2)!);
        final y = int.tryParse(dotMatch.group(3)!);
        if (d != null && m != null && y != null) {
          return DateTime(y, m, d);
        }
      }
      try {
        return DateFormat('dd MMM yyyy').parseLoose(trimmed);
      } catch (_) {}
    }
    return null;
  }

  static String readAuditUniqueId(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[auditUniqueId],
      ], ignorePlaceholder: false);

  static String readNcUniqueId(Map<dynamic, dynamic> map) => firstNonEmpty([
        map[ncUniqueId],
      ], ignorePlaceholder: false);

  static String readStorageBasePath(Map<dynamic, dynamic> map) =>
      firstNonEmpty([
        map[storageBasePath],
      ], ignorePlaceholder: false);

  // ── Strict NC Classification & Sanitization ──────────────────────────────

  static String _normalizedStatus(dynamic rawStatus) =>
      (rawStatus ?? '').toString().trim().toLowerCase();

  static bool isNotOkStatus(dynamic rawStatus) {
    final s = _normalizedStatus(rawStatus);
    return s == 'not ok' || s == 'not_ok' || s == 'notok';
  }

  static bool isOkStatus(dynamic rawStatus) =>
      _normalizedStatus(rawStatus) == 'ok';

  static bool isNaStatus(dynamic rawStatus) {
    final s = _normalizedStatus(rawStatus);
    return s == 'na' || s == 'n/a' || s == 'not applicable';
  }

  static bool isGenuineNcTask(Map<dynamic, dynamic> task) =>
      isNotOkStatus(task['status']);

  /// Removes all NC-specific fields, workflow fields, and aliases from a non-NC
  /// task map while resetting `photos` to an empty list and `observation` to `''`.
  static void clearNcFieldsFromTask(Map<String, dynamic> task) {
    const keysToRemove = <String>[
      ncUniqueId,
      ncSortKey,
      'ref_order',
      'main_cat_order',
      'task_seq',
      ncCategory,
      'nc_category_name',
      'ncCategory',
      ncCategoryId,
      'ncCategoryId',
      severity,
      'sub_status',
      'nc_criticality',
      'level',
      actionPlan,
      'plan_of_action',
      rootCause,
      'cause_of_nc',
      rootCauseId,
      'rootCauseId',
      'target_date',
      'material_status',
      materialStatusId,
      'materialStatusId',
      isMaterialRelated,
      piStatus,
      piNumber,
      'pi_date',
      closedDuringAudit,
      isClosed,
      'auto_closed',
      'is_corrected',
      'closure_status',
      'nc_status',
      closureWorkflowStage,
      'workflow_stage',
      workflowHistory,
      reworkTarget,
      returnReason,
      returnedByName,
      returnedByRole,
      returnedAt,
      assignedEngineerId,
      assignedEngineerName,
      engineerSubmittedBy,
      engineerSubmittedById,
      engineerSubmittedAt,
      inchargeReviewedBy,
      inchargeReviewedById,
      inchargeReviewedAt,
      inchargeRemark,
      auditorVerifiedBy,
      auditorVerifiedById,
      auditorVerifiedAt,
      auditorRemark,
      managerApprovedBy,
      managerApprovedById,
      managerApprovedAt,
      managerRemark,
      'manager_comment',
      rejectionRemark,
      rejectedAt,
      reviewedBy,
      reviewedAt,
      'closure_rejection_reason',
      'previous_rejection_remark',
      closureRemark,
      'action_remark',
      'action_taken',
      'closure_remarks',
      'closing_remark',
      'closing_remarks',
      'closure_comment',
      'closure_note',
      closureDate,
      'closing_date',
      'final_closure_date',
      'closure_submitted_at',
      closurePhotos,
      'closure_photo',
      'closure_photo_url',
      'closure_photo_urls',
      'closing_photo',
      'closing_photos',
      'closure_evidence',
      'action_photo',
      'action_photos',
      'is_marked',
      'is_note',
      'is_marked_by',
      'is_marked_at',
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
      'problem_description',
      'finding',
      'description',
      'comment',
      'remarks',
    ];
    for (final k in keysToRemove) {
      task.remove(k);
    }
    task[photos] = <String>[];
    task[observation] = '';
  }

  /// Strips stale NC fields from every task in [rawAuditData] whose status is
  /// not `Not OK`.
  static void sanitizeAuditData(dynamic rawAuditData) {
    if (rawAuditData is! Map) return;
    for (final value in rawAuditData.values) {
      if (value is Map<String, dynamic>) {
        if (!isGenuineNcTask(value)) {
          clearNcFieldsFromTask(value);
        }
      }
    }
  }

  /// Resolves the canonical `state_id` for a given [siteId] or [siteName].
  static String resolveStateIdForSite({String? siteId, String? siteName}) {
    final cleanId = (siteId ?? '').trim();
    if (cleanId.isNotEmpty) {
      final byId = _siteIdToStateId[cleanId];
      if (byId != null && byId.isNotEmpty) return byId;
    }
    final cleanName = (siteName ?? '').trim().toLowerCase();
    if (cleanName.isNotEmpty) {
      final byName = _siteNameLowerToStateId[cleanName];
      if (byName != null && byName.isNotEmpty) return byName;
    }
    return '';
  }

  /// Resolves the canonical state name for a given [siteId] or [siteName].
  static String resolveStateNameForSite({String? siteId, String? siteName}) {
    final cleanId = (siteId ?? '').trim();
    if (cleanId.isNotEmpty) {
      final byId = _siteIdToStateName[cleanId];
      if (byId != null && byId.isNotEmpty) return byId;
      final stId = _siteIdToStateId[cleanId];
      if (stId != null && _stateIdToName.containsKey(stId)) {
        return _stateIdToName[stId]!;
      }
    }
    final cleanName = (siteName ?? '').trim().toLowerCase();
    if (cleanName.isNotEmpty) {
      final byName = _siteNameLowerToStateName[cleanName];
      if (byName != null && byName.isNotEmpty) return byName;
      final stId = _siteNameLowerToStateId[cleanName];
      if (stId != null && _stateIdToName.containsKey(stId)) {
        return _stateIdToName[stId]!;
      }
    }
    return '';
  }

  /// Registers a `site -> state` mapping in memory (used by unit tests).
  static void registerSiteStateMappingForTest({
    required String siteId,
    required String siteName,
    required String stateId,
    required String stateName,
  }) {
    if (stateId.isNotEmpty && stateName.isNotEmpty) {
      _stateIdToName[stateId] = stateName;
    }
    if (siteId.isNotEmpty) {
      _siteIdToName[siteId] = siteName;
      if (stateId.isNotEmpty) _siteIdToStateId[siteId] = stateId;
      if (stateName.isNotEmpty) _siteIdToStateName[siteId] = stateName;
    }
    if (siteName.isNotEmpty) {
      final lower = siteName.trim().toLowerCase();
      if (stateId.isNotEmpty) _siteNameLowerToStateId[lower] = stateId;
      if (stateName.isNotEmpty) _siteNameLowerToStateName[lower] = stateName;
    }
  }

  /// True when an `ncs` document came from the legacy Excel historical import.
  static bool isHistoricalImportMap(
    Map<String, dynamic>? data, {
    String? docId,
  }) {
    if (data?['is_historical_import'] == true) return true;
    final source = (data?['source'] ?? '').toString().trim().toLowerCase();
    if (source == 'legacy_excel_import') return true;
    final effectiveId = (docId ?? data?['id'] ?? '').toString().trim();
    return effectiveId.startsWith('hist-nc-');
  }

  /// True when an `ncs` document is a legacy standalone NC without an audit link.
  static bool isLegacyDirectNcMap(String docId, Map<String, dynamic>? data) {
    if (isHistoricalImportMap(data, docId: docId)) return false;
    final auditId = (data?['audit_id'] ?? '').toString().trim();
    final taskKey = (data?['task_key'] ?? '').toString().trim();
    return auditId.isEmpty && taskKey.isEmpty && !docId.contains('_');
  }

  /// Builds Firestore `ncs/{docId}` updates for manager-only IS severity,
  /// matching `riqma-webapp` (`is_marked`, `is_note`, `is_marked_by`,
  /// `is_marked_at`, `updated_at`) and clearing fields via `FieldValue.delete()`.
  static Map<String, dynamic> buildIsSeverityUpdates({
    required bool isMarked,
    required String actorDisplay,
    String? isNote,
    String? updatedBy,
  }) {
    final trimmedNote = (isNote ?? '').trim();
    return <String, dynamic>{
      'is_marked': isMarked,
      'is_note': (isMarked && trimmedNote.isNotEmpty)
          ? trimmedNote
          : FieldValue.delete(),
      'is_marked_by': isMarked ? actorDisplay : FieldValue.delete(),
      'is_marked_at':
          isMarked ? FieldValue.serverTimestamp() : FieldValue.delete(),
      'updated_at': FieldValue.serverTimestamp(),
      if (updatedBy != null && updatedBy.isNotEmpty) 'updated_by': updatedBy,
    };
  }

  /// Builds `FieldPath`-keyed task updates for `audit_submissions.audit_data.<taskKey>.*`,
  /// safe even when [taskKey] contains dots.
  static Map<FieldPath, dynamic> buildAuditTaskIsSeverityFields({
    required String taskKey,
    required bool isMarked,
    required String actorDisplay,
    String? isNote,
  }) {
    final trimmedNote = (isNote ?? '').trim();
    return <FieldPath, dynamic>{
      FieldPath(['audit_data', taskKey, 'is_marked']): isMarked,
      FieldPath(['audit_data', taskKey, 'is_note']):
          (isMarked && trimmedNote.isNotEmpty)
              ? trimmedNote
              : FieldValue.delete(),
      FieldPath(['audit_data', taskKey, 'is_marked_by']):
          isMarked ? actorDisplay : FieldValue.delete(),
      FieldPath(['audit_data', taskKey, 'is_marked_at']):
          isMarked ? FieldValue.serverTimestamp() : FieldValue.delete(),
    };
  }

  /// Returns a deep-copied `audit_data` map safe for Firestore persistence:
  /// clears stale NC fields on non-NC tasks and strips transient UI-only keys
  /// (`original_index`, `key`) without mutating the in-memory UI map.
  ///
  /// When [excludeNa] is true, tasks with status `NA` / `N/A` are omitted so
  /// they are never saved to Firestore.
  static Map<String, dynamic> sanitizeAuditDataForSave(
    dynamic rawAuditData, {
    bool excludeNa = false,
  }) {
    if (rawAuditData is! Map) return <String, dynamic>{};
    final result = <String, dynamic>{};
    for (final entry in rawAuditData.entries) {
      final taskKey = entry.key.toString();
      final rawVal = entry.value;
      if (rawVal is Map) {
        final statusNorm =
            (rawVal['status'] ?? '').toString().trim().toLowerCase();
        if (excludeNa && (statusNorm == 'na' || statusNorm == 'n/a')) {
          continue;
        }
        final taskCopy = Map<String, dynamic>.from(rawVal)
          ..remove('original_index')
          ..remove('key');
        if (!isGenuineNcTask(taskCopy)) {
          clearNcFieldsFromTask(taskCopy);
        }
        result[taskKey] = taskCopy;
      } else {
        result[taskKey] = rawVal;
      }
    }
    return result;
  }
}
