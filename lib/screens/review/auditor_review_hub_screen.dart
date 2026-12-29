import 'package:flutter/material.dart';

import '../../core/design/app_design_tokens.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/screens/oms_review_queue_screen.dart';
import '../../oms/services/oms_nc_repository.dart';
import '../../services/audit_self_review_service.dart';
import 'auditor_audit_review_list_screen.dart';

/// Clean, modern Review Hub rendered inside the Auditor Dashboard `Review` tab.
///
/// Gives two clear, non-conflicting options:
/// 1. **NC Review** -> Opens the full existing [OmsReviewQueueScreen] workflow.
/// 2. **Audit Review** -> Opens the full portal-parity [AuditorAuditReviewListScreen]
///    and [PortalAuditSelfReviewScreen] workflow (`riqma-webapp`).
class AuditorReviewHubScreen extends StatelessWidget {
  final OmsUserProfile userProfile;
  final int pendingNcCount;
  final int pendingAuditCount;
  final Stream<OmsNcFeedSnapshot>? ncFeedStreamOverride;
  final Stream<List<AuditorSubmissionRecord>>? auditSubmissionsStreamOverride;

  const AuditorReviewHubScreen({
    required this.userProfile,
    this.pendingNcCount = 0,
    this.pendingAuditCount = 0,
    this.ncFeedStreamOverride,
    this.auditSubmissionsStreamOverride,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA);
    final bottomInset = MediaQuery.paddingOf(context).bottom + 104;
    final totalPending = pendingNcCount + pendingAuditCount;

    return ColoredBox(
      color: bgColor,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 18, 16, bottomInset),
        children: [
          // ── Modern Header Summary Banner ──
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF00897B), Color(0xFF0F4C81)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00897B).withValues(alpha: 0.24),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.rate_review_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Review Center',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Synced live with RIQMA Web Portal',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white70,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (totalPending > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '$totalPending Pending',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F4C81),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _buildBannerStat(
                      label: 'NC Queue',
                      value: '$pendingNcCount',
                    ),
                    const SizedBox(width: 10),
                    _buildBannerStat(
                      label: 'Audit Drafts',
                      value: '$pendingAuditCount',
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          Text(
            'Choose Review Workflow',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: isDark ? Colors.white70 : const Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 12),

          // ── Option 1: NC Review (existing OmsReviewQueueScreen workflow) ──
          _ReviewOptionCard(
            title: 'NC Review',
            subtitle:
                'Verify site NC closures, inspect before/after evidence photos, and approve or return to site engineers.',
            icon: Icons.fact_check_rounded,
            accentColor: AppDesignTokens.primaryTeal,
            secondaryColor: const Color(0xFF00695C),
            badgeCount: pendingNcCount,
            badgeText: pendingNcCount > 0
                ? '$pendingNcCount Pending Verify'
                : 'All Caught Up',
            buttonLabel: 'Open NC Review',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OmsReviewQueueScreen(
                    userProfile: userProfile,
                    feedStreamOverride: ncFeedStreamOverride,
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 14),

          // ── Option 2: Audit Review (full riqma-webapp self-review parity) ──
          _ReviewOptionCard(
            title: 'Audit Review',
            subtitle:
                'Complete pending audit metadata, dates, PM team, action plans, root causes & photos, then send to Manager for approval.',
            icon: Icons.assignment_turned_in_rounded,
            accentColor: const Color(0xFF1E40AF),
            secondaryColor: const Color(0xFF0F4C81),
            badgeCount: pendingAuditCount,
            badgeText: pendingAuditCount > 0
                ? '$pendingAuditCount Action Needed'
                : 'All Clear',
            buttonLabel: 'Open Audit Review',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AuditorAuditReviewListScreen(
                    userProfile: userProfile,
                    submissionsStreamOverride: auditSubmissionsStreamOverride,
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 18),

          // ── Portal Sync Assurance Note ──
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.sync_rounded,
                  size: 19,
                  color: isDark ? Colors.tealAccent.shade200 : AppDesignTokens.primaryTeal,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Changes saved or submitted here reflect instantly in RIQMA Web Portal and Manager Review with zero conflict.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBannerStat({required String label, required String value}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Colors.white70,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final Color secondaryColor;
  final int badgeCount;
  final String badgeText;
  final String buttonLabel;
  final VoidCallback onTap;

  const _ReviewOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.secondaryColor,
    required this.badgeCount,
    required this.badgeText,
    required this.buttonLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPending = badgeCount > 0;
    final cardColor = isDark ? const Color(0xFF1C2026) : Colors.white;
    final statusColor =
        hasPending ? accentColor : (isDark ? Colors.greenAccent.shade400 : const Color(0xFF15803D));

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(20),
      elevation: isDark ? 0 : 1,
      shadowColor: accentColor.withValues(alpha: 0.12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: hasPending
                  ? accentColor.withValues(alpha: 0.30)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFFE2E8F0)),
              width: hasPending ? 1.3 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [accentColor, secondaryColor],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(15),
                      boxShadow: [
                        BoxShadow(
                          color: accentColor.withValues(alpha: 0.28),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: Colors.white, size: 25),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      buttonLabel,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : accentColor,
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: isDark ? Colors.white : accentColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
