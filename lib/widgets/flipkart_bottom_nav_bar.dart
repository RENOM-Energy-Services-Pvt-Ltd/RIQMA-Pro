import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Navigation item model for [FlipkartBottomNavBar].
class FlipkartNavItem {
  final IconData icon;
  final String label;
  final IconData? activeIcon;
  final int badgeCount;

  const FlipkartNavItem({
    required this.icon,
    required this.label,
    this.activeIcon,
    this.badgeCount = 0,
  });
}

/// An iOS-inspired floating frosted glass bottom navigation bar with an
/// intelligent, horizontally draggable animated indicator capsule and an iPhone
/// Home Indicator bar.
///
/// Features:
/// - Real Frosted Glassmorphism with BackdropFilter blur and specular border.
/// - Adaptive indicator pill that dynamically sizes to fit all label lengths without clipping.
/// - FittedBox text scaling to guarantee text never overflows the glass capsule.
/// - Draggable with spring physics & haptic feedback across tabs.
/// - Authentic iPhone Home Indicator horizontal line centered at the bottom.
class FlipkartBottomNavBar extends StatefulWidget {
  final List<FlipkartNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? indicatorColor;
  final Color? backgroundColor;
  final double height;
  final bool showHomeIndicator;

  const FlipkartBottomNavBar({
    required this.items,
    required this.currentIndex,
    required this.onTap,
    super.key,
    this.activeColor,
    this.inactiveColor,
    this.indicatorColor,
    this.backgroundColor,
    this.height = 64.0,
    this.showHomeIndicator = false,
  }) : assert(items.length >= 2, 'FlipkartBottomNavBar requires at least 2 items');

  @override
  State<FlipkartBottomNavBar> createState() => _FlipkartBottomNavBarState();
}

