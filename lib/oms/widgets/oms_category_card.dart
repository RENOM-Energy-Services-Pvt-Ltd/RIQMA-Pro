import 'package:flutter/material.dart';

/// Polished 2-column category/sub-category card matching Auditor's [AuditCard].
class OmsCategoryCard extends StatelessWidget {
  final String title;
  final int total;
  final int closedCount;
  final int cfCount;
  final int mcfCount;
  final int aobsCount;
  final bool hasOpenOrRework;
  final VoidCallback onTap;

  const OmsCategoryCard({
    required this.title,
    required this.total,
    required this.closedCount,
    required this.cfCount,
    required this.mcfCount,
    required this.aobsCount,
    required this.hasOpenOrRework,
    required this.onTap,
    super.key,
  });

  Color get _baseColor {
    if (total > 0 && closedCount == total) return const Color(0xFF10B981);
    if (cfCount > 0 || hasOpenOrRework) return const Color(0xFFEF4444);
    if (total > closedCount) return const Color(0xFFF59E0B);
    return const Color(0xFF6366F1);
  }

  @override
  Widget build(BuildContext context) {
    final color = _baseColor;
    final progress = total > 0 ? (closedCount / total).clamp(0.0, 1.0) : 1.0;
    final isComplete = total > 0 && closedCount == total;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withValues(alpha: isDark ? 0.65 : 0.85),
            width: 1.8,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: isDark ? 0.12 : 0.16),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      color.withValues(alpha: isDark ? 0.14 : 0.10),
                      color.withValues(alpha: isDark ? 0.22 : 0.18),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: Container(color: color),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14.0, 10.0, 12.0, 10.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                            height: 1.15,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isComplete
                              ? 'COMPLETE'
                              : '$total NC${total == 1 ? '' : 's'}',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _buildPillStat(
                          'CF',
                          cfCount,
                          const Color(0xFFB91C1C),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildPillStat(
                          'MCF',
                          mcfCount,
                          const Color(0xFF1565C0),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildPillStat(
                          'Aobs',
                          aobsCount,
                          isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: color.withValues(alpha: 0.22),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      minHeight: 5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPillStat(String label, int count, Color statColor) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4.5, horizontal: 4),
      decoration: BoxDecoration(
        color: statColor.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: statColor.withValues(alpha: 0.55),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: statColor,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: statColor,
            ),
          ),
        ],
      ),
    );
  }
}
