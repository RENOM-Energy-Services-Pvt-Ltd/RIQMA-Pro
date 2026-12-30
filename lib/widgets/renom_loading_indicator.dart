import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/design/app_design_tokens.dart';

/// Instant non-dismissible overlay displaying [RenomWorkspaceLoader] for a
/// deterministic minimum duration before route transitions.
class RenomLoadingOverlay {
  RenomLoadingOverlay._();

  /// Default display duration for category/screen transitions.
  @visibleForTesting
  static Duration defaultTransitionDuration = const Duration(seconds: 1);

  /// Shows the custom Renom loading overlay immediately, waits for [duration]
  /// (defaults to [defaultTransitionDuration]), and closes it cleanly.
  static Future<void> showFor(
    BuildContext context, {
    String message = 'Loading...',
    Duration? duration,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    var closed = false;

    final dialogFuture = showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Loading',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: Duration.zero,
      pageBuilder: (dialogCtx, _, _) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return PopScope(
          canPop: false,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 24,
                ),
                constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E2430) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RenomLoadingIndicator(size: 52),
                    const SizedBox(height: 14),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.primaryText(dialogCtx),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ).whenComplete(() {
      closed = true;
    });

    await Future<void>.delayed(duration ?? defaultTransitionDuration);
    if (!closed && navigator.mounted) {
      navigator.pop();
    }
    await dialogFuture;
  }
}

/// Branded lightweight wind-turbine loading indicator for RIQMA Pro.
class RenomLoadingIndicator extends StatefulWidget {
  /// Diameter of the indicator in logical pixels.
  final double size;

  /// Primary ring and blade color (defaults to brand teal).
  final Color? primaryColor;

  /// Accent arc color (defaults to solar amber from the Renom logo).
  final Color? accentColor;

  /// Rotation duration for one full cycle.
  final Duration duration;

  /// Creates a [RenomLoadingIndicator].
  const RenomLoadingIndicator({
    super.key,
    this.size = 54,
    this.primaryColor,
    this.accentColor,
    this.duration = const Duration(milliseconds: 1400),
  });

  @override
  State<RenomLoadingIndicator> createState() => _RenomLoadingIndicatorState();
}

class _RenomLoadingIndicatorState extends State<RenomLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant RenomLoadingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primaryColor ?? AppDesignTokens.brandColor(context);
    final accent = widget.accentColor ?? const Color(0xFFF59E0B);

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: _RenomTurbineLoaderPainter(
                progress: _controller.value,
                primaryColor: primary,
                accentColor: accent,
                hubHighlightColor: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF1E1E1E)
                    : Colors.white,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RenomTurbineLoaderPainter extends CustomPainter {
  final double progress;
  final Color primaryColor;
  final Color accentColor;
  final Color hubHighlightColor;

  _RenomTurbineLoaderPainter({
    required this.progress,
    required this.primaryColor,
    required this.accentColor,
    required this.hubHighlightColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    final center = Offset(size.width / 2, size.height / 2);
    final minDim = math.min(size.width, size.height);
    final strokeWidth = (minDim * 0.085).clamp(1.8, 5.0);
    final radius = (minDim - strokeWidth) / 2;
    if (!radius.isFinite || radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. Subtle circular track ring
    final trackPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    // 2. Two sweeping energy arcs rotating smoothly around the perimeter
    final angle = progress * math.pi * 2;
    final primaryArcPaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, angle - (math.pi / 2), math.pi * 0.72, false, primaryArcPaint);

    final accentArcPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.88
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, angle + (math.pi * 0.65), math.pi * 0.34, false, accentArcPaint);

    // 3. Crisp 3-blade wind turbine rotor rotating smoothly inside the ring
    final rotorRadius = radius * 0.66;
    if (rotorRadius >= 4.0) {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(angle);

      final bladePaint = Paint()
        ..color = primaryColor
        ..style = PaintingStyle.fill;

      final bladeAccentPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.92)
        ..style = PaintingStyle.fill;

      for (var i = 0; i < 3; i++) {
        canvas
          ..save()
          ..rotate((i * 2 * math.pi) / 3);
        final path = Path()
          ..moveTo(0, -rotorRadius * 0.14)
          ..quadraticBezierTo(
            rotorRadius * 0.19,
            -rotorRadius * 0.44,
            0,
            -rotorRadius,
          )
          ..quadraticBezierTo(
            -rotorRadius * 0.09,
            -rotorRadius * 0.46,
            0,
            -rotorRadius * 0.14,
          )
          ..close();
        canvas
          ..drawPath(path, i == 0 ? bladeAccentPaint : bladePaint)
          ..restore();
      }

      // Clean turbine center hub dot
      final hubRadius = (rotorRadius * 0.21).clamp(1.6, 5.2);
      canvas
        ..drawCircle(Offset.zero, hubRadius, Paint()..color = primaryColor)
        ..drawCircle(
          Offset.zero,
          hubRadius * 0.46,
          Paint()..color = hubHighlightColor,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(covariant _RenomTurbineLoaderPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.hubHighlightColor != hubHighlightColor;
  }
}

/// Centered branded workspace loading view using [RenomLoadingIndicator].
class RenomWorkspaceLoader extends StatelessWidget {
  /// Message displayed below the custom wind-turbine indicator.
  final String message;

  /// Whether to show the Renom SVG logo above the indicator.
  final bool showLogo;

  /// Creates a [RenomWorkspaceLoader].
  const RenomWorkspaceLoader({
    super.key,
    this.message = 'Loading workspace...',
    this.showLogo = true,
  });

  @override
  Widget build(BuildContext context) {
    final brand = AppDesignTokens.brandColor(context);

    return ColoredBox(
      color: AppDesignTokens.canvas(context),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showLogo) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: RadialGradient(
                      colors: [
                        brand.withValues(alpha: 0.14),
                        brand.withValues(alpha: 0.0),
                      ],
                      radius: 1.15,
                    ),
                  ),
                  child: SvgPicture.asset(
                    'assets/images/renom_logo.svg',
                    height: 46,
                  ),
                ),
                const SizedBox(height: 18),
              ],
              const RenomLoadingIndicator(size: 58),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.mutedText(context),
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
