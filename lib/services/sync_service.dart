import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../utils/canonical_schema.dart';
import 'renom_master_data_service.dart';

/// Service responsible for proactive deep offline syncing of audit data.
/// It ensures that all checklists, tasks, and master data for approved plans
/// are "pre-warmed" in the Firestore local cache.
class SyncService extends ChangeNotifier {
  static final SyncService instance = SyncService._();
  SyncService._();

  static const Duration _masterDataTtl = Duration(minutes: 10);
  static const int _batchSize = 4;

  bool _isSyncing = false;
  bool _syncInFlight = false;
  bool _isReady = false;
  double _progress = 0;
  String? _statusMessage;
  DateTime? _masterDataSyncedAt;
  Timer? _deferredSyncTimer;
  List<QueryDocumentSnapshot> _pendingPlanDocs = const [];
  final Set<String> _syncedModelIds = <String>{};
  final Set<String> _syncedCategoryIds = <String>{};
  StreamSubscription<QuerySnapshot>? _plansSubscription;

  bool get isSyncing => _isSyncing;
  bool get isReady => _isReady;
  double get progress => _progress;
  String? get statusMessage => _statusMessage;

  /// Starts the proactive sync process.
  /// Should be called after the user is authenticated.
  void startSync() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (_plansSubscription != null) return;

    _isSyncing = true;
    _statusMessage = 'Preparing offline sync...';
    notifyListeners();

    // Listen to approved plans to know what to sync
    _plansSubscription = FirebaseFirestore.instance
        .collection('planning_data')
        .where('auditor_id', isEqualTo: user.uid)
        .where('status', isEqualTo: 'approved')
        .snapshots()
        .listen((snapshot) {
      _pendingPlanDocs = snapshot.docs;
      _scheduleDeepSync(delay: _masterDataSyncedAt == null
          ? const Duration(milliseconds: 6000)
          : const Duration(milliseconds: 500));
    });
  }

  void _scheduleDeepSync({required Duration delay}) {
    _deferredSyncTimer?.cancel();
    _deferredSyncTimer = Timer(delay, () {
      if (_syncInFlight) return;
      unawaited(_performDeepSync(_pendingPlanDocs));
    });
  }

  Future<void> _performDeepSync(List<QueryDocumentSnapshot> planDocs) async {
    if (_syncInFlight) return;
    _syncInFlight = true;
    try {
      _isSyncing = true;
      _isReady = false;
      _progress = 0.1;
      _statusMessage = 'Syncing master data...';
      notifyListeners();

      // 1. Sync master data sequentially at most once per 10-minute TTL
      // so background warm-up never spikes startup memory or platform channels.
      final now = DateTime.now();
      final shouldRefreshMaster = _masterDataSyncedAt == null ||
          now.difference(_masterDataSyncedAt!) >= _masterDataTtl;
      if (shouldRefreshMaster) {
        await CanonicalSchema.preloadMasterLookups();
        await Future<void>.delayed(Duration.zero);
        await RenomMasterDataService.instance.getStates(forceRefresh: false);
        await Future<void>.delayed(Duration.zero);
        await RenomMasterDataService.instance.getSites(forceRefresh: false);
        await Future<void>.delayed(Duration.zero);
        await RenomMasterDataService.instance
            .getTurbinesAndModels(forceRefresh: false);
        await Future<void>.delayed(Duration.zero);
        try {
          await FirebaseFirestore.instance
              .collection('audit_configs')
              .get()
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
        _masterDataSyncedAt = now;
      }

      _progress = 0.3;
      _statusMessage = 'Syncing checklists...';
      notifyListeners();

      // 2. Identify only newly added unique turbine models from plans
      final modelIds = <String>{};
      for (final doc in planDocs) {
        final rawData = doc.data();
        if (rawData is! Map) continue;
        final rawRef = rawData['turbinemodel_ref'] ?? rawData['turbine_model_ref'];
        final modelRef = rawRef is DocumentReference ? rawRef : null;
        if (modelRef != null && !_syncedModelIds.contains(modelRef.id)) {
          modelIds.add(modelRef.id);
        }
      }

      if (modelIds.isEmpty) {
        _isSyncing = false;
        _isReady = true;
        _progress = 1.0;
        _statusMessage = 'Offline Ready (${planDocs.length} plans found)';
        notifyListeners();
        return;
      }

      // Fetch "All Models" categories once per session
      final allModelCats = await FirebaseFirestore.instance
          .collection('main_categories')
          .where('is_all_models', isEqualTo: true)
          .get();

      // 3. Deep sync each unsynced model with bounded batch concurrency
      var processedModels = 0;
      for (final modelId in modelIds) {
        _statusMessage = 'Syncing model ($processedModels/${modelIds.length})...';
        notifyListeners();

        final mainCats = await FirebaseFirestore.instance
            .collection('main_categories')
            .where('target_models', arrayContains: modelId)
            .get();

        final catsToSync = <QueryDocumentSnapshot>[];
        for (final cat in [...mainCats.docs, ...allModelCats.docs]) {
          if (_syncedCategoryIds.add(cat.id)) {
            catsToSync.add(cat);
          }
        }

        for (var i = 0; i < catsToSync.length; i += _batchSize) {
          final catBatch = catsToSync.sublist(
            i,
            i + _batchSize > catsToSync.length ? catsToSync.length : i + _batchSize,
          );
          await Future.wait(catBatch.map((cat) async {
            final subCats = await FirebaseFirestore.instance
                .collection('sub_categories')
                .where('main_categories_ref', isEqualTo: cat.reference)
                .get();
            for (var j = 0; j < subCats.docs.length; j += _batchSize) {
              final subBatch = subCats.docs.sublist(
                j,
                j + _batchSize > subCats.docs.length
                    ? subCats.docs.length
                    : j + _batchSize,
              );
              await Future.wait(subBatch.map((subCat) {
                return FirebaseFirestore.instance
                    .collection('tasks')
                    .where('sub_categories_ref', isEqualTo: subCat.reference)
                    .get();
              }));
            }
          }));
        }

        _syncedModelIds.add(modelId);
        processedModels++;
        _progress = 0.3 + (0.7 * (processedModels / modelIds.length));
        notifyListeners();
      }

      _isSyncing = false;
      _isReady = true;
      _progress = 1.0;
      _statusMessage = 'Offline Ready (${planDocs.length} plans found)';
      notifyListeners();
    } catch (e) {
      _isSyncing = false;
      _statusMessage = 'Sync failed. Retry on reconnection.';
      debugPrint('Sync Error: $e');
      notifyListeners();
    } finally {
      _syncInFlight = false;
    }
  }

  void stopSync() {
    _deferredSyncTimer?.cancel();
    _deferredSyncTimer = null;
    unawaited(_plansSubscription?.cancel());
    _plansSubscription = null;
    _syncedModelIds.clear();
    _syncedCategoryIds.clear();
    _masterDataSyncedAt = null;
    _pendingPlanDocs = const [];
    _syncInFlight = false;
    _isSyncing = false;
    _isReady = false;
    notifyListeners();
  }
}
