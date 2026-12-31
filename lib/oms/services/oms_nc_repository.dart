import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../management/services/manager_mis_sync_service.dart';
import '../../services/activity_log_service.dart';
import '../../services/audit_nc_id_service.dart';
import '../../services/firestore_collection_cache.dart';
import '../../services/storage_cleanup_service.dart';
import '../../utils/audit_storage_path_helper.dart';
import '../../utils/canonical_schema.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_score_summary.dart';
import '../models/oms_user_profile.dart';
import 'oms_closure_draft_manager.dart';

/// Combined snapshot of scoped approved audit documents and extracted NC items.
class OmsNcFeedSnapshot {
  final List<OmsNcItem> items;
  final List<Map<String, dynamic>> approvedAuditDocs;
  final Map<String, bool> workmanPenaltyMap;

  const OmsNcFeedSnapshot({
    required this.items,
    required this.approvedAuditDocs,
    this.workmanPenaltyMap = const <String, bool>{},
  });

  OmsScoreSummary computeScore({String? siteFilter, bool currentFyOnly = false}) {
    final filteredAudits = approvedAuditDocs.where((doc) {
      if (siteFilter != null && siteFilter.isNotEmpty) {
        final s = CanonicalSchema.readSiteName(doc).toLowerCase();
        if (s != siteFilter.trim().toLowerCase()) return false;
      }
      if (currentFyOnly && !isAuditInCurrentFy(doc)) return false;
      return true;
    }).toList();

    final filteredItems = items.where((item) {
      if (siteFilter != null &&
          siteFilter.isNotEmpty &&
          item.site.trim().toLowerCase() != siteFilter.trim().toLowerCase()) {
        return false;
      }
      if (currentFyOnly && item.auditDate != null) {
        if (!isDateInCurrentFy(item.auditDate!)) return false;
      }
      return true;
    }).toList();

    return OmsScoreSummary.compute(
      auditDocs: filteredAudits,
      ncItems: filteredItems,
      workmanPenaltyByNcCategory: workmanPenaltyMap,
      scoringConfig: ManagerMisSyncService.instance.cachedScoringConfig,
    );
  }

  static bool isDateInCurrentFy(DateTime date) {
    final now = DateTime.now();
    final startYear = now.month >= 4 ? now.year : now.year - 1;
    final fyStart = DateTime(startYear, 4, 1);
    final fyEnd = DateTime(startYear + 1, 3, 31, 23, 59, 59, 999);
    return !date.isBefore(fyStart) && !date.isAfter(fyEnd);
  }

  static bool isAuditInCurrentFy(Map<String, dynamic> doc) {
    final d = CanonicalSchema.parseDate(
      doc['timestamp'] ??
          doc['audit_date'] ??
          doc['actual_date_of_maintenance'] ??
          doc['actual_date_maintenance'] ??
          doc['completed_at'] ??
          doc['created_at'],
    );
    if (d == null) return true;
    return isDateInCurrentFy(d);
  }
}

/// Site engineer summary for assignment picker.
class SiteEngineerOption {
  final String uid;
  final String name;
  final String email;
  final String employeeId;
  final String assignedSite;

  const SiteEngineerOption({
    required this.uid,
    required this.name,
    required this.email,
    required this.employeeId,
    required this.assignedSite,
  });
}

/// Option item from `audit_configs` preserving canonical ID and display label.
class OmsConfigOption {
  final String id;
  final String label;

  const OmsConfigOption({
    required this.id,
    required this.label,
  });
}

/// Repository powering OMS NC closure, 4-stage review, scoring, and dual MIS sync.
class OmsNcRepository {
  OmsNcRepository._([
    FirebaseFirestore? firestore,
    bool enableActivityLog = true,
    bool useSharedCache = true,
  ])  : _firestore = firestore ?? FirebaseFirestore.instance,
        _enableActivityLog = enableActivityLog,
        _useSharedCache = useSharedCache;
  static final OmsNcRepository instance = OmsNcRepository._();

  /// Creates an isolated repository backed by [firestore] (for unit tests).
  @visibleForTesting
  factory OmsNcRepository.withFirestore(FirebaseFirestore firestore) =>
      OmsNcRepository._(firestore, false, false);

  final FirebaseFirestore _firestore;
  final bool _enableActivityLog;
  final bool _useSharedCache;
  Map<String, bool>? _cachedWorkmanPenaltyMap;
  final Map<String, String> _rootCauseLabelToId = <String, String>{};
  final Map<String, String> _materialStatusLabelToId = <String, String>{};
  final Map<String, Stream<OmsNcFeedSnapshot>> _ncFeedStreams = {};
  final Map<String, OmsNcFeedSnapshot> _latestNcFeeds = {};
  final Map<String, Future<void> Function()> _activeFeedRefreshers = {};
  final Map<String, Stream<int>> _pendingCountStreams = {};
  final Map<String, int> _latestPendingCounts = {};

  static const int _whereInChunkSize = 10;
  static const List<String> _hotWorkflowStages = <String>[
    'pending_site_incharge',
    'pending_auditor',
    'pending_manager',
    'rework_engineer',
    'rework_incharge',
  ];
  static const List<String> _activeNcStatuses = <String>[
    'open',
    'pending_review',
    'rejected',
    'Not OK',
  ];

  /// Clears cached NC feed streams and snapshots (should be called on logout).
  void clearCache() {
    _ncFeedStreams.clear();
    _latestNcFeeds.clear();
    _activeFeedRefreshers.clear();
    _pendingCountStreams.clear();
    _latestPendingCounts.clear();
    _cachedWorkmanPenaltyMap = null;
    _rootCauseLabelToId.clear();
    _materialStatusLabelToId.clear();
  }

  Future<void> _triggerMutationRefresh() async {
    final refreshers = List<Future<void> Function()>.of(
      _activeFeedRefreshers.values,
    );
    if (refreshers.isEmpty) return;
    try {
      await Future.wait(refreshers.map((fn) => fn()));
    } catch (e) {
      debugPrint('OmsNcRepository._triggerMutationRefresh notice: $e');
    }
  }

  static List<List<String>> _chunkValues(Iterable<String> values) {
    final clean = values
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    if (clean.isEmpty) return const <List<String>>[];
    final chunks = <List<String>>[];
    for (var i = 0; i < clean.length; i += _whereInChunkSize) {
      final end = min(i + _whereInChunkSize, clean.length);
      chunks.add(clean.sublist(i, end));
    }
    return chunks;
  }

  String _buildStreamKey(OmsUserProfile profile) {
    final sites = profile.assignedSites
        .map((site) => site.trim().toLowerCase())
        .toList()
      ..sort();
    final siteIds = profile.assignedSiteIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList()
      ..sort();
    return [
      profile.uid,
      profile.role.name,
      profile.assignedState.trim().toLowerCase(),
      profile.assignedStateId.trim(),
      sites.join(','),
      siteIds.join(','),
    ].join('|');
  }

