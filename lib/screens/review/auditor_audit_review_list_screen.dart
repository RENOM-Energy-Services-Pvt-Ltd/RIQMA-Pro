import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/design/app_design_tokens.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../services/audit_self_review_service.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/renom_loading_indicator.dart';
import 'portal_audit_self_review_screen.dart';

/// Full mobile equivalent of `riqma-webapp`'s `AuditorDashboardScreen`
/// (`Action Needed`, `Under Review`, `All My Audits`).
class AuditorAuditReviewListScreen extends StatefulWidget {
  final OmsUserProfile userProfile;
  final int initialTab;
  final Stream<List<AuditorSubmissionRecord>>? submissionsStreamOverride;
  final AuditSelfReviewService? serviceOverride;

  const AuditorAuditReviewListScreen({
    required this.userProfile,
    this.initialTab = 0,
    this.submissionsStreamOverride,
    this.serviceOverride,
    super.key,
  });

  @override
  State<AuditorAuditReviewListScreen> createState() =>
      _AuditorAuditReviewListScreenState();
}

class _AuditorAuditReviewListScreenState
    extends State<AuditorAuditReviewListScreen> {
  late int _selectedTab;
  late Stream<List<AuditorSubmissionRecord>> _stream;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  final Set<String> _deletingIds = <String>{};

  AuditSelfReviewService get _service =>
      widget.serviceOverride ?? AuditSelfReviewService.instance;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    final auditorId = AuditSelfReviewService.resolveEffectiveAuditorId(
      fallbackUid: widget.userProfile.uid,
    );
    _stream = widget.submissionsStreamOverride ??
        _service.watchAuditorSubmissions(
          auditorId: auditorId,
          assignedState: widget.userProfile.assignedState,
          assignedStateId: widget.userProfile.assignedStateId,
          assignedSites: widget.userProfile.assignedSites,
          assignedSiteIds: widget.userProfile.assignedSiteIds,
        );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmDeletePending(
    AuditorSubmissionRecord record, {
    required bool hasSubmittedTwin,
  }) async {
    if (_deletingIds.contains(record.docId)) return;
    final dateText = record.effectiveDate != null
        ? DateFormat('MMM dd, yyyy • hh:mm a').format(record.effectiveDate!)
        : 'N/A';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: Colors.red.shade700),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasSubmittedTwin
                    ? 'Delete Duplicate Audit?'
                    : 'Delete Pending Audit?',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${record.siteName} — ${record.turbineName}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const SizedBox(height: 4),
            Text('Audit Time: $dateText', style: const TextStyle(fontSize: 12.5)),
            Text('ID: ${record.auditUniqueId}', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
            const SizedBox(height: 12),
            if (record.hasWebEdits)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Text(
                  'This copy already has metadata or action plans filled in. Confirm before deleting.',
                  style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
                ),
              ),
            Text(
              hasSubmittedTwin
                  ? 'Your main submitted report and all uploaded photos will remain 100% safe.'
                  : 'This permanently removes the unsubmitted Pending Self Review report.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _deletingIds.add(record.docId));
    try {
      await _service.deletePendingAuditSubmission(
        auditId: record.docId,
        auditData: record.data,
        reason: hasSubmittedTwin
            ? 'Auditor deleted duplicate pending_self_review report from mobile'
            : 'Auditor deleted pending_self_review report from mobile',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted ${record.turbineName} report.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete report: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingIds.remove(record.docId));
    }
  }

  void _openRecord(AuditorSubmissionRecord record) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PortalAuditSelfReviewScreen(
          documentId: record.docId,
          auditData: record.data,
          userProfile: widget.userProfile,
          serviceOverride: widget.serviceOverride,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          elevation: 0,
          foregroundColor: Colors.white,
          title: const Text(
            'Audit Review',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          flexibleSpace: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1E40AF), Color(0xFF00897B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
        ),
        body: StreamBuilder<List<AuditorSubmissionRecord>>(
          stream: _stream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return AppSkeleton.list(context);
            }
            if (snapshot.hasError && !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Error loading audits: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final allRecords = snapshot.data ?? const <AuditorSubmissionRecord>[];
            final actionNeededCount = allRecords.where((r) => r.isActionNeeded).length;
            final underReviewCount = allRecords.where((r) => r.isUnderReview).length;

            final q = _searchQuery.trim().toLowerCase();
            final filtered = allRecords.where((r) {
              final tabMatch = _selectedTab == 0
                  ? r.isActionNeeded
                  : _selectedTab == 1
                      ? r.isUnderReview
                      : true;
              if (!tabMatch) return false;
              if (q.isEmpty) return true;
              return r.siteName.toLowerCase().contains(q) ||
                  r.turbineName.toLowerCase().contains(q) ||
                  r.docId.toLowerCase().contains(q) ||
                  r.auditUniqueId.toLowerCase().contains(q) ||
                  r.status.contains(q);
            }).toList();

            return Column(
              children: [
                // ── Tabs & Search Header ──
                Container(
                  color: isDark ? const Color(0xFF1B1F26) : Colors.white,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildTabChip(
                              index: 0,
                              label: 'Action Needed',
                              count: actionNeededCount,
                              color: const Color(0xFFC2410C),
                            ),
                            const SizedBox(width: 8),
                            _buildTabChip(
                              index: 1,
                              label: 'Under Review',
                              count: underReviewCount,
                              color: const Color(0xFF0284C7),
                            ),
                            const SizedBox(width: 8),
                            _buildTabChip(
                              index: 2,
                              label: 'All My Audits',
                              count: allRecords.length,
                              color: AppDesignTokens.primaryTeal,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (v) {
                          _searchDebounce?.cancel();
                          _searchDebounce = Timer(const Duration(milliseconds: 220), () {
                            if (mounted) setState(() => _searchQuery = v);
                          });
                        },
                        decoration: InputDecoration(
                          hintText: 'Search site, turbine, or audit ID...',
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // ── Audit List ──
                Expanded(
                  child: filtered.isEmpty
                      ? _buildEmptyState()
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            14,
                            16,
                            24 + MediaQuery.paddingOf(context).bottom,
                          ),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (_, i) {
                            final record = filtered[i];
                            var hasDuplicate = false;
                            var hasSubmittedTwin = false;
                            for (final peer in allRecords) {
                              if (peer.docId == record.docId) continue;
                              if (AuditSelfReviewService.isSameAuditTarget(
                                record.data,
                                record.effectiveDate,
                                peer.data,
                                peer.effectiveDate,
                              )) {
                                hasDuplicate = true;
                                if (!peer.isPendingSelfReview) {
                                  hasSubmittedTwin = true;
                                }
                              }
                            }
                            return _buildAuditCard(
                              record,
                              hasDuplicate: hasDuplicate,
                              hasSubmittedTwin: hasSubmittedTwin,
                              isDeleting: _deletingIds.contains(record.docId),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTabChip({
    required int index,
    required String label,
    required int count,
    required Color color,
  }) {
    final selected = _selectedTab == index;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: () => setState(() => _selectedTab = index),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? color
              : (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? color : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected
                    ? Colors.white
                    : (isDark ? Colors.white70 : const Color(0xFF334155)),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.24)
                    : color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuditCard(
    AuditorSubmissionRecord record, {
    required bool hasDuplicate,
    required bool hasSubmittedTwin,
    required bool isDeleting,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1C2026) : Colors.white;
    final dateStr = record.effectiveDate != null
        ? DateFormat('dd MMM yyyy • hh:mm a').format(record.effectiveDate!)
        : 'Date not set';

    Color statusColor;
    String statusLabel;
    if (record.isCorrection) {
      statusColor = const Color(0xFFB91C1C);
      statusLabel = 'CORRECTION REQUIRED';
    } else if (record.isPendingSelfReview) {
      statusColor = const Color(0xFFC2410C);
      statusLabel = 'PENDING SELF REVIEW';
    } else if (record.isUnderReview) {
      statusColor = const Color(0xFF0369A1);
      statusLabel = record.status == 'pending'
          ? 'UNDER MANAGER REVIEW'
          : record.status.replaceAll('_', ' ').toUpperCase();
    } else if (record.isApproved) {
      statusColor = const Color(0xFF15803D);
      statusLabel = 'APPROVED';
    } else {
      statusColor = const Color(0xFF475569);
      statusLabel = record.status.replaceAll('_', ' ').toUpperCase();
    }

    final managerRemark = record.latestManagerRemark;

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(18),
      elevation: isDark ? 0 : 1,
      child: InkWell(
        onTap: isDeleting ? null : () => _openRecord(record),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: record.isCorrection
                  ? statusColor.withValues(alpha: 0.4)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${record.turbineName} • ${record.siteName}',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dateStr,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                        if (record.auditUniqueId != record.docId) ...[
                          const SizedBox(height: 2),
                          Text(
                            record.auditUniqueId,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (record.isPendingSelfReview)
                    IconButton(
                      tooltip: 'Delete Pending Audit',
                      onPressed: isDeleting
                          ? null
                          : () => _confirmDeletePending(
                                record,
                                hasSubmittedTwin: hasSubmittedTwin,
                              ),
                      icon: isDeleting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: RenomLoadingIndicator(size: 18),
                            )
                          : Icon(Icons.delete_outline_rounded, color: Colors.red.shade600, size: 22),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _miniBadge(statusLabel, statusColor),
                  _miniBadge('${record.ncCount} NCs', const Color(0xFF475569)),
                  if (record.ncCount > 0)
                    _miniBadge(
                      '${record.readyNcCount}/${record.ncCount} Plans Ready',
                      record.readyNcCount == record.ncCount
                          ? const Color(0xFF15803D)
                          : const Color(0xFFD97706),
                    ),
                  if (record.isPendingSelfReview && hasDuplicate)
                    _miniBadge(
                      hasSubmittedTwin ? 'DUPLICATE • MAIN SENT' : 'DUPLICATE',
                      hasSubmittedTwin ? const Color(0xFFB91C1C) : const Color(0xFFB45309),
                    ),
                  if (record.isPendingSelfReview && record.hasWebEdits && !hasSubmittedTwin)
                    _miniBadge('EDITED', const Color(0xFF0369A1)),
                ],
              ),
              if (record.isCorrection && managerRemark != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB91C1C).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFB91C1C).withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.feedback_outlined, size: 16, color: Color(0xFFB91C1C)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Manager: $managerRemark',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFB91C1C),
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: isDeleting ? null : () => _openRecord(record),
                  style: FilledButton.styleFrom(
                    backgroundColor: record.isActionNeeded
                        ? AppDesignTokens.primaryTeal
                        : const Color(0xFF1E40AF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    record.isActionNeeded
                        ? Icons.rate_review_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                  label: Text(
                    record.isActionNeeded ? 'Review & Submit' : 'View Audit',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(16),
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

  Widget _buildEmptyState() {
    final msg = _selectedTab == 0
        ? 'No pending audit reviews right now.'
        : _selectedTab == 1
            ? 'No audits currently under manager review.'
            : 'No audits found.';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.task_alt_rounded,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              msg,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
