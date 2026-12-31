import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../utils/canonical_schema.dart';

/// A single piecewise linear anchor `(penalty, score)` on the SQA rating curve.
class MisScoreCurveBreakpoint {
  final int penalty;
  final double score;

  const MisScoreCurveBreakpoint({
    required this.penalty,
    required this.score,
  });

  factory MisScoreCurveBreakpoint.fromMap(Map<dynamic, dynamic> raw) {
    final p = raw['penalty'] is num
        ? (raw['penalty'] as num).toInt()
        : (int.tryParse((raw['penalty'] ?? '0').toString()) ?? 0);
    final s = raw['score'] is num
        ? (raw['score'] as num).toDouble()
        : (double.tryParse((raw['score'] ?? '0').toString()) ?? 0.0);
    return MisScoreCurveBreakpoint(
      penalty: p < 0 ? 0 : p,
      score: s.clamp(0.0, 100.0),
    );
  }
}

/// Dynamic SQA scoring configuration loaded from `app_config/sqa_scoring_config`
/// with clean offline fallback to official defaults.
class MisScoringConfig {
  final int cfWeight;
  final int mcfWeight;
  final int aobsWeight;
  final bool groupByReference;
  final double complianceDenominator;
  final double maxScore;
  final double minScore;
  final List<String> workmanshipCategories;
  final List<MisScoreCurveBreakpoint> curveBreakpoints;

  const MisScoringConfig({
    this.cfWeight = 3,
    this.mcfWeight = 2,
    this.aobsWeight = 1,
    this.groupByReference = true,
    this.complianceDenominator = 75.0,
    this.maxScore = 15.0,
    this.minScore = 0.1,
    this.workmanshipCategories = const <String>[
      'Service',
      'Quality of Workmanship',
    ],
    this.curveBreakpoints = officialDefaultCurve,
  });

  static const List<MisScoreCurveBreakpoint> officialDefaultCurve =
      <MisScoreCurveBreakpoint>[
    MisScoreCurveBreakpoint(penalty: 0, score: 15.0),
    MisScoreCurveBreakpoint(penalty: 20, score: 5.0),
    MisScoreCurveBreakpoint(penalty: 21, score: 4.8),
    MisScoreCurveBreakpoint(penalty: 22, score: 4.5),
    MisScoreCurveBreakpoint(penalty: 23, score: 4.4),
    MisScoreCurveBreakpoint(penalty: 66, score: 0.1),
  ];

  factory MisScoringConfig.officialDefault() => const MisScoringConfig();

