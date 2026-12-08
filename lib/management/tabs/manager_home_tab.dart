import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/screens/oms_review_queue_screen.dart';
import '../../oms/services/oms_nc_repository.dart';
import '../screens/manager_audit_review_screen.dart';
import '../services/manager_analytics_service.dart';
import '../services/manager_audit_service.dart';
import '../services/manager_mis_sync_service.dart';
import '../services/manager_planning_service.dart';

/// Executive overview tab for Manager, Admin, and SuperAdmin roles.
class ManagerHomeTab extends StatelessWidget {
  /// Active management session.
  final UserSession session;

  /// Live list of accessible audit submissions.
  final List<AuditSubmissionItem> audits;

  /// Live list of accessible plans.
  final List<PlanItem> plans;

  /// Whether streams are still loading initial snapshots.
  final bool isLoading;

  /// Callback to navigate straight to Pending Reviews.
  final VoidCallback onOpenPendingReviews;

  /// Callback to navigate straight to Pending Plans.
  final VoidCallback onOpenPendingPlans;

  /// Creates a [ManagerHomeTab].
  const ManagerHomeTab({
    required this.session,
    required this.audits,
    required this.plans,
    required this.isLoading,
    required this.onOpenPendingReviews,
    required this.onOpenPendingPlans,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading && audits.isEmpty && plans.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final currentFy = ManagerMisSyncService.getFinancialYearLabel(DateTime.now());
    final report = ManagerAnalyticsService.compute(
      plans: plans,
      audits: audits,
      filter: AnalyticsFilter(
        financialYear: currentFy,
        period: AnalyticsPeriod.ytd,
      ),
    );

    final pendingAudits = audits
        .where((a) => a.bucket == AuditReviewBucket.pendingReview)
        .toList();
    final pendingPlansCount =
        plans.where((p) => p.bucket == PlanStatusBucket.pending).length;

    return Container(
      color: AppDesignTokens.canvas(context),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 108),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Overview',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: AppDesignTokens.primaryText(context),
                  ),
                ),
              ),
              CleanStatusPill(
                label: currentFy,
                tone: CleanBadgeTone.info,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Priority Action Strip
          Row(
            children: [
              Expanded(
                child: CleanMetricCard(
                  label: 'Pending Reviews',
                  value: '${pendingAudits.length}',
                  accentColor: pendingAudits.isNotEmpty
                      ? AppDesignTokens.badgeColors(
                          context,
                          CleanBadgeTone.pending,
                        ).fg
                      : AppDesignTokens.brandColor(context),
                  onTap: onOpenPendingReviews,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Pending Plans',
                  value: '$pendingPlansCount',
                  accentColor: pendingPlansCount > 0
                      ? AppDesignTokens.badgeColors(
                          context,
                          CleanBadgeTone.info,
                        ).fg
                      : AppDesignTokens.brandColor(context),
                  onTap: onOpenPendingPlans,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          _buildNcApprovalStrip(context),

          // FY Snapshot Row
          Row(
            children: [
              Expanded(
                child: CleanMetricCard(
                  label: 'Planned',
                  value: '${report.totalPlanned}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Approved',
                  value: '${report.totalApprovedAudits}',
                  accentColor: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.approved,
                  ).fg,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CleanMetricCard(
                  label: 'Completion',
                  value: '${report.completionRatePct}%',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Quality Score Pair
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
          const SizedBox(height: 22),

          // Awaiting Review Queue
          CleanSectionHeader(
            title: 'Awaiting Review',
            trailingText: pendingAudits.isNotEmpty ? 'View all' : null,
            onTrailingTap:
                pendingAudits.isNotEmpty ? onOpenPendingReviews : null,
          ),
          const SizedBox(height: 10),
          if (pendingAudits.isEmpty)
            const CleanEmptyState(title: 'No audits pending review')
          else
            ...pendingAudits.take(5).map((audit) {
              return _buildPendingAuditTile(context, audit);
            }),

          const SizedBox(height: 22),

          // Top Sites Snapshot
          CleanSectionHeader(
            title: 'Site Completion',
            trailingText: '${report.siteRankings.length} Sites',
          ),
          const SizedBox(height: 10),
          if (report.siteRankings.isEmpty)
            const CleanEmptyState(title: 'No site plans yet')
          else
            ...report.siteRankings.take(5).map((site) {
              return _buildSiteProgressCard(context, site);
            }),
        ],
      ),
    );
  }

  Widget _buildPendingAuditTile(
    BuildContext context,
    AuditSubmissionItem audit,
  ) {
    final summary = audit.scoreSummary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ManagerAuditReviewScreen(
                  item: audit,
                  session: session,
                ),
              ),
            );
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppDesignTokens.cardSurface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppDesignTokens.hairlineBorder(context),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${audit.site} - ${audit.turbine}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.primaryText(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const CleanStatusPill(
                      label: 'Pending Review',
                      tone: CleanBadgeTone.pending,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                CleanKeyValueGrid(
                  columns: 2,
                  items: [
                    CleanKeyValue(label: 'Auditor', value: audit.auditorName),
                    CleanKeyValue(
                      label: 'Date',
                      value: DateFormat('dd MMM yyyy').format(audit.auditDate),
                    ),
                    CleanKeyValue(
                      label: 'Overall Score',
                      value:
                          '${summary.overallScore}/15 (${summary.overallCompliance.round()}%)',
                    ),
                    CleanKeyValue(
                      label: 'Workman Score',
                      value:
                          '${summary.workmanScore}/15 (${summary.workmanCompliance.round()}%)',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSiteProgressCard(
    BuildContext context,
    SitePerformanceStat site,
  ) {
    final pct = site.completionPct;
    final barColor = pct >= 80
        ? AppDesignTokens.badgeColors(context, CleanBadgeTone.approved).fg
        : (pct >= 40
            ? AppDesignTokens.badgeColors(context, CleanBadgeTone.pending).fg
            : AppDesignTokens.brandColor(context));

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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      site.siteName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${site.completed} of ${site.planned} audits approved',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              CleanStatusPill(
                label: '$pct%',
                tone: pct >= 80
                    ? CleanBadgeTone.approved
                    : (pct >= 40
                        ? CleanBadgeTone.pending
                        : CleanBadgeTone.info),
                compact: true,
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

  Widget _buildNcApprovalStrip(BuildContext context) {
    final profile = OmsUserProfile(
      uid: session.actorId,
      name: session.name,
      email: session.email,
      employeeId: session.username,
      role: OmsUserRole.manager,
      roleDisplay: session.roleLabel,
      teamType: 'management',
      assignedState: session.assignedState ?? '',
      assignedSites: session.assignedSites,
    );

    return StreamBuilder<int>(
      stream: OmsNcRepository.instance.watchPendingActionCount(profile),
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count <= 0) return const SizedBox.shrink();
        final colors = AppDesignTokens.badgeColors(context, CleanBadgeTone.info);
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: CleanMetricCard(
            label: 'OMS NC Closures',
            value: '$count',
            subtext: 'Ready for final approval',
            accentColor: colors.fg,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => OmsReviewQueueScreen(userProfile: profile),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
