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

  OmsNcFeedSnapshot? _lastFeed;
  bool? _lastFyOnly;
  String? _lastSite;
  late List<String> _cachedSites;
  late OmsScoreSummary _cachedSummary;

  void _refreshMemoized() {
    if (identical(_lastFeed, widget.feed) &&
        _lastFyOnly == _currentFyOnly &&
        _lastSite == _selectedSite) {
      return;
    }

    _cachedSites = _collectSites(widget.feed);
    if (_selectedSite != 'All Sites' && !_cachedSites.contains(_selectedSite)) {
      _selectedSite = 'All Sites';
    }

    _cachedSummary = widget.feed.computeScore(
      siteFilter: _selectedSite == 'All Sites' ? null : _selectedSite,
      currentFyOnly: _currentFyOnly,
    );

    _lastFeed = widget.feed;
    _lastFyOnly = _currentFyOnly;
    _lastSite = _selectedSite;
  }

  @override
  Widget build(BuildContext context) {
    _refreshMemoized();
    final sites = _cachedSites;
    final summary = _cachedSummary;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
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
                      selectedColor:
                          const Color(0xFF00897B).withValues(alpha: 0.16),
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
                      selectedColor:
                          const Color(0xFF00897B).withValues(alpha: 0.16),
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
                        color: const Color(0xFF10B981),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildVelocityCard(
                        context: context,
                        title: 'Avg Days Close',
                        value: '${summary.avgDaysToClose.toStringAsFixed(1)}d',
                        color: const Color(0xFF0284C7),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildVelocityCard(
                        context: context,
                        title: 'First-Time Pass',
                        value: '${summary.firstTimeApprovalPct.round()}%',
                        color: const Color(0xFF6366F1),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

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

                // Turbine Scorecard Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Turbine Scorecard',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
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
                if (summary.turbineScores.isEmpty) _buildEmptyScoreCard(context),
              ],
            ),
          ),
        ),
        if (summary.turbineScores.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: summary.turbineScores.length,
              itemBuilder: (context, index) =>
                  _buildTurbineScoreRow(context, summary.turbineScores[index]),
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 20),
        ),
      ],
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Site Quality Summary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'NC Closed ${summary.closureRatePct.round()}%',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${summary.totalAudits} Approved Audits, ${summary.totalNcs} Total NCs',
            style: const TextStyle(
              fontSize: 12,
              color: Colors.white70,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildHeroRingTile(
                  label: 'Overall',
                  score: summary.avgOverallScore,
                  compliancePct: summary.avgOverallCompliance,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildHeroRingTile(
                  label: 'Workman',
                  score: summary.avgWorkmanScore,
                  compliancePct: summary.avgWorkmanCompliance,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroRingTile({
    required String label,
    required double score,
    required double compliancePct,
  }) {
    final ratio = (score / 15.0).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 54,
                  height: 54,
                  child: CircularProgressIndicator(
                    value: ratio,
                    strokeWidth: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                Text(
                  score.toStringAsFixed(1),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${compliancePct.round()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVelocityCard({
    required BuildContext context,
    required String title,
    required String value,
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
          Text(
            value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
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
    Color colorForScore(double s) => s >= 12.0
        ? const Color(0xFF10B981)
        : (s >= 9.0 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    final overallColor = colorForScore(entry.overallScore);
    final workmanColor = colorForScore(entry.workmanScore);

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
                      entry.turbine,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${entry.site}, ${entry.closedNcs}/${entry.totalNcs} NCs closed',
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
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildScoreBadge(
                  label: 'Overall',
                  score: entry.overallScore,
                  compliancePct: entry.overallCompliance,
                  color: overallColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildScoreBadge(
                  label: 'Workman',
                  score: entry.workmanScore,
                  compliancePct: entry.workmanCompliance,
                  color: workmanColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScoreBadge({
    required String label,
    required double score,
    required double compliancePct,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '${score.toStringAsFixed(1)}/15 (${compliancePct.round()}%)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ),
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
      child: const Center(
        child: Text(
          'No Scored Audits Yet',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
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
