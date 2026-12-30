import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../widgets/app_skeleton.dart';
import '../services/manager_analytics_service.dart';
import '../services/manager_audit_service.dart';
import '../services/manager_mis_sync_service.dart';
import '../services/manager_planning_service.dart';

/// Executive Quality Analytics tab for Manager, Admin, and SuperAdmin roles.
class ManagerAnalyticsTab extends StatefulWidget {
  /// Active management session.
  final UserSession session;

  /// Live list of accessible audit submissions.
  final List<AuditSubmissionItem> audits;

  /// Live list of accessible plans.
  final List<PlanItem> plans;

  /// Whether streams are still loading initial snapshots.
  final bool isLoading;

  /// Creates a [ManagerAnalyticsTab].
  const ManagerAnalyticsTab({
    required this.session,
    required this.audits,
    required this.plans,
    required this.isLoading,
    super.key,
  });

  @override
  State<ManagerAnalyticsTab> createState() => _ManagerAnalyticsTabState();
}

class _ManagerAnalyticsTabState extends State<ManagerAnalyticsTab> {
  late String _selectedFy;
  AnalyticsPeriod _selectedPeriod = AnalyticsPeriod.ytd;
  String? _selectedState;
  String? _selectedSite;

  List<AuditSubmissionItem>? _lastAudits;
  List<PlanItem>? _lastPlans;
  String? _lastFy;
  AnalyticsPeriod? _lastPeriod;
  String? _lastState;
  String? _lastSite;

  late List<String> _cachedFyOptions;
  late List<String> _cachedStates;
  late List<String> _cachedSites;
  late ManagementAnalyticsReport _cachedReport;