  factory MisScoringConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) {
      return MisScoringConfig.officialDefault();
    }

    int readInt(String key, int fallback, {int min = 0, int max = 50}) {
      final raw = data[key];
      final v = raw is num
          ? raw.toInt()
          : (int.tryParse(raw?.toString() ?? '') ?? fallback);
      return v.clamp(min, max);
    }

    double readDouble(
      String key,
      double fallback, {
      double min = 0.0,
      double max = 1000.0,
    }) {
      final raw = data[key];
      final v = raw is num
          ? raw.toDouble()
          : (double.tryParse(raw?.toString() ?? '') ?? fallback);
      return v.clamp(min, max);
    }

    final rawCategories = data['workmanship_categories'];
    final categories = rawCategories is List
        ? rawCategories
            .map((dynamic e) => e.toString().trim())
            .where((String e) => e.isNotEmpty)
            .toList()
        : const <String>['Service', 'Quality of Workmanship'];

    final rawCurve = data['curve_breakpoints'];
    final breakpoints = <MisScoreCurveBreakpoint>[];
    if (rawCurve is List) {
      for (final item in rawCurve) {
        if (item is Map) {
          breakpoints.add(MisScoreCurveBreakpoint.fromMap(item));
        }
      }
    }

    return MisScoringConfig(
      cfWeight: readInt('cf_weight', 3),
      mcfWeight: readInt('mcf_weight', 2),
      aobsWeight: readInt('aobs_weight', 1),
      groupByReference:
          data['group_by_reference'] is! bool || data['group_by_reference'] as bool,
      complianceDenominator:
          readDouble('compliance_denominator', 75.0, min: 1.0, max: 1000.0),
      maxScore: readDouble('max_score', 15.0, min: 1.0, max: 100.0),
      minScore: readDouble('min_score', 0.1, min: 0.0, max: 50.0),
      workmanshipCategories: categories,
      curveBreakpoints:
          breakpoints.isEmpty ? officialDefaultCurve : breakpoints,
    );
  }

  List<MisScoreCurveBreakpoint> get sortedBreakpoints {
    final copy = List<MisScoreCurveBreakpoint>.from(
      curveBreakpoints.isEmpty ? officialDefaultCurve : curveBreakpoints,
    )..sort((a, b) => a.penalty.compareTo(b.penalty));

    final dedup = <int, MisScoreCurveBreakpoint>{};
    for (final pt in copy) {
      dedup[pt.penalty] = pt;
    }
    return dedup.values.toList()..sort((a, b) => a.penalty.compareTo(b.penalty));
  }

  int weightForSeverity(String normalizedSeverity) {
    switch (normalizedSeverity) {
      case 'CF':
        return cfWeight < 0 ? 0 : cfWeight;
      case 'MCF':
        return mcfWeight < 0 ? 0 : mcfWeight;
      case 'Aobs':
        return aobsWeight < 0 ? 0 : aobsWeight;
      default:
        return 0;
    }
  }

  bool isWorkmanCategory(
    String? ncCategory,
    Map<String, bool> workmanPenaltyMap, {
    String? ncCategoryId,
  }) {
    bool? lookupMap(String rawKey) {
      final key = rawKey.trim();
      if (key.isEmpty) return null;
      if (workmanPenaltyMap.containsKey(key)) {
        return workmanPenaltyMap[key];
      }
      final lower = key.toLowerCase();
      for (final entry in workmanPenaltyMap.entries) {
        if (entry.key.trim().toLowerCase() == lower) {
          return entry.value;
        }
      }
      return null;
    }

    final trimmedId = (ncCategoryId ?? '').trim();
    final idMatch = lookupMap(trimmedId);
    if (idMatch != null) return idMatch;

    final trimmedName = (ncCategory ?? '').trim();
    final nameMatch = lookupMap(trimmedName);
    if (nameMatch != null) return nameMatch;

    if (trimmedId.isNotEmpty) {
      final lowerId = trimmedId.toLowerCase();
      if (workmanshipCategories.any((c) => c.trim().toLowerCase() == lowerId)) {
        return true;
      }
    }

    if (trimmedName.isNotEmpty) {
      final lowerName = trimmedName.toLowerCase();
      return workmanshipCategories
          .any((c) => c.trim().toLowerCase() == lowerName);
    }

    return false;
  }

  double calculateAssessmentScore(int penaltyPoints) {
    final points = sortedBreakpoints;
    if (points.isEmpty) return minScore;
    if (penaltyPoints <= points.first.penalty) {
      return double.parse(
        points.first.score.clamp(minScore, maxScore).toStringAsFixed(1),
      );
    }
    if (penaltyPoints >= points.last.penalty) {
      return double.parse(
        points.last.score.clamp(minScore, maxScore).toStringAsFixed(1),
      );
    }

    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      if (penaltyPoints >= a.penalty && penaltyPoints <= b.penalty) {
        if (b.penalty == a.penalty) {
          return double.parse(
            b.score.clamp(minScore, maxScore).toStringAsFixed(1),
          );
        }
        final ratio = (penaltyPoints - a.penalty) / (b.penalty - a.penalty);
        final raw = a.score + ((b.score - a.score) * ratio);
        return double.parse(raw.clamp(minScore, maxScore).toStringAsFixed(1));
      }
    }

    return minScore;
  }

  double calculateCompliancePercentage(int totalPenalty) {
    final denom = complianceDenominator <= 0 ? 75.0 : complianceDenominator;
    final pct = (100.0 - (totalPenalty * 100.0 / denom)).clamp(0.0, 100.0);
    return double.parse(pct.toStringAsFixed(2));
  }
}

/// Calculated quality scores and NC counts for a single audit submission.
class AuditScoreSummary {
  /// Overall 15-point score (0.1 - 15.0).
  final double overallScore;

  /// Workman-only 15-point score (0.1 - 15.0).
  final double workmanScore;

  /// Overall compliance percentage (0.0 - 100.0).
  final double overallCompliance;

  /// Workman compliance percentage (0.0 - 100.0).
  final double workmanCompliance;

  /// Total weighted overall penalty points after reference anti-inflation.
  final int totalOverallPenalty;

  /// Total weighted workman penalty points after reference anti-inflation.
  final int totalWorkmanPenalty;

  /// Number of Critical Findings (CF).
  final int cfCount;

  /// Number of Moderate Critical Findings (MCF).
  final int mcfCount;

  /// Number of Aobs findings.
  final int aobsCount;

  /// Number of open NCs (Not OK and not closed during audit).
  final int openNcCount;

  /// Number of NCs closed on the spot during the audit.
  final int onSpotClosedCount;

  /// Number of OK tasks.
  final int okCount;

  /// Number of N/A tasks.
  final int naCount;

  /// Total tasks in `audit_data`.
  final int totalTasks;

  /// Creates an [AuditScoreSummary].
  const AuditScoreSummary({
    required this.overallScore,
    required this.workmanScore,
    required this.overallCompliance,
    required this.workmanCompliance,
    required this.totalOverallPenalty,
    required this.totalWorkmanPenalty,
    required this.cfCount,
    required this.mcfCount,
    required this.aobsCount,
    required this.openNcCount,
    required this.onSpotClosedCount,
    required this.okCount,
    required this.naCount,
    required this.totalTasks,
  });

  /// Total NC count (`CF + MCF + Aobs` or all Not OK items).
  int get totalNcCount => openNcCount + onSpotClosedCount;
}

/// Computes 15-point assessment scores and synchronizes approved audits
/// into the flattened `SQA RIQMA MIS` Firestore collection (parity with `riqma-webapp`).
class ManagerMisSyncService {
  ManagerMisSyncService._();

  /// Shared singleton instance.
  static final ManagerMisSyncService instance = ManagerMisSyncService._();

  static const int _maxBatchOps = 400;
  static const Duration _scoringConfigCacheTtl = Duration(minutes: 5);

