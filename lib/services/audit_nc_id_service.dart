import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/audit_storage_path_helper.dart';
import '../utils/canonical_schema.dart';

/// Snapshot of master catalog rankings used to produce deterministic,
/// conflict-free NC Unique IDs ordered strictly by:
/// `Reference master order -> Main Category master sort_order -> Master Task ordinal`.
class MasterOrderingCatalog {
  MasterOrderingCatalog({
    required this.refRankById,
    required this.refRankByNameLower,
    required this.mainCatRankById,
    required this.mainCatRankByNameLower,
    required this.taskSeqByTaskId,
    required this.mainCatRankByTaskId,
    required this.maxRefRank,
    required this.maxMainCatRank,
  });

  final Map<String, int> refRankById;
  final Map<String, int> refRankByNameLower;
  final Map<String, int> mainCatRankById;
  final Map<String, int> mainCatRankByNameLower;
  final Map<String, int> taskSeqByTaskId;
  final Map<String, int> mainCatRankByTaskId;
  final int maxRefRank;
  final int maxMainCatRank;

  factory MasterOrderingCatalog.empty() => MasterOrderingCatalog(
        refRankById: const <String, int>{},
        refRankByNameLower: const <String, int>{},
        mainCatRankById: const <String, int>{},
        mainCatRankByNameLower: const <String, int>{},
        taskSeqByTaskId: const <String, int>{},
        mainCatRankByTaskId: const <String, int>{},
        maxRefRank: 0,
        maxMainCatRank: 0,
      );

  int get unassignedRefRank => math.max(99, maxRefRank + 1);
  int get unassignedMainCatRank => math.max(99, maxMainCatRank + 1);

  static int _parseSortInt(dynamic orderVal, [dynamic codeVal]) {
    if (orderVal is int) return orderVal;
    if (orderVal is num) return orderVal.toInt();
    if (orderVal is String) {
      final parsed = int.tryParse(orderVal.trim());
      if (parsed != null) return parsed;
    }
    if (codeVal != null) {
      final raw = codeVal.toString().trim();
      final exact = int.tryParse(raw);
      if (exact != null) return exact;
      final match = RegExp(r'\d+').firstMatch(raw);
      if (match != null) {
        final digits = int.tryParse(match.group(0)!);
        if (digits != null) return digits;
      }
    }
    return 999999;
  }

  static String? _extractDocId(dynamic val) {
    if (val is DocumentReference) return val.id;
    if (val is String && val.trim().isNotEmpty) {
      final trimmed = val.trim();
      if (trimmed.contains('/')) return trimmed.split('/').last;
      return trimmed;
    }
    return null;
  }

