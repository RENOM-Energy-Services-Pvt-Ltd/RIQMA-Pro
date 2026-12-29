import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/oms_nc_item.dart';

/// Visual 4-stage NC closure stepper with optional workflow history modal.
class OmsCycleStepper extends StatelessWidget {
  final NcWorkflowStage stage;
  final List<NcWorkflowHistoryEntry> history;
  final bool showHistoryButton;
  final bool requiresManagerApproval;

  const OmsCycleStepper({
    required this.stage,
    required this.history,
    this.showHistoryButton = true,
    this.requiresManagerApproval = true,
    super.key,
  });

  /// Opens the Closure Cycle Progress & Timeline modal bottom sheet from anywhere.
  static void showHistorySheet(
    BuildContext context, {
    required NcWorkflowStage stage,
    required List<NcWorkflowHistoryEntry> history,
    bool requiresManagerApproval = true,
  }) {
    OmsCycleStepper(
      stage: stage,
      history: history,
      showHistoryButton: false,
      requiresManagerApproval: requiresManagerApproval,
    )._showHistorySheet(context);
  }

  List<String> get _stepLabels => requiresManagerApproval
      ? const ['Engineer', 'Incharge', 'Auditor', 'Manager']
      : const ['Engineer', 'Incharge', 'Auditor'];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labels = _stepLabels;
    final activeStep = stage.stepIndex.clamp(1, labels.length);
    final isAllDone = stage.isClosed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              Expanded(
                child: _buildStepNode(
                  context: context,
                  stepNumber: i + 1,
                  label: labels[i],
                  isCompleted: isAllDone || (i + 1) < activeStep,
                  isActive: !isAllDone && (i + 1) == activeStep,
                  isRework: !isAllDone && (i + 1) == activeStep && stage.isRework,
                  isDark: isDark,
                ),
              ),
              if (i < labels.length - 1)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: (isAllDone || (i + 1) < activeStep)
                            ? const Color(0xFF00897B)
                            : (isDark
                                ? Colors.white12
                                : const Color(0xFFE2E8F0)),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
        if (showHistoryButton && history.isNotEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: () => _showHistorySheet(context),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A237E).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFF1A237E).withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 14,
                      color: Color(0xFF1A237E),
                    ),
                    SizedBox(width: 5),
                    Text(
                      'View Cycle History',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A237E),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStepNode({
    required BuildContext context,
    required int stepNumber,
    required String label,
    required bool isCompleted,
    required bool isActive,
    required bool isRework,
    required bool isDark,
  }) {
    final Color circleColor;
    if (isCompleted) {
      circleColor = const Color(0xFF10B981);
    } else if (isRework) {
      circleColor = const Color(0xFFD97706);
    } else if (isActive) {
      circleColor = const Color(0xFF00897B);
    } else {
      circleColor = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    }

    final textColor = (isCompleted || isActive || isRework)
        ? Theme.of(context).colorScheme.onSurface
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: circleColor,
            shape: BoxShape.circle,
            border: isActive
                ? Border.all(
                    color: (isRework
                            ? const Color(0xFFD97706)
                            : const Color(0xFF00897B))
                        .withValues(alpha: 0.35),
                    width: 3,
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: isCompleted
              ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
              : Text(
                  '$stepNumber',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: (isActive || isRework)
                        ? Colors.white
                        : (isDark ? Colors.grey.shade400 : Colors.grey.shade700),
                  ),
                ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: (isActive || isCompleted)
                ? FontWeight.w700
                : FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }

  void _showHistorySheet(BuildContext context) {
    final reversed = history.reversed.toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.58,
          maxChildSize: 0.85,
          minChildSize: 0.35,
          builder: (_, scrollController) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.timeline_rounded,
                        color: Color(0xFF00897B),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Closure Cycle Timeline',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: OmsCycleStepper(
                    stage: stage,
                    history: const [],
                    showHistoryButton: false,
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: reversed.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No closure actions recorded yet.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            16,
                            16,
                            16 + MediaQuery.paddingOf(sheetContext).bottom,
                          ),
                          itemCount: reversed.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, index) {
                      final entry = reversed[index];
                      final isReturn = entry.action == 'RETURNED';
                      final accent = isReturn
                          ? const Color(0xFFD32F2F)
                          : const Color(0xFF00897B);
                      final dateStr = entry.timestamp != null
                          ? DateFormat('dd MMM yyyy, hh:mm a')
                              .format(entry.timestamp!)
                          : '';

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.3),
                          ),
                          color: accent.withValues(alpha: 0.05),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  isReturn
                                      ? Icons.undo_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 16,
                                  color: accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _formatActionTitle(entry),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                if (dateStr.isNotEmpty)
                                  Text(
                                    dateStr,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'By ${entry.actorName} (${_formatRole(entry.actorRole)})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(sheetContext)
                                    .colorScheme
                                    .onSurface,
                              ),
                            ),
                            if (entry.remark.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                entry.remark,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Theme.of(sheetContext)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _formatActionTitle(NcWorkflowHistoryEntry entry) {
    switch (entry.action) {
      case 'SUBMITTED':
        return 'Closure Submitted by Engineer';
      case 'RESUBMITTED':
        return 'Rework Resubmitted by Engineer';
      case 'INCHARGE_APPROVED':
        return 'Approved by Site Incharge';
      case 'AUDITOR_VERIFIED':
        return 'Verified by Auditor';
      case 'MANAGER_APPROVED':
        return 'Final Approval by Manager';
      case 'RETURNED':
        final target = entry.reworkTarget == 'incharge'
            ? 'Site Incharge'
            : 'Site Engineer';
        return 'Returned for Rework to $target';
      default:
        return entry.action;
    }
  }

  String _formatRole(String role) {
    switch (role.toLowerCase()) {
      case 'engineer':
        return 'Site Engineer';
      case 'incharge':
        return 'Site Incharge';
      case 'auditor':
        return 'Auditor';
      case 'manager':
        return 'Manager';
      default:
        return role;
    }
  }
}
