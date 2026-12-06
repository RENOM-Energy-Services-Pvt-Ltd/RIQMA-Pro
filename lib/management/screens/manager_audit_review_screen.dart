import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../services/manager_audit_service.dart';

enum _TaskViewFilter {
  ncsOnly,
  onSpotClosed,
  ok,
  na,
  all,
}

/// Mobile-optimized audit inspection screen with Approve, Send for Correction,
/// per-task flagging, score preview, and MIS sync on approval.
class ManagerAuditReviewScreen extends StatefulWidget {
  /// Audit submission to inspect.
  final AuditSubmissionItem item;

  /// Active management session.
  final UserSession session;

  /// Creates a [ManagerAuditReviewScreen].
  const ManagerAuditReviewScreen({
    required this.item,
    required this.session,
    super.key,
  });

  @override
  State<ManagerAuditReviewScreen> createState() =>
      _ManagerAuditReviewScreenState();
}

class _ManagerAuditReviewScreenState extends State<ManagerAuditReviewScreen> {
  static const List<String> _quickCorrectionChips = <String>[
    'Incomplete photo evidence',
    'Root cause mismatch',
    'Action plan missing',
    'Severity needs revision',
    'Closure proof unclear',
  ];

  _TaskViewFilter _taskFilter = _TaskViewFilter.ncsOnly;
  String? _selectedCategory;
  bool _detailsExpanded = false;
  bool _isSubmitting = false;

  /// Local overrides before final Approve / Correction decision.
  final Map<String, ({String status, String remarks})> _pendingTaskMarks =
      <String, ({String status, String remarks})>{};

  bool get _canDecide {
    if (widget.item.bucket == AuditReviewBucket.pendingReview) return true;
    if (widget.session.role == AppUserRole.admin ||
        widget.session.role == AppUserRole.superadmin) {
      return widget.item.bucket == AuditReviewBucket.correction;
    }
    return false;
  }

