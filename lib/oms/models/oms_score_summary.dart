import '../../management/services/manager_mis_sync_service.dart';
import '../../utils/canonical_schema.dart';
import 'oms_nc_item.dart';

/// Per-turbine quality score and NC closure rollup.
class TurbineScoreEntry {
  final String turbine;
  final String site;
  final double overallScore;
  final double workmanScore;
  final double overallCompliance;
  final double workmanCompliance;
  final int totalNcs;
  final int closedNcs;
  final int openCf;
  final int openMcf;
  final int openAobs;

  const TurbineScoreEntry({
    required this.turbine,
    required this.site,
    required this.overallScore,
    required this.workmanScore,
    required this.overallCompliance,
    required this.totalNcs,
    required this.closedNcs,
    required this.openCf,
    required this.openMcf,
    required this.openAobs,
    this.workmanCompliance = 0.0,
  });

  double get closureRate => totalNcs > 0 ? (closedNcs / totalNcs) * 100.0 : 100.0;
  int get openNcs => totalNcs - closedNcs;
}

/// Main category NC distribution and closure rollup.
class CategoryNcBreakdown {
  final String category;
  final int totalNcs;
  final int closedNcs;

  const CategoryNcBreakdown({
    required this.category,
    required this.totalNcs,
    required this.closedNcs,
  });

  double get closureRate => totalNcs > 0 ? (closedNcs / totalNcs) : 1.0;
}

/// Engineer / Site performance metrics for leaderboards.
class EngineerPerformanceEntry {
  final String name;
  final int closedCount;
  final int inReviewCount;
  final int reworkCount;
  final double avgDaysToClose;

  const EngineerPerformanceEntry({
    required this.name,
    required this.closedCount,
    required this.inReviewCount,
    required this.reworkCount,
    required this.avgDaysToClose,
  });

  double get firstTimeRightPct {
    final total = closedCount + inReviewCount;
    if (total == 0) return 100.0;
    final clean = (total - reworkCount).clamp(0, total);
    return (clean / total) * 100.0;
  }
}

/// Aggregated OMS quality scorecard computed from approved audits and NC items.
class OmsScoreSummary {
  final int totalAudits;
  final int totalNcs;
  final int openNcs;
  final int inReviewNcs;
  final int closedNcs;
  final double avgOverallScore;
  final double avgWorkmanScore;
  final double avgOverallCompliance;
  final double avgWorkmanCompliance;
  final double onTimeClosurePct;
  final double avgDaysToClose;
  final double firstTimeApprovalPct;
  final List<TurbineScoreEntry> turbineScores;
  final List<CategoryNcBreakdown> categoryBreakdowns;
  final List<EngineerPerformanceEntry> engineerLeaderboard;

  const OmsScoreSummary({
    required this.totalAudits,
    required this.totalNcs,
    required this.openNcs,
    required this.inReviewNcs,
    required this.closedNcs,
    required this.avgOverallScore,
    required this.avgWorkmanScore,
    required this.avgOverallCompliance,
    required this.avgWorkmanCompliance,
    required this.onTimeClosurePct,
    required this.avgDaysToClose,
    required this.firstTimeApprovalPct,
    required this.turbineScores,
    required this.categoryBreakdowns,
    required this.engineerLeaderboard,
  });

  double get closureRatePct =>
      totalNcs > 0 ? (closedNcs / totalNcs) * 100.0 : 100.0;

