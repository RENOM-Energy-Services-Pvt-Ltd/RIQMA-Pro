import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/user_session_provider.dart';
import '../../services/activity_log_service.dart';
import '../../services/firestore_collection_cache.dart';
import '../../utils/canonical_schema.dart';

/// Lifecycle buckets for audit plans in `planning_data`.
enum PlanStatusBucket {
  pending,
  approved,
  completed,
  rejected,
}

/// Typed representation of a document in `planning_data`.
class PlanItem {
  /// Firestore document ID.
  final String id;

  /// Raw Firestore map.
  final Map<String, dynamic> raw;

  /// State name.
  final String state;

  /// Site name.
  final String siteName;

  /// WTG model name.
  final String turbineModel;

  /// Number of turbines planned.
  final int numberOfTurbines;

  /// Assigned auditor ID.
  final String auditorId;

  /// Assigned auditor UIDs (`auditor_uids` array).
  final List<String> auditorUids;

  /// Assigned auditor display names.
  final String auditorDisplay;

  /// Planned inspection date.
  final DateTime? plannedDate;

  /// Raw status field.
  final String rawStatus;

  /// Normalized lifecycle bucket.
  final PlanStatusBucket bucket;

  /// Rejection reason if rejected.
  final String rejectionReason;

  /// Linked audit submission document ID if completed.
  final String? linkedAuditId;

  /// Name of approver if approved.
  final String approvedByName;

  /// Creates a [PlanItem].
  const PlanItem({
    required this.id,
    required this.raw,
    required this.state,
    required this.siteName,
    required this.turbineModel,
    required this.numberOfTurbines,
    required this.auditorId,
    required this.auditorDisplay,
    required this.plannedDate,
    required this.rawStatus,
    required this.bucket,
    required this.rejectionReason,
    required this.linkedAuditId,
    required this.approvedByName,
    this.auditorUids = const <String>[],
  });

  /// Matches this plan against an auditor by `auditor_id` / `auditor_uids`
  /// first, falling back to `auditors` / `auditor_name` only when no UID
  /// identifiers are present on the plan.
  bool matchesAuditor({
    Iterable<String> auditorIds = const <String>[],
    String? auditorName,
  }) {
    final normalizedIds = auditorIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final planIds = <String>{
      if (auditorId.trim().isNotEmpty) auditorId.trim(),
      ...auditorUids.map((id) => id.trim()).where((id) => id.isNotEmpty),
    };

    if (planIds.isNotEmpty) {
      if (normalizedIds.isEmpty) return false;
      return normalizedIds.any(planIds.contains);
    }

    final targetName = (auditorName ?? '').trim().toLowerCase();
    if (targetName.isEmpty) return false;

    final rawAuditors = raw['auditors'];
    if (rawAuditors is List) {
      for (final entry in rawAuditors) {
        if (entry.toString().trim().toLowerCase() == targetName) {
          return true;
        }
      }
    }
    final singleName = (raw['auditor_name'] ?? '').toString().trim().toLowerCase();
    return singleName.isNotEmpty && singleName == targetName;
  }

  /// Constructs a [PlanItem] from a Firestore document map.
  factory PlanItem.fromMap(String id, Map<String, dynamic> data) {
    final rawAuditors = data['auditors'];
    final auditorsJoined = rawAuditors is List
        ? rawAuditors
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : '';

    final rawUids = data['auditor_uids'];
    final parsedUids = rawUids is Iterable
        ? rawUids
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : const <String>[];
    final primaryAuditorId = CanonicalSchema.readAuditorId(data);
    final resolvedAuditorId = primaryAuditorId.isNotEmpty
        ? primaryAuditorId
        : (parsedUids.isNotEmpty ? parsedUids.first : '');

    final rawCount = data['number_of_turbines'];
    final rawTurbines = data['turbines'];
    final turbineCount = rawCount is num
        ? rawCount.toInt()
        : (int.tryParse(rawCount?.toString() ?? '') ??
            ((rawTurbines is List && rawTurbines.isNotEmpty)
                ? rawTurbines.length
                : 1));

    final linked = data['linked_audit_id']?.toString().trim();

    final resolvedState = CanonicalSchema.readStateName(data);
    final resolvedSite = CanonicalSchema.readSiteName(data);
    final resolvedModel = CanonicalSchema.readTurbineModel(data);

    return PlanItem(
      id: id,
      raw: data,
      state: resolvedState,
      siteName: resolvedSite.isNotEmpty ? resolvedSite : 'Unknown Site',
      turbineModel:
          resolvedModel.isNotEmpty ? resolvedModel : 'Unknown Model',
      numberOfTurbines: turbineCount,
      auditorId: resolvedAuditorId,
      auditorUids: parsedUids,
      auditorDisplay: CanonicalSchema.firstNonEmpty([
        auditorsJoined,
        data['auditor_name'],
        'Unassigned',
      ]),
      plannedDate: CanonicalSchema.parseDate(
        data['planned_date'] ??
            data['plan_date'] ??
            data['date'] ??
            data['created_at'],
      ),
      rawStatus: (data['status'] ?? 'pending_approval').toString().trim(),
      bucket: ManagerPlanningService.classifyPlanStatus(data),
      rejectionReason: (data['rejection_reason'] ?? '').toString().trim(),
      linkedAuditId: (linked != null && linked.isNotEmpty) ? linked : null,
      approvedByName: (data['approved_by_name'] ?? '').toString().trim(),
    );
  }
}