  List<Query<Map<String, dynamic>>> _buildSiteScopedAuditQueries(
    OmsUserProfile effectiveProfile,
  ) {
    final queries = <Query<Map<String, dynamic>>>[];
    final col = _firestore.collection('audit_submissions');

    for (final chunk in _chunkValues(effectiveProfile.assignedSiteIds)) {
      queries.add(col.where('site_id', whereIn: chunk));
    }
    for (final chunk in _chunkValues(effectiveProfile.assignedSites)) {
      queries
        ..add(col.where('site_name', whereIn: chunk))
        ..add(col.where('site', whereIn: chunk));
    }
    return queries;
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _fetchScopedNcDocs(
    OmsUserProfile effectiveProfile,
  ) async {
    final col = _firestore.collection('ncs');
    final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};

    void mergeSnap(QuerySnapshot<Map<String, dynamic>> snap) {
      for (final doc in snap.docs) {
        byId[doc.id] = doc;
      }
    }

    Future<QuerySnapshot<Map<String, dynamic>>?> safeGet(
      Query<Map<String, dynamic>> query, {
      Duration timeout = const Duration(seconds: 10),
    }) async {
      try {
        return await query.get().timeout(timeout);
      } catch (e) {
        debugPrint('OmsNcRepository: scoped ncs query notice: $e');
        return null;
      }
    }

    final isSiteScopedUser =
        (effectiveProfile.isSiteEngineer || effectiveProfile.isSiteIncharge) &&
            (effectiveProfile.assignedSiteIds.isNotEmpty ||
                effectiveProfile.assignedSites.isNotEmpty);

    if (isSiteScopedUser) {
      final queries = <Query<Map<String, dynamic>>>[
        for (final chunk in _chunkValues(effectiveProfile.assignedSiteIds))
          col.where('site_id', whereIn: chunk),
        for (final chunk in _chunkValues(effectiveProfile.assignedSites)) ...[
          col.where('site_name', whereIn: chunk),
          col.where('site', whereIn: chunk),
        ],
      ];
      for (final q in queries) {
        final snap = await safeGet(q);
        if (snap != null) mergeSnap(snap);
      }
      return byId.values.toList();
    }

    final hasStateScope = !effectiveProfile.isManager &&
        (effectiveProfile.assignedStateId.isNotEmpty ||
            (effectiveProfile.assignedState.isNotEmpty &&
                effectiveProfile.assignedState.toLowerCase() != 'all'));

    if (hasStateScope) {
      final stateId = effectiveProfile.assignedStateId.trim();
      final stateName = effectiveProfile.assignedState.trim();
      final queries = <Query<Map<String, dynamic>>>[
        if (stateId.isNotEmpty) col.where('state_id', isEqualTo: stateId),
        if (stateName.isNotEmpty && stateName.toLowerCase() != 'all') ...[
          col.where('state_name', isEqualTo: stateName),
          col.where('state', isEqualTo: stateName),
        ],
      ];

      // Include historical NCs missing `state_name` by matching master sites in this state.
      final stateSiteNames = CanonicalSchema.siteNamesForState(
        stateId: stateId,
        stateName: stateName,
      );
      final stateSiteIds = CanonicalSchema.siteIdsForState(
        stateId: stateId,
        stateName: stateName,
      );
      for (final chunk in _chunkValues(stateSiteNames).take(4)) {
        queries.add(col.where('site_name', whereIn: chunk));
      }
      for (final chunk in _chunkValues(stateSiteIds).take(4)) {
        queries.add(col.where('site_id', whereIn: chunk));
      }

      for (var i = 0; i < queries.length; i += 3) {
        final batch = queries.sublist(i, min(i + 3, queries.length));
        final snaps = await Future.wait(batch.map(safeGet));
        for (final snap in snaps) {
          if (snap != null) mergeSnap(snap);
        }
        await Future<void>.delayed(Duration.zero);
      }
      return byId.values.toList();
    }

    // Manager / All-States: bounded active NC pagination (max 6 * 300 = 1,800 docs)
    // plus recent workflow-closed NCs; never downloads 11k+ closed legacy archive docs.
    const pageSize = 300;
    const maxPages = 6;
    QueryDocumentSnapshot<Map<String, dynamic>>? lastDoc;
    var usedFallback = false;

    for (var page = 0; page < maxPages; page++) {
      var query = col
          .where('status', whereIn: _activeNcStatuses)
          .orderBy(FieldPath.documentId)
          .limit(pageSize);
      if (lastDoc != null) {
        query = query.startAfterDocument(lastDoc);
      }
      try {
        final snap = await query.get().timeout(const Duration(seconds: 12));
        if (snap.docs.isEmpty) break;
        mergeSnap(snap);
        if (snap.docs.length < pageSize) break;
        lastDoc = snap.docs.last;
        await Future<void>.delayed(Duration.zero);
      } catch (e) {
        debugPrint('OmsNcRepository: active ncs paginated fetch notice: $e');
        usedFallback = page == 0;
        break;
      }
    }

    if (usedFallback) {
      final fallbackSnap = await safeGet(
        col.where('status', whereIn: _activeNcStatuses).limit(pageSize),
        timeout: const Duration(seconds: 12),
      );
      if (fallbackSnap != null) mergeSnap(fallbackSnap);
    }

    final closedWorkflowSnap = await safeGet(
      col
          .where(
            CanonicalSchema.closureWorkflowStage,
            isEqualTo: NcWorkflowStage.closedApproved.key,
          )
          .limit(pageSize),
      timeout: const Duration(seconds: 10),
    );
    if (closedWorkflowSnap != null) mergeSnap(closedWorkflowSnap);

    return byId.values.toList();
  }

  Future<Map<String, bool>> _getWorkmanPenaltyMap() async {
    if (_cachedWorkmanPenaltyMap != null &&
        _cachedWorkmanPenaltyMap!.isNotEmpty) {
      return _cachedWorkmanPenaltyMap!;
    }
    final results = await Future.wait<Object>([
      ManagerMisSyncService.instance.loadWorkmanPenaltyMap(),
      ManagerMisSyncService.instance.loadScoringConfig(),
    ]);
    _cachedWorkmanPenaltyMap = results[0] as Map<String, bool>;
    return _cachedWorkmanPenaltyMap!;
  }

  static const List<String> _defaultRootCauses = [
    'Workmanship',
    'Material Defect',
    'Component Wear & Tear',
    'Preventive Maintenance Gap',
    'Tooling / Calibration',
    'Environmental / External',
  ];

  static const List<String> _defaultMaterialStatuses = [
    'Not Required',
    'Indent Raised',
    'PO Issued',
    'Material Dispatched',
    'Material Available at Site',
  ];

  /// Real-time feed of NC items and approved audits scoped to [profile].
  Stream<OmsNcFeedSnapshot> watchNcFeed(OmsUserProfile profile) {
    final streamKey = _buildStreamKey(profile);
    final cachedStream = _ncFeedStreams[streamKey];
    if (cachedStream != null) return _replayLatestFeed(streamKey, cachedStream);

    if (!_useSharedCache) {
      return _watchNcFeedUnscopedForTesting(profile, streamKey);
    }
    return _watchNcFeedScopedProduction(profile, streamKey);
  }

  /// Isolated test-only feed using `FakeFirebaseFirestore` directly with no timers.
  Stream<OmsNcFeedSnapshot> _watchNcFeedUnscopedForTesting(
    OmsUserProfile profile,
    String streamKey,
  ) {
    final auditSourceStream =
        _firestore.collection('audit_submissions').snapshots();
    final ncSourceStream = _firestore.collection('ncs').snapshots();

    final approvedDocsById = <String, Map<String, dynamic>>{};
    final ncItemsByAuditId = <String, List<OmsNcItem>>{};
    var latestNcDocs = const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var initialized = false;
    var lastLookupGen = -1;
    var hasAuditSnap = false;
    var hasNcSnap = false;
    var isEmitting = false;
    var emitPending = false;
    QuerySnapshot<Map<String, dynamic>>? lastAuditSnap;

    void parseSingleDoc(String docId, Map<String, dynamic> data) {
      try {
        if (!_isApprovedAudit(data) || !_matchesUserScope(data, profile)) {
          approvedDocsById.remove(docId);
          ncItemsByAuditId.remove(docId);
          return;
        }
        approvedDocsById[docId] = <String, dynamic>{'id': docId, ...data};
        final auditData = data['audit_data'];
        if (auditData is! Map) {
          ncItemsByAuditId.remove(docId);
          return;
        }
        final parsedItems = <OmsNcItem>[];
        for (final entry in auditData.entries) {
          final rawTask = entry.value;
          if (rawTask is! Map) continue;
          final taskMap = rawTask is Map<String, dynamic>
              ? rawTask
              : Map<String, dynamic>.from(rawTask);
          final status =
              taskMap['status']?.toString().trim().toLowerCase() ?? '';
          if (status != 'not ok') continue;
          try {
            parsedItems.add(
              OmsNcItem.fromTaskMap(
                auditId: docId,
                taskKey: entry.key.toString(),
                auditDoc: data,
                taskMap: taskMap,
              ),
            );
          } catch (e) {
            debugPrint(
              'OmsNcRepository: skipping malformed task $docId/${entry.key}: $e',
            );
          }
        }
        if (parsedItems.isEmpty) {
          ncItemsByAuditId.remove(docId);
        } else {
          ncItemsByAuditId[docId] = parsedItems;
        }
      } catch (e) {
        debugPrint('OmsNcRepository: skipping malformed audit $docId: $e');
        approvedDocsById.remove(docId);
        ncItemsByAuditId.remove(docId);
      }
    }

    late final StreamController<OmsNcFeedSnapshot> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? auditSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? ncSub;

    Future<void> runEmitOnce() async {
      if (!hasAuditSnap || !hasNcSnap || controller.isClosed) return;
      final snap = lastAuditSnap!;
      final ncDocsSnapshot = latestNcDocs;
      if (CanonicalSchema.masterLookupsGeneration == 0) {
        await CanonicalSchema.preloadMasterLookups(firestore: _firestore);
      }
      final workmanMap = await _getWorkmanPenaltyMap();
      if (controller.isClosed) return;
      final currentLookupGen = CanonicalSchema.masterLookupsGeneration;

      if (!initialized ||
          lastLookupGen != currentLookupGen ||
          snap.docChanges.isEmpty) {
        approvedDocsById.clear();
        ncItemsByAuditId.clear();
        for (final doc in snap.docs) {
          parseSingleDoc(doc.id, doc.data());
        }
        initialized = true;
        lastLookupGen = currentLookupGen;
      } else {
        for (final change in snap.docChanges) {
          final docId = change.doc.id;
          if (change.type == DocumentChangeType.removed) {
            approvedDocsById.remove(docId);
            ncItemsByAuditId.remove(docId);
          } else {
            final data = change.doc.data();
            if (data == null) {
              approvedDocsById.remove(docId);
              ncItemsByAuditId.remove(docId);
            } else {
              parseSingleDoc(docId, data);
            }
          }
        }
      }

      final itemsByCompositeId = <String, OmsNcItem>{};
      for (final list in ncItemsByAuditId.values) {
        for (final item in list) {
          itemsByCompositeId[item.compositeId] = item;
        }
      }

      _mergeNcDocsIntoMap(
        ncDocs: ncDocsSnapshot.map((d) => MapEntry(d.id, d.data())),
        profile: profile,
        itemsByCompositeId: itemsByCompositeId,
      );

      final approvedDocs = approvedDocsById.values.toList(growable: false);
      final items = _sortFeedItems(itemsByCompositeId.values.toList());

      final feed = OmsNcFeedSnapshot(
        items: items,
        approvedAuditDocs: approvedDocs,
        workmanPenaltyMap: workmanMap,
      );
      _latestNcFeeds[streamKey] = feed;
      if (!controller.isClosed) controller.add(feed);
    }

    Future<void> emitCombined() async {
      if (isEmitting) {
        emitPending = true;
        return;
      }
      isEmitting = true;
      try {
        do {
          emitPending = false;
          await runEmitOnce();
        } while (emitPending && !controller.isClosed);
      } finally {
        isEmitting = false;
      }
    }

    controller = StreamController<OmsNcFeedSnapshot>.broadcast(
      onListen: () {
        auditSub ??= auditSourceStream.listen(
          (snap) {
            lastAuditSnap = snap;
            hasAuditSnap = true;
            unawaited(emitCombined());
          },
          onError: (Object err, StackTrace st) {
            if (!controller.isClosed) controller.addError(err, st);
          },
        );
        ncSub ??= ncSourceStream.listen(
          (snap) {
            latestNcDocs =
                List<QueryDocumentSnapshot<Map<String, dynamic>>>.unmodifiable(
              snap.docs,
            );
            hasNcSnap = true;
            if (hasAuditSnap) {
              unawaited(emitCombined());
            }
          },
          onError: (Object err) {
            debugPrint('OmsNcRepository: ncs stream notice: $err');
            hasNcSnap = true;
            if (hasAuditSnap) {
              unawaited(emitCombined());
            }
          },
        );
      },
      onCancel: () {
        if (!controller.hasListener) {
          unawaited(auditSub?.cancel());
          unawaited(ncSub?.cancel());
          auditSub = null;
          ncSub = null;
          _ncFeedStreams.remove(streamKey);
          if (!controller.isClosed) {
            unawaited(controller.close());
          }
        }
      },
    );

    _ncFeedStreams[streamKey] = controller.stream;
    return _replayLatestFeed(streamKey, controller.stream);
  }

