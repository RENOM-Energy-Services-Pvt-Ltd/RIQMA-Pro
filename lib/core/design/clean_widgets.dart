import 'package:flutter/material.dart';

import 'app_design_tokens.dart';

/// Text-only status badge pill with zero dots or icons.
class CleanStatusPill extends StatelessWidget {
  /// Display label.
  final String label;

  /// Semantic color tone.
  final CleanBadgeTone tone;

  /// Compact padding mode for dense cards.
  final bool compact;

  /// Creates a [CleanStatusPill].
  const CleanStatusPill({
    required this.label,
    required this.tone,
    this.compact = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppDesignTokens.badgeColors(context, tone);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w700,
          color: colors.fg,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

/// Clean typographic KPI card without decorative icons or dot symbols.
class CleanMetricCard extends StatelessWidget {
  /// Uppercase micro-label.
  final String label;

  /// Large tabular metric value.
  final String value;

  /// Optional supporting subtitle below the value.
  final String? subtext;

  /// Optional normalized progress bar [0.0 .. 1.0].
  final double? progress;

  /// Optional accent color for value/progress.
  final Color? accentColor;

  /// Optional tap callback.
  final VoidCallback? onTap;

  /// Creates a [CleanMetricCard].
  const CleanMetricCard({
    required this.label,
    required this.value,
    this.subtext,
    this.progress,
    this.accentColor,
    this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? AppDesignTokens.brandColor(context);
    final border = AppDesignTokens.hairlineBorder(context);

    final content = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppDesignTokens.mutedText(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: accentColor ?? AppDesignTokens.primaryText(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (subtext != null && subtext!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              subtext!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: accent.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: content,
      ),
    );
  }
}

/// Segment descriptor for [CleanSegmentedBar].
class CleanSegmentItem {
  /// Segment title.
  final String label;

  /// Optional integer count displayed inline without dots.
  final int? count;

  /// Creates a [CleanSegmentItem].
  const CleanSegmentItem({
    required this.label,
    this.count,
  });
}

/// Clean horizontal segmented pill bar with zero icons or dots.
class CleanSegmentedBar extends StatelessWidget {
  /// Ordered segment definitions.
  final List<CleanSegmentItem> items;

  /// Currently active segment index.
  final int selectedIndex;

  /// Called when user taps a segment.
  final ValueChanged<int> onChanged;

  /// Creates a [CleanSegmentedBar].
  const CleanSegmentedBar({
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final brand = AppDesignTokens.brandColor(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppDesignTokens.subtleSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Row(
        children: List.generate(items.length, (index) {
          final item = items[index];
          final selected = index == selectedIndex;
          final label = item.count != null ? '${item.label} (${item.count})' : item.label;

          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(index),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: BoxDecoration(
                  color: selected
                      ? (isDark ? brand.withValues(alpha: 0.24) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: selected
                      ? Border.all(
                          color: isDark
                              ? brand.withValues(alpha: 0.55)
                              : AppDesignTokens.hairlineBorder(context),
                        )
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? (isDark ? Colors.white : brand)
                          : AppDesignTokens.mutedText(context),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Clean text-only filter chip. Only shows a functional close button when active.
class CleanFilterChip extends StatelessWidget {
  /// Filter category label (e.g. "Site").
  final String label;

  /// Currently selected value, or null if inactive.
  final String? selectedValue;

  /// Tap callback to open picker.
  final VoidCallback onTap;

  /// Optional clear callback when selected and unlocked.
  final VoidCallback? onClear;

  /// Whether the chip is locked to a territory.
  final bool locked;

  /// Creates a [CleanFilterChip].
  const CleanFilterChip({
    required this.label,
    required this.onTap,
    this.selectedValue,
    this.onClear,
    this.locked = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = selectedValue != null && selectedValue!.trim().isNotEmpty;
    final brand = AppDesignTokens.brandColor(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: locked ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            12,
            7,
            isSelected && !locked && onClear != null ? 8 : 12,
            7,
          ),
          decoration: BoxDecoration(
            color: isSelected ? brand : AppDesignTokens.cardSurface(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? brand : AppDesignTokens.hairlineBorder(context),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isSelected ? '$label: $selectedValue' : label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected
                      ? Colors.white
                      : AppDesignTokens.primaryText(context),
                ),
              ),
              if (isSelected && !locked && onClear != null) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onClear,
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean section header with optional right-aligned text or link.
class CleanSectionHeader extends StatelessWidget {
  /// Section heading text.
  final String title;

  /// Optional trailing text.
  final String? trailingText;

  /// Optional tap callback on trailing text.
  final VoidCallback? onTrailingTap;

  /// Creates a [CleanSectionHeader].
  const CleanSectionHeader({
    required this.title,
    this.trailingText,
    this.onTrailingTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: AppDesignTokens.primaryText(context),
            ),
          ),
        ),
        if (trailingText != null && trailingText!.isNotEmpty)
          GestureDetector(
            onTap: onTrailingTap,
            child: Text(
              trailingText!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: onTrailingTap != null
                    ? AppDesignTokens.brandColor(context)
                    : AppDesignTokens.mutedText(context),
              ),
            ),
          ),
      ],
    );
  }
}

/// Label-value pair for [CleanKeyValueGrid].
class CleanKeyValue {
  /// Uppercase micro-label.
  final String label;

  /// Formatted display value.
  final String value;

  /// Creates a [CleanKeyValue].
  const CleanKeyValue({
    required this.label,
    required this.value,
  });
}

/// Multi-column metadata grid with zero decorative icons.
class CleanKeyValueGrid extends StatelessWidget {
  /// Items to render.
  final List<CleanKeyValue> items;

  /// Number of columns per row.
  final int columns;

  /// Creates a [CleanKeyValueGrid].
  const CleanKeyValueGrid({
    required this.items,
    this.columns = 3,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    final rows = <List<CleanKeyValue>>[];
    for (var i = 0; i < items.length; i += columns) {
      final end = (i + columns < items.length) ? i + columns : items.length;
      rows.add(items.sublist(i, end));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++)
                Expanded(
                  child: c < rows[r].length
                      ? Padding(
                          padding: EdgeInsets.only(right: c < columns - 1 ? 8 : 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rows[r][c].label.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: AppDesignTokens.mutedText(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                rows[r][c].value.isNotEmpty ? rows[r][c].value : '-',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppDesignTokens.primaryText(context),
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Clean typographic empty state card without icons or decorative symbols.
class CleanEmptyState extends StatelessWidget {
  /// Primary empty message.
  final String title;

  /// Optional supporting explanation text.
  final String? subtitle;

  /// Creates a [CleanEmptyState].
  const CleanEmptyState({
    required this.title,
    this.subtitle,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final sub = subtitle;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.primaryText(context),
            ),
          ),
          if (sub != null && sub.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Clean typographic action banner with a subtle accent border and text CTA.
class CleanActionBanner extends StatelessWidget {
  /// Banner headline.
  final String title;

  /// Supporting subtitle.
  final String subtitle;

  /// Right-aligned CTA pill label.
  final String ctaLabel;

  /// Tap callback for the banner.
  final VoidCallback onTap;

  /// Optional accent color for border and CTA pill.
  final Color? accentColor;

  /// Creates a [CleanActionBanner].
  const CleanActionBanner({
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.onTap,
    this.accentColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? AppDesignTokens.brandColor(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppDesignTokens.cardSurface(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.2),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  ctaLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
