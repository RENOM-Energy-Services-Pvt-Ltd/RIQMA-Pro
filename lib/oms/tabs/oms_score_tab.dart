import 'package:flutter/material.dart';

import '../models/oms_score_summary.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';

/// Quality Score & Closure Efficiency scorecard tab for OMS & Management.
class OmsScoreTab extends StatefulWidget {
  final OmsUserProfile userProfile;
  final OmsNcFeedSnapshot feed;

  const OmsScoreTab({
    required this.userProfile,
    required this.feed,
    super.key,
  });

  @override
  State<OmsScoreTab> createState() => _OmsScoreTabState();
}

class _OmsScoreTabState extends State<OmsScoreTab> {
  bool _currentFyOnly = true;
  String _selectedSite = 'All Sites';

  @override
  Widget build(BuildContext context) {
    final sites = _collectSites(widget.feed);
    if (_selectedSite != 'All Sites' && !sites.contains(_selectedSite)) {
      _selectedSite = 'All Sites';
    }

    final summary = widget.feed.computeScore(
      siteFilter: _selectedSite == 'All Sites' ? null : _selectedSite,
      currentFyOnly: _currentFyOnly,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + Period Filter
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Quality Score',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              ChoiceChip(
                label: const Text('Current FY'),
                selected: _currentFyOnly,
                onSelected: (_) => setState(() => _currentFyOnly = true),
                selectedColor: const Color(0xFF00897B).withValues(alpha: 0.16),
                labelStyle: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: _currentFyOnly
                      ? const Color(0xFF00897B)
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('All Time'),
                selected: !_currentFyOnly,
                onSelected: (_) => setState(() => _currentFyOnly = false),
                selectedColor: const Color(0xFF00897B).withValues(alpha: 0.16),
                labelStyle: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: !_currentFyOnly
                      ? const Color(0xFF00897B)
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
          if (sites.length > 2) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: _buildSiteSelector(sites),
            ),
          ],
          const SizedBox(height: 14),

          // Hero Quality Score Card
          _buildHeroScoreCard(context, summary),
          const SizedBox(height: 14),