/// Service for streaming and approving/rejecting audit plans.
class ManagerPlanningService {
  ManagerPlanningService._();

  /// Shared singleton instance.
  static final ManagerPlanningService instance = ManagerPlanningService._();

  /// Normalizes a `planning_data` status string to a [PlanStatusBucket].
  static PlanStatusBucket classifyPlanStatus(Map<String, dynamic> data) {
    final status =
        (data['status'] ?? 'pending_approval').toString().trim().toLowerCase();
    if (status == 'completed') return PlanStatusBucket.completed;
    if (status == 'approved' || status == 'planned') {
      return PlanStatusBucket.approved;
    }
    if (status == 'rejected') return PlanStatusBucket.rejected;
    return PlanStatusBucket.pending;
  }

  /// Streams all plans in `planning_data`, filtered by optional [assignedState],
  /// [assignedStateId], or auditor match ([auditorIds] / [auditorName]).
  Stream<List<PlanItem>> watchPlans({
    String? assignedState,
    String? assignedStateId,
    Iterable<String> auditorIds = const <String>[],
    String? auditorName,
  }) {
    unawaited(CanonicalSchema.preloadMasterLookups());
    final hasStateFilter =
        !UserSessionProvider.isNonTerritorialState(assignedState);
    final targetState = assignedState?.trim().toLowerCase() ?? '';
    final targetStateId = (assignedStateId ?? '').trim();
    final hasAuditorFilter =
        auditorIds.any((id) => id.trim().isNotEmpty) ||
        (auditorName != null && auditorName.trim().isNotEmpty);

    final parsedById = <String, PlanItem>{};
    var initialized = false;
    var lastLookupGen = -1;

    PlanItem? parseIfMatching(String docId, Map<String, dynamic> data) {
      if (hasStateFilter || targetStateId.isNotEmpty) {
        final docStateId = CanonicalSchema.readStateId(data);
        if (targetStateId.isNotEmpty && docStateId.isNotEmpty) {
          if (docStateId != targetStateId) return null;
        } else {
          final docState = CanonicalSchema.readStateName(data).toLowerCase();
          if (hasStateFilter &&
              docState.isNotEmpty &&
              docState != targetState) {
            return null;
          }
        }
      }
      final item = PlanItem.fromMap(docId, data);
      if (hasAuditorFilter &&
          !item.matchesAuditor(
            auditorIds: auditorIds,
            auditorName: auditorName,
          )) {
        return null;
      }
      return item;
    }

    return FirestoreCollectionCache.instance
        .watchPlanningData()
        .map((snapshot) {
      final currentLookupGen = CanonicalSchema.masterLookupsGeneration;

      if (!initialized ||
          lastLookupGen != currentLookupGen ||
          snapshot.docChanges.isEmpty) {
        parsedById.clear();
        for (final doc in snapshot.docs) {
          try {
            final item = parseIfMatching(doc.id, doc.data());
            if (item != null) parsedById[doc.id] = item;
          } catch (e) {
            debugPrint(
              'ManagerPlanningService: skipping malformed plan ${doc.id}: $e',
            );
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
              try {
                final item = parseIfMatching(docId, data);
                if (item != null) {
                  parsedById[docId] = item;
                } else {
                  parsedById.remove(docId);
                }
              } catch (e) {
                debugPrint(
                  'ManagerPlanningService: skipping malformed plan change $docId: $e',
                );
              }
            }
          }
        }
      }

      final items = parsedById.values.toList()
        ..sort((a, b) {
          if (a.plannedDate == null && b.plannedDate == null) return 0;
          if (a.plannedDate == null) return 1;
          if (b.plannedDate == null) return -1;
          return a.plannedDate!.compareTo(b.plannedDate!);
        });
      return items;
    });
  }

  /// Approves a single pending audit plan.
  Future<void> approvePlan({
    required PlanItem plan,
    required UserSession reviewer,
  }) async {
    final firestore = FirebaseFirestore.instance;
    await firestore.collection('planning_data').doc(plan.id).update({
      'status': 'approved',
      'admin_status': 'approved',
      'manager_status': 'approved',
      'approved_by': reviewer.actorId,
      'approved_by_name': reviewer.name,
      'approved_at': FieldValue.serverTimestamp(),
      'rejection_reason': '',
    });

    await ActivityLogService.instance.logActivity(
      actionType: 'PLAN_APPROVE',
      description: 'Approved audit plan for ${plan.siteName} (${plan.turbineModel})',
      metadata: <String, dynamic>{
        'planId': plan.id,
        'siteName': plan.siteName,
        'stateName': plan.state,
      },
    );

    if (plan.auditorId.isNotEmpty) {
      try {
        await firestore.collection('notifications').add({
          'recipient_id': plan.auditorId,
          'title': 'Audit Plan Approved',
          'body':
              '${reviewer.name} approved your audit plan for ${plan.siteName}.',
          'is_read': false,
          'link': plan.id,
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }

  /// Approves multiple selected pending plans atomically via [WriteBatch].
  Future<void> batchApprovePlans({
    required List<PlanItem> plans,
    required UserSession reviewer,
  }) async {
    if (plans.isEmpty) return;
    final firestore = FirebaseFirestore.instance;
    const chunkSize = 400;

    for (var i = 0; i < plans.length; i += chunkSize) {
      final end = (i + chunkSize < plans.length) ? i + chunkSize : plans.length;
      final batch = firestore.batch();
      for (var j = i; j < end; j++) {
        final ref = firestore.collection('planning_data').doc(plans[j].id);
        batch.update(ref, {
          'status': 'approved',
          'admin_status': 'approved',
          'manager_status': 'approved',
          'approved_by': reviewer.actorId,
          'approved_by_name': reviewer.name,
          'approved_at': FieldValue.serverTimestamp(),
          'rejection_reason': '',
        });
      }
      await batch.commit();
    }

    await ActivityLogService.instance.logActivity(
      actionType: 'PLAN_APPROVE',
      description: 'Batch approved ${plans.length} audit plans',
      metadata: <String, dynamic>{
        'count': plans.length,
        'planIds': plans.map((p) => p.id).toList(),
      },
    );
  }

  /// Rejects a pending plan with a mandatory reason.
  Future<void> rejectPlan({
    required PlanItem plan,
    required UserSession reviewer,
    required String reason,
  }) async {
    final firestore = FirebaseFirestore.instance;
    final trimmedReason = reason.trim();

    await firestore.collection('planning_data').doc(plan.id).update({
      'status': 'rejected',
      'admin_status': 'rejected',
      'manager_status': 'rejected',
      'rejection_reason': trimmedReason,
      'rejected_by': reviewer.actorId,
      'rejected_by_name': reviewer.name,
      'rejected_at': FieldValue.serverTimestamp(),
    });

    await ActivityLogService.instance.logActivity(
      actionType: 'PLAN_REJECT',
      description: 'Rejected audit plan for ${plan.siteName}',
      metadata: <String, dynamic>{
        'planId': plan.id,
        'siteName': plan.siteName,
        'stateName': plan.state,
        'reason': trimmedReason,
      },
    );

    if (plan.auditorId.isNotEmpty) {
      try {
        await firestore.collection('notifications').add({
          'recipient_id': plan.auditorId,
          'title': 'Audit Plan Rejected',
          'body':
              '${reviewer.name} rejected your plan for ${plan.siteName}: $trimmedReason',
          'is_read': false,
          'link': plan.id,
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }
}