  static MasterOrderingCatalog buildFromRawLists({
    required List<Map<String, dynamic>> references,
    required List<Map<String, dynamic>> mainCategories,
    required List<Map<String, dynamic>> subCategories,
    required List<Map<String, dynamic>> tasks,
  }) {
    final sortedRefs = references
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) {
        final oa = _parseSortInt(a['order'], a['code']);
        final ob = _parseSortInt(b['order'], b['code']);
        if (oa != ob) return oa.compareTo(ob);
        final na = (a['name'] ?? '').toString().trim().toLowerCase();
        final nb = (b['name'] ?? '').toString().trim().toLowerCase();
        final nc = na.compareTo(nb);
        if (nc != 0) return nc;
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });

    final refRankById = <String, int>{};
    final refRankByNameLower = <String, int>{};
    for (var i = 0; i < sortedRefs.length; i++) {
      final rank = i + 1;
      final id = (sortedRefs[i]['id'] ?? '').toString().trim();
      final nameLower =
          (sortedRefs[i]['name'] ?? '').toString().trim().toLowerCase();
      if (id.isNotEmpty) refRankById[id] = rank;
      if (nameLower.isNotEmpty) {
        refRankByNameLower.putIfAbsent(nameLower, () => rank);
      }
    }

    final sortedCats = mainCategories
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) {
        final sa = _parseSortInt(a['sort_order'] ?? a['order']);
        final sb = _parseSortInt(b['sort_order'] ?? b['order']);
        if (sa != sb) return sa.compareTo(sb);
        final na = (a['name'] ?? '').toString().trim().toLowerCase();
        final nb = (b['name'] ?? '').toString().trim().toLowerCase();
        final nc = na.compareTo(nb);
        if (nc != 0) return nc;
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });

    final mainCatRankById = <String, int>{};
    final mainCatRankByNameLower = <String, int>{};
    for (var i = 0; i < sortedCats.length; i++) {
      final rank = i + 1;
      final id = (sortedCats[i]['id'] ?? '').toString().trim();
      final nameLower =
          (sortedCats[i]['name'] ?? '').toString().trim().toLowerCase();
      if (id.isNotEmpty) mainCatRankById[id] = rank;
      if (nameLower.isNotEmpty) {
        mainCatRankByNameLower.putIfAbsent(nameLower, () => rank);
      }
    }

    final sortedSubs = subCategories
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) {
        final sa = _parseSortInt(a['sort_order'] ?? a['order']);
        final sb = _parseSortInt(b['sort_order'] ?? b['order']);
        if (sa != sb) return sa.compareTo(sb);
        final na = (a['name'] ?? '').toString().trim().toLowerCase();
        final nb = (b['name'] ?? '').toString().trim().toLowerCase();
        final nc = na.compareTo(nb);
        if (nc != 0) return nc;
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });

    final subRankById = <String, int>{};
    final subIdToMainCatId = <String, String>{};
    for (var i = 0; i < sortedSubs.length; i++) {
      final sub = sortedSubs[i];
      final id = (sub['id'] ?? '').toString().trim();
      if (id.isNotEmpty) {
        subRankById[id] = i + 1;
        final mainCatId = _extractDocId(
          sub['main_categories_ref'] ?? sub['main_category_id'],
        );
        if (mainCatId != null && mainCatId.isNotEmpty) {
          subIdToMainCatId[id] = mainCatId;
        }
      }
    }

    final tasksByMainCat = <String, List<Map<String, dynamic>>>{};
    for (final rawTask in tasks) {
      final task = Map<String, dynamic>.from(rawTask);
      final subId = _extractDocId(
        task['sub_categories_ref'] ?? task['sub_category_id'],
      );
      final directMainId = _extractDocId(
        task['main_categories_ref'] ?? task['main_category_id'],
      );
      final mainId = directMainId ??
          (subId != null ? subIdToMainCatId[subId] : null) ??
          '_global';
      task['_resolved_sub_rank'] =
          subId != null ? (subRankById[subId] ?? 999999) : 999999;
      task['_resolved_main_id'] = mainId;
      tasksByMainCat.putIfAbsent(mainId, () => <Map<String, dynamic>>[]).add(task);
    }

    final taskSeqByTaskId = <String, int>{};
    final mainCatRankByTaskId = <String, int>{};

    for (final entry in tasksByMainCat.entries) {
      final list = entry.value;
      list.sort((a, b) {
        final subA = a['_resolved_sub_rank'] as int;
        final subB = b['_resolved_sub_rank'] as int;
        if (subA != subB) return subA.compareTo(subB);
        final sa = _parseSortInt(a['sort_order'] ?? a['order']);
        final sb = _parseSortInt(b['sort_order'] ?? b['order']);
        if (sa != sb) return sa.compareTo(sb);
        final ta = (a['task'] ?? a['checkpoint'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final tb = (b['task'] ?? b['checkpoint'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final tc = ta.compareTo(tb);
        if (tc != 0) return tc;
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });

      final mainRank = mainCatRankById[entry.key];
      for (var i = 0; i < list.length; i++) {
        final taskId = (list[i]['id'] ?? '').toString().trim();
        if (taskId.isEmpty) continue;
        taskSeqByTaskId[taskId] = i + 1;
        if (mainRank != null) {
          mainCatRankByTaskId[taskId] = mainRank;
        }
      }
    }

    return MasterOrderingCatalog(
      refRankById: refRankById,
      refRankByNameLower: refRankByNameLower,
      mainCatRankById: mainCatRankById,
      mainCatRankByNameLower: mainCatRankByNameLower,
      taskSeqByTaskId: taskSeqByTaskId,
      mainCatRankByTaskId: mainCatRankByTaskId,
      maxRefRank: sortedRefs.length,
      maxMainCatRank: sortedCats.length,
    );
  }

  static Future<MasterOrderingCatalog> loadFromFirestore({
    required FirebaseFirestore firestore,
    DocumentReference? turbineModelRef,
    String? turbineModelId,
  }) async {
    Future<QuerySnapshot<Map<String, dynamic>>> fetchCol(
      Query<Map<String, dynamic>> query,
    ) async {
      try {
        return await query.get();
      } catch (_) {
        return await query.get(const GetOptions(source: Source.cache));
      }
    }

    DocumentReference? effectiveModelRef = turbineModelRef;
    if (effectiveModelRef == null &&
        turbineModelId != null &&
        turbineModelId.trim().isNotEmpty) {
      effectiveModelRef = firestore
          .collection('turbinemodel')
          .doc(turbineModelId.trim());
    }

    final refsFuture = fetchCol(firestore.collection('references'));
    final catsFuture = effectiveModelRef != null
        ? fetchCol(
            firestore
                .collection('main_categories')
                .where('turbinemodel_ref', isEqualTo: effectiveModelRef),
          )
        : fetchCol(firestore.collection('main_categories'));
    final subsFuture = fetchCol(firestore.collection('sub_categories'));
    final tasksFuture = fetchCol(firestore.collection('tasks'));

    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      refsFuture,
      catsFuture,
      subsFuture,
      tasksFuture,
    ]);

    var catDocs = results[1].docs;
    if (catDocs.isEmpty && effectiveModelRef != null) {
      catDocs = (await fetchCol(firestore.collection('main_categories'))).docs;
    }

    List<Map<String, dynamic>> toList(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    ) =>
        docs.map((d) => <String, dynamic>{'id': d.id, ...d.data()}).toList();

    return buildFromRawLists(
      references: toList(results[0].docs),
      mainCategories: toList(catDocs),
      subCategories: toList(results[2].docs),
      tasks: toList(results[3].docs),
    );
  }
}