  @override
  void initState() {
    super.initState();
    _selectedFy = ManagerMisSyncService.getFinancialYearLabel(DateTime.now());
    _refreshMemoized();
    ManagerAnalyticsService.preloadMasterLookups().then((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  void _refreshMemoized() {
    if (identical(_lastAudits, widget.audits) &&
        identical(_lastPlans, widget.plans) &&
        _lastFy == _selectedFy &&
        _lastPeriod == _selectedPeriod &&
        _lastState == _selectedState &&
        _lastSite == _selectedSite) {
      return;
    }

    _cachedFyOptions = ManagerAnalyticsService.availableFinancialYears(
      widget.plans,
      widget.audits,
    );
    if (!_cachedFyOptions.contains(_selectedFy) && _cachedFyOptions.isNotEmpty) {
      _selectedFy = _cachedFyOptions.first;
    }

    _cachedStates = <String>{
      ...widget.plans.map((p) => p.state),
      ...widget.audits.map((a) => a.state),
    }.where((s) => s.isNotEmpty).toList()
      ..sort();

    _cachedSites = <String>{
      ...widget.plans
          .where((p) => _selectedState == null || p.state == _selectedState)
          .map((p) => p.siteName),
      ...widget.audits
          .where((a) => _selectedState == null || a.state == _selectedState)
          .map((a) => a.site),
    }.where((s) => s.isNotEmpty).toList()
      ..sort();

    _cachedReport = ManagerAnalyticsService.compute(
      plans: widget.plans,
      audits: widget.audits,
      filter: AnalyticsFilter(
        financialYear: _selectedFy,
        period: _selectedPeriod,
        state: _selectedState,
        site: _selectedSite,
      ),
    );

    _lastAudits = widget.audits;
    _lastPlans = widget.plans;
    _lastFy = _selectedFy;
    _lastPeriod = _selectedPeriod;
    _lastState = _selectedState;
    _lastSite = _selectedSite;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading && widget.audits.isEmpty && widget.plans.isEmpty) {
      return AppSkeleton.analytics(context);
    }

    _refreshMemoized();
    final fyOptions = _cachedFyOptions;
    final states = _cachedStates;
    final sites = _cachedSites;
    final report = _cachedReport;

    return Container(
      color: AppDesignTokens.canvas(context),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        children: [
          const CleanSectionHeader(title: 'Quality Analytics'),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                CleanFilterChip(
                  label: 'FY',
                  selectedValue: _selectedFy,
                  onTap: () => _openPicker(
                    title: 'Select Financial Year',
                    options: fyOptions,
                    current: _selectedFy,
                    allowClear: false,
                    onSelected: (v) {
                      if (v != null) setState(() => _selectedFy = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                CleanFilterChip(
                  label: 'Period',
                  selectedValue: _periodLabel(_selectedPeriod),
                  onTap: () => _openPicker(
                    title: 'Select Period',
                    options: const ['Month', 'Quarter', 'YTD', 'All'],
                    current: _periodLabel(_selectedPeriod),
                    allowClear: false,
                    onSelected: (v) {
                      if (v != null) {
                        setState(() => _selectedPeriod = _parsePeriod(v));
                      }
                    },
                  ),
                ),
                if (widget.session.hasAllStateAccess) ...[
                  const SizedBox(width: 8),
                  CleanFilterChip(
                    label: 'State',
                    selectedValue: _selectedState,
                    onTap: () => _openPicker(
                      title: 'Select State',
                      options: states,
                      current: _selectedState,
                      onSelected: (v) => setState(() {
                        _selectedState = v;
                        _selectedSite = null;
                      }),
                    ),
                    onClear: () => setState(() {
                      _selectedState = null;
                      _selectedSite = null;
                    }),
                  ),
                ],
                const SizedBox(width: 8),
                CleanFilterChip(
                  label: 'Site',
                  selectedValue: _selectedSite,
                  onTap: () => _openPicker(
                    title: 'Select Site',
                    options: sites,
                    current: _selectedSite,
                    onSelected: (v) => setState(() => _selectedSite = v),
                  ),
                  onClear: () => setState(() => _selectedSite = null),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Quality Score KPI Row
          Row(
            children: [
              Expanded(
                child: CleanMetricCard(
                  label: 'Overall Score',
                  value: '${report.avgOverallScore}/15',
                  subtext: '${report.avgCompliancePct}% compliance',
                  accentColor: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.approved,
                  ).fg,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Workman Score',
                  value: '${report.avgWorkmanScore}/15',
                  subtext: '${report.avgWorkmanCompliancePct}% compliance',
                  accentColor: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.info,
                  ).fg,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Operational KPI Row
          Row(
            children: [
              Expanded(
                child: CleanMetricCard(
                  label: 'Completion',
                  value: '${report.completionRatePct}%',
                  subtext:
                      '${report.totalApprovedAudits}/${report.totalPlanned}',
                  progress: report.totalPlanned > 0
                      ? report.totalApprovedAudits / report.totalPlanned
                      : 0.0,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Open NCs',
                  value: '${report.openNcs}',
                  subtext: 'Of ${report.totalNcs} total',
                  accentColor: report.openNcs > 0
                      ? AppDesignTokens.badgeColors(
                          context,
                          CleanBadgeTone.cf,
                        ).fg
                      : AppDesignTokens.primaryText(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Closure During Audit',
                  value: '${report.onSpotClosureRatePct}%',
                  subtext: '${report.onSpotClosedNcs} closed',
                  accentColor: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.info,
                  ).fg,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Monthly Trend Chart
          const CleanSectionHeader(
            title: 'Monthly Trend',
            trailingText: 'Planned vs Approved',
          ),
          const SizedBox(height: 10),
          _buildMonthlyChartCard(context, report.monthlySeries),
          const SizedBox(height: 22),

          // NC Severity Split
          CleanSectionHeader(
            title: 'NC Severity Distribution',
            trailingText: '${report.totalNcs} NCs',
          ),
          const SizedBox(height: 10),
          _buildSeverityBreakdownCard(context, report),
          const SizedBox(height: 22),

          // Site Performance Rankings
          CleanSectionHeader(
            title: 'Site Performance',
            trailingText: '${report.siteRankings.length} Sites',
          ),
          const SizedBox(height: 10),
          if (report.siteRankings.isEmpty)
            const CleanEmptyState(title: 'No site analytics available')
          else
            ...report.siteRankings.take(8).map((s) => _buildSiteCard(context, s)),
          const SizedBox(height: 22),

          // Auditor Performance
          const CleanSectionHeader(title: 'Auditor Performance'),
          const SizedBox(height: 10),
          if (report.auditorStats.isEmpty)
            const CleanEmptyState(title: 'No auditor submissions yet')
          else
            _buildAuditorTableCard(context, report.auditorStats),
          const SizedBox(height: 22),

          // Top NC Categories
          const CleanSectionHeader(title: 'Top NC Categories'),
          const SizedBox(height: 10),
          if (report.topNcCategories.isEmpty)
            const CleanEmptyState(title: 'No NC categories recorded')
          else
            _buildTopCategoriesCard(context, report.topNcCategories),
        ],
      ),
    );
  }

  Widget _buildMonthlyChartCard(
    BuildContext context,
    List<MonthlyAuditPoint> series,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plannedColor =
        isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
    final approvedColor = AppDesignTokens.brandColor(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CleanStatusPill(
                label: 'Planned',
                tone: CleanBadgeTone.neutral,
                compact: true,
              ),
              SizedBox(width: 8),
              CleanStatusPill(
                label: 'Approved',
                tone: CleanBadgeTone.approved,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 160,
            width: double.infinity,
            child: CustomPaint(
              painter: _MonthlyBarChartPainter(
                series: series,
                plannedColor: plannedColor,
                approvedColor: approvedColor,
                labelColor: AppDesignTokens.mutedText(context),
                gridColor: AppDesignTokens.hairlineBorder(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeverityBreakdownCard(
    BuildContext context,
    ManagementAnalyticsReport report,
  ) {
    final total = report.cfCount + report.mcfCount + report.aobsCount;
    final cfPct = total > 0 ? ((report.cfCount / total) * 100).round() : 0;
    final mcfPct = total > 0 ? ((report.mcfCount / total) * 100).round() : 0;
    final aobsPct = total > 0 ? ((report.aobsCount / total) * 100).round() : 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: total == 0
                  ? Container(color: AppDesignTokens.subtleSurface(context))
                  : Row(
                      children: [
                        if (report.cfCount > 0)
                          Flexible(
                            flex: report.cfCount,
                            child: Container(color: const Color(0xFFEF4444)),
                          ),
                        if (report.mcfCount > 0)
                          Flexible(
                            flex: report.mcfCount,
                            child: Container(color: const Color(0xFFF59E0B)),
                          ),
                        if (report.aobsCount > 0)
                          Flexible(
                            flex: report.aobsCount,
                            child: Container(color: const Color(0xFF0284C7)),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 14),
          CleanKeyValueGrid(
            columns: 3,
            items: [
              CleanKeyValue(
                label: 'CF',
                value: '${report.cfCount} ($cfPct%)',
              ),
              CleanKeyValue(
                label: 'MCF',
                value: '${report.mcfCount} ($mcfPct%)',
              ),
              CleanKeyValue(
                label: 'Aobs',
                value: '${report.aobsCount} ($aobsPct%)',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSiteCard(BuildContext context, SitePerformanceStat site) {
    final pct = site.completionPct;
    final barColor = pct >= 80
        ? AppDesignTokens.badgeColors(context, CleanBadgeTone.approved).fg
        : AppDesignTokens.brandColor(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  site.siteName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.primaryText(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CleanStatusPill(
                label: '$pct%',
                tone: pct >= 80 ? CleanBadgeTone.approved : CleanBadgeTone.info,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          CleanKeyValueGrid(
            columns: 2,
            items: [
              CleanKeyValue(
                label: 'Audits',
                value: '${site.completed}/${site.planned}',
              ),
              CleanKeyValue(
                label: 'Open NCs',
                value: '${site.openNcs}',
              ),
              CleanKeyValue(
                label: 'Overall Score',
                value: '${site.avgOverallScore}/15 (${site.avgCompliancePct}%)',
              ),
              CleanKeyValue(
                label: 'Workman Score',
                value:
                    '${site.avgWorkmanScore}/15 (${site.avgWorkmanCompliancePct}%)',
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: site.completionFraction,
              minHeight: 5,
              backgroundColor: barColor.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditorTableCard(
    BuildContext context,
    List<AuditorPerformanceStat> stats,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < stats.length && i < 10; i++) ...[
            if (i > 0) const Divider(height: 18),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stats[i].auditorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.primaryText(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Submitted ${stats[i].submitted}, Approved ${stats[i].approved}, Correction ${stats[i].corrections}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppDesignTokens.mutedText(context),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    CleanStatusPill(
                      label: 'Overall ${stats[i].avgScore}/15',
                      tone: CleanBadgeTone.approved,
                      compact: true,
                    ),
                    CleanStatusPill(
                      label: 'Workman ${stats[i].avgWorkmanScore}/15',
                      tone: CleanBadgeTone.info,
                      compact: true,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTopCategoriesCard(
    BuildContext context,
    List<NcCategoryStat> categories,
  ) {
    final maxCount =
        categories.isNotEmpty ? math.max(1, categories.first.count) : 1;
    final brand = AppDesignTokens.brandColor(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < categories.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    categories[i].category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${categories[i].count}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.primaryText(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: categories[i].count / maxCount,
                minHeight: 5,
                backgroundColor: brand.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(brand),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _periodLabel(AnalyticsPeriod period) {
    switch (period) {
      case AnalyticsPeriod.month:
        return 'Month';
      case AnalyticsPeriod.quarter:
        return 'Quarter';
      case AnalyticsPeriod.ytd:
        return 'YTD';
      case AnalyticsPeriod.all:
        return 'All';
    }
  }

  AnalyticsPeriod _parsePeriod(String label) {
    switch (label) {
      case 'Month':
        return AnalyticsPeriod.month;
      case 'Quarter':
        return AnalyticsPeriod.quarter;
      case 'YTD':
        return AnalyticsPeriod.ytd;
      default:
        return AnalyticsPeriod.all;
    }
  }

  Future<void> _openPicker({
    required String title,
    required List<String> options,
    required String? current,
    required ValueChanged<String?> onSelected,
    bool allowClear = true,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                child: CleanSectionHeader(
                  title: title,
                  trailingText: (allowClear && current != null) ? 'Clear' : null,
                  onTrailingTap: (allowClear && current != null)
                      ? () {
                          onSelected(null);
                          Navigator.pop(sheetCtx);
                        }
                      : null,
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (c, idx) {
                    final val = options[idx];
                    final isSelected = val == current;
                    return ListTile(
                      title: Text(
                        val,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? AppDesignTokens.brandColor(context)
                              : AppDesignTokens.primaryText(context),
                        ),
                      ),
                      onTap: () {
                        onSelected(val);
                        Navigator.pop(sheetCtx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MonthlyBarChartPainter extends CustomPainter {
  final List<MonthlyAuditPoint> series;
  final Color plannedColor;
  final Color approvedColor;
  final Color labelColor;
  final Color gridColor;

  _MonthlyBarChartPainter({
    required this.series,
    required this.plannedColor,
    required this.approvedColor,
    required this.labelColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty ||
        !size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }

    var maxVal = 1;
    for (final pt in series) {
      if (pt.plannedCount > maxVal) maxVal = pt.plannedCount;
      if (pt.approvedCount > maxVal) maxVal = pt.approvedCount;
    }

    const bottomLabelHeight = 20.0;
    const topPadding = 8.0;
    final chartHeight = size.height - bottomLabelHeight - topPadding;
    if (!chartHeight.isFinite || chartHeight <= 0) return;

    // Subtle horizontal grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var g = 0; g <= 2; g++) {
      final y = topPadding + (chartHeight * (g / 2));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / series.length;
    final barWidth = math.max(4.0, math.min(9.0, slotWidth * 0.28));
    final plannedPaint = Paint()..color = plannedColor;
    final approvedPaint = Paint()..color = approvedColor;

    for (var i = 0; i < series.length; i++) {
      final pt = series[i];
      final centerX = (i * slotWidth) + (slotWidth / 2);

      final plannedH = (pt.plannedCount / maxVal) * chartHeight;
      final approvedH = (pt.approvedCount / maxVal) * chartHeight;

      final plannedRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          centerX - barWidth - 1.5,
          topPadding + chartHeight - plannedH,
          barWidth,
          plannedH,
        ),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(plannedRect, plannedPaint);

      final approvedRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          centerX + 1.5,
          topPadding + chartHeight - approvedH,
          barWidth,
          approvedH,
        ),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(approvedRect, approvedPaint);

      final tp = TextPainter(
        text: TextSpan(
          text: pt.label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centerX - (tp.width / 2), topPadding + chartHeight + 5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyBarChartPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.plannedColor != plannedColor ||
        oldDelegate.approvedColor != approvedColor;
  }
}