  /// Production feed: scopes `audit_submissions` and `ncs` server-side and uses
  /// a tiny hot workflow listener instead of downloading 17k+ unfiltered `ncs`.
  Stream<OmsNcFeedSnapshot> _watchNcFeedScopedProduction(
    OmsUserProfile profile,
    String streamKey,
  ) {
    final auditSlotDocs = <Map<String, Map<String, dynamic>>>[];
    final auditSlotReady = <bool>[];
    final baselineNcDocsById = <String, Map<String, dynamic>>{};
    final hotNcDocsById = <String, Map<String, dynamic>>{};
    final subs = <StreamSubscription<dynamic>>[];
    Timer? idleCloseTimer;
    var disposed = false;
    var started = false;
    var baselineLoaded = false;
    var isEmitting = false;
    var emitPending = false;
    var pendingRefetchBaseline = false;
    var effectiveProfile = profile;

    late final StreamController<OmsNcFeedSnapshot> controller;

    Future<void> runEmitOnce({required bool refetchBaseline}) async {
      if (disposed || controller.isClosed) return;
      final workmanMap = await _getWorkmanPenaltyMap();
      if (disposed || controller.isClosed) return;

      if (refetchBaseline || !baselineLoaded) {
        final scopedDocs = await _fetchScopedNcDocs(effectiveProfile);
        if (disposed || controller.isClosed) return;
        baselineNcDocsById.clear();
        for (final doc in scopedDocs) {
          baselineNcDocsById[doc.id] = doc.data();
        }
        baselineLoaded = true;
      }

      final mergedAuditDocs = <String, Map<String, dynamic>>{};
      for (final slot in auditSlotDocs) {
        mergedAuditDocs.addAll(slot);
      }

      final approvedDocs = <Map<String, dynamic>>[];
      final itemsByCompositeId = <String, OmsNcItem>{};

      for (final entry in mergedAuditDocs.entries) {
        final docId = entry.key;
        final data = entry.value;
        try {
          if (!_isApprovedAudit(data) ||
              !_matchesUserScope(data, effectiveProfile)) {
            continue;
          }
          approvedDocs.add(<String, dynamic>{'id': docId, ...data});
          final auditData = data['audit_data'];
          if (auditData is! Map) continue;
          for (final taskEntry in auditData.entries) {
            final rawTask = taskEntry.value;
            if (rawTask is! Map) continue;
            final taskMap = rawTask is Map<String, dynamic>
                ? rawTask
                : Map<String, dynamic>.from(rawTask);
            final status =
                taskMap['status']?.toString().trim().toLowerCase() ?? '';
            if (status != 'not ok') continue;
            try {
              final item = OmsNcItem.fromTaskMap(
                auditId: docId,
                taskKey: taskEntry.key.toString(),
                auditDoc: data,
                taskMap: taskMap,
              );
              itemsByCompositeId[item.compositeId] = item;
            } catch (e) {
              debugPrint(
                'OmsNcRepository: skipping malformed task $docId/${taskEntry.key}: $e',
              );
            }
          }
        } catch (e) {
          debugPrint('OmsNcRepository: skipping malformed audit $docId: $e');
        }
      }

      final mergedNcDocs = <String, Map<String, dynamic>>{
        ...baselineNcDocsById,
        ...hotNcDocsById,
      };
      _mergeNcDocsIntoMap(
        ncDocs: mergedNcDocs.entries,
        profile: effectiveProfile,
        itemsByCompositeId: itemsByCompositeId,
      );

      final feed = OmsNcFeedSnapshot(
        items: _sortFeedItems(itemsByCompositeId.values.toList()),
        approvedAuditDocs: approvedDocs,
        workmanPenaltyMap: workmanMap,
      );
      _latestNcFeeds[streamKey] = feed;
      if (!controller.isClosed) controller.add(feed);
    }

    Future<void> emitCombined({bool refetchBaseline = false}) async {
      if (isEmitting) {
        emitPending = true;
        if (refetchBaseline) pendingRefetchBaseline = true;
        return;
      }
      isEmitting = true;
      var nextRefetch = refetchBaseline;
      try {
        do {
          emitPending = false;
          pendingRefetchBaseline = false;
          await runEmitOnce(refetchBaseline: nextRefetch);
          nextRefetch = pendingRefetchBaseline;
        } while (emitPending && !disposed && !controller.isClosed);
      } catch (e, st) {
        debugPrint('OmsNcRepository: scoped feed error: $e');
        if (!disposed && !controller.isClosed) {
          controller.addError(e, st);
        }
      } finally {
        isEmitting = false;
      }
    }

    Future<void> initScopedStreams() async {
      try {
        await CanonicalSchema.preloadMasterLookups(firestore: _firestore);
        if (disposed || controller.isClosed) return;
        effectiveProfile = profile.resolveMasterLabels();

        final isSiteScopedUser =
            (effectiveProfile.isSiteEngineer ||
                    effectiveProfile.isSiteIncharge) &&
                (effectiveProfile.assignedSiteIds.isNotEmpty ||
                    effectiveProfile.assignedSites.isNotEmpty);

        List<Stream<QuerySnapshot<Map<String, dynamic>>>> auditStreams;
        if (isSiteScopedUser) {
          final siteQueries = _buildSiteScopedAuditQueries(effectiveProfile);
          auditStreams = siteQueries.isNotEmpty
              ? siteQueries.map((q) => q.snapshots()).toList()
              : <Stream<QuerySnapshot<Map<String, dynamic>>>>[
                  _firestore
                      .collection('audit_submissions')
                      .where('status', isEqualTo: 'approved')
                      .snapshots(),
                ];
        } else if (FirestoreCollectionCache.instance.latestAuditSubmissions !=
            null) {
          auditStreams = <Stream<QuerySnapshot<Map<String, dynamic>>>>[
            FirestoreCollectionCache.instance.watchAuditSubmissions(),
          ];
        } else {
          auditStreams = <Stream<QuerySnapshot<Map<String, dynamic>>>>[
            _firestore
                .collection('audit_submissions')
                .where('status', isEqualTo: 'approved')
                .snapshots(),
          ];
        }

        auditSlotDocs.addAll(
          List.generate(
            auditStreams.length,
            (_) => <String, Map<String, dynamic>>{},
          ),
        );
        auditSlotReady.addAll(List.filled(auditStreams.length, false));

        for (var i = 0; i < auditStreams.length; i++) {
          final slotIndex = i;
          final sub = auditStreams[slotIndex].listen(
            (snap) {
              if (disposed) return;
              auditSlotDocs[slotIndex] = <String, Map<String, dynamic>>{
                for (final doc in snap.docs) doc.id: doc.data(),
              };
              auditSlotReady[slotIndex] = true;
              if (auditSlotReady.every((r) => r)) {
                unawaited(emitCombined(refetchBaseline: !baselineLoaded));
              }
            },
            onError: (Object err, StackTrace st) {
              debugPrint('OmsNcRepository: audit slot $slotIndex error: $err');
              auditSlotReady[slotIndex] = true;
              if (!controller.isClosed && auditSlotReady.every((r) => r)) {
                unawaited(emitCombined(refetchBaseline: !baselineLoaded));
              }
            },
          );
          subs.add(sub);
        }

        // Hot listener for active workflow stage transitions only (tiny slice).
        final hotSub = _firestore
            .collection('ncs')
            .where(
              CanonicalSchema.closureWorkflowStage,
              whereIn: _hotWorkflowStages,
            )
            .snapshots()
            .listen(
          (snap) {
            if (disposed) return;
            hotNcDocsById
              ..clear()
              ..addEntries(snap.docs.map((d) => MapEntry(d.id, d.data())));
            if (auditSlotReady.isNotEmpty && auditSlotReady.every((r) => r)) {
              unawaited(emitCombined());
            }
          },
          onError: (Object err) {
            debugPrint('OmsNcRepository: hot workflow ncs notice: $err');
          },
        );
        subs.add(hotSub);
      } catch (e, st) {
        if (!disposed && !controller.isClosed) {
          controller.addError(e, st);
        }
      }
    }

    _activeFeedRefreshers[streamKey] = () => emitCombined(refetchBaseline: true);

    controller = StreamController<OmsNcFeedSnapshot>.broadcast(
      onListen: () {
        idleCloseTimer?.cancel();
        idleCloseTimer = null;
        if (!started) {
          started = true;
          unawaited(initScopedStreams());
        }
      },
      onCancel: () {
        if (!controller.hasListener) {
          idleCloseTimer?.cancel();
          idleCloseTimer = Timer(const Duration(seconds: 3), () {
            if (!controller.hasListener) {
              disposed = true;
              for (final sub in subs) {
                unawaited(sub.cancel());
              }
              subs.clear();
              _activeFeedRefreshers.remove(streamKey);
              _ncFeedStreams.remove(streamKey);
              if (!controller.isClosed) {
                unawaited(controller.close());
              }
            }
          });
        }
      },
    );

    _ncFeedStreams[streamKey] = controller.stream;
    return _replayLatestFeed(streamKey, controller.stream);
  }

