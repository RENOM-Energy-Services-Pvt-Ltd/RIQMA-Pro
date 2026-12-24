import '../../utils/canonical_schema.dart';
import 'manager_audit_service.dart';
import 'manager_mis_sync_service.dart';
import 'manager_planning_service.dart';

/// Timeframe options for the Management Analytics view.
enum AnalyticsPeriod {
  month,
  quarter,
  ytd,
  all,
}

/// Filter parameters for [ManagerAnalyticsService.compute].
class AnalyticsFilter {
  /// Financial year label such as `FY 2026-27`, or `All`.
  final String financialYear;

  /// Period slice within the selected scope.
  final AnalyticsPeriod period;

  /// Optional state filter (`null` = all accessible states).
  final String? state;

  /// Optional site filter (`null` = all sites).
  final String? site;

  /// Creates an [AnalyticsFilter].
  const AnalyticsFilter({
    required this.financialYear,
    required this.period,
    this.state,
    this.site,
  });
}

/// Monthly planned vs approved bar chart data point.
class MonthlyAuditPoint {
  /// Short 3-letter month label (Apr .. Mar).
  final String label;

  /// Month number (1..12).
  final int month;

  /// Count of planned turbine audits in this month.
  final int plannedCount;

  /// Count of approved audits in this month.
  final int approvedCount;

  /// Creates a [MonthlyAuditPoint].
  const MonthlyAuditPoint({
    required this.label,
    required this.month,
    required this.plannedCount,
    required this.approvedCount,
  });
}

/// Site-level completion and compliance breakdown.
class SitePerformanceStat {
  /// Site name.
  final String siteName;

  /// State name.
  final String stateName;

  /// Planned turbine count.
  final int planned;

  /// Approved audit count.
  final int completed;

  /// Average overall score out of 15.0.
  final double avgOverallScore;

  /// Average overall compliance %.
  final double avgCompliancePct;

  /// Average workman score out of 15.0.
  final double avgWorkmanScore;

  /// Average workman compliance %.
  final double avgWorkmanCompliancePct;

  /// Open NC count.
  final int openNcs;

  /// Creates a [SitePerformanceStat].
  const SitePerformanceStat({
    required this.siteName,
    required this.stateName,
    required this.planned,
    required this.completed,
    required this.avgOverallScore,
    required this.avgCompliancePct,
    required this.avgWorkmanScore,
    required this.avgWorkmanCompliancePct,
    required this.openNcs,
  });

  /// Completion fraction `[0.0 .. 1.0]`.
  double get completionFraction =>
      planned > 0 ? (completed / planned).clamp(0.0, 1.0) : 0.0;

  /// Completion percentage integer.
  int get completionPct =>
      planned > 0 ? ((completed / planned) * 100).round() : 0;
}

/// Auditor-level throughput and quality stats.
class AuditorPerformanceStat {
  /// Auditor display name.
  final String auditorName;

  /// Total submitted audits (excluding draft/self-review).
  final int submitted;

  /// Approved audits.
  final int approved;

  /// Returned-for-correction audits.
  final int corrections;

  /// Average overall score out of 15.
  final double avgScore;

  /// Average workman score out of 15.
  final double avgWorkmanScore;

  /// Creates an [AuditorPerformanceStat].
  const AuditorPerformanceStat({
    required this.auditorName,
    required this.submitted,
    required this.approved,
    required this.corrections,
    required this.avgScore,
    required this.avgWorkmanScore,
  });
}

/// Recurring NC category count.
class NcCategoryStat {
  /// Category name.
  final String category;

  /// Number of NC occurrences.
  final int count;

  /// Creates an [NcCategoryStat].
  const NcCategoryStat({
    required this.category,
    required this.count,
  });
}

/// Aggregated executive analytics snapshot.
class ManagementAnalyticsReport {
  /// Total planned turbine audits in filtered scope.
  final int totalPlanned;

  /// Total approved audits in filtered scope.
  final int totalApprovedAudits;

  /// Completion percentage (`0..100`).
  final int completionRatePct;

  /// Audits currently waiting for manager review.
  final int pendingReviewsCount;

  /// Plans currently waiting for manager approval.
  final int pendingPlansCount;

  /// Average overall score out of 15.0 across approved audits.
  final double avgOverallScore;

  /// Average overall compliance % across approved audits.
  final double avgCompliancePct;

  /// Average workman score out of 15.0 across approved audits.
  final double avgWorkmanScore;

  /// Average workman compliance % across approved audits.
  final double avgWorkmanCompliancePct;

  /// Total NCs across approved audits.
  final int totalNcs;

  /// Critical Findings count.
  final int cfCount;

  /// Major Critical Findings count.
  final int mcfCount;

  /// Minor observations count.
  final int aobsCount;

  /// Open NCs count.
  final int openNcs;

