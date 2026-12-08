import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';

/// Filter payload passed when navigating from Dashboard to Queue tab.
class OmsQueueFilterRequest {
  final int initialSegmentIndex;
  final NcWorkflowStage? stageFilter;
  final String? severityFilter;
  final bool overdueOnly;

  const OmsQueueFilterRequest({
    this.initialSegmentIndex = 0,
    this.stageFilter,
    this.severityFilter,
    this.overdueOnly = false,
  });
}

/// OMS NC Dashboard showing KPIs, 4-stage pipeline, severity/aging, and turbine performance.
class OmsDashboardTab extends StatefulWidget {
  final OmsUserProfile userProfile;
  final OmsNcFeedSnapshot feed;
  final void Function(OmsQueueFilterRequest request) onNavigateToQueue;
  final void Function(List<OmsNcItem> items, String title) onOpenTurbineNcs;

  const OmsDashboardTab({
    required this.userProfile,
    required this.feed,
    required this.onNavigateToQueue,
    required this.onOpenTurbineNcs,
    super.key,
  });

  @override
  State<OmsDashboardTab> createState() => _OmsDashboardTabState();
}

class _OmsDashboardTabState extends State<OmsDashboardTab> {
  String _selectedSite = 'All Sites';

  @override
  Widget build(BuildContext context) {
    final items = widget.feed.items;
    final availableSites = _collectSites(items);
    if (_selectedSite != 'All Sites' && !availableSites.contains(_selectedSite)) {
      _selectedSite = 'All Sites';
    }

    final scopedItems = _selectedSite == 'All Sites'
        ? items
        : items.where((i) => i.site == _selectedSite).toList();

    final totalNcs = scopedItems.length;
    final openEngineerCount =
        scopedItems.where((i) => i.stage.canEngineerAct).length;
    final reworkEngineerCount =
        scopedItems.where((i) => i.stage == NcWorkflowStage.reworkEngineer).length;
    final inchargePendingCount =
        scopedItems.where((i) => i.stage.canInchargeAct).length;
    final auditorPendingCount =
        scopedItems.where((i) => i.stage.canAuditorAct).length;
    final managerPendingCount =
        scopedItems.where((i) => i.stage.canManagerAct).length;
    final inReviewCount =
        inchargePendingCount + auditorPendingCount + managerPendingCount;
    final closedCount = scopedItems.where((i) => i.stage.isClosed).length;
    final closureRate =
        totalNcs > 0 ? ((closedCount / totalNcs) * 100).round() : 100;

    final openItems = scopedItems.where((i) => !i.stage.isClosed).toList();
    final cfOpen = openItems.where((i) => i.severity == 'CF').length;
    final mcfOpen = openItems.where((i) => i.severity == 'MCF').length;
    final aobsOpen = openItems.where((i) => i.severity == 'Aobs').length;

    final age0to7 = openItems.where((i) => i.daysOpen <= 7).length;
    final age8to15 =
        openItems.where((i) => i.daysOpen >= 8 && i.daysOpen <= 15).length;
    final age16to30 =
        openItems.where((i) => i.daysOpen >= 16 && i.daysOpen <= 30).length;
    final age30Plus = openItems.where((i) => i.daysOpen > 30).length;

    final turbineGroups = _groupByTurbine(scopedItems);
    final engineerWorkload = _groupEngineerWorkload(scopedItems);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Site: ${widget.userProfile.scopeSummary}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _buildFyBadge(),
            ],
          ),
          if (availableSites.length > 2) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: _buildSiteDropdown(availableSites),
            ),
          ],
          const SizedBox(height: 16),

          // Role Priority Banner
          if (widget.userProfile.isSiteIncharge && inchargePendingCount > 0) ...[
            _buildPriorityBanner(
              context: context,
              title: '$inchargePendingCount Closures Awaiting Your Review',
              subtitle:
                  'Verify engineer actions and forward approved closures to Auditor.',
              buttonLabel: 'Review Now',
              color: const Color(0xFF0284C7),
              onTap: () => widget.onNavigateToQueue(
                const OmsQueueFilterRequest(initialSegmentIndex: 0),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.userProfile.isSiteEngineer && reworkEngineerCount > 0) ...[
            _buildPriorityBanner(
              context: context,
              title: '$reworkEngineerCount Returned NCs Need Rework',
              subtitle:
                  'Review remarks from reviewer and resubmit updated proof photos.',
              buttonLabel: 'Fix Now',
              color: const Color(0xFFD97706),
              onTap: () => widget.onNavigateToQueue(
                const OmsQueueFilterRequest(
                  initialSegmentIndex: 0,
                  stageFilter: NcWorkflowStage.reworkEngineer,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 2x2 KPI Summary Grid
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildMetricCard(
                    context: context,
                    title: 'Open NCs',
                    value: '$openEngineerCount',
                    subtitle: reworkEngineerCount > 0
                        ? '$reworkEngineerCount rework'
                        : 'Action pending',
                    accentColor: const Color(0xFFEF4444),
                    onTap: () => widget.onNavigateToQueue(
                      OmsQueueFilterRequest(
                        initialSegmentIndex:
                            widget.userProfile.isSiteIncharge ? 1 : 0,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildMetricCard(
                    context: context,
                    title: 'In Review',
                    value: '$inReviewCount',
                    accentColor: const Color(0xFFF59E0B),
                    onTap: () => widget.onNavigateToQueue(
                      OmsQueueFilterRequest(
                        initialSegmentIndex:
                            widget.userProfile.isSiteIncharge ? 0 : 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildMetricCard(
                    context: context,
                    title: 'Closed (Approved)',
                    value: '$closedCount',
                    subtitle: 'Of $totalNcs total NCs',
                    accentColor: const Color(0xFF10B981),
                    onTap: () => widget.onNavigateToQueue(
                      const OmsQueueFilterRequest(initialSegmentIndex: 2),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildMetricCard(
                    context: context,
                    title: 'Closure Rate',
                    value: '$closureRate%',
                    subtitle: 'Of $totalNcs total NCs',
                    accentColor: const Color(0xFF6366F1),
                    onTap: () => widget.onNavigateToQueue(
                      const OmsQueueFilterRequest(initialSegmentIndex: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // Severity & Aging Card
          const Text(
            'Open NC Severity & Aging',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 10),
          _buildSeverityAndAgingCard(
            context: context,
            totalOpen: openItems.length,
            cfCount: cfOpen,
            mcfCount: mcfOpen,
            aobsCount: aobsOpen,
            age0to7: age0to7,
            age8to15: age8to15,
            age16to30: age16to30,
            age30Plus: age30Plus,
          ),

          if (widget.userProfile.isSiteIncharge &&
              engineerWorkload.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Text(
              'Engineer Workload',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 10),
            _buildEngineerWorkloadCard(context, engineerWorkload),
          ],

          const SizedBox(height: 22),

          // Turbine Performance List
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Turbine NC Progress',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              Text(
                '${turbineGroups.length} Turbines',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (turbineGroups.isEmpty)
            _buildEmptyStateCard(context)
          else
            ...turbineGroups.map(
              (group) => _buildTurbineRow(context: context, group: group),
            ),
        ],
      ),
    );
  }

  Widget _buildFyBadge() {
    final now = DateTime.now();
    final startYear = now.month >= 4 ? now.year : now.year - 1;
    final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF00897B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF00897B).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.calendar_today_rounded,
            size: 13,
            color: Color(0xFF00897B),
          ),
          const SizedBox(width: 5),
          Text(
            'FY $startYear-$endShort',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF00897B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteDropdown(List<String> sites) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.25),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedSite,
          isDense: true,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          items: sites
              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _selectedSite = val);
          },
        ),
      ),
    );
  }

  Widget _buildPriorityBanner({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: isDark ? 0.25 : 0.14),
            color.withValues(alpha: isDark ? 0.14 : 0.06),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 1.3),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: onTap,
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: Text(
              buttonLabel,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required BuildContext context,
    required String title,
    required String value,
    required Color accentColor,
    required VoidCallback onTap,
    String? subtitle,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: isDark ? 0.08 : 0.09),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: accentColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSeverityAndAgingCard({
    required BuildContext context,
    required int totalOpen,
    required int cfCount,
    required int mcfCount,
    required int aobsCount,
    required int age0to7,
    required int age8to15,
    required int age16to30,
    required int age30Plus,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 116,
                height: 116,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(116, 116),
                      painter: _SeverityDonutChartPainter(
                        cfCount: cfCount,
                        mcfCount: mcfCount,
                        aobsCount: aobsCount,
                        trackColor: isDark
                            ? Colors.white12
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$totalOpen',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Open NCs',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSeverityLegendItem(
                      context: context,
                      label: 'CF (Critical Finding)',
                      count: cfCount,
                      total: totalOpen,
                      color: const Color(0xFFD32F2F),
                    ),
                    const SizedBox(height: 10),
                    _buildSeverityLegendItem(
                      context: context,
                      label: 'MCF (Moderate Critical Finding)',
                      count: mcfCount,
                      total: totalOpen,
                      color: const Color(0xFF1565C0),
                    ),
                    const SizedBox(height: 10),
                    _buildSeverityLegendItem(
                      context: context,
                      label: 'Aobs (Observation)',
                      count: aobsCount,
                      total: totalOpen,
                      color: const Color(0xFF334155),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 22),
          Text(
            'Aging Buckets (Active NCs)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildAgingChip(
                  '0-7d',
                  age0to7,
                  const Color(0xFF10B981),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildAgingChip(
                  '8-15d',
                  age8to15,
                  const Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildAgingChip(
                  '16-30d',
                  age16to30,
                  const Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildAgingChip(
                  '30+d',
                  age30Plus,
                  const Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSeverityLegendItem({
    required BuildContext context,
    required String label,
    required int count,
    required int total,
    required Color color,
  }) {
    final pct = total > 0 ? ((count / total) * 100).round() : 0;
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$count ($pct%)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildAgingChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEngineerWorkloadCard(
    BuildContext context,
    List<_EngineerWorkload> list,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: list.map((w) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor:
                      const Color(0xFF00897B).withValues(alpha: 0.15),
                  child: Text(
                    w.name.isNotEmpty ? w.name[0].toUpperCase() : 'E',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF00897B),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    w.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _buildSmallCountBadge('Open ${w.openCount}', Colors.red.shade700),
                const SizedBox(width: 6),
                _buildSmallCountBadge(
                  'Closed ${w.closedCount}',
                  Colors.green.shade700,
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSmallCountBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildTurbineRow({
    required BuildContext context,
    required _TurbineGroup group,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pct = group.total > 0 ? group.closed / group.total : 1.0;
    final pctInt = (pct * 100).round();
    final Color statusColor;
    if (pctInt >= 80) {
      statusColor = const Color(0xFF10B981);
    } else if (pctInt >= 40) {
      statusColor = const Color(0xFFF59E0B);
    } else {
      statusColor = const Color(0xFFEF4444);
    }

    return InkWell(
      onTap: () => widget.onOpenTurbineNcs(
        group.items,
        '${group.site} | ${group.turbine}',
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.turbine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${group.site} | ${group.closed} of ${group.total} NCs closed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    '$pctInt%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct.clamp(0.0, 1.0),
                backgroundColor: statusColor.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                minHeight: 7,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyStateCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        children: [
          Icon(
            Icons.verified_outlined,
            size: 42,
            color: const Color(0xFF00897B).withValues(alpha: 0.7),
          ),
          const SizedBox(height: 10),
          const Text(
            'No Non-Conformances Found',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Approved audits with open or closed NC points for your assigned site will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  List<String> _collectSites(List<OmsNcItem> items) {
    final set = <String>{};
    for (final item in items) {
      if (item.site.isNotEmpty) set.add(item.site);
    }
    final list = set.toList()..sort();
    return ['All Sites', ...list];
  }

  List<_TurbineGroup> _groupByTurbine(List<OmsNcItem> items) {
    final map = <String, List<OmsNcItem>>{};
    for (final item in items) {
      final key = '${item.site}__${item.turbine}';
      map.putIfAbsent(key, () => []).add(item);
    }
    final groups = map.values.map((list) {
      final closed = list.where((i) => i.stage.isClosed).length;
      return _TurbineGroup(
        site: list.first.site,
        turbine: list.first.turbine,
        items: list,
        total: list.length,
        closed: closed,
      );
    }).toList()
      ..sort((a, b) => (b.total - b.closed).compareTo(a.total - a.closed));
    return groups;
  }

  List<_EngineerWorkload> _groupEngineerWorkload(List<OmsNcItem> items) {
    final map = <String, _EngineerWorkload>{};
    for (final item in items) {
      final name = item.assignedEngineerName.isNotEmpty
          ? item.assignedEngineerName
          : item.engineerSubmittedBy;
      if (name.isEmpty) continue;
      final existing = map.putIfAbsent(name, () => _EngineerWorkload(name: name));
      if (item.stage.isClosed) {
        existing.closedCount++;
      } else {
        existing.openCount++;
      }
    }
    return map.values.toList()
      ..sort((a, b) => b.openCount.compareTo(a.openCount));
  }
}

class _TurbineGroup {
  final String site;
  final String turbine;
  final List<OmsNcItem> items;
  final int total;
  final int closed;

  const _TurbineGroup({
    required this.site,
    required this.turbine,
    required this.items,
    required this.total,
    required this.closed,
  });
}

class _EngineerWorkload {
  final String name;
  int openCount = 0;
  int closedCount = 0;

  _EngineerWorkload({required this.name});
}

class _SeverityDonutChartPainter extends CustomPainter {
  final int cfCount;
  final int mcfCount;
  final int aobsCount;
  final Color trackColor;

  _SeverityDonutChartPainter({
    required this.cfCount,
    required this.mcfCount,
    required this.aobsCount,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = cfCount + mcfCount + aobsCount;
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 14.0;
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final basePaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, basePaint);

    if (total <= 0) return;

    final segments = <(int count, Color color)>[
      (cfCount, const Color(0xFFD32F2F)),
      (mcfCount, const Color(0xFF1565C0)),
      (aobsCount, const Color(0xFF334155)),
    ].where((s) => s.$1 > 0).toList();

    final hasGap = segments.length > 1;
    final gapAngle = hasGap ? 0.05 : 0.0;
    final availableSweep = (2 * math.pi) - (gapAngle * segments.length);

    var startAngle = -math.pi / 2;
    for (final seg in segments) {
      final sweep = (seg.$1 / total) * availableSweep;
      final paint = Paint()
        ..color = seg.$2
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep + gapAngle;
    }
  }

  @override
  bool shouldRepaint(covariant _SeverityDonutChartPainter oldDelegate) {
    return oldDelegate.cfCount != cfCount ||
        oldDelegate.mcfCount != mcfCount ||
        oldDelegate.aobsCount != aobsCount ||
        oldDelegate.trackColor != trackColor;
  }
}