/// Allocates Audit Unique IDs (`AUD-<Turbine>-<MMYY>-<Seq>`) and deterministic,
/// conflict-free NC Unique IDs (`NC-<Turbine>-<MMYY>-<Seq>-Rxx-Myy-Tzzz`) for
/// `Not OK` checkpoints only.
class AuditNcIdService {
  AuditNcIdService({FirebaseFirestore? firestore}) : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  static final RegExp _ncIdPattern = RegExp(
    r'^NC-([^-]+)-(\d{4})-(\d+)-R(\d+)-M(\d+)-T(\d+)(?:-D(\d+))?$',
  );

  static String buildPeriodKey(String turbineName, DateTime auditDate) {
    final code = AuditStoragePathHelper.sanitizeCodeToken(
      turbineName,
      fallback: 'WTG',
    );
    final mmYy = AuditStoragePathHelper.formatMmYy(auditDate);
    return '${code}_$mmYy';
  }

  static String buildAuditUniqueId({
    required String turbineName,
    required DateTime auditDate,
    required int auditSeq,
  }) {
    final code = AuditStoragePathHelper.sanitizeCodeToken(
      turbineName,
      fallback: 'WTG',
    );
    final mmYy = AuditStoragePathHelper.formatMmYy(auditDate);
    final seqStr = auditSeq.toString().padLeft(2, '0');
    return 'AUD-$code-$mmYy-$seqStr';
  }

