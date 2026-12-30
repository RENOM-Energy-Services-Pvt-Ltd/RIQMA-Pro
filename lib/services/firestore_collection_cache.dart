import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Deduplicated, replay-capable broadcast cache for RIQMA Pro's shared
/// Firestore collections (`audit_submissions` and `planning_data`).
///
/// Sharing a single upstream snapshot listener prevents duplicate downloads,
/// memory duplication, and UI lag across tabs and services.
///
/// Note: The `ncs` collection (~17k+ docs) is intentionally NOT cached as an
/// unfiltered full-collection stream on mobile to prevent Android JVM OOM.
class FirestoreCollectionCache {
  FirestoreCollectionCache._();

  /// Shared singleton instance.
  static final FirestoreCollectionCache instance = FirestoreCollectionCache._();

  static const Duration _idleGracePeriod = Duration(seconds: 5);

  _SharedCollectionStream? _auditSubmissions;
  _SharedCollectionStream? _planningData;

  /// Latest cached snapshot of `audit_submissions`, if received.
  QuerySnapshot<Map<String, dynamic>>? get latestAuditSubmissions =>
      _auditSubmissions?.latestSnapshot;

  /// Latest cached snapshot of `planning_data`, if received.
  QuerySnapshot<Map<String, dynamic>>? get latestPlanningData =>
      _planningData?.latestSnapshot;

  /// Broadcast stream of `audit_submissions` with immediate latest-snapshot replay.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchAuditSubmissions() {
    _auditSubmissions ??= _SharedCollectionStream(
      collectionName: 'audit_submissions',
      idleGracePeriod: _idleGracePeriod,
    );
    return _auditSubmissions!.stream;
  }

  /// Broadcast stream of `planning_data` with immediate latest-snapshot replay.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchPlanningData() {
    _planningData ??= _SharedCollectionStream(
      collectionName: 'planning_data',
      idleGracePeriod: _idleGracePeriod,
    );
    return _planningData!.stream;
  }

  /// Cancels active upstream listeners and clears all cached snapshots.
  /// Should be called on logout so stale account data never leaks.
  void reset() {
    _auditSubmissions?.dispose();
    _auditSubmissions = null;
    _planningData?.dispose();
    _planningData = null;
  }

  @visibleForTesting
  void debugClear() => reset();
}

class _SharedCollectionStream {
  _SharedCollectionStream({
    required this.collectionName,
    required this.idleGracePeriod,
  });

  final String collectionName;
  final Duration idleGracePeriod;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _upstreamSub;
  final Set<MultiStreamController<QuerySnapshot<Map<String, dynamic>>>>
      _listeners =
      <MultiStreamController<QuerySnapshot<Map<String, dynamic>>>>{};
  QuerySnapshot<Map<String, dynamic>>? _latestSnapshot;
  Object? _lastError;
  StackTrace? _lastStackTrace;
  Timer? _idleCancelTimer;

  QuerySnapshot<Map<String, dynamic>>? get latestSnapshot => _latestSnapshot;

  Stream<QuerySnapshot<Map<String, dynamic>>> get stream {
    return Stream<QuerySnapshot<Map<String, dynamic>>>.multi(
      (controller) {
        _idleCancelTimer?.cancel();
        _idleCancelTimer = null;

        _listeners.add(controller);

        final latest = _latestSnapshot;
        if (latest != null) {
          controller.add(latest);
        } else if (_lastError != null) {
          controller.addError(_lastError!, _lastStackTrace);
        }

        _ensureUpstream();

        controller.onCancel = () {
          _listeners.remove(controller);
          if (_listeners.isEmpty) {
            _idleCancelTimer?.cancel();
            _idleCancelTimer = Timer(idleGracePeriod, () {
              if (_listeners.isEmpty) {
                unawaited(_upstreamSub?.cancel());
                _upstreamSub = null;
              }
            });
          }
        };
      },
      isBroadcast: true,
    );
  }

  void _ensureUpstream() {
    if (_upstreamSub != null) return;
    _upstreamSub = FirebaseFirestore.instance
        .collection(collectionName)
        .snapshots()
        .listen(
      (snapshot) {
        _latestSnapshot = snapshot;
        _lastError = null;
        _lastStackTrace = null;
        for (final listener in List.of(_listeners)) {
          if (!listener.isClosed) {
            try {
              listener.add(snapshot);
            } catch (e) {
              debugPrint(
                'FirestoreCollectionCache($collectionName): listener dispatch error: $e',
              );
            }
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _lastError = error;
        _lastStackTrace = stackTrace;
        for (final listener in List.of(_listeners)) {
          if (!listener.isClosed) {
            try {
              listener.addError(error, stackTrace);
            } catch (e) {
              debugPrint(
                'FirestoreCollectionCache($collectionName): listener error dispatch failed: $e',
              );
            }
          }
        }
      },
    );
  }

  void dispose() {
    _idleCancelTimer?.cancel();
    _idleCancelTimer = null;
    unawaited(_upstreamSub?.cancel());
    _upstreamSub = null;
    _latestSnapshot = null;
    _lastError = null;
    _lastStackTrace = null;
    for (final listener in List.of(_listeners)) {
      if (!listener.isClosed) {
        unawaited(listener.close());
      }
    }
    _listeners.clear();
  }
}
