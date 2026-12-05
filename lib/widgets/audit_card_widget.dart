import 'package:flutter/material.dart';

enum AuditStatusTheme { success, danger, warning, neutral }

class AuditCard extends StatelessWidget {
  final String title;
  final int total;
  final int ok;
  final int notOk;
  final int pending;
  final VoidCallback onTap;
  final VoidCallback? onAddNewNc;
  final VoidCallback? onViewCustomNcs;

  const AuditCard({
    required this.title,
    required this.total,
    required this.ok,
    required this.notOk,
    required this.pending,
    required this.onTap,
    this.onAddNewNc,
    this.onViewCustomNcs,
    super.key,
  });

  AuditStatusTheme get _theme {
    if (notOk > 0) return AuditStatusTheme.danger;
    if (total > 0 && pending == 0 && notOk == 0) return AuditStatusTheme.success;
    if (pending < total && pending > 0) return AuditStatusTheme.warning;
    return AuditStatusTheme.neutral;
  }

  Color get _baseColor {
    switch (_theme) {
      case AuditStatusTheme.success:
        return const Color(0xFF10B981);
      case AuditStatusTheme.danger:
        return const Color(0xFFEF4444);
      case AuditStatusTheme.warning:
        return const Color(0xFFF59E0B);
      case AuditStatusTheme.neutral:
        return const Color(0xFF6366F1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _baseColor;
    final progress = total > 0 ? (total - pending) / total : 0.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: isDark ? 0.65 : 0.85), width: 1.8),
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
            // Background Polished Tint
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

            // Solid left accent stripe
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: Container(color: color),
            ),

            // Content
            Padding(
              padding: const EdgeInsets.fromLTRB(14.0, 9.0, 12.0, 9.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                      _buildIndicatorTag(
                        pending == 0 ? 'COMPLETE' : '${(progress * 100).toInt()}%',
                        color,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Stats Row - Solid polished pill badges
                  Row(
                    children: [
                      Expanded(child: _buildPillStat('OK', ok, const Color(0xFF047857))),
                      const SizedBox(width: 6),
                      Expanded(child: _buildPillStat('NOK', notOk, const Color(0xFFB91C1C))),
                      const SizedBox(width: 6),
                      Expanded(child: _buildPillStat('P', pending, const Color(0xFFB45309))),
                    ],
                  ),
                  const SizedBox(height: 5),

                  // Progress Bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: color.withValues(alpha: 0.22),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      minHeight: 5,
                    ),
                  ),
                  if (onAddNewNc != null) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        InkWell(
                          onTap: onAddNewNc,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD32F2F).withValues(alpha: isDark ? 0.25 : 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFD32F2F).withValues(alpha: 0.55),
                                width: 1.0,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_circle_outline_rounded, size: 11, color: Color(0xFFB91C1C)),
                                SizedBox(width: 3),
                                Text(
                                  'Add New NC',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFB91C1C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (onViewCustomNcs != null)
                          InkWell(
                            onTap: onViewCustomNcs,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A237E).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFF1A237E).withValues(alpha: 0.45)),
                              ),
                              child: const Icon(Icons.view_list_rounded, size: 14, color: Color(0xFF1A237E)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIndicatorTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white),
      ),
    );
  }

  Widget _buildPillStat(String label, int count, Color statColor) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4.5, horizontal: 4),
      decoration: BoxDecoration(
        color: statColor.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statColor.withValues(alpha: 0.55), width: 1.0),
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

class AuditCardSkeleton extends StatefulWidget {
  const AuditCardSkeleton({super.key});

  @override
  State<AuditCardSkeleton> createState() => _AuditCardSkeletonState();
}

class _AuditCardSkeletonState extends State<AuditCardSkeleton> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? Colors.grey.shade800 : Colors.grey.shade300;

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final shimmerColor = baseColor.withValues(alpha: _animation.value);
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E2433) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Row: Title skeleton + Tag skeleton
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 12,
                          decoration: BoxDecoration(
                            color: shimmerColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          width: 80,
                          height: 12,
                          decoration: BoxDecoration(
                            color: shimmerColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 48,
                    height: 18,
                    decoration: BoxDecoration(
                      color: shimmerColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              // Stats Row (3 pill boxes)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: shimmerColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: shimmerColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: shimmerColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Progress Bar skeleton
              Container(
                width: double.infinity,
                height: 6,
                decoration: BoxDecoration(
                  color: shimmerColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