  MisScoringConfig? _cachedScoringConfig;
  DateTime? _scoringConfigFetchedAt;
  Future<MisScoringConfig>? _scoringConfigInFlight;
  Map<String, bool>? _cachedWorkmanPenaltyMap;
  DateTime? _workmanPenaltyFetchedAt;
  Future<Map<String, bool>>? _workmanPenaltyInFlight;
  int _scoringCacheGeneration = 0;

  /// Latest cached [MisScoringConfig], falling back to official defaults.
  MisScoringConfig get cachedScoringConfig =>
      _cachedScoringConfig ?? MisScoringConfig.officialDefault();

  /// Latest cached NC-category workman penalty map (empty until loaded).
  Map<String, bool> get cachedWorkmanPenaltyMap =>
      _cachedWorkmanPenaltyMap ?? const <String, bool>{};

  /// Incremented whenever the cached scoring config or workman map refreshes.
  int get scoringCacheGeneration => _scoringCacheGeneration;

  /// Clears cached scoring config and workman penalty map (intended for tests).
  void resetCachesForTesting() {
    _cachedScoringConfig = null;
    _scoringConfigFetchedAt = null;
    _scoringConfigInFlight = null;
    _cachedWorkmanPenaltyMap = null;
    _workmanPenaltyFetchedAt = null;
    _workmanPenaltyInFlight = null;
    _scoringCacheGeneration = 0;
  }