  /// Closed-during-audit NCs count.
  final int onSpotClosedNcs;

  /// On-spot closure rate %.
  final int onSpotClosureRatePct;

  /// 12-month Apr-Mar trend series.
  final List<MonthlyAuditPoint> monthlySeries;

  /// Ranked site breakdown.
  final List<SitePerformanceStat> siteRankings;

  /// Auditor throughput & quality breakdown.
  final List<AuditorPerformanceStat> auditorStats;

  /// Top recurring NC categories.
  final List<NcCategoryStat> topNcCategories;

  /// Creates a [ManagementAnalyticsReport].
  const ManagementAnalyticsReport({
    required this.totalPlanned,
    required this.totalApprovedAudits,
    required this.completionRatePct,
    required this.pendingReviewsCount,
    required this.pendingPlansCount,
    required this.avgOverallScore,
    required this.avgCompliancePct,
    required this.avgWorkmanScore,
    required this.avgWorkmanCompliancePct,
    required this.totalNcs,
    required this.cfCount,
    required this.mcfCount,
    required this.aobsCount,
    required this.openNcs,
    required this.onSpotClosedNcs,
    required this.onSpotClosureRatePct,
    required this.monthlySeries,
    required this.siteRankings,
    required this.auditorStats,
    required this.topNcCategories,
  });
}

/// Pure aggregation engine for executive analytics & dashboard KPIs.
class ManagerAnalyticsService {
  ManagerAnalyticsService._();

  /// Preloads master ID-to-label lookup caches for analytics aggregation.
  static Future<void> preloadMasterLookups({bool forceRefresh = false}) {
    return CanonicalSchema.preloadMasterLookups(forceRefresh: forceRefresh);
  }

  static const List<(int month, String label)> _fyMonths = [
    (4, 'Apr'),
    (5, 'May'),
    (6, 'Jun'),
    (7, 'Jul'),
    (8, 'Aug'),
    (9, 'Sep'),
    (10, 'Oct'),
    (11, 'Nov'),
    (12, 'Dec'),
    (1, 'Jan'),
    (2, 'Feb'),
    (3, 'Mar'),
  ];

  /// Returns the distinct Financial Year options sorted newest first.
  static List<String> availableFinancialYears(
    List<PlanItem> plans,
    List<AuditSubmissionItem> audits,
  ) {
    final years = <String>{
      ManagerMisSyncService.getFinancialYearLabel(DateTime.now()),
    };
    for (final p in plans) {
      if (p.plannedDate != null) {
        years.add(ManagerMisSyncService.getFinancialYearLabel(p.plannedDate!));
      }
    }
    for (final a in audits) {
      years.add(ManagerMisSyncService.getFinancialYearLabel(a.auditDate));
    }
    final list = years.toList()
      ..sort((a, b) => b.compareTo(a))
      ..add('All');
    return list;
  }