  void _mergeNcDocsIntoMap({
    required Iterable<MapEntry<String, Map<String, dynamic>>> ncDocs,
    required OmsUserProfile profile,
    required Map<String, OmsNcItem> itemsByCompositeId,
  }) {
    // Merge scoped `ncs` docs: reconcile closures & include historical/standalone NCs
    // (1-to-1 parity with `riqma-webapp`).
    for (final entry in ncDocs) {
      final docId = entry.key;
      final ncData = entry.value;
      try {
        if (ncData['is_deleted'] == true || ncData['deleted'] == true) continue;
        final rawStatus = (ncData['status'] ?? ncData['nc_status'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (rawStatus == 'ok' ||
            rawStatus == 'na' ||
            rawStatus == 'n/a' ||
            rawStatus == 'not applicable') {
          continue;
        }
        if (!_matchesUserScope(ncData, profile)) continue;

        final ncItem = OmsNcItem.fromNcDoc(docId: docId, data: ncData);
        final auditPairKey =
            (ncItem.auditId.isNotEmpty && ncItem.taskKey.isNotEmpty)
                ? '${ncItem.auditId}_${ncItem.taskKey}'
                : ncItem.compositeId;
        final existing = itemsByCompositeId[auditPairKey] ??
            itemsByCompositeId[ncItem.compositeId];

        if (existing != null) {
          if (CanonicalSchema.isNcClosed(ncData) && !existing.stage.isClosed) {
            itemsByCompositeId[existing.compositeId] = existing.copyWith(
              stage: NcWorkflowStage.closedApproved,
              closureDate: existing.closureDate ?? ncItem.closureDate,
              closureRemark: existing.closureRemark.isNotEmpty
                  ? existing.closureRemark
                  : ncItem.closureRemark,
              closurePhotos: existing.closurePhotos.isNotEmpty
                  ? existing.closurePhotos
                  : ncItem.closurePhotos,
              managerApprovedBy: existing.managerApprovedBy.isNotEmpty
                  ? existing.managerApprovedBy
                  : ncItem.managerApprovedBy,
              managerApprovedAt:
                  existing.managerApprovedAt ?? ncItem.managerApprovedAt,
              managerRemark: existing.managerRemark.isNotEmpty
                  ? existing.managerRemark
                  : ncItem.managerRemark,
              auditorVerifiedBy: existing.auditorVerifiedBy.isNotEmpty
                  ? existing.auditorVerifiedBy
                  : ncItem.auditorVerifiedBy,
              auditorVerifiedAt:
                  existing.auditorVerifiedAt ?? ncItem.auditorVerifiedAt,
              auditorRemark: existing.auditorRemark.isNotEmpty
                  ? existing.auditorRemark
                  : ncItem.auditorRemark,
            );
          }
          continue;
        }

        final isHistoricalOrStandalone =
            CanonicalSchema.isHistoricalImportMap(ncData, docId: docId) ||
                CanonicalSchema.isLegacyDirectNcMap(docId, ncData) ||
                ncItem.auditId.trim().isEmpty;
        if (isHistoricalOrStandalone) {
          itemsByCompositeId[ncItem.compositeId] = ncItem;
        }
      } catch (e) {
        debugPrint('OmsNcRepository: skipping malformed nc $docId: $e');
      }
    }
  }

  List<OmsNcItem> _sortFeedItems(List<OmsNcItem> items) {
    items.sort((a, b) {
      final stageCmp = a.stage.stepIndex.compareTo(b.stage.stepIndex);
      if (stageCmp != 0) return stageCmp;
      if (a.auditId.isNotEmpty && a.auditId == b.auditId) {
        final idCmp = AuditNcIdService.compareNcIdsForAudit(
          a.ncUniqueId,
          b.ncUniqueId,
        );
        if (idCmp != 0) return idCmp;
      }
      final dA = a.auditDate ?? DateTime(2000);
      final dB = b.auditDate ?? DateTime(2000);
      return dB.compareTo(dA);
    });
    return items;
  }

  Stream<OmsNcFeedSnapshot> _replayLatestFeed(
    String streamKey,
    Stream<OmsNcFeedSnapshot> sharedStream,
  ) {
    return Stream<OmsNcFeedSnapshot>.multi(
      (controller) {
        final latest = _latestNcFeeds[streamKey];
        if (latest != null) {
          controller.add(latest);
        }
        final sub = sharedStream.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = sub.cancel;
      },
      isBroadcast: true,
    );
  }

  /// Watches pending review count for Auditor or Manager AppBar badge.
  ///
  /// In production (`_useSharedCache == true`), Auditor & Manager badge counts
  /// combine the shared `audit_submissions` stream with a single stage-filtered
  /// `ncs` query (typically 0-25 docs) instead of loading 17k+ `ncs` documents.
  Stream<int> watchPendingActionCount(OmsUserProfile profile) {
    if (!_useSharedCache ||
        (profile.role != OmsUserRole.auditor &&
            profile.role != OmsUserRole.manager)) {
      return watchNcFeed(profile).map((feed) {
        return feed.items
            .where((item) => item.stage.canRoleAct(profile.role))
            .length;
      }).distinct();
    }

    final streamKey = _buildStreamKey(profile);
    final cached = _pendingCountStreams[streamKey];
    if (cached != null) {
      return Stream<int>.multi((controller) {
        final latest = _latestPendingCounts[streamKey];
        if (latest != null) controller.add(latest);
        final sub = cached.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = sub.cancel;
      }, isBroadcast: true);
    }

    final targetStageKey = profile.role == OmsUserRole.manager
        ? NcWorkflowStage.pendingManager.key
        : NcWorkflowStage.pendingAuditor.key;

    late final StreamController<int> controller;
    final subs = <StreamSubscription<dynamic>>[];
    Timer? idleCloseTimer;
    var disposed = false;
    var started = false;
    var effectiveProfile = profile;
    QuerySnapshot<Map<String, dynamic>>? lastAuditSnap;
    var latestStageNcDocs =
        const <QueryDocumentSnapshot<Map<String, dynamic>>>[];

    void recomputeCount() {
      if (disposed || controller.isClosed) return;
      final auditSnap = lastAuditSnap;
      if (auditSnap == null) return;

      final matchingCompositeIds = <String>{};
      for (final doc in auditSnap.docs) {
        try {
          final data = doc.data();
          if (!_isApprovedAudit(data) ||
              !_matchesUserScope(data, effectiveProfile)) {
            continue;
          }
          final auditData = data['audit_data'];
          if (auditData is! Map) continue;
          for (final entry in auditData.entries) {
            final rawTask = entry.value;
            if (rawTask is! Map) continue;
            final status =
                rawTask['status']?.toString().trim().toLowerCase() ?? '';
            if (status != 'not ok') continue;
            final taskMap = rawTask is Map<String, dynamic>
                ? rawTask
                : Map<String, dynamic>.from(rawTask);
            final stageKey = CanonicalSchema.readWorkflowStage(taskMap)
                .trim()
                .toLowerCase();
            if (stageKey == targetStageKey) {
              matchingCompositeIds.add('${doc.id}_${entry.key}');
            }
          }
        } catch (e) {
          debugPrint('OmsNcRepository: badge count skip audit ${doc.id}: $e');
        }
      }

      for (final ncDoc in latestStageNcDocs) {
        try {
          final ncData = ncDoc.data();
          if (ncData['is_deleted'] == true || ncData['deleted'] == true) {
            continue;
          }
          if (!_matchesUserScope(ncData, effectiveProfile)) continue;
          final auditId = (ncData['audit_id'] ?? '').toString().trim();
          final taskKey = (ncData['task_key'] ?? '').toString().trim();
          final pairKey = (auditId.isNotEmpty && taskKey.isNotEmpty)
              ? '${auditId}_$taskKey'
              : ncDoc.id;
          if (CanonicalSchema.isNcClosed(ncData)) {
            matchingCompositeIds
              ..remove(pairKey)
              ..remove(ncDoc.id);
          } else {
            matchingCompositeIds.add(pairKey);
          }
        } catch (e) {
          debugPrint('OmsNcRepository: badge count skip nc ${ncDoc.id}: $e');
        }
      }

      final nextCount = matchingCompositeIds.length;
      if (_latestPendingCounts[streamKey] != nextCount) {
        _latestPendingCounts[streamKey] = nextCount;
        if (!controller.isClosed) controller.add(nextCount);
      } else if (_latestPendingCounts.containsKey(streamKey) &&
          !controller.isClosed) {
        controller.add(nextCount);
      }
    }

    Future<void> initCountStreams() async {
      try {
        await CanonicalSchema.preloadMasterLookups(firestore: _firestore);
        if (disposed || controller.isClosed) return;
        effectiveProfile = profile.resolveMasterLabels();

        subs
          ..add(
            FirestoreCollectionCache.instance.watchAuditSubmissions().listen(
              (snap) {
                lastAuditSnap = snap;
                recomputeCount();
              },
              onError: (Object err, StackTrace st) {
                if (!controller.isClosed) controller.addError(err, st);
              },
            ),
          )
          ..add(
            _firestore
                .collection('ncs')
                .where(
                  CanonicalSchema.closureWorkflowStage,
                  isEqualTo: targetStageKey,
                )
                .snapshots()
                .listen(
              (snap) {
                latestStageNcDocs =
                    List<QueryDocumentSnapshot<Map<String, dynamic>>>.unmodifiable(
                  snap.docs,
                );
                recomputeCount();
              },
              onError: (Object err) {
                debugPrint('OmsNcRepository: badge stage ncs notice: $err');
              },
            ),
          );
      } catch (e, st) {
        if (!disposed && !controller.isClosed) {
          controller.addError(e, st);
        }
      }
    }

    controller = StreamController<int>.broadcast(
      onListen: () {
        idleCloseTimer?.cancel();
        idleCloseTimer = null;
        if (!started) {
          started = true;
          unawaited(initCountStreams());
        }
      },
      onCancel: () {
        if (!controller.hasListener) {
          idleCloseTimer?.cancel();
          idleCloseTimer = Timer(const Duration(seconds: 3), () {
            if (!controller.hasListener) {
              disposed = true;
              for (final sub in subs) {
                unawaited(sub.cancel());
              }
              subs.clear();
              _pendingCountStreams.remove(streamKey);
              if (!controller.isClosed) {
                unawaited(controller.close());
              }
            }
          });
        }
      },
    );

    final distinctStream = controller.stream.distinct();
    _pendingCountStreams[streamKey] = distinctStream;
    return Stream<int>.multi((out) {
      final latest = _latestPendingCounts[streamKey];
      if (latest != null) out.add(latest);
      final sub = distinctStream.listen(
        out.add,
        onError: out.addError,
        onDone: out.close,
      );
      out.onCancel = sub.cancel;
    }, isBroadcast: true);
  }

  bool _isApprovedAudit(Map<String, dynamic> data) {
    final adminStatus = data['admin_status']?.toString().trim().toLowerCase();
    final managerStatus = data['manager_status']?.toString().trim().toLowerCase();
    final reviewStatus =
        data['manager_review_status']?.toString().trim().toLowerCase();
    final docStatus = data['status']?.toString().trim().toLowerCase();

    if (adminStatus == 'approved' ||
        managerStatus == 'approved' ||
        reviewStatus == 'approved' ||
        docStatus == 'approved' ||
        docStatus == 'manager_approved' ||
        docStatus == 'completed_approved') {
      return true;
    }

    final auditData = data['audit_data'];
    if (auditData is Map && auditData.isNotEmpty) {
      var hasDecision = false;
      var allApproved = true;
      for (final task in auditData.values) {
        if (task is Map) {
          final tStatus = task['admin_status']?.toString().trim().toLowerCase();
          if (tStatus != null && tStatus.isNotEmpty) {
            hasDecision = true;
            if (tStatus != 'approved') {
              allApproved = false;
            }
          }
        }
      }
      if (hasDecision && allApproved) return true;
    }

    return false;
  }

  bool _matchesUserScope(Map<String, dynamic> doc, OmsUserProfile profile) {
    if (profile.isManager) return true;

    final docSiteId = CanonicalSchema.readSiteId(doc);
    final docSite = CanonicalSchema.readSiteName(doc);
    final docStateId = CanonicalSchema.readStateId(doc);
    final docState = CanonicalSchema.readStateName(doc);

    if (profile.isSiteEngineer || profile.isSiteIncharge) {
      return profile.matchesScope(
        siteId: docSiteId,
        siteName: docSite,
        stateId: docStateId,
        stateName: docState,
      );
    }

    // Auditor scope: territorial state filter (ID-first) OR audits created by this auditor
    if (profile.matchesScope(
      siteId: docSiteId,
      siteName: docSite,
      stateId: docStateId,
      stateName: docState,
    )) {
      return true;
    }
    final auditorId = CanonicalSchema.readAuditorId(doc);
    return profile.uid.isNotEmpty && auditorId == profile.uid;
  }

  /// Fetches site engineers from `users` for Site Incharge NC assignment.
  Future<List<SiteEngineerOption>> fetchSiteEngineers(
    List<String> siteFilters,
  ) async {
    try {
      final snap = await _firestore
          .collection('users')
          .where('team_type', isEqualTo: 'site_oms')
          .get();

      final normalizedFilters =
          siteFilters.map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toSet();

      final options = <SiteEngineerOption>[];
      for (final doc in snap.docs) {
        final data = doc.data();
        final role = data['role']?.toString().trim().toLowerCase() ?? '';
        if (role != 'engineer' && role != 'site_engineer') continue;

        final site = data['assigned_site']?.toString().trim() ?? '';
        if (normalizedFilters.isNotEmpty && site.isNotEmpty) {
          final siteLower = site.toLowerCase();
          final matches = normalizedFilters.any(
            (f) => siteLower == f || siteLower.contains(f) || f.contains(siteLower),
          );
          if (!matches) continue;
        }

        options.add(
          SiteEngineerOption(
            uid: data['uid']?.toString().trim().isNotEmpty == true
                ? data['uid'].toString().trim()
                : doc.id,
            name: data['name']?.toString().trim() ?? 'Site Engineer',
            email: data['email']?.toString().trim() ?? '',
            employeeId: data['employee_id']?.toString().trim() ?? '',
            assignedSite: site,
          ),
        );
      }

      options.sort((a, b) => a.name.compareTo(b.name));
      return options;
    } catch (e) {
      debugPrint('OmsNcRepository.fetchSiteEngineers error: $e');
      return const [];
    }
  }

  /// Fetches root cause options from `audit_configs/root_causes`.
  Future<List<String>> fetchRootCauses() async {
    final options = await fetchRootCauseOptions();
    return options.map((e) => e.label).toList();
  }

  /// Fetches root cause options preserving `{id, label}` pairs.
  Future<List<OmsConfigOption>> fetchRootCauseOptions() {
    return _fetchConfigOptions(
      docId: 'root_causes',
      fallback: _defaultRootCauses,
      masterKind: 'root_cause',
      labelToIdCache: _rootCauseLabelToId,
    );
  }

  /// Fetches material / PI status options from `audit_configs/material_statuses`.
  Future<List<String>> fetchMaterialStatuses() async {
    final options = await fetchMaterialStatusOptions();
    return options.map((e) => e.label).toList();
  }

  /// Fetches material / PI status options preserving `{id, label}` pairs.
  Future<List<OmsConfigOption>> fetchMaterialStatusOptions() {
    return _fetchConfigOptions(
      docId: 'material_statuses',
      fallback: _defaultMaterialStatuses,
      masterKind: 'material_status',
      labelToIdCache: _materialStatusLabelToId,
    );
  }

  Future<List<OmsConfigOption>> _fetchConfigOptions({
    required String docId,
    required List<String> fallback,
    required String masterKind,
    required Map<String, String> labelToIdCache,
  }) async {
    try {
      final doc = await _firestore.collection('audit_configs').doc(docId).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final out = <OmsConfigOption>[];
        final items = data['items'];
        if (items is Iterable) {
          for (final item in items) {
            if (item is Map) {
              final id = (item['id'] ?? '').toString().trim();
              final label =
                  (item['label'] ?? item['name'] ?? '').toString().trim();
              if (label.isNotEmpty) {
                out.add(OmsConfigOption(id: id, label: label));
                if (id.isNotEmpty) {
                  labelToIdCache[label.toLowerCase()] = id;
                  CanonicalSchema.registerMasterLabel(masterKind, id, label);
                }
              }
            } else {
              final s = item?.toString().trim() ?? '';
              if (s.isNotEmpty) {
                out.add(OmsConfigOption(id: '', label: s));
              }
            }
          }
        }
        final values = data['values'];
        if (out.isEmpty && values is Iterable) {
          for (final v in values) {
            final s = v?.toString().trim() ?? '';
            if (s.isNotEmpty) {
              out.add(OmsConfigOption(id: '', label: s));
            }
          }
        }
        if (out.isNotEmpty) return out;
      }
    } catch (e) {
      debugPrint('OmsNcRepository._fetchConfigOptions($docId) error: $e');
    }
    return fallback
        .map((label) => OmsConfigOption(id: '', label: label))
        .toList();
  }

  /// Uploads a closure proof photo to Firebase Storage with exponential backoff retry.
  Future<String?> uploadClosurePhoto({
    required OmsNcItem item,
    required String localOrUrlPath,
    int photoIndex = 0,
    int maxRetries = 4,
  }) async {
    if (localOrUrlPath.startsWith('http://') ||
        localOrUrlPath.startsWith('https://')) {
      return localOrUrlPath;
    }

    var basePath = item.storageBasePath.trim();
    if (basePath.isEmpty ||
        !basePath.startsWith('${AuditStoragePathHelper.rootFolder}/')) {
      final resolvedState =
          await AuditStoragePathHelper.resolveStateNameFromFirestore(
        firestore: _firestore,
        currentStateName: item.state,
        siteName: item.site,
      );
      basePath = AuditStoragePathHelper.buildAuditBasePath(
        stateName: resolvedState,
        siteName: item.site,
        turbineName: item.turbine,
        auditDate: item.auditDate ?? DateTime.now(),
      );
    }

    final storagePath = AuditStoragePathHelper.buildClosurePhotoPath(
      basePath: basePath,
      ncUniqueId: item.ncUniqueId,
      auditUniqueId: item.auditUniqueId.isNotEmpty
          ? item.auditUniqueId
          : item.auditId,
      taskKey: item.taskKey,
      index: photoIndex,
      suffix: 'oms_closure',
    );
    final ref = FirebaseStorage.instance.ref().child(storagePath);

    File? resolvedFile;
    if (!kIsWeb) {
      resolvedFile = File(localOrUrlPath);
      if (!await resolvedFile.exists()) return null;
      final size = await resolvedFile.length();
      if (size == 0) return null;
    }

    for (var attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        if (kIsWeb) {
          final bytes = await XFile(localOrUrlPath)
              .readAsBytes()
              .timeout(const Duration(seconds: 15));
          final snap = await ref
              .putData(bytes, SettableMetadata(contentType: 'image/jpeg'))
              .timeout(const Duration(seconds: 60));
          if (snap.state != TaskState.success) continue;
        } else {
          final snap = await ref
              .putFile(resolvedFile!, SettableMetadata(contentType: 'image/jpeg'))
              .timeout(const Duration(seconds: 60));
          if (snap.state != TaskState.success || snap.bytesTransferred == 0) {
            continue;
          }
        }
        return await ref.getDownloadURL().timeout(const Duration(seconds: 30));
      } catch (e) {
        debugPrint('OmsNcRepository upload attempt $attempt failed: $e');
        if (attempt == maxRetries) return null;
        final delayMs = min(8000, 1000 * (1 << (attempt - 1)));
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
    }
    return null;
  }

  /// Stage 1: Site Engineer submits NC closure -> moves to Site Incharge review.
  Future<void> submitEngineerClosure({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required String closureRemark,
    required List<String> localPhotoPaths,
    String rootCause = '',
    String rootCauseId = '',
    bool isMaterialRelated = false,
    String piStatus = '',
    String materialStatusId = '',
    String piNumber = '',
  }) async {
    final previousRemoteUrls = List<String>.from(item.closurePhotos);
    final uploadedUrls = <String>[];
    for (var i = 0; i < localPhotoPaths.length; i++) {
      final url = await uploadClosurePhoto(
        item: item,
        localOrUrlPath: localPhotoPaths[i],
        photoIndex: i,
      );
      if (url != null && url.isNotEmpty) {
        uploadedUrls.add(url);
      }
    }
    if (uploadedUrls.isEmpty) {
      throw Exception('Unable to upload proof photo. Check network and retry.');
    }

    final cleanRootCause = rootCause.trim();
    var resolvedRootCauseId = rootCauseId.trim();
    if (cleanRootCause.isNotEmpty && resolvedRootCauseId.isEmpty) {
      if (_rootCauseLabelToId.isEmpty) {
        await fetchRootCauseOptions();
      }
      resolvedRootCauseId =
          _rootCauseLabelToId[cleanRootCause.toLowerCase()] ?? '';
    }

    final cleanPiStatus = isMaterialRelated ? piStatus.trim() : '';
    var resolvedMaterialStatusId =
        isMaterialRelated ? materialStatusId.trim() : '';
    if (cleanPiStatus.isNotEmpty && resolvedMaterialStatusId.isEmpty) {
      if (_materialStatusLabelToId.isEmpty) {
        await fetchMaterialStatusOptions();
      }
      resolvedMaterialStatusId =
          _materialStatusLabelToId[cleanPiStatus.toLowerCase()] ?? '';
    }

    final nowIso = DateTime.now().toIso8601String();
    final updatedHistory = [
      ...item.workflowHistory.map((e) => e.toMap()),
      NcWorkflowHistoryEntry(
        stage: NcWorkflowStage.pendingSiteIncharge.key,
        action: item.stage == NcWorkflowStage.reworkEngineer
            ? 'RESUBMITTED'
            : 'SUBMITTED',
        actorId: actor.uid,
        actorName: actor.name,
        actorRole: actor.role.key,
        remark: closureRemark.trim(),
        timestamp: DateTime.now(),
      ).toMap(),
    ];

    final updates = <FieldPath, dynamic>{
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureWorkflowStage]):
          NcWorkflowStage.pendingSiteIncharge.key,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureRemark]):
          closureRemark.trim(),
      if (cleanRootCause.isNotEmpty)
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.rootCause]):
            cleanRootCause,
      if (resolvedRootCauseId.isNotEmpty)
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.rootCauseId]):
            resolvedRootCauseId,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closurePhotos]):
          uploadedUrls,
      FieldPath(['audit_data', item.taskKey, 'closure_photo']): uploadedUrls.first,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.isMaterialRelated]):
          isMaterialRelated,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.piStatus]):
          cleanPiStatus,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.materialStatusId]):
          resolvedMaterialStatusId,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.piNumber]):
          isMaterialRelated ? piNumber.trim() : '',
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.engineerSubmittedBy]):
          actor.name,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.engineerSubmittedById]):
          actor.uid,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.engineerSubmittedAt]):
          nowIso,
      FieldPath(['audit_data', item.taskKey, 'closure_status']): 'In Review',
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]): '',
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]): '',
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.workflowHistory]):
          updatedHistory,
    };

    if (item.isAuditBacked) {
      await _applyFieldPathUpdate(item.auditId, updates);
    }
    await _syncNcDocument(
      item: item,
      status: 'pending_review',
      closureStatus: 'pending_review',
      workflowStage: NcWorkflowStage.pendingSiteIncharge.key,
      isClosed: false,
      closureRemark: closureRemark.trim(),
      closurePhotos: uploadedUrls,
      extraFields: <String, dynamic>{
        'closure_photo_url': uploadedUrls.first,
        if (cleanRootCause.isNotEmpty) CanonicalSchema.rootCause: cleanRootCause,
        if (resolvedRootCauseId.isNotEmpty)
          CanonicalSchema.rootCauseId: resolvedRootCauseId,
        CanonicalSchema.isMaterialRelated: isMaterialRelated,
        CanonicalSchema.piStatus: cleanPiStatus,
        CanonicalSchema.materialStatusId: resolvedMaterialStatusId,
        CanonicalSchema.piNumber: isMaterialRelated ? piNumber.trim() : '',
        CanonicalSchema.engineerSubmittedBy: actor.name,
        CanonicalSchema.engineerSubmittedById: actor.uid,
        CanonicalSchema.engineerSubmittedAt: nowIso,
        CanonicalSchema.returnReason: '',
        CanonicalSchema.reworkTarget: '',
        CanonicalSchema.workflowHistory: updatedHistory,
      },
    );
    await StorageCleanupService().deleteRemovedUrls(
      previousUrls: previousRemoteUrls,
      survivingUrls: uploadedUrls,
    );
    await OmsClosureDraftManager.instance.clearDraft(item.compositeId);

    await _logAndNotify(
      actionType: 'NC_CLOSURE_SUBMITTED',
      description:
          '${actor.name} submitted NC closure for ${item.turbine} (${item.site})',
      item: item,
      actor: actor,
      remark: closureRemark.trim(),
    );
    await _triggerMutationRefresh();
  }

  /// Assigns an open NC to a specific Site Engineer.
  Future<void> assignNcToEngineer({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required SiteEngineerOption engineer,
  }) async {
    final updates = <FieldPath, dynamic>{
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.assignedEngineerId]):
          engineer.uid,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.assignedEngineerName]):
          engineer.name,
    };
    if (item.isAuditBacked) {
      await _applyFieldPathUpdate(item.auditId, updates);
    }
    final ncDocId = item.effectiveNcDocId;
    if (ncDocId.isNotEmpty) {
      try {
        await _firestore.collection('ncs').doc(ncDocId).set(
          <String, dynamic>{
            CanonicalSchema.assignedEngineerId: engineer.uid,
            CanonicalSchema.assignedEngineerName: engineer.name,
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('OmsNcRepository.assignNcToEngineer($ncDocId) error: $e');
      }
    }

    await ActivityLogService.instance.logActivity(
      actionType: 'NC_ASSIGNED',
      description:
          '${actor.name} assigned NC on ${item.turbine} to ${engineer.name}',
      metadata: {
        'auditId': item.auditId,
        'taskKey': item.taskKey,
        'siteName': item.site,
        'turbineName': item.turbine,
        'assignedEngineerId': engineer.uid,
        'assignedEngineerName': engineer.name,
      },
    );
    await _triggerMutationRefresh();
  }

  /// Stage 2: Site Incharge reviews closure -> Approve to Auditor OR Return to Engineer.
  Future<void> reviewBySiteIncharge({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required bool approve,
    required String remark,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final nextStage = approve
        ? NcWorkflowStage.pendingAuditor
        : NcWorkflowStage.reworkEngineer;

    final updatedHistory = [
      ...item.workflowHistory.map((e) => e.toMap()),
      NcWorkflowHistoryEntry(
        stage: nextStage.key,
        action: approve ? 'INCHARGE_APPROVED' : 'RETURNED',
        actorId: actor.uid,
        actorName: actor.name,
        actorRole: actor.role.key,
        remark: remark.trim(),
        reworkTarget: approve ? '' : NcReworkTarget.engineer.key,
        timestamp: now,
      ).toMap(),
    ];

    final updates = <FieldPath, dynamic>{
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureWorkflowStage]):
          nextStage.key,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.inchargeReviewedBy]):
          actor.name,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.inchargeReviewedById]):
          actor.uid,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.inchargeReviewedAt]):
          nowIso,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.inchargeRemark]):
          remark.trim(),
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.workflowHistory]):
          updatedHistory,
      if (!approve) ...{
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]):
            NcReworkTarget.engineer.key,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]):
            remark.trim(),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByName]):
            actor.name,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByRole]):
            'Site Incharge',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedAt]):
            nowIso,
        FieldPath(['audit_data', item.taskKey, 'closure_status']): 'Rework',
      } else ...{
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]): '',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]): '',
      },
    };

    if (item.isAuditBacked) {
      await _applyFieldPathUpdate(item.auditId, updates);
    }
    await _syncNcDocument(
      item: item,
      status: approve ? 'pending_review' : 'open',
      closureStatus: approve ? 'pending_review' : 'rejected',
      workflowStage: nextStage.key,
      isClosed: false,
      closureRemark: item.closureRemark,
      closurePhotos: item.closurePhotos,
      extraFields: <String, dynamic>{
        CanonicalSchema.inchargeReviewedBy: actor.name,
        CanonicalSchema.inchargeReviewedById: actor.uid,
        CanonicalSchema.inchargeReviewedAt: nowIso,
        CanonicalSchema.inchargeRemark: remark.trim(),
        CanonicalSchema.workflowHistory: updatedHistory,
        if (!approve) ...{
          CanonicalSchema.reworkTarget: NcReworkTarget.engineer.key,
          CanonicalSchema.returnReason: remark.trim(),
          CanonicalSchema.rejectionRemark: remark.trim(),
          CanonicalSchema.returnedByName: actor.name,
          CanonicalSchema.returnedByRole: 'Site Incharge',
          CanonicalSchema.returnedAt: nowIso,
        } else ...{
          CanonicalSchema.returnReason: '',
          CanonicalSchema.reworkTarget: '',
        },
      },
    );

    await _logAndNotify(
      actionType: approve ? 'NC_INCHARGE_APPROVED' : 'NC_INCHARGE_REJECTED',
      description: approve
          ? '${actor.name} approved NC closure for ${item.turbine} to Auditor'
          : '${actor.name} returned NC closure for ${item.turbine} to Site Engineer',
      item: item,
      actor: actor,
      remark: remark.trim(),
      reworkTarget: approve ? '' : NcReworkTarget.engineer.key,
    );
    await _triggerMutationRefresh();
  }

  /// Stage 3: Auditor verifies closure.
  ///
  /// Matches `riqma-webapp`:
  /// - Approve on `Aobs` / `MCF` self-closes directly (`closed_approved`) and syncs MIS.
  /// - Approve on `CF` forwards to Manager (`pending_manager`).
  /// - Reject returns to Engineer or Incharge with `returned_by_role: 'Auditor'`.
  Future<void> reviewByAuditor({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required bool approve,
    required String remark,
    NcReworkTarget reworkTarget = NcReworkTarget.engineer,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final selfClose = approve && !item.requiresManagerApproval;
    final nextStage = approve
        ? (selfClose
            ? NcWorkflowStage.closedApproved
            : NcWorkflowStage.pendingManager)
        : reworkTarget.targetStage;

    final updatedHistory = [
      ...item.workflowHistory.map((e) => e.toMap()),
      NcWorkflowHistoryEntry(
        stage: nextStage.key,
        action: approve ? 'AUDITOR_VERIFIED' : 'RETURNED',
        actorId: actor.uid,
        actorName: actor.name,
        actorRole: actor.role.key,
        remark: remark.trim(),
        reworkTarget: approve ? '' : reworkTarget.key,
        timestamp: now,
      ).toMap(),
    ];

    final updates = <FieldPath, dynamic>{
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureWorkflowStage]):
          nextStage.key,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.auditorVerifiedBy]):
          actor.name,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.auditorVerifiedById]):
          actor.uid,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.auditorVerifiedAt]):
          nowIso,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.auditorRemark]):
          remark.trim(),
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.workflowHistory]):
          updatedHistory,
      if (!approve) ...{
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]):
            reworkTarget.key,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]):
            remark.trim(),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByName]):
            actor.name,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByRole]):
            'Auditor',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedAt]):
            nowIso,
        FieldPath(['audit_data', item.taskKey, 'closure_status']): 'Rework',
      } else if (selfClose) ...{
        FieldPath(['audit_data', item.taskKey, 'closure_status']): 'Closed',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.isClosed]): true,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.closedDuringAudit]):
            item.closedDuringAudit,
        FieldPath(['audit_data', item.taskKey, 'is_corrected']): true,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureDate]):
            Timestamp.fromDate(now),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reviewedBy]):
            actor.name,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reviewedAt]):
            FieldValue.serverTimestamp(),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]): '',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]): '',
      } else ...{
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]): '',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]): '',
      },
    };

    if (item.isAuditBacked) {
      await _applyFieldPathUpdate(item.auditId, updates);
    }
    await _syncNcDocument(
      item: item,
      status: selfClose
          ? 'closed'
          : (approve ? 'pending_review' : 'open'),
      closureStatus: selfClose
          ? 'approved'
          : (approve ? 'pending_review' : 'rejected'),
      workflowStage: nextStage.key,
      isClosed: selfClose,
      closureDate: selfClose ? now : null,
      closureRemark: item.closureRemark,
      closurePhotos: item.closurePhotos,
      extraFields: <String, dynamic>{
        CanonicalSchema.auditorVerifiedBy: actor.name,
        CanonicalSchema.auditorVerifiedById: actor.uid,
        CanonicalSchema.auditorVerifiedAt: nowIso,
        CanonicalSchema.auditorRemark: remark.trim(),
        CanonicalSchema.workflowHistory: updatedHistory,
        if (selfClose) ...{
          'auto_closed': false,
          'is_corrected': true,
          CanonicalSchema.reviewedBy: actor.name,
          CanonicalSchema.reviewedAt: FieldValue.serverTimestamp(),
          CanonicalSchema.returnReason: '',
          CanonicalSchema.reworkTarget: '',
        } else if (!approve) ...{
          CanonicalSchema.reworkTarget: reworkTarget.key,
          CanonicalSchema.returnReason: remark.trim(),
          CanonicalSchema.rejectionRemark: remark.trim(),
          CanonicalSchema.returnedByName: actor.name,
          CanonicalSchema.returnedByRole: 'Auditor',
          CanonicalSchema.returnedAt: nowIso,
        } else ...{
          CanonicalSchema.returnReason: '',
          CanonicalSchema.reworkTarget: '',
        },
      },
    );

    if (selfClose && item.isAuditBacked) {
      await _syncMisClosureDoc(
        item: item,
        actor: actor,
        now: now,
        approvedByField: 'approved_by_auditor',
      );
    }

    await _logAndNotify(
      actionType: approve
          ? (selfClose ? 'NC_AUDITOR_CLOSED' : 'NC_AUDITOR_VERIFIED')
          : 'NC_AUDITOR_REJECTED',
      description: approve
          ? (selfClose
              ? '${actor.name} approved & closed ${item.severity} NC on ${item.turbine}'
              : '${actor.name} verified CF NC closure for ${item.turbine} to Manager')
          : '${actor.name} returned NC closure for ${item.turbine} to ${reworkTarget.label}',
      item: item,
      actor: actor,
      remark: remark.trim(),
      reworkTarget: approve ? '' : reworkTarget.key,
    );
    await _triggerMutationRefresh();
  }

  /// Stage 4: Manager final approval (atomic sync to `SQA RIQMA MIS`) OR Return to Engineer/Incharge.
  Future<void> reviewByManager({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required bool approve,
    required String remark,
    NcReworkTarget reworkTarget = NcReworkTarget.engineer,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final nextStage =
        approve ? NcWorkflowStage.closedApproved : reworkTarget.targetStage;

    final updatedHistory = [
      ...item.workflowHistory.map((e) => e.toMap()),
      NcWorkflowHistoryEntry(
        stage: nextStage.key,
        action: approve ? 'MANAGER_APPROVED' : 'RETURNED',
        actorId: actor.uid,
        actorName: actor.name,
        actorRole: actor.role.key,
        remark: remark.trim(),
        reworkTarget: approve ? '' : reworkTarget.key,
        timestamp: now,
      ).toMap(),
    ];

    final updates = <FieldPath, dynamic>{
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureWorkflowStage]):
          nextStage.key,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.managerApprovedBy]):
          actor.name,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.managerApprovedById]):
          actor.uid,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.managerApprovedAt]):
          nowIso,
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.managerRemark]):
          remark.trim(),
      FieldPath(['audit_data', item.taskKey, CanonicalSchema.workflowHistory]):
          updatedHistory,
      if (approve) ...{
        FieldPath(['audit_data', item.taskKey, 'closure_status']): 'Closed',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.isClosed]): true,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.closedDuringAudit]):
            item.closedDuringAudit,
        FieldPath(['audit_data', item.taskKey, 'is_corrected']): true,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.closureDate]):
            Timestamp.fromDate(now),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]): '',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]): '',
      } else ...{
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.isClosed]): false,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.closedDuringAudit]):
            item.closedDuringAudit,
        FieldPath(['audit_data', item.taskKey, 'is_corrected']): false,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.reworkTarget]):
            reworkTarget.key,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnReason]):
            remark.trim(),
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByName]):
            actor.name,
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedByRole]):
            'Manager',
        FieldPath(['audit_data', item.taskKey, CanonicalSchema.returnedAt]):
            nowIso,
        FieldPath(['audit_data', item.taskKey, 'closure_status']): 'Rework',
      },
    };

    if (approve && item.isAuditBacked) {
      final batch = _firestore.batch();
      final auditRef = _firestore.collection('audit_submissions').doc(item.auditId);
      final misRef =
          _firestore.collection('SQA RIQMA MIS').doc(item.effectiveNcDocId);
      final ncRef = _firestore.collection('ncs').doc(item.effectiveNcDocId);

      // Update audit_submissions using FieldPath entries
      final updateArgs = <Object, Object?>{};
      updates.forEach((fp, val) {
        updateArgs[fp] = val;
      });
      batch.update(auditRef, updateArgs);

      final daysTaken = item.auditDate != null
          ? max(0, now.difference(item.auditDate!).inDays)
          : 0;
      final closureDateStr =
          '${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}.${now.year}';
      final closureTs = Timestamp.fromDate(now);

      batch
        ..set(
          misRef,
          <String, dynamic>{
            'doc_id': item.compositeId,
            'audit_id': item.auditId,
            if (item.auditUniqueId.isNotEmpty)
              CanonicalSchema.auditUniqueId: item.auditUniqueId,
            if (item.ncUniqueId.isNotEmpty)
              CanonicalSchema.ncUniqueId: item.ncUniqueId,
            'task_key': item.taskKey,
            'state': item.state,
            'site': item.site,
            'turbine_no': item.turbine,
            'turbine_model': item.turbineModel,
            'turbine_make': item.turbineMake,
            'customer': item.customerName,
            'main_category': item.mainCategory,
            'sub_category': item.subCategory,
            'task_description': item.checkpoint,
            'observation_summary': item.observation,
            'severity_classification': item.severity,
            'root_cause': item.rootCause,
            'is_material_related': item.isMaterialRelated,
            'pi_status': item.piStatus,
            'pi_number': item.piNumber,
            'status': 'Close',
            'date_of_closure': closureDateStr,
            'action_taken': item.closureRemark,
            'closure_photos': item.closurePhotos,
            if (item.closurePhotos.isNotEmpty)
              'closure_photo': item.closurePhotos.first,
            'days_taken': daysTaken,
            'approved_by_manager': actor.name,
            'approval_timestamp': FieldValue.serverTimestamp(),
            'closure_workflow_stage': NcWorkflowStage.closedApproved.key,
            CanonicalSchema.closedDuringAudit: item.closedDuringAudit,
          },
          SetOptions(merge: true),
        )
        ..set(
          ncRef,
          <String, dynamic>{
            'audit_id': item.auditId,
            'task_key': item.taskKey,
            'status': 'closed',
            'closure_status': 'approved',
            CanonicalSchema.closureWorkflowStage: NcWorkflowStage.closedApproved.key,
            CanonicalSchema.isClosed: true,
            CanonicalSchema.closedDuringAudit: item.closedDuringAudit,
            'is_corrected': true,
            CanonicalSchema.closureRemark: item.closureRemark,
            'action_remark': item.closureRemark,
            CanonicalSchema.closurePhotos: item.closurePhotos,
            if (item.closurePhotos.isNotEmpty)
              'closure_photo_url': item.closurePhotos.first,
            CanonicalSchema.closureDate: closureTs,
            CanonicalSchema.managerApprovedBy: actor.name,
            CanonicalSchema.managerApprovedById: actor.uid,
            CanonicalSchema.managerApprovedAt: nowIso,
            CanonicalSchema.managerRemark: remark.trim(),
            CanonicalSchema.returnReason: '',
            CanonicalSchema.reworkTarget: '',
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

      await batch.commit();
    } else if (approve) {
      await _syncNcDocument(
        item: item,
        status: 'closed',
        closureStatus: 'approved',
        workflowStage: NcWorkflowStage.closedApproved.key,
        isClosed: true,
        closureDate: now,
        closureRemark: item.closureRemark,
        closurePhotos: item.closurePhotos,
        extraFields: <String, dynamic>{
          'is_corrected': true,
          if (item.closurePhotos.isNotEmpty)
            'closure_photo_url': item.closurePhotos.first,
          CanonicalSchema.managerApprovedBy: actor.name,
          CanonicalSchema.managerApprovedById: actor.uid,
          CanonicalSchema.managerApprovedAt: nowIso,
          CanonicalSchema.managerRemark: remark.trim(),
          CanonicalSchema.workflowHistory: updatedHistory,
          CanonicalSchema.returnReason: '',
          CanonicalSchema.reworkTarget: '',
        },
      );
    } else {
      if (item.isAuditBacked) {
        await _applyFieldPathUpdate(item.auditId, updates);
      }
      await _syncNcDocument(
        item: item,
        status: 'open',
        closureStatus: 'rejected',
        workflowStage: nextStage.key,
        isClosed: false,
        closureRemark: item.closureRemark,
        closurePhotos: item.closurePhotos,
        extraFields: <String, dynamic>{
          CanonicalSchema.managerApprovedBy: actor.name,
          CanonicalSchema.managerApprovedById: actor.uid,
          CanonicalSchema.managerApprovedAt: nowIso,
          CanonicalSchema.managerRemark: remark.trim(),
          CanonicalSchema.workflowHistory: updatedHistory,
          CanonicalSchema.reworkTarget: reworkTarget.key,
          CanonicalSchema.returnReason: remark.trim(),
          CanonicalSchema.rejectionRemark: remark.trim(),
          CanonicalSchema.returnedByName: actor.name,
          CanonicalSchema.returnedByRole: 'Manager',
          CanonicalSchema.returnedAt: nowIso,
        },
      );
    }

    await _logAndNotify(
      actionType: approve ? 'NC_MANAGER_APPROVED' : 'NC_MANAGER_REJECTED',
      description: approve
          ? '${actor.name} gave final approval for NC closure on ${item.turbine}'
          : '${actor.name} returned NC closure for ${item.turbine} to ${reworkTarget.label}',
      item: item,
      actor: actor,
      remark: remark.trim(),
      reworkTarget: approve ? '' : reworkTarget.key,
    );
    await _triggerMutationRefresh();
  }

  Future<void> _syncMisClosureDoc({
    required OmsNcItem item,
    required OmsUserProfile actor,
    required DateTime now,
    required String approvedByField,
  }) async {
    try {
      final daysTaken = item.auditDate != null
          ? max(0, now.difference(item.auditDate!).inDays)
          : 0;
      final closureDateStr =
          '${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}.${now.year}';
      await _firestore
          .collection('SQA RIQMA MIS')
          .doc(item.effectiveNcDocId)
          .set(
            <String, dynamic>{
              'doc_id': item.effectiveNcDocId,
              'audit_id': item.auditId,
              if (item.auditUniqueId.isNotEmpty)
                CanonicalSchema.auditUniqueId: item.auditUniqueId,
              if (item.ncUniqueId.isNotEmpty)
                CanonicalSchema.ncUniqueId: item.ncUniqueId,
              'task_key': item.taskKey,
              'state': item.state,
              'site': item.site,
              'turbine_no': item.turbine,
              'turbine_model': item.turbineModel,
              'turbine_make': item.turbineMake,
              'customer': item.customerName,
              'main_category': item.mainCategory,
              'sub_category': item.subCategory,
              'task_description': item.checkpoint,
              'observation_summary': item.observation,
              'severity_classification': item.severity,
              'root_cause': item.rootCause,
              'is_material_related': item.isMaterialRelated,
              'pi_status': item.piStatus,
              'pi_number': item.piNumber,
              'status': 'Close',
              'date_of_closure': closureDateStr,
              'action_taken': item.closureRemark,
              'closure_photos': item.closurePhotos,
              if (item.closurePhotos.isNotEmpty)
                'closure_photo': item.closurePhotos.first,
              'days_taken': daysTaken,
              approvedByField: actor.name,
              'approval_timestamp': FieldValue.serverTimestamp(),
              'closure_workflow_stage': NcWorkflowStage.closedApproved.key,
              CanonicalSchema.closedDuringAudit: item.closedDuringAudit,
            },
            SetOptions(merge: true),
          );
    } catch (e) {
      debugPrint('OmsNcRepository._syncMisClosureDoc(${item.effectiveNcDocId}) notice: $e');
    }
  }

  Future<void> _syncNcDocument({
    required OmsNcItem item,
    required String status,
    required String closureStatus,
    required String workflowStage,
    required bool isClosed,
    required String closureRemark,
    required List<String> closurePhotos,
    DateTime? closureDate,
    Map<String, dynamic> extraFields = const <String, dynamic>{},
  }) async {
    final docId = item.effectiveNcDocId;
    if (docId.isEmpty) return;
    try {
      await _firestore.collection('ncs').doc(docId).set(
        <String, dynamic>{
          if (item.auditId.isNotEmpty) 'audit_id': item.auditId,
          if (item.taskKey.isNotEmpty) 'task_key': item.taskKey,
          'status': status,
          'closure_status': closureStatus,
          CanonicalSchema.closureWorkflowStage: workflowStage,
          CanonicalSchema.isClosed: isClosed,
          CanonicalSchema.closedDuringAudit: item.closedDuringAudit,
          CanonicalSchema.closureRemark: closureRemark,
          'action_remark': closureRemark,
          CanonicalSchema.closurePhotos: closurePhotos,
          CanonicalSchema.closureDate:
              closureDate != null ? Timestamp.fromDate(closureDate) : null,
          'updated_at': FieldValue.serverTimestamp(),
          ...extraFields,
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('OmsNcRepository._syncNcDocument($docId) error: $e');
    }
  }

  Future<void> _applyFieldPathUpdate(
    String auditId,
    Map<FieldPath, dynamic> updates,
  ) async {
    final docRef = _firestore.collection('audit_submissions').doc(auditId);
    final entries = updates.entries.toList();
    if (entries.isEmpty) return;
    await docRef.update(
      Map<Object, Object?>.fromEntries(entries),
    );
  }

  Future<void> _logAndNotify({
    required String actionType,
    required String description,
    required OmsNcItem item,
    required OmsUserProfile actor,
    required String remark,
    String reworkTarget = '',
  }) async {
    if (!_enableActivityLog) return;
    await ActivityLogService.instance.logActivity(
      actionType: actionType,
      description: description,
      metadata: {
        'auditId': item.auditId,
        'taskKey': item.taskKey,
        'siteName': item.site,
        'stateName': item.state,
        'turbineName': item.turbine,
        'auditorId': item.auditorId,
        'assignedEngineerId': item.assignedEngineerId,
        'actorRole': actor.role.key,
        'remark': remark,
        if (reworkTarget.isNotEmpty) 'reworkTarget': reworkTarget,
      },
    );
  }
}
