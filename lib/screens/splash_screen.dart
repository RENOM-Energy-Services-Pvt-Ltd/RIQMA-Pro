import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Light, bright, responsive daylight wind-energy Splash Screen.
class WindFarmSplash extends StatefulWidget {
  final VoidCallback? onComplete;
  final Future<void>? initializationFuture;

  const WindFarmSplash({
    super.key,
    this.onComplete,
    this.initializationFuture,
  });

  @override
  State<WindFarmSplash> createState() => _WindFarmSplashState();
}

class _WindFarmSplashState extends State<WindFarmSplash>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _spinController;
  late final AnimationController _ambientController;
  late final AnimationController _birdController;

  @override
  void initState() {
    super.initState();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();

    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    _birdController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();

    _handleStartup();
  }

  Future<void> _handleStartup() async {
    final minDurationFuture =
        Future<void>.delayed(const Duration(milliseconds: 3500));

    final initFuture = widget.initializationFuture ?? Future.value();
    final safeInitFuture = initFuture
        .timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        debugPrint('WindFarmSplash: Initialization timed out, proceeding.');
      },
    )
        .catchError((Object e) {
      debugPrint('WindFarmSplash: Initialization error: $e');
    });

    await Future.wait([minDurationFuture, safeInitFuture]);

    if (mounted && widget.onComplete != null) {
      widget.onComplete!();
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _spinController.dispose();
    _ambientController.dispose();
    _birdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final hillHeight = (size.height * 0.34).clamp(180.0, 320.0);

    final centerTurbineHeight = (size.height * 0.27).clamp(150.0, 240.0);
    final sideTurbineHeight = centerTurbineHeight * 0.68;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Bright Daylight Sky Gradient
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFE0F7FA),
                    Color(0xFFF0FDFA),
                    Color(0xFFE6FFFA),
                    Color(0xFFDCFCE7),
                  ],
                  stops: [0.0, 0.35, 0.72, 1.0],
                ),
              ),
            ),

            // 2. Soft Animated Solar Halo, Wind Streams & Drifting Clouds
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _DaylightSkyPainter(
                      progress: _ambientController.value,
                    ),
                    size: size,
                  );
                },
              ),
            ),

            // 3. Distant Birds Gliding Smoothly
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _birdController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _GlidingBirdsPainter(
                      progress: _birdController.value,
                    ),
                    size: size,
                  );
                },
              ),
            ),

            // 4. Background Rolling Hill
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _BackHillPainter(),
                  size: Size(size.width, hillHeight),
                ),
              ),
            ),

            // 5. Left & Right Side Wind Turbines (Behind foreground hill)
            Positioned(
              left: (size.width * 0.14).clamp(24.0, 260.0),
              bottom: hillHeight * 0.44,
              child: _TurbineRiseWrapper(
                animation: CurvedAnimation(
                  parent: _entranceController,
                  curve: const Interval(0.12, 0.88, curve: Curves.easeOutBack),
                ),
                child: _ModernTurbineWidget(
                  height: sideTurbineHeight,
                  spinController: _spinController,
                  phaseOffset: 0.35,
                  towerOpacity: 0.9,
                ),
              ),
            ),
            Positioned(
              right: (size.width * 0.14).clamp(24.0, 260.0),
              bottom: hillHeight * 0.48,
              child: _TurbineRiseWrapper(
                animation: CurvedAnimation(
                  parent: _entranceController,
                  curve: const Interval(0.20, 0.94, curve: Curves.easeOutBack),
                ),
                child: _ModernTurbineWidget(
                  height: sideTurbineHeight * 0.94,
                  spinController: _spinController,
                  phaseOffset: 0.7,
                  towerOpacity: 0.9,
                ),
              ),
            ),

            // 6. Foreground Emerald & Mint Hills
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight * 0.78,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FrontHillPainter(),
                  size: Size(size.width, hillHeight * 0.78),
                ),
              ),
            ),

            // 7. Hero Center Wind Turbine
            Positioned(
              left: (size.width / 2) - (centerTurbineHeight * 0.45),
              bottom: hillHeight * 0.20,
              child: _TurbineRiseWrapper(
                animation: CurvedAnimation(
                  parent: _entranceController,
                  curve: const Interval(0.0, 0.80, curve: Curves.easeOutBack),
                ),
                child: _ModernTurbineWidget(
                  height: centerTurbineHeight,
                  spinController: _spinController,
                  phaseOffset: 0.0,
                ),
              ),
            ),

            // 8. Centered Glassmorphic Brand Card (Always crisp & never dark/blank)
            SafeArea(
              child: Align(
                alignment: const Alignment(0, -0.38),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: AnimatedBuilder(
                    animation: _entranceController,
                    builder: (context, child) {
                      final fade = CurvedAnimation(
                        parent: _entranceController,
                        curve: const Interval(0.05, 0.65, curve: Curves.easeOut),
                      ).value;
                      final slide = Tween<double>(begin: 18, end: 0)
                          .animate(
                            CurvedAnimation(
                              parent: _entranceController,
                              curve: const Interval(
                                0.05,
                                0.70,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                          )
                          .value;
                      return Opacity(
                        opacity: fade,
                        child: Transform.translate(
                          offset: Offset(0, slide),
                          child: child,
                        ),
                      );
                    },
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 360),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 24,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.86),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0xFF0BA1AC).withValues(alpha: 0.22),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF00897B).withValues(alpha: 0.10),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgPicture.asset(
                            'assets/images/renom_logo.svg',
                            height: 54,
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'RiQMA Pro',
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Wind Quality & Asset Assurance',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(height: 18),
                          _AnimatedTealPulseBar(controller: _ambientController),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedTealPulseBar extends StatelessWidget {
  final AnimationController controller;

  const _AnimatedTealPulseBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      height: 5,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Stack(
          children: [
            Container(
              color: const Color(0xFF0BA1AC).withValues(alpha: 0.16),
            ),
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final t = (controller.value * 3) % 1.0;
                return Align(
                  alignment: Alignment(-1.4 + (t * 2.8), 0),
                  child: Container(
                    width: 64,
                    height: 5,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0BA1AC), Color(0xFF10B981)],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TurbineRiseWrapper extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;

  const _TurbineRiseWrapper({
    required this.animation,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, widgetChild) {
        final v = animation.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 48),
            child: Transform.scale(
              scale: 0.78 + (0.22 * v),
              alignment: Alignment.bottomCenter,
              child: widgetChild,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

class _ModernTurbineWidget extends StatelessWidget {
  final double height;
  final AnimationController spinController;
  final double phaseOffset;
  final double towerOpacity;

  const _ModernTurbineWidget({
    required this.height,
    required this.spinController,
    this.phaseOffset = 0.0,
    this.towerOpacity = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final boxWidth = height * 0.90;
    final rotorDiameter = height * 0.88;
    final towerWidth = math.max(10.0, height * 0.075);

    return Opacity(
      opacity: towerOpacity,
      child: SizedBox(
        height: height,
        width: boxWidth,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            CustomPaint(
              painter: _ModernTowerPainter(),
              size: Size(towerWidth, height),
            ),
            Positioned(
              top: -rotorDiameter / 2,
              left: (boxWidth - rotorDiameter) / 2,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: spinController,
                  builder: (context, _) {
                    final angle =
                        ((spinController.value + phaseOffset) % 1.0) *
                            2 *
                            math.pi;
                    return Transform.rotate(
                      angle: angle,
                      child: CustomPaint(
                        painter: _ModernBladesPainter(),
                        size: Size(rotorDiameter, rotorDiameter),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DaylightSkyPainter extends CustomPainter {
  final double progress;

  _DaylightSkyPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    // Soft luminous solar halo in upper-right sky
    final sunCenter = Offset(size.width * 0.82, size.height * 0.14);
    final pulse = 1.0 + math.sin(progress * 2 * math.pi) * 0.06;
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFEF9C3).withValues(alpha: 0.90),
          const Color(0xFFCCFBF1).withValues(alpha: 0.45),
          Colors.transparent,
        ],
        stops: const [0.0, 0.42, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: sunCenter,
          radius: size.shortestSide * 0.34 * pulse,
        ),
      );
    canvas.drawCircle(
      sunCenter,
      size.shortestSide * 0.34 * pulse,
      haloPaint,
    );

    // Subtle flowing breeze curves
    final breezePaint = Paint()
      ..color = const Color(0xFF0BA1AC).withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 3; i++) {
      final yBase = size.height * (0.24 + i * 0.12);
      final shift = ((progress + i * 0.33) % 1.0) * size.width;
      final path = Path()
        ..moveTo(shift - 180, yBase)
        ..quadraticBezierTo(
          shift - 80,
          yBase - 14,
          shift + 20,
          yBase,
        )
        ..quadraticBezierTo(
          shift + 90,
          yBase + 10,
          shift + 150,
          yBase - 4,
        );
      canvas.drawPath(path, breezePaint);
    }

    // Soft bright drifting clouds
    _drawCloud(
      canvas,
      Offset(
        ((progress * size.width * 1.3 + size.width * 0.1) % (size.width + 220)) -
            110,
        size.height * 0.14,
      ),
      1.0,
    );
    _drawCloud(
      canvas,
      Offset(
        ((progress * size.width * 1.1 + size.width * 0.58) %
                (size.width + 240)) -
            120,
        size.height * 0.25,
      ),
      0.78,
    );
    _drawCloud(
      canvas,
      Offset(
        ((progress * size.width * 0.9 + size.width * 0.85) %
                (size.width + 220)) -
            110,
        size.height * 0.08,
      ),
      0.65,
    );
  }

  void _drawCloud(Canvas canvas, Offset center, double scale) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..style = PaintingStyle.fill;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-46, -12, 92, 26),
          const Radius.circular(13),
        ),
        paint,
      )
      ..drawCircle(const Offset(-18, -12), 18, paint)
      ..drawCircle(const Offset(8, -16), 22, paint)
      ..drawCircle(const Offset(28, -9), 14, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _DaylightSkyPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _GlidingBirdsPainter extends CustomPainter {
  final double progress;

  _GlidingBirdsPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final baseX =
        size.width + 80 - (progress * (size.width + 200));
    final baseY = size.height * 0.19 - (progress * 32);
    final flap = math.sin(progress * 26 * math.pi) * 4.5;

    final birdPaint = Paint()
      ..color = const Color(0xFF0F766E).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    const offsets = <Offset>[
      Offset(0, 0),
      Offset(22, 10),
      Offset(42, 4),
    ];

    for (final off in offsets) {
      final bx = baseX + off.dx;
      final by = baseY + off.dy;
      final path = Path()
        ..moveTo(bx - 7, by - flap)
        ..quadraticBezierTo(bx - 3, by - 2, bx, by + 1)
        ..quadraticBezierTo(bx + 3, by - 2, bx + 7, by - flap);
      canvas.drawPath(path, birdPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlidingBirdsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _BackHillPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF99F6E4),
          Color(0xFF5EEAD4),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final path = Path()
      ..moveTo(0, size.height * 0.34)
      ..quadraticBezierTo(
        size.width * 0.28,
        size.height * 0.08,
        size.width * 0.56,
        size.height * 0.28,
      )
      ..quadraticBezierTo(
        size.width * 0.80,
        size.height * 0.44,
        size.width,
        size.height * 0.18,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FrontHillPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF34D399),
          Color(0xFF10B981),
          Color(0xFF059669),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final path = Path()
      ..moveTo(0, size.height * 0.48)
      ..quadraticBezierTo(
        size.width * 0.25,
        size.height * 0.68,
        size.width * 0.52,
        size.height * 0.30,
      )
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height * 0.04,
        size.width,
        size.height * 0.42,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ModernTowerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFFCBD5E1),
          Color(0xFFFFFFFF),
          Color(0xFF94A3B8),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final path = Path()
      ..moveTo(w * 0.30, 0)
      ..lineTo(w * 0.70, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ModernBladesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final scale = radius / 155.0;

    for (var i = 0; i < 3; i++) {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(i * 120 * (math.pi / 180))
        ..scale(scale);
      _drawBlade(canvas, i);
      canvas.restore();
    }

    final hubScale = scale.clamp(0.55, 1.3);
    canvas
      ..drawCircle(
        center,
        11 * hubScale,
        Paint()..color = const Color(0xFF94A3B8),
      )
      ..drawCircle(
        center,
        8.5 * hubScale,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFFFFFFFF), Color(0xFFE2E8F0)],
          ).createShader(
            Rect.fromCircle(center: center, radius: 9 * hubScale),
          ),
      );
  }

  void _drawBlade(Canvas canvas, int index) {
    final tipColors = <Color>[
      const Color(0xFF0BA1AC),
      const Color(0xFF10B981),
      const Color(0xFF0284C7),
    ];

    final path = Path()
      ..moveTo(-5, -14)
      ..quadraticBezierTo(-22, -88, 0, -152)
      ..quadraticBezierTo(20, -88, 5, -14)
      ..close();

    canvas
      ..drawPath(
        path,
        Paint()..color = Colors.white,
      )
      ..drawPath(
        path,
        Paint()
          ..color = const Color(0xFFCBD5E1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      )
      ..save()
      ..clipPath(path)
      ..drawRect(
        const Rect.fromLTWH(-25, -156, 50, 30),
        Paint()..color = tipColors[index % tipColors.length],
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