  /// Idempotently allocates `(auditSeq, auditUniqueId, periodKey)` for an audit
  /// using `audit_counters/<PeriodKey>` keyed by `submissionId`.
  Future<({int auditSeq, String auditUniqueId, String periodKey})>
      allocateAuditIdentity({
    required String submissionId,
    required String turbineName,
    required DateTime auditDate,
    int? existingAuditSeq,
  }) async {
    final periodKey = buildPeriodKey(turbineName, auditDate);
    if (existingAuditSeq != null && existingAuditSeq > 0) {
      return (
        auditSeq: existingAuditSeq,
        auditUniqueId: buildAuditUniqueId(
          turbineName: turbineName,
          auditDate: auditDate,
          auditSeq: existingAuditSeq,
        ),
        periodKey: periodKey,
      );
    }

    final db = _firestore ?? FirebaseFirestore.instance;
    final cleanSubId = submissionId.trim().isNotEmpty
        ? submissionId.trim()
        : 'sub_${DateTime.now().millisecondsSinceEpoch}';
    final counterRef = db.collection('audit_counters').doc(periodKey);

    try {
      final seq = await db.runTransaction<int>((tx) async {
        final snap = await tx.get(counterRef);
        final data = snap.data();
        final rawIssued = data?['issued_submissions'];
        if (rawIssued is Map && rawIssued[cleanSubId] is int) {
          return rawIssued[cleanSubId] as int;
        }
        if (rawIssued is Map && rawIssued[cleanSubId] is num) {
          return (rawIssued[cleanSubId] as num).toInt();
        }
        final currentSeq = (data?['seq'] is num) ? (data!['seq'] as num).toInt() : 0;
        final nextSeq = currentSeq + 1;
        final updatedIssued = <String, dynamic>{
          if (rawIssued is Map)
            ...rawIssued.map((k, v) => MapEntry(k.toString(), v)),
          cleanSubId: nextSeq,
        };
        tx.set(
          counterRef,
          <String, dynamic>{
            'period_key': periodKey,
            'seq': nextSeq,
            'issued_submissions': updatedIssued,
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
        return nextSeq;
      });

      return (
        auditSeq: seq,
        auditUniqueId: buildAuditUniqueId(
          turbineName: turbineName,
          auditDate: auditDate,
          auditSeq: seq,
        ),
        periodKey: periodKey,
      );
    } catch (_) {
      var maxSeq = 0;
      try {
        final q = await db
            .collection('audit_submissions')
            .where('audit_period_key', isEqualTo: periodKey)
            .get();
        for (final doc in q.docs) {
          final d = doc.data();
          if (d['submission_id']?.toString() == cleanSubId &&
              d['audit_seq'] is num) {
            final existing = (d['audit_seq'] as num).toInt();
            return (
              auditSeq: existing,
              auditUniqueId: buildAuditUniqueId(
                turbineName: turbineName,
                auditDate: auditDate,
                auditSeq: existing,
              ),
              periodKey: periodKey,
            );
          }
          if (d['audit_seq'] is num) {
            maxSeq = math.max(maxSeq, (d['audit_seq'] as num).toInt());
          }
        }
        if (maxSeq == 0 && q.docs.isNotEmpty) {
          maxSeq = q.docs.length;
        }
      } catch (_) {}
      final fallbackSeq = maxSeq + 1;
      return (
        auditSeq: fallbackSeq,
        auditUniqueId: buildAuditUniqueId(
          turbineName: turbineName,
          auditDate: auditDate,
          auditSeq: fallbackSeq,
        ),
        periodKey: periodKey,
      );
    }
  }

  /// Generates / refreshes `nc_unique_id` & `nc_sort_key` strictly on `Not OK`
  /// tasks inside [auditDataMap], clearing NC IDs on all `OK`/`NA` tasks.
  static Map<String, dynamic> assignAndSyncNcUniqueIds({
    required Map<String, dynamic> auditDataMap,
    required String turbineName,
    required DateTime auditDate,
    required int auditSeq,
    required MasterOrderingCatalog catalog,
  }) {
    final turbineCode = AuditStoragePathHelper.sanitizeCodeToken(
      turbineName,
      fallback: 'WTG',
    );
    final mmYy = AuditStoragePathHelper.formatMmYy(auditDate);
    final seqStr = auditSeq.toString().padLeft(2, '0');

    final updated = <String, dynamic>{};
    final usedCustomByBucket = <String, Set<int>>{};
    final ncKeysToProcess = <String>[];

    final sortedKeys = auditDataMap.keys.toList()..sort();
    for (final key in sortedKeys) {
      final rawVal = auditDataMap[key];
      if (rawVal is! Map) {
        updated[key] = rawVal;
        continue;
      }
      final task = Map<String, dynamic>.from(rawVal);
      if (!CanonicalSchema.isGenuineNcTask(task)) {
        task.remove(CanonicalSchema.ncUniqueId);
        task.remove(CanonicalSchema.ncSortKey);
        task.remove('ref_order');
        task.remove('main_cat_order');
        task.remove('task_seq');
        updated[key] = task;
        continue;
      }
      ncKeysToProcess.add(key);
      updated[key] = task;
    }

    int resolveRefRank(Map<String, dynamic> task) {
      final refId = (task['reference_id'] ?? task['ref_id'] ?? '')
          .toString()
          .trim();
      if (refId.isNotEmpty && catalog.refRankById.containsKey(refId)) {
        return catalog.refRankById[refId]!;
      }
      final refNameLower =
          CanonicalSchema.readReferenceName(task).trim().toLowerCase();
      if (refNameLower.isNotEmpty &&
          catalog.refRankByNameLower.containsKey(refNameLower)) {
        return catalog.refRankByNameLower[refNameLower]!;
      }
      final existing = task['ref_order'];
      if (existing is num && existing.toInt() > 0 && catalog.maxRefRank == 0) {
        return existing.toInt();
      }
      return catalog.unassignedRefRank;
    }

    int resolveMainCatRank(String taskKey, Map<String, dynamic> task) {
      final catId = (task['main_category_id'] ?? '').toString().trim();
      if (catId.isNotEmpty && catalog.mainCatRankById.containsKey(catId)) {
        return catalog.mainCatRankById[catId]!;
      }
      if (catalog.mainCatRankByTaskId.containsKey(taskKey)) {
        return catalog.mainCatRankByTaskId[taskKey]!;
      }
      final catNameLower =
          CanonicalSchema.readCategory(task).trim().toLowerCase();
      if (catNameLower.isNotEmpty &&
          catalog.mainCatRankByNameLower.containsKey(catNameLower)) {
        return catalog.mainCatRankByNameLower[catNameLower]!;
      }
      final existing = task['main_cat_order'];
      if (existing is num && existing.toInt() > 0 && catalog.maxMainCatRank == 0) {
        return existing.toInt();
      }
      return catalog.unassignedMainCatRank;
    }

    final preAssignedCustomSeq = <String, int>{};
    for (final key in ncKeysToProcess) {
      if (catalog.taskSeqByTaskId.containsKey(key)) continue;
      final task = updated[key] as Map<String, dynamic>;
      final refRank = resolveRefRank(task);
      final mainCatRank = resolveMainCatRank(key, task);
      final bucket = '${refRank}_$mainCatRank';
      final existingSeq = task['task_seq'];
      if (existingSeq is num && existingSeq.toInt() >= 901) {
        final s = existingSeq.toInt();
        final set = usedCustomByBucket.putIfAbsent(bucket, () => <int>{});
        if (!set.contains(s)) {
          set.add(s);
          preAssignedCustomSeq[key] = s;
        }
      }
    }

    final usedIds = <String>{};
    final rankedList = <({String key, int refRank, int mainCatRank, int taskSeq})>[];
    for (final key in ncKeysToProcess) {
      final task = updated[key] as Map<String, dynamic>;
      final refRank = resolveRefRank(task);
      final mainCatRank = resolveMainCatRank(key, task);
      int taskSeq;
      if (catalog.taskSeqByTaskId.containsKey(key)) {
        taskSeq = catalog.taskSeqByTaskId[key]!;
      } else if (preAssignedCustomSeq.containsKey(key)) {
        taskSeq = preAssignedCustomSeq[key]!;
      } else {
        final bucket = '${refRank}_$mainCatRank';
        final set = usedCustomByBucket.putIfAbsent(bucket, () => <int>{});
        var candidate = 901;
        while (set.contains(candidate)) {
          candidate++;
        }
        set.add(candidate);
        taskSeq = candidate;
      }
      rankedList.add((
        key: key,
        refRank: refRank,
        mainCatRank: mainCatRank,
        taskSeq: taskSeq,
      ));
    }

    rankedList.sort((a, b) {
      final rc = a.refRank.compareTo(b.refRank);
      if (rc != 0) return rc;
      final mc = a.mainCatRank.compareTo(b.mainCatRank);
      if (mc != 0) return mc;
      final tc = a.taskSeq.compareTo(b.taskSeq);
      if (tc != 0) return tc;
      return a.key.compareTo(b.key);
    });

    for (final entry in rankedList) {
      final task = updated[entry.key] as Map<String, dynamic>;
      final rStr = entry.refRank.toString().padLeft(2, '0');
      final mStr = entry.mainCatRank.toString().padLeft(2, '0');
      final tStr = entry.taskSeq.toString().padLeft(3, '0');

      var candidateId = 'NC-$turbineCode-$mmYy-$seqStr-R$rStr-M$mStr-T$tStr';
      if (usedIds.contains(candidateId)) {
        var dup = 2;
        while (usedIds.contains('$candidateId-D$dup')) {
          dup++;
        }
        candidateId = '$candidateId-D$dup';
      }
      usedIds.add(candidateId);

      final sortKey =
          '${auditSeq.toString().padLeft(4, '0')}-${entry.refRank.toString().padLeft(4, '0')}-${entry.mainCatRank.toString().padLeft(4, '0')}-${entry.taskSeq.toString().padLeft(4, '0')}-${entry.key}';

      task[CanonicalSchema.ncUniqueId] = candidateId;
      task[CanonicalSchema.ncSortKey] = sortKey;
      task['ref_order'] = entry.refRank;
      task['main_cat_order'] = entry.mainCatRank;
      task['task_seq'] = entry.taskSeq;
    }

    return updated;
  }

  static int compareNcIdsForAudit(String? a, String? b) {
    final sa = (a ?? '').trim();
    final sb = (b ?? '').trim();
    if (sa.isEmpty && sb.isEmpty) return 0;
    if (sa.isEmpty) return 1;
    if (sb.isEmpty) return -1;

    final ma = _ncIdPattern.firstMatch(sa);
    final mb = _ncIdPattern.firstMatch(sb);
    if (ma == null || mb == null) return sa.compareTo(sb);

    final refA = int.parse(ma.group(4)!);
    final refB = int.parse(mb.group(4)!);
    if (refA != refB) return refA.compareTo(refB);

    final catA = int.parse(ma.group(5)!);
    final catB = int.parse(mb.group(5)!);
    if (catA != catB) return catA.compareTo(catB);

    final taskA = int.parse(ma.group(6)!);
    final taskB = int.parse(mb.group(6)!);
    if (taskA != taskB) return taskA.compareTo(taskB);

    final dupA = int.tryParse(ma.group(7) ?? '1') ?? 1;
    final dupB = int.tryParse(mb.group(7) ?? '1') ?? 1;
    if (dupA != dupB) return dupA.compareTo(dupB);

    return sa.compareTo(sb);
  }

  static int compareNcIdsGlobal(String? a, String? b) {
    final sa = (a ?? '').trim();
    final sb = (b ?? '').trim();
    if (sa.isEmpty && sb.isEmpty) return 0;
    if (sa.isEmpty) return 1;
    if (sb.isEmpty) return -1;

    final ma = _ncIdPattern.firstMatch(sa);
    final mb = _ncIdPattern.firstMatch(sb);
    if (ma == null || mb == null) return sa.compareTo(sb);

    final turbCmp = ma.group(1)!.compareTo(mb.group(1)!);
    if (turbCmp != 0) return turbCmp;

    final mmYyA = ma.group(2)!;
    final mmYyB = mb.group(2)!;
    final yyMmA = '${mmYyA.substring(2)}${mmYyA.substring(0, 2)}';
    final yyMmB = '${mmYyB.substring(2)}${mmYyB.substring(0, 2)}';
    final dateCmp = yyMmA.compareTo(yyMmB);
    if (dateCmp != 0) return dateCmp;

    final seqA = int.parse(ma.group(3)!);
    final seqB = int.parse(mb.group(3)!);
    if (seqA != seqB) return seqA.compareTo(seqB);

    return compareNcIdsForAudit(sa, sb);
  }
}