  /// Loads `app_config/sqa_scoring_config` with a 5-minute cache and clean
  /// offline fallback to official defaults.
  Future<MisScoringConfig> loadScoringConfig({
    bool forceRefresh = false,
    FirebaseFirestore? firestore,
  }) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedScoringConfig != null &&
        _scoringConfigFetchedAt != null &&
        now.difference(_scoringConfigFetchedAt!) < _scoringConfigCacheTtl) {
      return _cachedScoringConfig!;
    }
    if (!forceRefresh && _scoringConfigInFlight != null) {
      return _scoringConfigInFlight!;
    }

    final db = firestore ?? FirebaseFirestore.instance;
    final future = () async {
      try {
        final doc = await db
            .collection('app_config')
            .doc('sqa_scoring_config')
            .get()
            .timeout(const Duration(seconds: 6));
        final cfg = MisScoringConfig.fromMap(doc.data());
        _cachedScoringConfig = cfg;
        _scoringConfigFetchedAt = DateTime.now();
        _scoringCacheGeneration++;
        return cfg;
      } catch (e) {
        debugPrint('ManagerMisSyncService: sqa_scoring_config load notice: $e');
        return _cachedScoringConfig ?? MisScoringConfig.officialDefault();
      } finally {
        _scoringConfigInFlight = null;
      }
    }();

    _scoringConfigInFlight = future;
    return future;
  }

  /// Exact 15-point rating formula matching `riqma-webapp`'s `MISService`.
  static double getAssessmentScore(int penaltyPoints) {
    if (penaltyPoints <= 0) return 15.0;
    if (penaltyPoints <= 20) {
      return double.parse((15.0 - (penaltyPoints * 0.5)).toStringAsFixed(1));
    }
    if (penaltyPoints == 21) return 4.8;
    if (penaltyPoints == 22) return 4.5;
    if (penaltyPoints < 66) {
      return double.parse((4.4 - ((penaltyPoints - 23) * 0.1)).toStringAsFixed(1));
    }
    return 0.1;
  }

  /// Normalizes a raw severity value to `CF`, `MCF`, or `Aobs` (1:1 parity with `riqma-webapp`).
  static String normalizeSeverity(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty) return 'Aobs';
    if (norm == 'mcf' ||
        norm.contains('moderate critical') ||
        norm.contains('major critical') ||
        norm.contains('major')) {
      return 'MCF';
    }
    if (norm == 'cf' || norm.contains('critical')) {
      return 'CF';
    }
    if (norm == 'aobs' ||
        norm == 'a-obs' ||
        norm == 'obs' ||
        norm == 'minor' ||
        norm.contains('observation')) {
      return 'Aobs';
    }
    return 'Aobs';
  }

  /// Penalty weight for a normalized severity label.
  static int severityWeight(String normalizedSeverity) {
    switch (normalizedSeverity) {
      case 'CF':
        return 3;
      case 'MCF':
        return 2;
      case 'Aobs':
        return 1;
      default:
        return 0;
    }
  }

  /// Indian Financial Year label (1 April - 31 March), e.g. `FY 2026-27`.
  static String getFinancialYearLabel(DateTime date) {
    final startYear = date.month >= 4 ? date.year : date.year - 1;
    final endYearShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return 'FY $startYear-$endYearShort';
  }

  /// Computes scores and counts purely from `audit_data` and workman penalty flags.
  static AuditScoreSummary computeScoreSummary({
    required Map<String, dynamic> auditData,
    Map<String, bool> workmanPenaltyByNcCategory = const <String, bool>{},
    MisScoringConfig? scoringConfig,
  }) {
    final config = scoringConfig ?? MisScoringConfig.officialDefault();
    var cfCount = 0;
    var mcfCount = 0;
    var aobsCount = 0;
    var openNcCount = 0;
    var onSpotClosedCount = 0;
    var okCount = 0;
    var naCount = 0;

    // Anti-inflation grouping using CanonicalSchema.resolveReferenceGroups (1:1 parity with `riqma-webapp`)
    final notOkTasks = <Map<String, dynamic>>[];

    for (final entry in auditData.entries) {
      if (entry.value is! Map) continue;
      final task = Map<String, dynamic>.from(entry.value as Map);
      final rawStatus = task['status'];

      if (CanonicalSchema.isOkStatus(rawStatus)) {
        okCount++;
        continue;
      }
      if (CanonicalSchema.isNaStatus(rawStatus)) {
        naCount++;
        continue;
      }
      if (!CanonicalSchema.isGenuineNcTask(task)) {
        continue;
      }

      if (CanonicalSchema.isClosedDuringAudit(task)) {
        onSpotClosedCount++;
      } else {
        openNcCount++;
      }

      final rawSev = CanonicalSchema.readSeverityRaw(task);
      final sev = normalizeSeverity(rawSev);
      if (sev == 'CF') {
        cfCount++;
      } else if (sev == 'MCF') {
        mcfCount++;
      } else {
        aobsCount++;
      }

      task['task_key'] = entry.key;
      notOkTasks.add(task);
    }

    var totalOverallPenalty = 0;
    var totalWorkmanPenalty = 0;

    if (config.groupByReference) {
      final resolvedGroups = CanonicalSchema.resolveReferenceGroups(notOkTasks);
      final grouped = <String, List<Map<String, dynamic>>>{};
      for (var i = 0; i < notOkTasks.length; i++) {
        final refKey = resolvedGroups[i].groupKey;
        grouped.putIfAbsent(refKey, () => <Map<String, dynamic>>[]).add(notOkTasks[i]);
      }

      for (final group in grouped.values) {
        var maxOverall = 0;
        var maxWorkman = 0;
        for (final t in group) {
          final sev = normalizeSeverity(CanonicalSchema.readSeverityRaw(t));
          final penalty = config.weightForSeverity(sev);
          final ncCategoryId = CanonicalSchema.readNcCategoryId(t);
          final ncCategory = CanonicalSchema.readNcCategory(t);
          final isWorkmanPenalty = config.isWorkmanCategory(
            ncCategory,
            workmanPenaltyByNcCategory,
            ncCategoryId: ncCategoryId,
          );
          if (penalty > maxOverall) maxOverall = penalty;
          if (isWorkmanPenalty && penalty > maxWorkman) maxWorkman = penalty;
        }
        totalOverallPenalty += maxOverall;
        totalWorkmanPenalty += maxWorkman;
      }
    } else {
      for (final t in notOkTasks) {
        final sev = normalizeSeverity(CanonicalSchema.readSeverityRaw(t));
        final penalty = config.weightForSeverity(sev);
        final ncCategoryId = CanonicalSchema.readNcCategoryId(t);
        final ncCategory = CanonicalSchema.readNcCategory(t);
        final isWorkmanPenalty = config.isWorkmanCategory(
          ncCategory,
          workmanPenaltyByNcCategory,
          ncCategoryId: ncCategoryId,
        );
        totalOverallPenalty += penalty;
        if (isWorkmanPenalty) {
          totalWorkmanPenalty += penalty;
        }
      }
    }

    final overallScore = config.calculateAssessmentScore(totalOverallPenalty);
    final workmanScore = config.calculateAssessmentScore(totalWorkmanPenalty);
    final overallCompliance =
        config.calculateCompliancePercentage(totalOverallPenalty);
    final workmanCompliance =
        config.calculateCompliancePercentage(totalWorkmanPenalty);

    return AuditScoreSummary(
      overallScore: overallScore,
      workmanScore: workmanScore,
      overallCompliance: overallCompliance,
      workmanCompliance: workmanCompliance,
      totalOverallPenalty: totalOverallPenalty,
      totalWorkmanPenalty: totalWorkmanPenalty,
      cfCount: cfCount,
      mcfCount: mcfCount,
      aobsCount: aobsCount,
      openNcCount: openNcCount,
      onSpotClosedCount: onSpotClosedCount,
      okCount: okCount,
      naCount: naCount,
      totalTasks: auditData.length,
    );
  }

  /// Fetches NC Category workman-penalty configuration from `audit_configs/nc_categories`.
  Future<Map<String, bool>> loadWorkmanPenaltyMap({
    FirebaseFirestore? firestore,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedWorkmanPenaltyMap != null &&
        _workmanPenaltyFetchedAt != null &&
        now.difference(_workmanPenaltyFetchedAt!) < _scoringConfigCacheTtl) {
      return _cachedWorkmanPenaltyMap!;
    }
    if (!forceRefresh && _workmanPenaltyInFlight != null) {
      return _workmanPenaltyInFlight!;
    }

    final db = firestore ?? FirebaseFirestore.instance;
    final future = () async {
      final result = <String, bool>{};
      try {
        final doc = await db
            .collection('audit_configs')
            .doc('nc_categories')
            .get()
            .timeout(const Duration(seconds: 6));
        final data = doc.data();
        if (data != null) {
          final items = data['items'];
          if (items is List) {
            for (final rawItem in items) {
              if (rawItem is Map) {
                final isWorkman = rawItem['is_workman_penalty'] == true;
                final id = (rawItem['id'] ?? rawItem['nc_category_id'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
                final name = (rawItem['name'] ??
                        rawItem['label'] ??
                        rawItem['title'] ??
                        '')
                    .toString()
                    .trim()
                    .toLowerCase();
                if (id.isNotEmpty) {
                  result[id] = isWorkman;
                }
                if (name.isNotEmpty) {
                  result[name] = isWorkman;
                }
              }
            }
          }
          _cachedWorkmanPenaltyMap = result;
          _workmanPenaltyFetchedAt = DateTime.now();
          _scoringCacheGeneration++;
          return result;
        }
      } catch (e) {
        debugPrint('ManagerMisSyncService: nc_categories load notice: $e');
      }
      return _cachedWorkmanPenaltyMap ?? result;
    }();

    _workmanPenaltyInFlight = future.whenComplete(() {
      _workmanPenaltyInFlight = null;
    });
    return _workmanPenaltyInFlight!;
  }

  /// Loads `audit_configs/root_causes` and returns lowercase IDs/labels whose
  /// `is_material` flag is `true`.
  Future<Set<String>> _loadRootCauseMaterialSet({
    FirebaseFirestore? firestore,
  }) async {
    final result = <String>{};
    try {
      final db = firestore ?? FirebaseFirestore.instance;
      final doc = await db
          .collection('audit_configs')
          .doc('root_causes')
          .get()
          .timeout(const Duration(seconds: 6));
      final items = doc.data()?['items'];
      if (items is List) {
        for (final rawItem in items) {
          if (rawItem is Map && rawItem['is_material'] == true) {
            for (final key in const [
              'id',
              'root_cause_id',
              'label',
              'name',
              'title',
            ]) {
              final val = (rawItem[key] ?? '').toString().trim().toLowerCase();
              if (val.isNotEmpty) {
                result.add(val);
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('ManagerMisSyncService: root_causes load notice: $e');
    }
    return result;
  }

  /// Flattens and syncs all Not OK findings of an approved audit to `SQA RIQMA MIS`.
  Future<AuditScoreSummary> syncAuditToMIS({
    required String auditId,
    required Map<String, dynamic> auditDocData,
    required String approvedByName,
    FirebaseFirestore? firestore,
    bool forceRefreshConfig = false,
  }) async {
    final rawAuditData = auditDocData['audit_data'];
    final auditData = rawAuditData is Map
        ? Map<String, dynamic>.from(rawAuditData)
        : <String, dynamic>{};

    final db = firestore ?? FirebaseFirestore.instance;
    late final MisScoringConfig scoringConfig;
    late final Map<String, bool> workmanMap;
    late final Set<String> materialRootCauses;
    await Future.wait([
      CanonicalSchema.preloadMasterLookups(
        firestore: db,
        forceRefresh: forceRefreshConfig,
      ),
      loadScoringConfig(
        forceRefresh: forceRefreshConfig,
        firestore: db,
      ).then((v) => scoringConfig = v),
      loadWorkmanPenaltyMap(
        firestore: db,
        forceRefresh: forceRefreshConfig,
      ).then((v) => workmanMap = v),
      _loadRootCauseMaterialSet(firestore: db)
          .then((v) => materialRootCauses = v),
    ]);

    final summary = computeScoreSummary(
      auditData: auditData,
      workmanPenaltyByNcCategory: workmanMap,
      scoringConfig: scoringConfig,
    );

    final misCollection = db.collection('SQA RIQMA MIS');

    // Canonical IDs from audit header
    final stateId = CanonicalSchema.readStateId(auditDocData);
    var zoneId = CanonicalSchema.readZoneId(auditDocData);
    final siteId = CanonicalSchema.readSiteId(auditDocData);
    final customerId = CanonicalSchema.readCustomerId(auditDocData);
    final turbineRawId = CanonicalSchema.readTurbineRawId(auditDocData);
    final turbineModelId = CanonicalSchema.readTurbineModelId(auditDocData);
    final auditorId = CanonicalSchema.readAuditorId(auditDocData);

    // Best-effort master metadata lookup (district, warehouse_code, zone, turbine details)
    var district = (auditDocData['district'] ?? '').toString().trim();
    var warehouseCode = (auditDocData['warehouse_code'] ??
            auditDocData['whs_code'] ??
            '')
        .toString()
        .trim();
    var zone = CanonicalSchema.firstNonEmpty([
      auditDocData['zone'],
      auditDocData['zone_name'],
    ], ignorePlaceholder: false);
    var wtgCategory = (auditDocData['wtg_category'] ?? '').toString().trim();
    var turbineModel = CanonicalSchema.readTurbineModel(auditDocData);
    var turbineMake = (auditDocData['turbine_make'] ?? '').toString().trim();
    var turbineRating = CanonicalSchema.firstNonEmpty([
      auditDocData['turbine_rating'],
      auditDocData['rating_kw'],
      auditDocData['wtg_rating'],
    ], ignorePlaceholder: false);

    final masterLookups = <Future<void>>[];
    if ((district.isEmpty || warehouseCode.isEmpty) && siteId.isNotEmpty) {
      masterLookups.add(() async {
        try {
          final siteDoc = await db
              .collection('sites')
              .doc(siteId)
              .get()
              .timeout(const Duration(seconds: 5));
          final siteData = siteDoc.data();
          if (siteData != null) {
            if (district.isEmpty) {
              district = (siteData['district'] ?? '').toString().trim();
            }
            if (warehouseCode.isEmpty) {
              warehouseCode =
                  (siteData['whs_code'] ?? siteData['warehouse_code'] ?? '')
                      .toString()
                      .trim();
            }
            if (zoneId.isEmpty) {
              zoneId = CanonicalSchema.readZoneId(siteData);
            }
          }
        } catch (_) {}
      }());
    }
    if (zone.isEmpty && stateId.isNotEmpty) {
      masterLookups.add(() async {
        try {
          final stateDoc = await db
              .collection('states')
              .doc(stateId)
              .get()
              .timeout(const Duration(seconds: 5));
          final stateData = stateDoc.data();
          if (stateData != null) {
            zone = CanonicalSchema.firstNonEmpty([
              stateData['zone'],
              stateData['zone_name'],
            ], ignorePlaceholder: false);
            if (zoneId.isEmpty) {
              zoneId = CanonicalSchema.readZoneId(stateData);
            }
          }
        } catch (_) {}
      }());
    }
    if ((turbineMake.isEmpty || turbineModel.isEmpty || turbineRating.isEmpty) &&
        turbineModelId.isNotEmpty) {
      masterLookups.add(() async {
        try {
          final modelDoc = await db
              .collection('turbinemodel')
              .doc(turbineModelId)
              .get()
              .timeout(const Duration(seconds: 5));
          final modelData = modelDoc.data();
          if (modelData != null) {
            if (turbineMake.isEmpty) {
              turbineMake = (modelData['turbine_make'] ?? '').toString().trim();
            }
            if (turbineModel.isEmpty) {
              turbineModel = CanonicalSchema.firstNonEmpty([
                modelData['turbine_model'],
                modelData['model_name'],
                modelData['name'],
              ], ignorePlaceholder: false);
            }
            if (turbineRating.isEmpty) {
              turbineRating =
                  (modelData['turbine_rating'] ?? '').toString().trim();
            }
          }
        } catch (_) {}
      }());
    }
    if (wtgCategory.isEmpty && turbineRawId.isNotEmpty) {
      masterLookups.add(() async {
        try {
          final tDoc = await db
              .collection('turbinename')
              .doc(turbineRawId)
              .get()
              .timeout(const Duration(seconds: 5));
          if (tDoc.exists) {
            wtgCategory =
                (tDoc.data()?['wtg_category'] ?? 'Existing').toString().trim();
          }
        } catch (_) {}
      }());
    }
    if (masterLookups.isNotEmpty) {
      await Future.wait(masterLookups);
    }
    if (zone.isEmpty && zoneId.isNotEmpty) {
      try {
        final zoneDoc = await db
            .collection('zones')
            .doc(zoneId)
            .get()
            .timeout(const Duration(seconds: 5));
        final zData = zoneDoc.data();
        if (zData != null) {
          zone = CanonicalSchema.firstNonEmpty([
            zData['name'],
            zData['zone'],
            zData['zone_name'],
          ], ignorePlaceholder: false);
        }
      } catch (_) {}
    }
    if (wtgCategory.isEmpty) {
      wtgCategory = 'Existing';
    }

    final auditDt = CanonicalSchema.readAuditDate(auditDocData) ?? DateTime.now();

    final financialYear =
        (auditDocData['financial_year'] ?? '').toString().trim().isNotEmpty
            ? auditDocData['financial_year'].toString().trim()
            : getFinancialYearLabel(auditDt);
    final auditDateStr = DateFormat('dd.MM.yyyy').format(auditDt);

    final stateName = CanonicalSchema.readStateName(auditDocData);
    final siteName = CanonicalSchema.readSiteName(auditDocData);
    final turbineName = CanonicalSchema.readTurbineName(auditDocData);
    final customerName = CanonicalSchema.readCustomerName(auditDocData);
    final pmType = (auditDocData['maintenance_type'] ?? '').toString().trim();
    final pmLead = CanonicalSchema.firstNonEmpty([
      auditDocData['pm_lead'],
      auditDocData['pm_team_leader'],
    ], ignorePlaceholder: false);
    final rawPmTeam =
        auditDocData['pm_team'] ?? auditDocData['pm_team_members'];
    final pmTeam = rawPmTeam is List
        ? rawPmTeam
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : (rawPmTeam?.toString().trim() ?? '');

    final pmPlanDateDt = CanonicalSchema.parseDate(
      auditDocData['plan_date_maintenance'] ??
          auditDocData['plan_date_of_maintenance'],
    );
    final pmDoneDateDt = CanonicalSchema.parseDate(
      auditDocData['actual_date_maintenance'] ??
          auditDocData['actual_date_of_maintenance'],
    );
    final pmPlanDateStr =
        pmPlanDateDt != null ? DateFormat('dd.MM.yyyy').format(pmPlanDateDt) : '';
    final pmDoneDateStr =
        pmDoneDateDt != null ? DateFormat('dd.MM.yyyy').format(pmDoneDateDt) : '';

    // Prepare desired MIS records for all Not OK tasks
    final targetMisDocs = <String, Map<String, dynamic>>{};

    for (final entry in auditData.entries) {
      if (entry.value is! Map) continue;
      final task = Map<String, dynamic>.from(entry.value as Map);
      if (!CanonicalSchema.isGenuineNcTask(task)) continue;

      final taskKey = entry.key;
      final docId = '${auditId}_$taskKey';

      final taskId = CanonicalSchema.readTaskId(task);
      final mainCategoryId = CanonicalSchema.readMainCategoryId(task);
      final subCategoryId = CanonicalSchema.readSubCategoryId(task);
      final referenceId = CanonicalSchema.readReferenceId(task);
      final ncCategoryId = CanonicalSchema.readNcCategoryId(task);
      final rootCauseId = CanonicalSchema.readRootCauseId(task);
      final materialStatusId = CanonicalSchema.readMaterialStatusId(task);

      final mainCategory = CanonicalSchema.readCategory(task);
      final subCategory = CanonicalSchema.readSubCategory(task);
      final referenceName = CanonicalSchema.readReferenceName(task);
      final checkpoint = CanonicalSchema.readCheckpoint(task);
      final observation = CanonicalSchema.readObservation(task);
      final sev = normalizeSeverity(CanonicalSchema.readSeverityRaw(task));
      final ratingCategory = sev == 'CF' ? 3 : (sev == 'MCF' ? 2 : 1);
      final penalty = scoringConfig.weightForSeverity(sev);
      final ncCategory = CanonicalSchema.readNcCategory(task);
      final rootCause = CanonicalSchema.readRootCause(task);

      final isWorkman = scoringConfig.isWorkmanCategory(
        ncCategory,
        workmanMap,
        ncCategoryId: ncCategoryId,
      );

      final isMaterialRelated = task['is_material_related'] == true ||
          (rootCauseId.isNotEmpty &&
              materialRootCauses.contains(rootCauseId.toLowerCase())) ||
          (rootCause.isNotEmpty &&
              materialRootCauses.contains(rootCause.toLowerCase())) ||
          rootCause.toLowerCase().contains('material');

      final closedDuringAudit = CanonicalSchema.isClosedDuringAudit(task);
      final isClosed = CanonicalSchema.isNcClosed(task);
      final statusStr = isClosed ? 'Closed' : 'Open';
      final targetDt = CanonicalSchema.parseDate(task['target_date']);
      final closureDt = CanonicalSchema.readClosureDate(task) ??
          (isClosed ? auditDt : null);

      var daysTaken = 0;
      if (isClosed && closureDt != null) {
        final diff = closureDt.difference(auditDt).inDays;
        daysTaken = diff < 0 ? 0 : diff;
      }

      final closureRemark = CanonicalSchema.readClosureRemark(task);
      final actionPlan = CanonicalSchema.readActionPlan(task);
      final piStatus = CanonicalSchema.firstNonEmpty([
        task[CanonicalSchema.piStatus],
        CanonicalSchema.readMaterialStatus(task),
      ], ignorePlaceholder: false);
      final piNumber = (task[CanonicalSchema.piNumber] ?? '').toString().trim();
      final piDateDt = CanonicalSchema.parseDate(task['pi_date']);
      final piDateStr =
          piDateDt != null ? DateFormat('dd.MM.yyyy').format(piDateDt) : '';

      final findingPhotos = CanonicalSchema.readAuditPhotos(task);
      final closurePhotos = CanonicalSchema.readClosurePhotos(task);

      targetMisDocs[docId] = <String, dynamic>{
        'doc_id': docId,
        // Canonical IDs
        'audit_id': auditId,
        'task_key': taskKey,
        'task_id': taskId,
        'audit_unique_id': CanonicalSchema.readAuditUniqueId(auditDocData),
        'nc_unique_id': CanonicalSchema.readNcUniqueId(task),
        'state_id': stateId,
        'zone_id': zoneId,
        'site_id': siteId,
        'customer_id': customerId,
        'turbine_id': turbineRawId,
        'turbine_model_id': turbineModelId,
        'main_category_id': mainCategoryId,
        'sub_category_id': subCategoryId,
        'reference_id': referenceId,
        'nc_category_id': ncCategoryId,
        'root_cause_id': rootCauseId,
        'material_status_id': materialStatusId,
        'auditor_id': auditorId,
        // Canonical Fields
        'financial_year': financialYear,
        'audit_date': auditDateStr,
        'state_name': stateName,
        'site_name': siteName,
        'district': district,
        'zone': zone,
        'warehouse_code': warehouseCode,
        'customer_name': customerName,
        'turbine_name': turbineName,
        'wtg_category': wtgCategory,
        'turbine_make': turbineMake,
        'turbine_model': turbineModel,
        'turbine_rating': turbineRating,
        'main_category': mainCategory,
        'sub_category': subCategory,
        'reference_name': referenceName,
        'checkpoint': checkpoint,
        'observation': observation,
        'severity': sev,
        'rating_category': ratingCategory,
        'nc_category': ncCategory,
        'root_cause': rootCause,
        'is_material_related': isMaterialRelated,
        'pi_status': piStatus,
        'pi_number': piNumber,
        'pi_date': piDateStr,
        'closed_during_audit': closedDuringAudit,
        'is_closed': isClosed,
        'status': statusStr,
        'action_plan': actionPlan,
        'plan_date':
            targetDt != null ? DateFormat('dd.MM.yyyy').format(targetDt) : '',
        'date_of_closure': isClosed && closureDt != null
            ? DateFormat('dd.MM.yyyy').format(closureDt)
            : '',
        'closure_remark': closureRemark,
        'days_taken': daysTaken,
        'finding_photos': findingPhotos,
        'closure_photos': closurePhotos,
        'closure_photo': closurePhotos.isNotEmpty ? closurePhotos.first : '',
        'pm_type': pmType,
        'pm_lead': pmLead,
        'pm_team': pmTeam,
        'pm_plan_date': pmPlanDateStr,
        'pm_done_date': pmDoneDateStr,
        'overall_score': summary.overallScore,
        'overall_compliance_pct': summary.overallCompliance,
        'workman_score': summary.workmanScore,
        'workman_compliance_pct': summary.workmanCompliance,
        'sync_timestamp': FieldValue.serverTimestamp(),
        // Backwards-Compatible Mirror Keys
        'fy': financialYear,
        'state': stateName,
        'site': siteName,
        'turbine_no': turbineName,
        'turbine_rating_mw': turbineRating,
        'customer': customerName,
        'main_head': mainCategory,
        'sub_component': subCategory,
        'task_description': checkpoint,
        'finding': observation,
        'observation_summary': observation,
        'criticality': sev,
        'severity_classification': sev,
        'action_taken': closureRemark,
        'sub_status': sev,
        // Manager approval metadata
        'workman_penalty_applied': isWorkman ? penalty : 0,
        'approved_by_manager': approvedByName,
        'approval_timestamp': FieldValue.serverTimestamp(),
        if (task['is_marked'] == true) ...<String, dynamic>{
          'is_marked': true,
          if ((task['is_note'] ?? '').toString().trim().isNotEmpty)
            'is_note': task['is_note'].toString().trim(),
          if ((task['is_marked_by'] ?? '').toString().trim().isNotEmpty)
            'is_marked_by': task['is_marked_by'].toString().trim(),
          if (task['is_marked_at'] != null)
            'is_marked_at': task['is_marked_at'],
        },
      };
    }

    // Identify stale MIS records for this audit that should be deleted
    final staleRefs = <DocumentReference<Map<String, dynamic>>>[];
    try {
      final existingSnap = await misCollection
          .where('audit_id', isEqualTo: auditId)
          .get()
          .timeout(const Duration(seconds: 8));
      for (final doc in existingSnap.docs) {
        if (!targetMisDocs.containsKey(doc.id)) {
          staleRefs.add(doc.reference);
        }
      }
    } catch (e) {
      debugPrint('ManagerMisSyncService: existing MIS lookup notice: $e');
    }

    // Commit deletions and upserts in chunked WriteBatches
    final ops = <_MisBatchOp>[
      for (final ref in staleRefs) _MisBatchOp.delete(ref),
      for (final entry in targetMisDocs.entries)
        _MisBatchOp.set(misCollection.doc(entry.key), entry.value),
    ];

    for (var i = 0; i < ops.length; i += _maxBatchOps) {
      final end = (i + _maxBatchOps < ops.length) ? i + _maxBatchOps : ops.length;
      final batch = db.batch();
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

    return summary;
  }

  /// Mirrors manager-only IS severity changes to `SQA RIQMA MIS/{auditId}_{taskKey}`
  /// when that MIS document exists (1:1 parity with `riqma-webapp`).
  Future<void> syncIsSeverityToMis({
    required String auditId,
    required String taskKey,
    required bool isMarked,
    required String actorDisplay,
    String? isNote,
    FirebaseFirestore? firestore,
  }) async {
    final cleanAudit = auditId.trim();
    final cleanTask = taskKey.trim();
    if (cleanAudit.isEmpty || cleanTask.isEmpty) return;
    final db = firestore ?? FirebaseFirestore.instance;
    try {
      final docRef = db
          .collection('SQA RIQMA MIS')
          .doc('${cleanAudit}_$cleanTask');
      final snap = await docRef.get();
      if (!snap.exists) return;

      final trimmedNote = (isNote ?? '').trim();
      await docRef.update(<String, dynamic>{
        'is_marked': isMarked,
        'is_note': isMarked && trimmedNote.isNotEmpty
            ? trimmedNote
            : FieldValue.delete(),
        'is_marked_by': isMarked ? actorDisplay : FieldValue.delete(),
        'is_marked_at':
            isMarked ? FieldValue.serverTimestamp() : FieldValue.delete(),
        'sync_timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('ManagerMisSyncService: IS severity sync warning: $e');
    }
  }
}

class _MisBatchOp {
  final DocumentReference<Map<String, dynamic>> ref;
  final Map<String, dynamic>? data;
  final bool isDelete;

  const _MisBatchOp.set(this.ref, this.data) : isDelete = false;
  const _MisBatchOp.delete(this.ref)
      : data = null,
        isDelete = true;
}
