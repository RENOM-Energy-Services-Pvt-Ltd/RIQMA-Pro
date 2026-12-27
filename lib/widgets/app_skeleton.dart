import 'package:flutter/material.dart';

import '../core/design/app_design_tokens.dart';

/// Smooth animated shimmer container for skeleton loading states.
class AppSkeleton extends StatefulWidget {
  final Widget Function(BuildContext context, double shimmerValue) builder;

  const AppSkeleton._({required this.builder});

  /// Dashboard skeleton with hero block, KPI grid, and list cards.
  static Widget dashboard(BuildContext context) {
    return AppSkeleton._(
      builder: (ctx, t) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SkeletonBar(t: t, width: 130, height: 24, radius: 8),
              _SkeletonBar(t: t, width: 74, height: 26, radius: 14),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _SkeletonCard(t: t, height: 84)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 84)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _SkeletonCard(t: t, height: 76)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 76)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 76)),
            ],
          ),
          const SizedBox(height: 22),
          _SkeletonBar(t: t, width: 140, height: 18, radius: 6),
          const SizedBox(height: 12),
          for (var i = 0; i < 3; i++) ...[
            _SkeletonListTile(t: t),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  /// List/queue skeleton with segmented tabs, search bar, and item cards.
  static Widget list(BuildContext context) {
    return AppSkeleton._(
      builder: (ctx, t) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          _SkeletonBar(t: t, width: double.infinity, height: 42, radius: 12),
          const SizedBox(height: 10),
          _SkeletonBar(t: t, width: double.infinity, height: 44, radius: 12),
          const SizedBox(height: 10),
          Row(
            children: [
              _SkeletonBar(t: t, width: 82, height: 30, radius: 16),
              const SizedBox(width: 8),
              _SkeletonBar(t: t, width: 92, height: 30, radius: 16),
              const SizedBox(width: 8),
              _SkeletonBar(t: t, width: 76, height: 30, radius: 16),
            ],
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < 4; i++) ...[
            _SkeletonListTile(t: t),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  /// Analytics/score skeleton with KPI cards, chart block, and rankings.
  static Widget analytics(BuildContext context) {
    return AppSkeleton._(
      builder: (ctx, t) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          Row(
            children: [
              _SkeletonBar(t: t, width: 86, height: 30, radius: 16),
              const SizedBox(width: 8),
              _SkeletonBar(t: t, width: 94, height: 30, radius: 16),
              const SizedBox(width: 8),
              _SkeletonBar(t: t, width: 80, height: 30, radius: 16),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _SkeletonCard(t: t, height: 88)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 88)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _SkeletonCard(t: t, height: 74)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 74)),
              const SizedBox(width: 10),
              Expanded(child: _SkeletonCard(t: t, height: 74)),
            ],
          ),
          const SizedBox(height: 18),
          _SkeletonCard(t: t, height: 170),
          const SizedBox(height: 14),
          _SkeletonListTile(t: t),
        ],
      ),
    );
  }

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => widget.builder(context, _controller.value),
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  final double t;
  final double width;
  final double height;
  final double radius;

  const _SkeletonBar({
    required this.t,
    required this.width,
    required this.height,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF262A33) : const Color(0xFFE2E8F0);
    final highlight = isDark ? const Color(0xFF333947) : const Color(0xFFF1F5F9);
    final slide = (t * 2.0) - 1.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment(-1.0 + slide, -0.2),
          end: Alignment(1.0 + slide, 0.2),
          colors: [base, highlight, base],
          stops: const [0.1, 0.5, 0.9],
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  final double t;
  final double height;

  const _SkeletonCard({required this.t, required this.height});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _SkeletonBar(t: t, width: 70, height: 11, radius: 5),
          _SkeletonBar(t: t, width: 52, height: 22, radius: 6),
        ],
      ),
    );
  }
}

class _SkeletonListTile extends StatelessWidget {
  final double t;

  const _SkeletonListTile({required this.t});

  @override
  Widget build(BuildContext context) {
    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SkeletonBar(t: t, width: 165, height: 15, radius: 6),
              _SkeletonBar(t: t, width: 64, height: 22, radius: 12),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _SkeletonBar(t: t, width: 90, height: 12, radius: 5)),
              const SizedBox(width: 12),
              Expanded(child: _SkeletonBar(t: t, width: 90, height: 12, radius: 5)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _SkeletonBar(t: t, width: 110, height: 12, radius: 5)),
              const SizedBox(width: 12),
              Expanded(child: _SkeletonBar(t: t, width: 110, height: 12, radius: 5)),
            ],
          ),
        ],
      ),
    );
  }
}
