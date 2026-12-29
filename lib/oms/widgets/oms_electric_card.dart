import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/oms_nc_item.dart';

class _OmsDiagonalLineTexturePainter extends CustomPainter {
  final Color color;
  _OmsDiagonalLineTexturePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    const spacing = 7.0;
    for (var x = -size.height; x < size.width + size.height; x += spacing) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OmsDiagonalLineTexturePainter old) =>
      old.color != color;
}

/// Card container matching AuditTaskScreen's `_buildElectricCard` design language.
class OmsElectricCard extends StatelessWidget {
  final Widget child;
  final String? sectionTitle;
  final Widget? trailingHeader;
  final Color? tagColor;
  final Color? borderColorOverride;

  const OmsElectricCard({
    required this.child,
    this.sectionTitle,
    this.trailingHeader,
    this.tagColor,
    this.borderColorOverride,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveTagColor = tagColor ?? const Color(0xFF1A237E);
    final effectiveBorderColor = borderColorOverride ??
        Theme.of(context).dividerColor.withValues(alpha: 0.14);

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.2)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: const Color(0xFF1A237E)
                .withValues(alpha: isDark ? 0.05 : 0.02),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
        border: Border.all(
          color: effectiveBorderColor,
          width: borderColorOverride != null ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sectionTitle != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: effectiveTagColor.withValues(alpha: 0.12),
                    borderRadius: const BorderRadius.only(
                      bottomRight: Radius.circular(10),
                    ),
                  ),
                  child: Text(
                    sectionTitle!,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: effectiveTagColor,
                      letterSpacing: 0.25,
                    ),
                  ),
                ),
                if (trailingHeader != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 10),
                    child: trailingHeader,
                  ),
              ],
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              12.0,
              sectionTitle != null ? 8.0 : 12.0,
              12.0,
              12.0,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Diagonal-textured decision/toggle button matching AuditTaskScreen's `_buildStatusButton`.
class OmsDiagonalActionButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  final bool compact;
  final ValueListenable<bool>? isPageScrolling;

  const OmsDiagonalActionButton({
    required this.label,
    required this.isSelected,
    required this.color,
    required this.icon,
    required this.onTap,
    this.compact = false,
    this.isPageScrolling,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final button = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: compact ? 6 : 9, horizontal: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? color
              : (isDark ? const Color(0xFF232834) : Colors.white),
          border: Border.all(
            color: isSelected
                ? color
                : (isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: CustomPaint(
            painter: _OmsDiagonalLineTexturePainter(
              isSelected
                  ? Colors.white.withValues(alpha: 0.18)
                  : const Color(0xFF94A3B8).withValues(alpha: 0.25),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  color: isSelected
                      ? Colors.white
                      : (isDark ? Colors.grey.shade300 : Colors.grey[600]),
                  size: compact ? 14 : 16,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : (isDark
                              ? Colors.grey.shade200
                              : const Color(0xFF334155)),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                      fontSize: compact ? 11 : 12,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (isPageScrolling != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: isPageScrolling!,
        builder: (context, isScrolling, child) {
          return IgnorePointer(ignoring: isScrolling, child: child);
        },
        child: button,
      );
    }
    return button;
  }
}

/// Multiline text field matching AuditTaskScreen's `_buildModernTextField`.
class OmsModernTextField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String hintText;
  final void Function(String) onChanged;
  final bool isMandatory;
  final int minLines;
  final int maxLines;

  const OmsModernTextField({
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.hintText,
    required this.onChanged,
    this.isMandatory = false,
    this.minLines = 3,
    this.maxLines = 6,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          minLines: minLines,
          maxLines: maxLines,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          enableInteractiveSelection: true,
          style: const TextStyle(fontSize: 13.5, height: 1.4),
          decoration: InputDecoration(
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isMandatory)
                  const Text(
                    ' *',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            hintText: hintText,
            hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
            labelStyle: TextStyle(
              color: isDark ? Colors.grey.shade300 : Colors.grey.shade600,
              fontSize: 13,
            ),
            floatingLabelStyle: const TextStyle(
              color: Color(0xFF00897B),
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
            alignLabelWithHint: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
            ),
            filled: true,
            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            return Row(
              children: [
                Text(
                  '${value.text.length} chars',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.grey.shade500,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                if (value.text.isNotEmpty)
                  InkWell(
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.red.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Clean severity pill (`CF`, `MCF`, `Aobs`).
class OmsSeverityBadge extends StatelessWidget {
  final String severity;
  final bool darkSurface;

  const OmsSeverityBadge({
    required this.severity,
    this.darkSurface = false,
    super.key,
  });

  Color _color(BuildContext context) {
    switch (severity.toUpperCase()) {
      case 'CF':
        return const Color(0xFFD32F2F);
      case 'MCF':
        return const Color(0xFF1565C0);
      default:
        return Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFF8FAFC)
            : const Color(0xFF000000);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _color(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = darkSurface
        ? (isDark && severity.toUpperCase() != 'CF' && severity.toUpperCase() != 'MCF'
            ? const Color(0xFF000000)
            : Colors.white)
        : c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: darkSurface ? c : c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: darkSurface ? Colors.white30 : c.withValues(alpha: 0.45),
        ),
      ),
      child: Text(
        severity,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: textColor,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// Clean workflow stage pill with icon + text (zero dot symbols).
class OmsStageBadge extends StatelessWidget {
  final NcWorkflowStage stage;

  const OmsStageBadge({required this.stage, super.key});

  Color get _color {
    switch (stage) {
      case NcWorkflowStage.open:
        return const Color(0xFFDC2626);
      case NcWorkflowStage.reworkEngineer:
      case NcWorkflowStage.reworkIncharge:
        return const Color(0xFFD97706);
      case NcWorkflowStage.pendingSiteIncharge:
        return const Color(0xFF0284C7);
      case NcWorkflowStage.pendingAuditor:
        return const Color(0xFF6366F1);
      case NcWorkflowStage.pendingManager:
        return const Color(0xFF7C3AED);
      case NcWorkflowStage.closedApproved:
        return const Color(0xFF059669);
    }
  }

  IconData get _icon {
    switch (stage) {
      case NcWorkflowStage.open:
        return Icons.error_outline_rounded;
      case NcWorkflowStage.reworkEngineer:
      case NcWorkflowStage.reworkIncharge:
        return Icons.replay_rounded;
      case NcWorkflowStage.pendingSiteIncharge:
        return Icons.engineering_outlined;
      case NcWorkflowStage.pendingAuditor:
        return Icons.fact_check_outlined;
      case NcWorkflowStage.pendingManager:
        return Icons.verified_user_outlined;
      case NcWorkflowStage.closedApproved:
        return Icons.check_circle_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon, size: 12, color: c),
          const SizedBox(width: 4),
          Text(
            stage.shortLabel,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}