          // Closure Velocity Row
          Row(
            children: [
              Expanded(
                child: _buildVelocityCard(
                  context: context,
                  title: 'On-Time (<=15d)',
                  value: '${summary.onTimeClosurePct.round()}%',
                  icon: Icons.timer_outlined,
                  color: const Color(0xFF10B981),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildVelocityCard(
                  context: context,
                  title: 'Avg Days Close',
                  value: '${summary.avgDaysToClose.toStringAsFixed(1)}d',
                  icon: Icons.speed_rounded,
                  color: const Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildVelocityCard(
                  context: context,
                  title: 'First-Time Pass',
                  value: '${summary.firstTimeApprovalPct.round()}%',
                  icon: Icons.verified_outlined,
                  color: const Color(0xFF6366F1),
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),

          // Category NC Closure Breakdown
          if (summary.categoryBreakdowns.isNotEmpty) ...[
            const Text(
              'Subsystem NC Compliance',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 10),
            _buildCategoryBreakdownCard(context, summary.categoryBreakdowns),
            const SizedBox(height: 22),
          ],

          // Engineer / Team Leaderboard (for Site Incharge & Manager)
          if ((widget.userProfile.isSiteIncharge ||
                  widget.userProfile.isManager) &&
              summary.engineerLeaderboard.isNotEmpty) ...[
            const Text(
              'Engineer Closure Performance',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 10),
            _buildLeaderboardCard(context, summary.engineerLeaderboard),
            const SizedBox(height: 22),
          ],

          // Turbine Scorecard
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Turbine Scorecard',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              Text(
                '${summary.turbineScores.length} Turbines',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (summary.turbineScores.isEmpty)
            _buildEmptyScoreCard(context)
          else
            ...summary.turbineScores.map(
              (entry) => _buildTurbineScoreRow(context, entry),
            ),
        ],
      ),
    );
  }

  Widget _buildSiteSelector(List<String> sites) {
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

  Widget _buildHeroScoreCard(BuildContext context, OmsScoreSummary summary) {
    final scoreRatio = (summary.avgOverallScore / 15.0).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF00897B), Color(0xFF1565C0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00897B).withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 82,
                height: 82,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 82,
                      height: 82,
                      child: CircularProgressIndicator(
                        value: scoreRatio,
                        strokeWidth: 8,
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          summary.avgOverallScore.toStringAsFixed(1),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            height: 1.0,
                          ),
                        ),
                        const Text(
                          '/ 15.0',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.white70,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Overall Site Quality',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${summary.totalAudits} Approved Audits | ${summary.totalNcs} Total NCs',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _buildHeroSubMetric(
                          'Compliance',
                          '${summary.avgOverallCompliance.round()}%',
                        ),
                        const SizedBox(width: 14),
                        _buildHeroSubMetric(
                          'Workmanship',
                          summary.avgWorkmanScore.toStringAsFixed(1),
                        ),
                        const SizedBox(width: 14),
                        _buildHeroSubMetric(
                          'NC Closed',
                          '${summary.closureRatePct.round()}%',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSubMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildVelocityCard({
    required BuildContext context,
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryBreakdownCard(
    BuildContext context,
    List<CategoryNcBreakdown> items,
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
        children: items.take(8).map((cat) {
          final pct = cat.closureRate.clamp(0.0, 1.0);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        cat.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${cat.closedNcs}/${cat.totalNcs} closed',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct,
                    backgroundColor:
                        const Color(0xFF00897B).withValues(alpha: 0.14),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF00897B),
                    ),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildLeaderboardCard(
    BuildContext context,
    List<EngineerPerformanceEntry> entries,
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
        children: entries.asMap().entries.map((mapEntry) {
          final rank = mapEntry.key + 1;
          final e = mapEntry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: rank == 1
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
                        : const Color(0xFF00897B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '#$rank',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: rank == 1
                          ? const Color(0xFFB45309)
                          : const Color(0xFF00897B),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${e.closedCount} closed | ${e.firstTimeRightPct.round()}% first-time pass',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${e.avgDaysToClose.toStringAsFixed(1)}d',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0284C7),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTurbineScoreRow(
    BuildContext context,
    TurbineScoreEntry entry,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scoreColor = entry.overallScore >= 12.0
        ? const Color(0xFF10B981)
        : (entry.overallScore >= 9.0
            ? const Color(0xFFF59E0B)
            : const Color(0xFFEF4444));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: scoreColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scoreColor.withValues(alpha: 0.4)),
            ),
            child: Column(
              children: [
                Text(
                  entry.overallScore.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: scoreColor,
                  ),
                ),
                Text(
                  '${entry.overallCompliance.round()}%',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: scoreColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.turbine,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${entry.site} | ${entry.closedNcs}/${entry.totalNcs} NCs closed',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (entry.openCf > 0)
            _buildTinyBadge('CF ${entry.openCf}', const Color(0xFFD32F2F)),
          if (entry.openMcf > 0) ...[
            const SizedBox(width: 4),
            _buildTinyBadge('MCF ${entry.openMcf}', const Color(0xFF1565C0)),
          ],
        ],
      ),
    );
  }

  Widget _buildTinyBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _buildEmptyScoreCard(BuildContext context) {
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
      child: const Column(
        children: [
          Icon(Icons.analytics_outlined, size: 40, color: Color(0xFF00897B)),
          SizedBox(height: 8),
          Text(
            'No Scored Audits Yet',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  List<String> _collectSites(OmsNcFeedSnapshot feed) {
    final set = <String>{};
    for (final item in feed.items) {
      if (item.site.isNotEmpty) set.add(item.site);
    }
    final list = set.toList()..sort();
    return ['All Sites', ...list];
  }
}