class _FlipkartBottomNavBarState extends State<FlipkartBottomNavBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _animation;

  // Continuous indicator position [0.0 ... items.length - 1]
  late final ValueNotifier<double> _progressNotifier;
  double _targetProgress = 0.0;
  final ValueNotifier<bool> _draggingNotifier = ValueNotifier<bool>(false);
  bool get _isDragging => _draggingNotifier.value;
  int _lastHapticIndex = -1;

  // Drag tracking anchor points to prevent sudden jumps
  double _dragStartX = 0.0;
  double _dragStartProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _progressNotifier = ValueNotifier<double>(widget.currentIndex.toDouble());
    _targetProgress = widget.currentIndex.toDouble();
    _lastHapticIndex = widget.currentIndex;

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );

    _animation = Tween<double>(
      begin: _progressNotifier.value,
      end: _progressNotifier.value,
    ).animate(
      CurvedAnimation(
        parent: _animController,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      ),
    );

    _animController.addListener(() {
      if (!_isDragging) {
        _progressNotifier.value = _animation.value;
      }
    });
  }

  @override
  void didUpdateWidget(covariant FlipkartBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      // Avoid interrupting an in-progress drag or an animation already moving to this target
      if (!_isDragging &&
          (!_animController.isAnimating ||
              (_targetProgress - widget.currentIndex.toDouble()).abs() > 0.01)) {
        _animateTo(widget.currentIndex.toDouble());
      }
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    _progressNotifier.dispose();
    _draggingNotifier.dispose();
    super.dispose();
  }

  void _animateTo(double targetValue) {
    if ((_progressNotifier.value - targetValue).abs() < 0.001) {
      _progressNotifier.value = targetValue;
      return;
    }

    _targetProgress = targetValue;
    _animController.stop();

    // Preserve exact visual position as the animation origin
    final start = _progressNotifier.value;

    _animation = Tween<double>(
      begin: start,
      end: targetValue,
    ).animate(
      CurvedAnimation(
        parent: _animController,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      ),
    );

    // Forward from 0.0 without reset() so listeners start strictly from 'start'
    _animController.forward(from: 0.0);
  }

  void _onHorizontalDragStart(DragStartDetails details, double totalWidth) {
    _animController.stop();
    _dragStartX = details.localPosition.dx;
    _dragStartProgress = _progressNotifier.value;
    _draggingNotifier.value = true;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double totalWidth) {
    final tabWidth = totalWidth / widget.items.length;
    final deltaProgress = (details.localPosition.dx - _dragStartX) / tabWidth;
    final newProgress = (_dragStartProgress + deltaProgress)
        .clamp(0.0, (widget.items.length - 1).toDouble());

    final nearestIndex = newProgress.round();
    if (nearestIndex != _lastHapticIndex) {
      _lastHapticIndex = nearestIndex;
      HapticFeedback.selectionClick();
    }

    _progressNotifier.value = newProgress;
  }

  void _onHorizontalDragEnd(DragEndDetails details, double totalWidth) {
    _draggingNotifier.value = false;

    final velocity = details.primaryVelocity ?? 0.0;
    // Fling bonus based on swipe speed
    final velocityBonus = (velocity / 1000.0).clamp(-0.8, 0.8);
    final projected = _progressNotifier.value + velocityBonus;
    final targetIndex = projected.round().clamp(0, widget.items.length - 1);

    HapticFeedback.lightImpact();
    _animateTo(targetIndex.toDouble());

    if (targetIndex != widget.currentIndex) {
      widget.onTap(targetIndex);
    }
  }

  void _onHorizontalDragCancel() {
    _draggingNotifier.value = false;
    _animateTo(widget.currentIndex.toDouble());
  }

  void _onTapUp(TapUpDetails details, double totalWidth) {
    final tabWidth = totalWidth / widget.items.length;
    final targetIndex =
        (details.localPosition.dx / tabWidth).floor().clamp(0, widget.items.length - 1);

    HapticFeedback.selectionClick();
    _animateTo(targetIndex.toDouble());

    if (targetIndex != widget.currentIndex) {
      widget.onTap(targetIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Renom Teal default active color
    final activeColor = widget.activeColor ?? const Color(0xFF00897B);

    final inactiveColor = widget.inactiveColor ??
        (isDark ? const Color(0xFF9EA3AE) : const Color(0xFF6B7280));

    final glassColors = widget.backgroundColor != null
        ? [
            widget.backgroundColor!.withValues(alpha: isDark ? 0.56 : 0.48),
            widget.backgroundColor!.withValues(alpha: isDark ? 0.40 : 0.24),
          ]
        : (isDark
            ? [
                const Color(0xFF252B38).withValues(alpha: 0.62),
                const Color(0xFF121620).withValues(alpha: 0.48),
              ]
            : [
                Colors.white.withValues(alpha: 0.66),
                Colors.white.withValues(alpha: 0.36),
              ]);

    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Liquid Glossy Glass Floating Dock
          LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = constraints.maxWidth;
              final count = widget.items.length;
              final tabWidth = totalWidth / count;

              // Spatially optimized capsule: leaves 5px on each side of the tab
              const indicatorPaddingH = 5.0;
              final baseIndicatorWidth = tabWidth - (indicatorPaddingH * 2);
              final indicatorHeight = widget.height - 10.0;

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => _onHorizontalDragStart(d, totalWidth),
                onHorizontalDragUpdate: (d) => _onHorizontalDragUpdate(d, totalWidth),
                onHorizontalDragEnd: (d) => _onHorizontalDragEnd(d, totalWidth),
                onHorizontalDragCancel: _onHorizontalDragCancel,
                onTapUp: (d) => _onTapUp(d, totalWidth),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(widget.height / 2),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                    child: Container(
                    height: widget.height,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(widget.height / 2),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: glassColors,
                      ),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.24)
                            : Colors.white.withValues(alpha: 0.78),
                        width: 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isDark
                              ? const Color(0x55000000)
                              : const Color(0x160F172A),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        // Glossy diagonal liquid sheen across the dock
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(alpha: isDark ? 0.14 : 0.36),
                                    Colors.white.withValues(alpha: 0.0),
                                  ],
                                  stops: const [0.0, 0.45],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Subtle top rim specular highlight
                        Positioned(
                          top: 1,
                          left: 22,
                          right: 22,
                          height: 1.2,
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.white.withValues(alpha: 0.0),
                                  Colors.white.withValues(alpha: isDark ? 0.42 : 0.85),
                                  Colors.white.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // Animated indicator & tab items scoped away from BackdropFilter
                        Positioned.fill(
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              _progressNotifier,
                              _draggingNotifier,
                            ]),
                            builder: (context, _) {
                              final currentProgress = _progressNotifier.value;
                              final isDragging = _draggingNotifier.value;
                              final fractionalDistance = currentProgress % 1.0;
                              final stretchFactor =
                                  math.sin(fractionalDistance * math.pi).abs();
                              final dynamicStretch = stretchFactor * 14.0;
                              final indicatorWidth =
                                  baseIndicatorWidth + dynamicStretch;
                              final indicatorLeft =
                                  (currentProgress * tabWidth) +
                                      indicatorPaddingH -
                                      (dynamicStretch / 2);

                              return Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  // Ambient Neon Underglow Light
                                  Positioned(
                                    left: indicatorLeft + (indicatorWidth * 0.1),
                                    top: (widget.height - indicatorHeight) / 2 + 2,
                                    width: indicatorWidth * 0.8,
                                    height: indicatorHeight - 4,
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(22),
                                          boxShadow: [
                                            BoxShadow(
                                              color: activeColor.withValues(
                                                alpha: isDark ? 0.48 : 0.30,
                                              ),
                                              blurRadius: isDragging ? 20 : 14,
                                              spreadRadius: isDragging ? 2.5 : 1.0,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Sliding Smart Pure Glass Capsule
                                  Positioned(
                                    left: indicatorLeft,
                                    top: (widget.height - indicatorHeight) / 2,
                                    width: indicatorWidth,
                                    height: indicatorHeight,
                                    child: AnimatedScale(
                                      scale: isDragging ? 1.05 : 1.0,
                                      duration:
                                          const Duration(milliseconds: 140),
                                      curve: Curves.easeOut,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(22),
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: isDark
                                                ? [
                                                    Colors.white.withValues(
                                                        alpha: 0.32),
                                                    Colors.white.withValues(
                                                        alpha: 0.10),
                                                    activeColor.withValues(
                                                        alpha: 0.32),
                                                  ]
                                                : [
                                                    Colors.white.withValues(
                                                        alpha: 0.98),
                                                    Colors.white.withValues(
                                                        alpha: 0.60),
                                                    activeColor.withValues(
                                                        alpha: 0.22),
                                                  ],
                                            stops: const [0.0, 0.42, 1.0],
                                          ),
                                          border: Border.all(
                                            color: isDark
                                                ? Colors.white
                                                    .withValues(alpha: 0.35)
                                                : Colors.white
                                                    .withValues(alpha: 0.95),
                                            width: 1.3,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: (isDark
                                                      ? Colors.black
                                                      : activeColor)
                                                  .withValues(
                                                alpha: isDark
                                                    ? (isDragging ? 0.60 : 0.35)
                                                    : (isDragging ? 0.26 : 0.14),
                                              ),
                                              blurRadius: isDragging ? 16 : 8,
                                              offset: const Offset(0, 3),
                                            ),
                                            if (!isDark)
                                              BoxShadow(
                                                color: Colors.white
                                                    .withValues(alpha: 0.85),
                                                blurRadius: 4,
                                                offset: const Offset(0, -1),
                                                spreadRadius: 0.5,
                                              ),
                                          ],
                                        ),
                                        child: Stack(
                                          children: [
                                            Positioned(
                                              top: 2,
                                              left: 10,
                                              right: 10,
                                              height: 1.5,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      Colors.white.withValues(
                                                          alpha: 0.0),
                                                      Colors.white.withValues(
                                                          alpha: isDark
                                                              ? 0.40
                                                              : 0.90),
                                                      Colors.white.withValues(
                                                          alpha: 0.0),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Tab Items Layer
                                  Row(
                                    children: List.generate(count, (index) {
                                      final item = widget.items[index];
                                      final distance =
                                          (currentProgress - index).abs();
                                      final proximity =
                                          (1.0 - distance).clamp(0.0, 1.0);

                                      final itemColor = Color.lerp(
                                        inactiveColor,
                                        activeColor,
                                        proximity,
                                      )!;

                                      final curvedProximity = Curves.easeOutBack
                                          .transform(proximity);
                                      final iconOffsetY = -2.2 * proximity;
                                      final iconScale =
                                          1.0 + (0.14 * curvedProximity);
                                      final isSelected = proximity > 0.5;

                                      return Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2.0),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Transform.translate(
                                                offset: Offset(0, iconOffsetY),
                                                child: Transform.scale(
                                                  scale: iconScale,
                                                  child: Builder(
                                                    builder: (context) {
                                                      final iconWidget = Icon(
                                                        (proximity > 0.6 &&
                                                                item.activeIcon !=
                                                                    null)
                                                            ? item.activeIcon
                                                            : item.icon,
                                                        size: 22,
                                                        color: itemColor,
                                                        shadows: isSelected
                                                            ? [
                                                                Shadow(
                                                                  color: activeColor
                                                                      .withValues(
                                                                    alpha: isDark
                                                                        ? 0.65
                                                                        : 0.40,
                                                                  ),
                                                                  blurRadius: 10,
                                                                ),
                                                              ]
                                                            : null,
                                                      );
                                                      if (item.badgeCount <= 0) {
                                                        return iconWidget;
                                                      }
                                                      final badgeText =
                                                          item.badgeCount > 99
                                                              ? '99+'
                                                              : '${item.badgeCount}';
                                                      return Stack(
                                                        clipBehavior: Clip.none,
                                                        children: [
                                                          iconWidget,
                                                          Positioned(
                                                            right: -9,
                                                            top: -5,
                                                            child: Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                horizontal: 4.5,
                                                                vertical: 1,
                                                              ),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                  0xFFD32F2F,
                                                                ),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                  10,
                                                                ),
                                                                border: Border.all(
                                                                  color: isDark
                                                                      ? const Color(
                                                                          0xFF1E2430,
                                                                        )
                                                                      : Colors
                                                                          .white,
                                                                  width: 1,
                                                                ),
                                                              ),
                                                              child: Text(
                                                                badgeText,
                                                                style:
                                                                    const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 9,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  height: 1.1,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(horizontal: 4.0),
                                                  child: Text(
                                                    item.label,
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: TextStyle(
                                                      fontSize: 11.0,
                                                      fontWeight: isSelected
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      color: itemColor,
                                                      letterSpacing: isSelected
                                                          ? -0.1
                                                          : -0.2,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
      ),
    );
  }
}

/// Wraps a floating bottom navigation bar with a subtle vertical fade into
/// [canvasColor] and bottom [SafeArea] clearance so scrolled content and the
/// dock never clash with Android 3-button or gesture navigation bars.
class FloatingNavDock extends StatelessWidget {
  final Widget child;
  final Color canvasColor;
  final double horizontalPadding;

  const FloatingNavDock({
    required this.child,
    required this.canvasColor,
    super.key,
    this.horizontalPadding = 14,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            canvasColor.withValues(alpha: 0.0),
            canvasColor.withValues(alpha: 0.85),
            canvasColor,
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            4,
            horizontalPadding,
            10,
          ),
          child: child,
        ),
      ),
    );
  }
}