  /// Computes a [ManagementAnalyticsReport] from live plans and audits.
  static ManagementAnalyticsReport compute({
    required List<PlanItem> plans,
    required List<AuditSubmissionItem> audits,
    required AnalyticsFilter filter,
  }) {
    final stateFilter = filter.state?.trim().toLowerCase();
    final siteFilter = filter.site?.trim().toLowerCase();
    final now = DateTime.now();

    bool matchesGeo(String itemState, String itemSite) {
      if (stateFilter != null &&
          stateFilter.isNotEmpty &&
          itemState.trim().toLowerCase() != stateFilter) {
        return false;
      }
      if (siteFilter != null &&
          siteFilter.isNotEmpty &&
          itemSite.trim().toLowerCase() != siteFilter) {
        return false;
      }
      return true;
    }

    bool matchesTime(DateTime? dt) {
      if (dt == null) return filter.financialYear == 'All' && filter.period == AnalyticsPeriod.all;
      if (filter.financialYear != 'All' &&
          ManagerMisSyncService.getFinancialYearLabel(dt) != filter.financialYear) {
        return false;
      }
      switch (filter.period) {
        case AnalyticsPeriod.month:
          return dt.year == now.year && dt.month == now.month;
        case AnalyticsPeriod.quarter:
          final currentQ = (now.month - 1) ~/ 3;
          final targetQ = (dt.month - 1) ~/ 3;
          return dt.year == now.year && targetQ == currentQ;
        case AnalyticsPeriod.ytd:
        case AnalyticsPeriod.all:
          return true;
      }
    }

    final filteredPlans = plans.where((p) {
      if (!matchesGeo(p.state, p.siteName)) return false;
      return matchesTime(p.plannedDate);
    }).toList();

    final filteredAudits = audits.where((a) {
      if (!matchesGeo(a.state, a.site)) return false;
      return matchesTime(a.auditDate);
    }).toList();

    var totalPlanned = 0;
    var pendingPlansCount = 0;
    final monthlyPlanned = <int, int>{};
    final sitePlanned = <String, int>{};
    final siteStates = <String, String>{};

    for (final p in filteredPlans) {
      if (p.bucket == PlanStatusBucket.pending) {
        pendingPlansCount++;
      }
      if (p.bucket == PlanStatusBucket.approved ||
          p.bucket == PlanStatusBucket.completed) {
        totalPlanned += p.numberOfTurbines;
        sitePlanned[p.siteName] =
            (sitePlanned[p.siteName] ?? 0) + p.numberOfTurbines;
        if (p.state.isNotEmpty) {
          siteStates[p.siteName] = p.state;
        }
        if (p.plannedDate != null) {
          final m = p.plannedDate!.month;
          monthlyPlanned[m] = (monthlyPlanned[m] ?? 0) + p.numberOfTurbines;
        }
      }
    }

    var pendingReviewsCount = 0;
    var totalApprovedAudits = 0;
    var sumScore = 0.0;
    var sumCompliance = 0.0;
    var sumWorkmanScore = 0.0;
    var sumWorkmanCompliance = 0.0;
    var cfCount = 0;
    var mcfCount = 0;
    var aobsCount = 0;
    var openNcs = 0;
    var onSpotClosedNcs = 0;

    final monthlyApproved = <int, int>{};
    final siteCompleted = <String, int>{};
    final siteOverallScoreSum = <String, double>{};
    final siteComplianceSum = <String, double>{};
    final siteWorkmanScoreSum = <String, double>{};
    final siteWorkmanComplianceSum = <String, double>{};
    final siteOpenNcs = <String, int>{};
    final ncCategoryCounts = <String, int>{};

    final auditorMap = <String, _AuditorMutable>{};

    for (final a in filteredAudits) {
      if (a.bucket == AuditReviewBucket.pendingReview) {
        pendingReviewsCount++;
      }

      if (a.bucket != AuditReviewBucket.selfReview) {
        final am = auditorMap.putIfAbsent(
          a.auditorName,
          () => _AuditorMutable(a.auditorName),
        );
        am.submitted++;
        if (a.bucket == AuditReviewBucket.approved) {
          am.recordApproved(
            a.scoreSummary.overallScore,
            a.scoreSummary.workmanScore,
          );
        } else if (a.bucket == AuditReviewBucket.correction) {
          am.corrections++;
        }
      }

      if (a.bucket == AuditReviewBucket.approved) {
        totalApprovedAudits++;
        sumScore += a.scoreSummary.overallScore;
        sumCompliance += a.scoreSummary.overallCompliance;
        sumWorkmanScore += a.scoreSummary.workmanScore;
        sumWorkmanCompliance += a.scoreSummary.workmanCompliance;
        cfCount += a.scoreSummary.cfCount;
        mcfCount += a.scoreSummary.mcfCount;
        aobsCount += a.scoreSummary.aobsCount;
        openNcs += a.scoreSummary.openNcCount;
        onSpotClosedNcs += a.scoreSummary.onSpotClosedCount;

        final m = a.auditDate.month;
        monthlyApproved[m] = (monthlyApproved[m] ?? 0) + 1;

        siteCompleted[a.site] = (siteCompleted[a.site] ?? 0) + 1;
        siteOverallScoreSum[a.site] =
            (siteOverallScoreSum[a.site] ?? 0.0) + a.scoreSummary.overallScore;
        siteComplianceSum[a.site] =
            (siteComplianceSum[a.site] ?? 0.0) + a.scoreSummary.overallCompliance;
        siteWorkmanScoreSum[a.site] =
            (siteWorkmanScoreSum[a.site] ?? 0.0) + a.scoreSummary.workmanScore;
        siteWorkmanComplianceSum[a.site] =
            (siteWorkmanComplianceSum[a.site] ?? 0.0) +
                a.scoreSummary.workmanCompliance;
        siteOpenNcs[a.site] =
            (siteOpenNcs[a.site] ?? 0) + a.scoreSummary.openNcCount;
        if (a.state.isNotEmpty) {
          siteStates.putIfAbsent(a.site, () => a.state);
        }

        for (final t in a.tasks) {
          if (!t.isNotOk) continue;
          final cat = t.ncCategory.isNotEmpty
              ? t.ncCategory
              : (t.mainCategory.isNotEmpty ? t.mainCategory : 'Uncategorized');
          ncCategoryCounts[cat] = (ncCategoryCounts[cat] ?? 0) + 1;
        }
      }
    }

    final completionRatePct = totalPlanned > 0
        ? ((totalApprovedAudits / totalPlanned) * 100).round().clamp(0, 999)
        : 0;
    final avgOverallScore = totalApprovedAudits > 0
        ? double.parse((sumScore / totalApprovedAudits).toStringAsFixed(1))
        : 0.0;
    final avgCompliancePct = totalApprovedAudits > 0
        ? double.parse((sumCompliance / totalApprovedAudits).toStringAsFixed(1))
        : 0.0;
    final avgWorkmanScore = totalApprovedAudits > 0
        ? double.parse((sumWorkmanScore / totalApprovedAudits).toStringAsFixed(1))
        : 0.0;
    final avgWorkmanCompliancePct = totalApprovedAudits > 0
        ? double.parse(
            (sumWorkmanCompliance / totalApprovedAudits).toStringAsFixed(1),
          )
        : 0.0;
    final totalNcs = openNcs + onSpotClosedNcs;
    final onSpotClosureRatePct =
        totalNcs > 0 ? ((onSpotClosedNcs / totalNcs) * 100).round() : 0;

    final monthlySeries = _fyMonths
        .map(
          (entry) => MonthlyAuditPoint(
            label: entry.$2,
            month: entry.$1,
            plannedCount: monthlyPlanned[entry.$1] ?? 0,
            approvedCount: monthlyApproved[entry.$1] ?? 0,
          ),
        )
        .toList();

    final allSites = <String>{
      ...sitePlanned.keys,
      ...siteCompleted.keys,
    };
    final siteRankings = allSites.map((siteName) {
      final planned = sitePlanned[siteName] ?? 0;
      final completed = siteCompleted[siteName] ?? 0;
      final avgOver = completed > 0
          ? (siteOverallScoreSum[siteName] ?? 0.0) / completed
          : 0.0;
      final avgComp = completed > 0
          ? (siteComplianceSum[siteName] ?? 0.0) / completed
          : 0.0;
      final avgWork = completed > 0
          ? (siteWorkmanScoreSum[siteName] ?? 0.0) / completed
          : 0.0;
      final avgWorkComp = completed > 0
          ? (siteWorkmanComplianceSum[siteName] ?? 0.0) / completed
          : 0.0;
      return SitePerformanceStat(
        siteName: siteName,
        stateName: siteStates[siteName] ?? '',
        planned: planned,
        completed: completed,
        avgOverallScore: double.parse(avgOver.toStringAsFixed(1)),
        avgCompliancePct: double.parse(avgComp.toStringAsFixed(1)),
        avgWorkmanScore: double.parse(avgWork.toStringAsFixed(1)),
        avgWorkmanCompliancePct: double.parse(avgWorkComp.toStringAsFixed(1)),
        openNcs: siteOpenNcs[siteName] ?? 0,
      );
    }).toList()
      ..sort((a, b) {
        final cmp = b.completionPct.compareTo(a.completionPct);
        if (cmp != 0) return cmp;
        return b.completed.compareTo(a.completed);
      });

    final auditorStats = auditorMap.values.map((m) {
      final avg = m.approved > 0
          ? double.parse((m.scoreSum / m.approved).toStringAsFixed(1))
          : 0.0;
      final avgWork = m.approved > 0
          ? double.parse((m.workmanScoreSum / m.approved).toStringAsFixed(1))
          : 0.0;
      return AuditorPerformanceStat(
        auditorName: m.name,
        submitted: m.submitted,
        approved: m.approved,
        corrections: m.corrections,
        avgScore: avg,
        avgWorkmanScore: avgWork,
      );
    }).toList()
      ..sort((a, b) => b.submitted.compareTo(a.submitted));

    final topNcCategories = ncCategoryCounts.entries
        .map((e) => NcCategoryStat(category: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    return ManagementAnalyticsReport(
      totalPlanned: totalPlanned,
      totalApprovedAudits: totalApprovedAudits,
      completionRatePct: completionRatePct,
      pendingReviewsCount: pendingReviewsCount,
      pendingPlansCount: pendingPlansCount,
      avgOverallScore: avgOverallScore,
      avgCompliancePct: avgCompliancePct,
      avgWorkmanScore: avgWorkmanScore,
      avgWorkmanCompliancePct: avgWorkmanCompliancePct,
      totalNcs: totalNcs,
      cfCount: cfCount,
      mcfCount: mcfCount,
      aobsCount: aobsCount,
      openNcs: openNcs,
      onSpotClosedNcs: onSpotClosedNcs,
      onSpotClosureRatePct: onSpotClosureRatePct,
      monthlySeries: monthlySeries,
      siteRankings: siteRankings,
      auditorStats: auditorStats,
      topNcCategories: topNcCategories.take(6).toList(),
    );
  }
}

class _AuditorMutable {
  final String name;
  int submitted = 0;
  int approved = 0;
  int corrections = 0;
  double scoreSum = 0.0;
  double workmanScoreSum = 0.0;

  _AuditorMutable(this.name);

  void recordApproved(double overallScore, double workmanScore) {
    approved++;
    scoreSum += overallScore;
    workmanScoreSum += workmanScore;
  }
}