  static double? _readNullableDouble(dynamic val) {
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val.trim());
    return null;
  }

  /// Computes a full [OmsScoreSummary] from scoped approved audit docs and NC items.
  factory OmsScoreSummary.compute({
    required List<Map<String, dynamic>> auditDocs,
    required List<OmsNcItem> ncItems,
    Map<String, bool> workmanPenaltyByNcCategory = const <String, bool>{},
    MisScoringConfig? scoringConfig,
  }) {
    var overallScoreSum = 0.0;
    var overallScoreCount = 0;
    var workmanScoreSum = 0.0;
    var workmanScoreCount = 0;
    var overallCompSum = 0.0;
    var overallCompCount = 0;
    var workmanCompSum = 0.0;
    var workmanCompCount = 0;

    final turbineAuditMap = <String, _TurbineAuditAccumulator>{};

    for (final doc in auditDocs) {
      final rawTurbine = CanonicalSchema.firstNonEmpty([
        doc['turbine_name'],
        doc['turbine'],
        doc['turbine_id'],
        doc['turbineId'],
      ]);
      final turbine = CanonicalSchema.resolveTurbineLabel(rawTurbine);
      final site = CanonicalSchema.firstNonEmpty([
        doc['site_name'],
        doc['site'],
      ]);

      var oScore = _readNullableDouble(doc['overall_score']) ?? 0.0;
      var wScore = _readNullableDouble(doc['workman_score']) ?? 0.0;
      var oComp = _readNullableDouble(
            doc['overall_compliance'] ?? doc['overall_compliance_pct'],
          ) ??
          0.0;
      var wComp = _readNullableDouble(
            doc['workman_compliance'] ?? doc['workman_compliance_pct'],
          ) ??
          0.0;

      final missingOverall = _readNullableDouble(doc['overall_score']) == null;
      final missingWorkman = _readNullableDouble(doc['workman_score']) == null;
      final missingOComp = _readNullableDouble(
            doc['overall_compliance'] ?? doc['overall_compliance_pct'],
          ) ==
          null;
      final missingWComp = _readNullableDouble(
            doc['workman_compliance'] ?? doc['workman_compliance_pct'],
          ) ==
          null;

      // Compute dynamically from `audit_data` whenever cached top-level score fields are missing
      if (missingOverall || missingWorkman || missingOComp || missingWComp) {
        final rawAuditData = doc['audit_data'];
        final auditDataMap = rawAuditData is Map
            ? Map<String, dynamic>.from(rawAuditData)
            : <String, dynamic>{};
        if (auditDataMap.isNotEmpty) {
          final computed = ManagerMisSyncService.computeScoreSummary(
            auditData: auditDataMap,
            workmanPenaltyByNcCategory: workmanPenaltyByNcCategory,
            scoringConfig: scoringConfig,
          );
          if (missingOverall) oScore = computed.overallScore;
          if (missingWorkman) wScore = computed.workmanScore;
          if (missingOComp) oComp = computed.overallCompliance;
          if (missingWComp) wComp = computed.workmanCompliance;
        }
      }

      if (oScore > 0) {
        overallScoreSum += oScore;
        overallScoreCount++;
      }
      if (wScore > 0) {
        workmanScoreSum += wScore;
        workmanScoreCount++;
      }
      if (oComp > 0 || oScore > 0) {
        overallCompSum += oComp;
        overallCompCount++;
      }
      if (wComp > 0 || wScore > 0) {
        workmanCompSum += wComp;
        workmanCompCount++;
      }

      if (turbine.isNotEmpty) {
        final acc = turbineAuditMap.putIfAbsent(
          turbine,
          () => _TurbineAuditAccumulator(turbine: turbine, site: site),
        );
        if (oScore > 0) {
          acc.overallScoreSum += oScore;
          acc.overallScoreCount++;
        }
        if (wScore > 0) {
          acc.workmanScoreSum += wScore;
          acc.workmanScoreCount++;
        }
        if (oComp > 0 || oScore > 0) {
          acc.overallCompSum += oComp;
          acc.overallCompCount++;
        }
        if (wComp > 0 || wScore > 0) {
          acc.workmanCompSum += wComp;
          acc.workmanCompCount++;
        }
      }
    }

    var openNcs = 0;
    var inReviewNcs = 0;
    var closedNcs = 0;
    var closedOnTime = 0;
    var closedDaysSum = 0;
    var firstTimeClosed = 0;

    final categoryMap = <String, _CategoryAccumulator>{};
    final engineerMap = <String, _EngineerAccumulator>{};

    for (final nc in ncItems) {
      final tAcc = turbineAuditMap.putIfAbsent(
        nc.turbine,
        () => _TurbineAuditAccumulator(turbine: nc.turbine, site: nc.site),
      );
      tAcc.totalNcs++;

      final cAcc = categoryMap.putIfAbsent(
        nc.mainCategory,
        () => _CategoryAccumulator(category: nc.mainCategory),
      );
      cAcc.totalNcs++;

      if (nc.stage.isClosed) {
        closedNcs++;
        tAcc.closedNcs++;
        cAcc.closedNcs++;
        final days = nc.daysOpen;
        closedDaysSum += days;
        if (days <= 15) closedOnTime++;
        if (!nc.wasEverReturned) firstTimeClosed++;
      } else {
        if (nc.stage.canEngineerAct) {
          openNcs++;
        } else {
          inReviewNcs++;
        }
        if (nc.severity == 'CF') {
          tAcc.openCf++;
        } else if (nc.severity == 'MCF') {
          tAcc.openMcf++;
        } else {
          tAcc.openAobs++;
        }
      }

      final engName = nc.engineerSubmittedBy.isNotEmpty
          ? nc.engineerSubmittedBy
          : nc.assignedEngineerName;
      if (engName.isNotEmpty) {
        final eAcc = engineerMap.putIfAbsent(
          engName,
          () => _EngineerAccumulator(name: engName),
        );
        if (nc.stage.isClosed) {
          eAcc.closedCount++;
          eAcc.daysSum += nc.daysOpen;
        } else if (nc.stage.isInReview) {
          eAcc.inReviewCount++;
        }
        if (nc.wasEverReturned) {
          eAcc.reworkCount++;
        }
      }
    }

    final turbineScores = turbineAuditMap.values.map((a) {
      return TurbineScoreEntry(
        turbine: a.turbine,
        site: a.site,
        overallScore:
            a.overallScoreCount > 0 ? a.overallScoreSum / a.overallScoreCount : 0.0,
        workmanScore:
            a.workmanScoreCount > 0 ? a.workmanScoreSum / a.workmanScoreCount : 0.0,
        overallCompliance:
            a.overallCompCount > 0 ? a.overallCompSum / a.overallCompCount : 0.0,
        workmanCompliance:
            a.workmanCompCount > 0 ? a.workmanCompSum / a.workmanCompCount : 0.0,
        totalNcs: a.totalNcs,
        closedNcs: a.closedNcs,
        openCf: a.openCf,
        openMcf: a.openMcf,
        openAobs: a.openAobs,
      );
    }).toList()
      ..sort((a, b) {
        final scoreCmp = b.overallScore.compareTo(a.overallScore);
        if (scoreCmp != 0) return scoreCmp;
        return b.closureRate.compareTo(a.closureRate);
      });

    final categoryBreakdowns = categoryMap.values
        .map((c) => CategoryNcBreakdown(
              category: c.category,
              totalNcs: c.totalNcs,
              closedNcs: c.closedNcs,
            ))
        .toList()
      ..sort((a, b) => b.totalNcs.compareTo(a.totalNcs));

    final engineerLeaderboard = engineerMap.values.map((e) {
      return EngineerPerformanceEntry(
        name: e.name,
        closedCount: e.closedCount,
        inReviewCount: e.inReviewCount,
        reworkCount: e.reworkCount,
        avgDaysToClose: e.closedCount > 0 ? e.daysSum / e.closedCount : 0.0,
      );
    }).toList()
      ..sort((a, b) => b.closedCount.compareTo(a.closedCount));

    return OmsScoreSummary(
      totalAudits: auditDocs.length,
      totalNcs: ncItems.length,
      openNcs: openNcs,
      inReviewNcs: inReviewNcs,
      closedNcs: closedNcs,
      avgOverallScore:
          overallScoreCount > 0 ? overallScoreSum / overallScoreCount : 0.0,
      avgWorkmanScore:
          workmanScoreCount > 0 ? workmanScoreSum / workmanScoreCount : 0.0,
      avgOverallCompliance:
          overallCompCount > 0 ? overallCompSum / overallCompCount : 0.0,
      avgWorkmanCompliance:
          workmanCompCount > 0 ? workmanCompSum / workmanCompCount : 0.0,
      onTimeClosurePct: closedNcs > 0 ? (closedOnTime / closedNcs) * 100.0 : 100.0,
      avgDaysToClose: closedNcs > 0 ? closedDaysSum / closedNcs : 0.0,
      firstTimeApprovalPct:
          closedNcs > 0 ? (firstTimeClosed / closedNcs) * 100.0 : 100.0,
      turbineScores: turbineScores,
      categoryBreakdowns: categoryBreakdowns,
      engineerLeaderboard: engineerLeaderboard,
    );
  }
}

class _TurbineAuditAccumulator {
  final String turbine;
  final String site;
  double overallScoreSum = 0;
  int overallScoreCount = 0;
  double workmanScoreSum = 0;
  int workmanScoreCount = 0;
  double overallCompSum = 0;
  int overallCompCount = 0;
  double workmanCompSum = 0;
  int workmanCompCount = 0;
  int totalNcs = 0;
  int closedNcs = 0;
  int openCf = 0;
  int openMcf = 0;
  int openAobs = 0;

  _TurbineAuditAccumulator({required this.turbine, required this.site});
}

class _CategoryAccumulator {
  final String category;
  int totalNcs = 0;
  int closedNcs = 0;

  _CategoryAccumulator({required this.category});
}

class _EngineerAccumulator {
  final String name;
  int closedCount = 0;
  int inReviewCount = 0;
  int reworkCount = 0;
  int daysSum = 0;

  _EngineerAccumulator({required this.name});
}