  ({String? status, String? remarks}) _effectiveTaskMark(AuditTaskEntry task) {
    final pending = _pendingTaskMarks[task.key];
    if (pending != null) {
      return (status: pending.status, remarks: pending.remarks);
    }
    return (status: task.adminStatus, remarks: task.adminRemarks);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final categories = item.tasks
        .map((t) => t.mainCategory)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filteredTasks = item.tasks.where((t) {
      if (_selectedCategory != null && t.mainCategory != _selectedCategory) {
        return false;
      }
      switch (_taskFilter) {
        case _TaskViewFilter.ncsOnly:
          return t.isNotOk;
        case _TaskViewFilter.onSpotClosed:
          return t.isNotOk && t.isCorrected;
        case _TaskViewFilter.ok:
          return t.isOk;
        case _TaskViewFilter.na:
          return t.isNa;
        case _TaskViewFilter.all:
          return true;
      }
    }).toList();

    return Scaffold(
      backgroundColor: AppDesignTokens.canvas(context),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.transparent,
        flexibleSpace: Container(
          decoration: AppDesignTokens.appBarDecoration(context),
        ),
        foregroundColor: AppDesignTokens.primaryText(context),
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.site} - ${item.turbine}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              DateFormat('dd MMM yyyy').format(item.auditDate),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: _buildBucketPill(item.bucket),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                _buildSummaryHeaderCard(context),
                const SizedBox(height: 14),
                if (item.managerComment.isNotEmpty) ...[
                  _buildManagerCommentBanner(context, item.managerComment),
                  const SizedBox(height: 14),
                ],
                _buildTaskFilterStrip(context, categories),
                const SizedBox(height: 12),
                CleanSectionHeader(
                  title: 'Checkpoints',
                  trailingText: '${filteredTasks.length} shown',
                ),
                const SizedBox(height: 10),
                if (filteredTasks.isEmpty)
                  const CleanEmptyState(
                    title: 'No matching checkpoints',
                    subtitle:
                        'Change the checkpoint filter above to inspect other items.',
                  )
                else
                  ...filteredTasks.map((t) => _buildTaskCard(context, t)),
              ],
            ),
          ),
          _buildBottomActionBar(context),
        ],
      ),
    );
  }

  Widget _buildBucketPill(AuditReviewBucket bucket) {
    switch (bucket) {
      case AuditReviewBucket.pendingReview:
        return const CleanStatusPill(
          label: 'Pending Review',
          tone: CleanBadgeTone.pending,
          compact: true,
        );
      case AuditReviewBucket.correction:
        return const CleanStatusPill(
          label: 'Correction',
          tone: CleanBadgeTone.correction,
          compact: true,
        );
      case AuditReviewBucket.approved:
        return const CleanStatusPill(
          label: 'Approved',
          tone: CleanBadgeTone.approved,
          compact: true,
        );
      case AuditReviewBucket.selfReview:
        return const CleanStatusPill(
          label: 'Self Review',
          tone: CleanBadgeTone.neutral,
          compact: true,
        );
    }
  }

  Widget _buildSummaryHeaderCard(BuildContext context) {
    final item = widget.item;
    final summary = item.scoreSummary;

    return Container(
      padding: const EdgeInsets.all(16),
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
                      'OVERALL SCORE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${summary.overallScore} / 15.0',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.brandColor(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '${summary.overallCompliance}% compliance',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WORKMAN SCORE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${summary.workmanScore} / 15.0',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.primaryText(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '${summary.workmanCompliance}% compliance',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CleanStatusPill(
                label: 'Total ${summary.totalTasks}',
                tone: CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'OK ${summary.okCount}',
                tone: CleanBadgeTone.approved,
                compact: true,
              ),
              CleanStatusPill(
                label: 'Open NC ${summary.openNcCount}',
                tone: summary.openNcCount > 0
                    ? CleanBadgeTone.cf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'On-Spot ${summary.onSpotClosedCount}',
                tone: CleanBadgeTone.info,
                compact: true,
              ),
              CleanStatusPill(
                label: 'CF ${summary.cfCount}',
                tone: summary.cfCount > 0
                    ? CleanBadgeTone.cf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'MCF ${summary.mcfCount}',
                tone: summary.mcfCount > 0
                    ? CleanBadgeTone.mcf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'Aobs ${summary.aobsCount}',
                tone: summary.aobsCount > 0
                    ? CleanBadgeTone.aobs
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
            ],
          ),
          const Divider(height: 24),
          CleanKeyValueGrid(
            columns: 3,
            items: [
              CleanKeyValue(label: 'Auditor', value: item.auditorName),
              CleanKeyValue(label: 'State', value: item.state),
              CleanKeyValue(label: 'Model', value: item.turbineModel),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
            child: Text(
              _detailsExpanded ? 'Hide audit metadata' : 'View audit metadata',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.brandColor(context),
              ),
            ),
          ),
          if (_detailsExpanded) ...[
            const SizedBox(height: 12),
            CleanKeyValueGrid(
              columns: 2,
              items: [
                CleanKeyValue(label: 'Customer', value: item.customerName),
                CleanKeyValue(
                  label: 'WTG Rating',
                  value: item.ratingKw.isNotEmpty ? '${item.ratingKw} kW' : '-',
                ),
                CleanKeyValue(
                  label: 'Maintenance Type',
                  value: item.maintenanceType,
                ),
                CleanKeyValue(
                  label: 'Assessment Stage',
                  value: item.assessmentStage,
                ),
                CleanKeyValue(label: 'PM Lead', value: item.pmLead),
                CleanKeyValue(label: 'PM Team', value: item.pmTeam),
                CleanKeyValue(
                  label: 'Plan Maint. Date',
                  value: item.planMaintenanceDate != null
                      ? DateFormat('dd MMM yyyy')
                          .format(item.planMaintenanceDate!)
                      : '-',
                ),
                CleanKeyValue(
                  label: 'Actual Maint. Date',
                  value: item.actualMaintenanceDate != null
                      ? DateFormat('dd MMM yyyy')
                          .format(item.actualMaintenanceDate!)
                      : '-',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildManagerCommentBanner(BuildContext context, String comment) {
    final colors = AppDesignTokens.badgeColors(
      context,
      widget.item.bucket == AuditReviewBucket.correction
          ? CleanBadgeTone.correction
          : CleanBadgeTone.info,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'MANAGER REVIEW COMMENT',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            comment,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskFilterStrip(
    BuildContext context,
    List<String> categories,
  ) {
    final filterLabels = <(_TaskViewFilter, String)>[
      (_TaskViewFilter.ncsOnly, 'NCs Only'),
      (_TaskViewFilter.onSpotClosed, 'On-Spot Closed'),
      (_TaskViewFilter.ok, 'OK'),
      (_TaskViewFilter.na, 'N/A'),
      (_TaskViewFilter.all, 'All'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < filterLabels.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _buildChip(
                  context: context,
                  label: filterLabels[i].$2,
                  selected: _taskFilter == filterLabels[i].$1,
                  onTap: () =>
                      setState(() => _taskFilter = filterLabels[i].$1),
                ),
              ],
            ],
          ),
        ),
        if (categories.length > 1) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                CleanFilterChip(
                  label: 'Category',
                  selectedValue: _selectedCategory,
                  onTap: () => _showCategoryPicker(categories),
                  onClear: () => setState(() => _selectedCategory = null),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildChip({
    required BuildContext context,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final brand = AppDesignTokens.brandColor(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? brand : AppDesignTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? brand : AppDesignTokens.hairlineBorder(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected
                ? Colors.white
                : AppDesignTokens.primaryText(context),
          ),
        ),
      ),
    );
  }

  Future<void> _showCategoryPicker(List<String> categories) async {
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
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: CleanSectionHeader(
                  title: 'Filter by Category',
                  trailingText: _selectedCategory != null ? 'Clear' : null,
                  onTrailingTap: _selectedCategory != null
                      ? () {
                          setState(() => _selectedCategory = null);
                          Navigator.pop(sheetCtx);
                        }
                      : null,
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: categories.length,
                  itemBuilder: (ctx, idx) {
                    final cat = categories[idx];
                    final isSelected = cat == _selectedCategory;
                    return ListTile(
                      title: Text(
                        cat,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? AppDesignTokens.brandColor(context)
                              : AppDesignTokens.primaryText(context),
                        ),
                      ),
                      onTap: () {
                        setState(() => _selectedCategory = cat);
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

  Widget _buildTaskCard(BuildContext context, AuditTaskEntry task) {
    final mark = _effectiveTaskMark(task);
    final isFlagged = mark.status?.toLowerCase() == 'correction';
    final isAccepted = mark.status?.toLowerCase() == 'approved';

    final CleanBadgeTone statusTone;
    final String statusLabel;
    if (task.isNotOk) {
      statusLabel = task.severity.isNotEmpty ? task.severity : 'Not OK';
      if (statusLabel == 'CF') {
        statusTone = CleanBadgeTone.cf;
      } else if (statusLabel == 'MCF') {
        statusTone = CleanBadgeTone.mcf;
      } else {
        statusTone = CleanBadgeTone.aobs;
      }
    } else if (task.isOk) {
      statusLabel = 'OK';
      statusTone = CleanBadgeTone.approved;
    } else {
      statusLabel = 'N/A';
      statusTone = CleanBadgeTone.neutral;
    }

    final borderColor = isFlagged
        ? AppDesignTokens.badgeColors(context, CleanBadgeTone.correction).fg
        : AppDesignTokens.hairlineBorder(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: isFlagged ? 1.5 : 1,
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
                      task.subCategory.isNotEmpty
                          ? '${task.mainCategory} / ${task.subCategory}'
                          : task.mainCategory,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (task.ncUniqueId.isNotEmpty) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00897B).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          task.ncUniqueId,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF00695C),
                          ),
                        ),
                      ),
                    ],
                    Text(
                      task.question,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              CleanStatusPill(
                label: statusLabel,
                tone: statusTone,
                compact: true,
              ),
            ],
          ),
          if (task.observation.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildTextBlock(context, 'Observation', task.observation),
          ],
          if (task.remarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildTextBlock(context, 'Auditor Remarks', task.remarks),
          ],
          if (task.rootCause.isNotEmpty ||
              task.actionPlan.isNotEmpty ||
              task.ncCategory.isNotEmpty ||
              task.piNumber.isNotEmpty) ...[
            const SizedBox(height: 10),
            CleanKeyValueGrid(
              columns: 2,
              items: [
                if (task.ncCategory.isNotEmpty)
                  CleanKeyValue(label: 'NC Category', value: task.ncCategory),
                if (task.rootCause.isNotEmpty)
                  CleanKeyValue(label: 'Root Cause', value: task.rootCause),
                if (task.actionPlan.isNotEmpty)
                  CleanKeyValue(label: 'Action Plan', value: task.actionPlan),
                if (task.targetDate != null)
                  CleanKeyValue(
                    label: 'Target Date',
                    value: DateFormat('dd MMM yyyy').format(task.targetDate!),
                  ),
                if (task.piStatus.isNotEmpty || task.piNumber.isNotEmpty)
                  CleanKeyValue(
                    label: 'PI Details',
                    value: [task.piStatus, task.piNumber]
                        .where((s) => s.isNotEmpty)
                        .join(' '),
                  ),
              ],
            ),
          ],
          if (task.photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'EVIDENCE PHOTOS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
            const SizedBox(height: 6),
            _buildPhotoStrip(context, task.photos),
          ],
          if (task.isCorrected) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppDesignTokens.badgeColors(
                  context,
                  CleanBadgeTone.approved,
                ).bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.approved,
                  ).border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'CLOSED DURING AUDIT',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: AppDesignTokens.badgeColors(
                            context,
                            CleanBadgeTone.approved,
                          ).fg,
                        ),
                      ),
                      const CleanStatusPill(
                        label: 'RESOLVED',
                        tone: CleanBadgeTone.approved,
                        compact: true,
                      ),
                    ],
                  ),
                  if (task.closureRemark.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      task.closureRemark,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                  ],
                  if (task.closurePhotos.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildPhotoStrip(context, task.closurePhotos),
                  ],
                ],
              ),
            ),
          ],
          if (mark.status != null && mark.status!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                CleanStatusPill(
                  label: isFlagged ? 'Flagged for Correction' : 'Accepted',
                  tone: isFlagged
                      ? CleanBadgeTone.correction
                      : CleanBadgeTone.approved,
                  compact: true,
                ),
                if (mark.remarks != null && mark.remarks!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      mark.remarks!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (_canDecide && task.isNotOk) ...[
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => _openTaskFlagDialog(task, mark.remarks ?? ''),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppDesignTokens.badgeColors(
                        context,
                        CleanBadgeTone.correction,
                      ).fg,
                      side: BorderSide(
                        color: isFlagged
                            ? AppDesignTokens.badgeColors(
                                context,
                                CleanBadgeTone.correction,
                              ).fg
                            : AppDesignTokens.hairlineBorder(context),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text(
                      isFlagged ? 'Edit Flag' : 'Flag Correction',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () {
                            setState(() {
                              _pendingTaskMarks[task.key] = (
                                status: 'Approved',
                                remarks: '',
                              );
                            });
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppDesignTokens.brandColor(context),
                      backgroundColor: isAccepted
                          ? AppDesignTokens.brandColor(context)
                              .withValues(alpha: 0.10)
                          : null,
                      side: BorderSide(
                        color: isAccepted
                            ? AppDesignTokens.brandColor(context)
                            : AppDesignTokens.hairlineBorder(context),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text(
                      isAccepted ? 'Accepted' : 'Accept NC',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTextBlock(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: AppDesignTokens.mutedText(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: AppDesignTokens.primaryText(context),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoStrip(BuildContext context, List<String> photos) {
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final url = photos[index];
          return GestureDetector(
            onTap: () => PhotoViewerDialog.show(
              context,
              photos: photos,
              initialIndex: index,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: AppDesignTokens.subtleSurface(context),
                  border: Border.all(
                    color: AppDesignTokens.hairlineBorder(context),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (ctx, err, st) => Center(
                        child: Text(
                          'Image',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppDesignTokens.mutedText(context),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(
                          Icons.zoom_in_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openTaskFlagDialog(
    AuditTaskEntry task,
    String initialRemark,
  ) async {
    final controller = TextEditingController(text: initialRemark);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Flag Checkpoint for Correction',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Specify what needs correction on this checkpoint',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
              foregroundColor: Colors.white,
            ),
            child: const Text('Flag'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (result != null && result.isNotEmpty && mounted) {
      setState(() {
        _pendingTaskMarks[task.key] = (
          status: 'Correction',
          remarks: result,
        );
      });
    }
  }

  Widget _buildBottomActionBar(BuildContext context) {
    final item = widget.item;
    if (!_canDecide) {
      if (item.bucket != AuditReviewBucket.approved) {
        return const SizedBox.shrink();
      }
      final approvedDate = item.approvedAt != null
          ? DateFormat('dd MMM yyyy').format(item.approvedAt!)
          : '';
      return SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppDesignTokens.cardSurface(context),
            border: Border(
              top: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
            ),
          ),
          child: Text(
            item.approvedByName.isNotEmpty
                ? 'Approved by ${item.approvedByName}${approvedDate.isNotEmpty ? ' on $approvedDate' : ''}'
                : 'Audit Approved',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.badgeColors(
                context,
                CleanBadgeTone.approved,
              ).fg,
            ),
          ),
        ),
      );
    }

    final hasFlaggedTasks = _pendingTaskMarks.values
        .any((m) => m.status.toLowerCase() == 'correction');

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: AppDesignTokens.cardSurface(context),
          border: Border(
            top: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _isSubmitting ? null : _showCorrectionSheet,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.correction,
                  ).fg,
                  side: BorderSide(
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).fg,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Text(
                  'Send for Correction',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: (_isSubmitting || hasFlaggedTasks)
                    ? null
                    : _showApproveSheet,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppDesignTokens.primaryTeal,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppDesignTokens.primaryTeal.withValues(alpha: 0.45),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.2,
                        ),
                      )
                    : const Text(
                        'Approve Audit',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCorrectionSheet() async {
    final commentController = TextEditingController();
    String? errorText;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Send Audit for Correction',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Select quick remarks or enter clear instructions for the auditor.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _quickCorrectionChips.map((chip) {
                        return GestureDetector(
                          onTap: () {
                            final current = commentController.text.trim();
                            commentController.text = current.isEmpty
                                ? chip
                                : '$current; $chip';
                            setSheetState(() => errorText = null);
                          },
                          child: CleanStatusPill(
                            label: chip,
                            tone: CleanBadgeTone.neutral,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: commentController,
                      maxLines: 3,
                      onChanged: (_) {
                        if (errorText != null) {
                          setSheetState(() => errorText = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Manager Correction Comment',
                        errorText: errorText,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        if (commentController.text.trim().isEmpty) {
                          setSheetState(() {
                            errorText = 'Please enter a correction comment.';
                          });
                          return;
                        }
                        Navigator.pop(sheetCtx, true);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFB91C1C),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Confirm Return for Correction',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final comment = commentController.text.trim();
    commentController.dispose();

    if (confirmed == true && comment.isNotEmpty) {
      setState(() => _isSubmitting = true);
      try {
        await ManagerAuditService.instance.sendForCorrection(
          item: widget.item,
          reviewer: widget.session,
          managerComment: comment,
          taskReviewUpdates:
              _pendingTaskMarks.isNotEmpty ? _pendingTaskMarks : null,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Audit returned for correction.'),
            backgroundColor: Color(0xFFB91C1C),
          ),
        );
        Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to send for correction: $e'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _showApproveSheet() async {
    final remarkController = TextEditingController();
    final summary = widget.item.scoreSummary;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Approve Audit & Sync MIS',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.primaryText(context),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.subtleSurface(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppDesignTokens.hairlineBorder(context),
                    ),
                  ),
                  child: CleanKeyValueGrid(
                    columns: 3,
                    items: [
                      CleanKeyValue(
                        label: 'Overall Score',
                        value: '${summary.overallScore}/15',
                      ),
                      CleanKeyValue(
                        label: 'Workman Score',
                        value: '${summary.workmanScore}/15',
                      ),
                      CleanKeyValue(
                        label: 'Total NCs',
                        value: '${summary.totalNcCount}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Approving will mark this audit approved and sync flattened NC records to SQA RIQMA MIS.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppDesignTokens.mutedText(context),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: remarkController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Approval Remark (Optional)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.pop(sheetCtx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppDesignTokens.primaryTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Confirm Approve Audit',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    final remark = remarkController.text.trim();
    remarkController.dispose();

    if (confirmed == true) {
      setState(() => _isSubmitting = true);
      try {
        await ManagerAuditService.instance.approveAudit(
          item: widget.item,
          reviewer: widget.session,
          managerComment: remark,
          taskReviewUpdates:
              _pendingTaskMarks.isNotEmpty ? _pendingTaskMarks : null,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Audit approved and synced to SQA RIQMA MIS.'),
            backgroundColor: AppDesignTokens.primaryTeal,
          ),
        );
        Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to approve audit: $e'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }
  }
}
