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
      duration: const Duration(milliseconds: 900),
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
        Future<void>.delayed(const Duration(milliseconds: 900));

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

  Widget _buildTurbineAt({
    required double left,
    required double bottom,
    required double height,
    required double phaseOffset,
    double speedFactor = 1.0,
    required Interval riseInterval,
    double towerOpacity = 1.0,
    bool detailed = true,
    bool showFoundation = true,
  }) {
    final boxWidth = height * 0.90;
    return Positioned(
      left: left - (boxWidth / 2),
      bottom: bottom,
      child: _TurbineRiseWrapper(
        animation: CurvedAnimation(
          parent: _entranceController,
          curve: riseInterval,
        ),
        child: _ModernTurbineWidget(
          height: height,
          spinController: _spinController,
          phaseOffset: phaseOffset,
          speedFactor: speedFactor,
          towerOpacity: towerOpacity,
          detailed: detailed,
          showFoundation: showFoundation,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final hillHeight = (size.height * 0.40).clamp(210.0, 360.0);

    // 3-tier wind farm scale: near hero -> mid-distance -> far horizon
    final nearTurbineHeight = (size.height * 0.25).clamp(145.0, 230.0);
    final midTurbineHeight = nearTurbineHeight * 0.58;
    final farTurbineHeight = nearTurbineHeight * 0.30;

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
                    Color(0xFFD8F3F8),
                    Color(0xFFECFEFF),
                    Color(0xFFE6FFFA),
                    Color(0xFFDCFCE7),
                  ],
                  stops: [0.0, 0.34, 0.70, 1.0],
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

            // 4. Far Misty Horizon Ridge
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FarHorizonRidgePainter(),
                  size: Size(size.width, hillHeight),
                ),
              ),
            ),

            // 5. Sequence 1 (Far Horizon): 3 Distant Turbines
            _buildTurbineAt(
              left: size.width * 0.14,
              bottom: hillHeight * 0.74,
              height: farTurbineHeight * 0.96,
              phaseOffset: 0.12,
              speedFactor: 0.58,
              towerOpacity: 0.56,
              detailed: false,
              riseInterval: const Interval(0.18, 0.88, curve: Curves.easeOutCubic),
            ),
            _buildTurbineAt(
              left: size.width * 0.36,
              bottom: hillHeight * 0.79,
              height: farTurbineHeight * 0.86,
              phaseOffset: 0.52,
              speedFactor: 0.52,
              towerOpacity: 0.50,
              detailed: false,
              riseInterval: const Interval(0.24, 0.92, curve: Curves.easeOutCubic),
            ),
            _buildTurbineAt(
              left: size.width * 0.72,
              bottom: hillHeight * 0.76,
              height: farTurbineHeight * 0.94,
              phaseOffset: 0.81,
              speedFactor: 0.62,
              towerOpacity: 0.55,
              detailed: false,
              riseInterval: const Interval(0.28, 0.96, curve: Curves.easeOutCubic),
            ),

            // 6. Mid-Distance Rolling Hill
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight * 0.80,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _MidHillPainter(),
                  size: Size(size.width, hillHeight * 0.80),
                ),
              ),
            ),

            // 7. Sequence 2 (Mid-Distance): 2 Medium Turbines with Foundations
            _buildTurbineAt(
              left: size.width * 0.22,
              bottom: hillHeight * 0.50,
              height: midTurbineHeight,
              phaseOffset: 0.34,
              speedFactor: 0.76,
              towerOpacity: 0.88,
              detailed: true,
              riseInterval: const Interval(0.10, 0.84, curve: Curves.easeOutCubic),
            ),
            _buildTurbineAt(
              left: size.width * 0.84,
              bottom: hillHeight * 0.52,
              height: midTurbineHeight * 0.92,
              phaseOffset: 0.67,
              speedFactor: 0.70,
              towerOpacity: 0.86,
              detailed: true,
              riseInterval: const Interval(0.14, 0.90, curve: Curves.easeOutCubic),
            ),

            // 8. Foreground Meadow, Gravel Road, USS Grid & Substation
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight * 0.66,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FrontWindFarmGroundPainter(),
                  size: Size(size.width, hillHeight * 0.66),
                ),
              ),
            ),

            // 9. Sequence 3 (Close / Foreground): Hero Wind Turbine + Concrete Foundation
            _buildTurbineAt(
              left: size.width * 0.46,
              bottom: hillHeight * 0.27,
              height: nearTurbineHeight,
              phaseOffset: 0.0,
              towerOpacity: 1.0,
              detailed: true,
              riseInterval: const Interval(0.0, 0.78, curve: Curves.easeOutCubic),
            ),

            // 10. Foreground Ground Level: Realistic Trees & Human Jhopdi
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: hillHeight * 0.46,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _GroundVillageAndTreesPainter(),
                  size: Size(size.width, hillHeight * 0.46),
                ),
              ),
            ),

            // 11. Renom Logo directly on the Sky Background (No card, box, text, or pulse bar)
            SafeArea(
              child: Align(
                alignment: const Alignment(0, -0.46),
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
                  child: SvgPicture.asset(
                    'assets/images/renom_logo.svg',
                    height: 68,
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
            offset: Offset(0, (1 - v) * 44),
            child: Transform.scale(
              scale: 0.80 + (0.20 * v),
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
  final double speedFactor;
  final double towerOpacity;
  final bool detailed;
  final bool showFoundation;

  const _ModernTurbineWidget({
    required this.height,
    required this.spinController,
    this.phaseOffset = 0.0,
    this.speedFactor = 1.0,
    this.towerOpacity = 1.0,
    this.detailed = true,
    this.showFoundation = true,
  });

  @override
  Widget build(BuildContext context) {
    final boxWidth = height * 0.90;
    final rotorDiameter = height * 0.86;
    final towerWidth = math.max(7.0, height * 0.072);
    final foundationWidth = towerWidth * 3.1;
    final foundationHeight = math.max(5.5, height * 0.068);

    return Opacity(
      opacity: towerOpacity,
      child: SizedBox(
        height: height,
        width: boxWidth,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            // Tiered Reinforced Concrete Foundation
            if (showFoundation)
              Positioned(
                bottom: -foundationHeight * 0.35,
                child: CustomPaint(
                  painter: _TurbineFoundationPainter(detailed: detailed),
                  size: Size(foundationWidth, foundationHeight),
                ),
              ),

            // Tapered Steel Tower with flange rings & access door
            CustomPaint(
              painter: _ModernTowerPainter(detailed: detailed),
              size: Size(towerWidth, height),
            ),

            // Nacelle & Aviation Beacon behind hub
            Positioned(
              top: -math.max(3.5, towerWidth * 0.42),
              child: CustomPaint(
                painter: _NacellePainter(detailed: detailed),
                size: Size(towerWidth * 1.45, math.max(6.0, towerWidth * 0.82)),
              ),
            ),

            // Rotating 3-Blade Rotor
            Positioned(
              top: -rotorDiameter / 2,
              left: (boxWidth - rotorDiameter) / 2,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: spinController,
                  builder: (context, _) {
                    final angle =
                        ((spinController.value * speedFactor + phaseOffset) % 1.0) *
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

class _TurbineFoundationPainter extends CustomPainter {
  final bool detailed;

  _TurbineFoundationPainter({required this.detailed});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Ground shadow under plinth
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.90),
        width: w * 1.18,
        height: h * 0.38,
      ),
      Paint()..color = const Color(0xFF064E3B).withValues(alpha: 0.25),
    );

    // Lower concrete base pad
    final lowerPad = Path()
      ..moveTo(w * 0.10, h * 0.45)
      ..lineTo(w * 0.90, h * 0.45)
      ..lineTo(w, h * 0.88)
      ..lineTo(0, h * 0.88)
      ..close();

    canvas.drawPath(
      lowerPad,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF94A3B8), Color(0xFFCBD5E1), Color(0xFF64748B)],
        ).createShader(Rect.fromLTWH(0, h * 0.45, w, h * 0.45)),
    );

    // Upper octagonal concrete collar
    final collar = Path()
      ..moveTo(w * 0.24, h * 0.14)
      ..lineTo(w * 0.76, h * 0.14)
      ..lineTo(w * 0.88, h * 0.50)
      ..lineTo(w * 0.12, h * 0.50)
      ..close();

    canvas.drawPath(
      collar,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFE2E8F0), Color(0xFFF8FAFC), Color(0xFF94A3B8)],
        ).createShader(Rect.fromLTWH(0, 0, w, h * 0.55)),
    );

    if (detailed) {
      // Steel anchor flange ring & plinth top highlight
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.30, 0, w * 0.40, h * 0.18),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFF475569),
        )
        ..drawLine(
          Offset(w * 0.12, h * 0.48),
          Offset(w * 0.88, h * 0.48),
          Paint()
            ..color = const Color(0xFF475569).withValues(alpha: 0.45)
            ..strokeWidth = 0.9,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _TurbineFoundationPainter oldDelegate) =>
      oldDelegate.detailed != detailed;
}

class _NacellePainter extends CustomPainter {
  final bool detailed;

  _NacellePainter({required this.detailed});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.18, w * 0.76, h * 0.78),
      Radius.circular(h * 0.32),
    );
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8FAFC), Color(0xFFCBD5E1)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    if (detailed) {
      // Red aviation warning light on top of nacelle
      canvas.drawCircle(
        Offset(w * 0.5, h * 0.16),
        math.max(1.5, h * 0.14),
        Paint()..color = const Color(0xFFEF4444),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NacellePainter oldDelegate) =>
      oldDelegate.detailed != detailed;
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
      final yBase = size.height * (0.24 + i * 0.11);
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
      ..color = Colors.white.withValues(alpha: 0.78)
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
    final baseX = size.width + 80 - (progress * (size.width + 200));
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

class _FarHorizonRidgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFA7F3D0),
          Color(0xFF6EE7B7),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final path = Path()
      ..moveTo(0, size.height * 0.30)
      ..quadraticBezierTo(
        size.width * 0.22,
        size.height * 0.12,
        size.width * 0.45,
        size.height * 0.25,
      )
      ..quadraticBezierTo(
        size.width * 0.72,
        size.height * 0.36,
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

class _MidHillPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF6EE7B7),
          Color(0xFF34D399),
          Color(0xFF10B981),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final path = Path()
      ..moveTo(0, size.height * 0.26)
      ..quadraticBezierTo(
        size.width * 0.24,
        size.height * 0.48,
        size.width * 0.56,
        size.height * 0.28,
      )
      ..quadraticBezierTo(
        size.width * 0.80,
        size.height * 0.12,
        size.width,
        size.height * 0.36,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FrontWindFarmGroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Foreground meadow slope
    final groundPath = Path()
      ..moveTo(0, h * 0.40)
      ..quadraticBezierTo(w * 0.28, h * 0.54, w * 0.52, h * 0.34)
      ..quadraticBezierTo(w * 0.78, h * 0.16, w, h * 0.34)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      groundPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF34D399),
            Color(0xFF10B981),
            Color(0xFF059669),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    // Subtle sunlit ridge highlight
    final ridgeHighlight = Path()
      ..moveTo(0, h * 0.40)
      ..quadraticBezierTo(w * 0.28, h * 0.54, w * 0.52, h * 0.34)
      ..quadraticBezierTo(w * 0.78, h * 0.16, w, h * 0.34);
    canvas.drawPath(
      ridgeHighlight,
      Paint()
        ..color = const Color(0xFFA7F3D0).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Winding wind-farm gravel service road from hero turbine to USS yard
    final roadPath = Path()
      ..moveTo(w * 0.46, h * 0.59)
      ..quadraticBezierTo(w * 0.54, h * 0.64, w * 0.68, h * 0.58)
      ..quadraticBezierTo(w * 0.80, h * 0.53, w * 1.02, h * 0.62);
    canvas.drawPath(
      roadPath,
      Paint()
        ..color = const Color(0xFFD6CEB8).withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.022).clamp(6.0, 12.0)
        ..strokeCap = StrokeCap.round,
    );

    // USS (Unit Substation) & Grid Yard on right-side meadow
    _drawUssGridYard(canvas, size);
  }

  void _drawUssGridYard(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final yardCenterX = w * 0.81;
    final yardBaseY = h * 0.56;
    final unitScale = (w / 400.0).clamp(0.75, 1.35);

    canvas
      ..save()
      ..translate(yardCenterX, yardBaseY)
      ..scale(unitScale);

    // Concrete/gravel substation pad
    final padRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-46, -4, 92, 14),
      const Radius.circular(3),
    );
    canvas
      ..drawRRect(
        padRect,
        Paint()..color = const Color(0xFFCBD5E1),
      )
      ..drawRRect(
        padRect,
        Paint()
          ..color = const Color(0xFF64748B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );

    // Perimeter safety fence posts & top rail
    final fencePaint = Paint()
      ..color = const Color(0xFF475569).withValues(alpha: 0.75)
      ..strokeWidth = 1.0;
    for (var fx = -44.0; fx <= 44.0; fx += 11.0) {
      canvas.drawLine(Offset(fx, -4), Offset(fx, -13), fencePaint);
    }
    canvas
      ..drawLine(const Offset(-44, -12), const Offset(44, -12), fencePaint)
      ..drawLine(const Offset(-44, -8), const Offset(44, -8), fencePaint)
      // Control / Switchgear Kiosk
      ..drawRect(
        const Rect.fromLTWH(-38, -22, 18, 18),
        Paint()..color = const Color(0xFFE2E8F0),
      )
      ..drawRect(
        const Rect.fromLTWH(-38, -22, 18, 18),
        Paint()
          ..color = const Color(0xFF475569)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      )
      // Kiosk door & green status indicator
      ..drawRect(
        const Rect.fromLTWH(-34, -18, 7, 13),
        Paint()..color = const Color(0xFF94A3B8),
      )
      ..drawCircle(
        const Offset(-23, -17),
        1.6,
        Paint()..color = const Color(0xFF22C55E),
      )
      // Main Step-Up USS Transformer Tank
      ..drawRect(
        const Rect.fromLTWH(-12, -26, 26, 22),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF0F766E), Color(0xFF115E59)],
          ).createShader(const Rect.fromLTWH(-12, -26, 26, 22)),
      );
    // Cooling radiator fins on transformer
    final finPaint = Paint()
      ..color = const Color(0xFF99F6E4).withValues(alpha: 0.75)
      ..strokeWidth = 1.1;
    for (var rx = -9.0; rx <= 11.0; rx += 4.0) {
      canvas.drawLine(Offset(rx, -23), Offset(rx, -7), finPaint);
    }
    // Conservator tank & high-voltage ceramic bushings
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-9, -31, 16, 4.5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF64748B),
    );
    final bushingPaint = Paint()
      ..color = const Color(0xFF7C2D12)
      ..strokeWidth = 2.0;
    for (final bx in const [-4.0, 2.0, 8.0]) {
      canvas
        ..drawLine(Offset(bx, -26), Offset(bx, -35), bushingPaint)
        ..drawCircle(
          Offset(bx, -35.5),
          1.4,
          Paint()..color = const Color(0xFF334155),
        );
    }

    // Lattice Steel Grid Transmission Tower (Pylon)
    const pylonBaseX = 30.0;
    const pylonTopY = -66.0;
    const pylonBaseY = -4.0;
    final pylonPaint = Paint()
      ..color = const Color(0xFF475569)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;

    // Pylon outer legs & peak
    canvas
      ..drawLine(
        const Offset(pylonBaseX - 9, pylonBaseY),
        const Offset(pylonBaseX - 2.5, pylonTopY),
        pylonPaint,
      )
      ..drawLine(
        const Offset(pylonBaseX + 9, pylonBaseY),
        const Offset(pylonBaseX + 2.5, pylonTopY),
        pylonPaint,
      )
      ..drawLine(
        const Offset(pylonBaseX - 2.5, pylonTopY),
        const Offset(pylonBaseX, pylonTopY - 7),
        pylonPaint,
      )
      ..drawLine(
        const Offset(pylonBaseX + 2.5, pylonTopY),
        const Offset(pylonBaseX, pylonTopY - 7),
        pylonPaint,
      );
    // Cross-bracing X rungs
    const rungs = 5;
    for (var i = 0; i < rungs; i++) {
      final t0 = i / rungs;
      final t1 = (i + 1) / rungs;
      final y0 = pylonBaseY + (pylonTopY - pylonBaseY) * t0;
      final y1 = pylonBaseY + (pylonTopY - pylonBaseY) * t1;
      final hw0 = 9.0 - 6.5 * t0;
      final hw1 = 9.0 - 6.5 * t1;
      canvas
        ..drawLine(Offset(pylonBaseX - hw0, y0), Offset(pylonBaseX + hw1, y1), pylonPaint)
        ..drawLine(Offset(pylonBaseX + hw0, y0), Offset(pylonBaseX - hw1, y1), pylonPaint)
        ..drawLine(Offset(pylonBaseX - hw1, y1), Offset(pylonBaseX + hw1, y1), pylonPaint);
    }
    // Cross-arms
    for (final armY in const [-58.0, -45.0]) {
      final armHalf = armY < -50 ? 13.0 : 16.0;
      canvas
        ..drawLine(
          Offset(pylonBaseX - armHalf, armY),
          Offset(pylonBaseX + armHalf, armY),
          pylonPaint..strokeWidth = 1.6,
        )
        ..drawLine(
          Offset(pylonBaseX - armHalf + 1, armY),
          Offset(pylonBaseX - armHalf + 1, armY + 4),
          Paint()
            ..color = const Color(0xFF0EA5E9)
            ..strokeWidth = 1.6,
        )
        ..drawLine(
          Offset(pylonBaseX + armHalf - 1, armY),
          Offset(pylonBaseX + armHalf - 1, armY + 4),
          Paint()
            ..color = const Color(0xFF0EA5E9)
            ..strokeWidth = 1.6,
        );
    }

    // Overhead Grid Power Lines (USS bushings -> Pylon -> Off-screen grid)
    final wirePaint = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95;

    final jumper1 = Path()
      ..moveTo(-4, -35.5)
      ..quadraticBezierTo(6, -34, pylonBaseX - 12, -54);
    final jumper2 = Path()
      ..moveTo(8, -35.5)
      ..quadraticBezierTo(18, -32, pylonBaseX - 15, -41);
    final outgoing1 = Path()
      ..moveTo(pylonBaseX + 12, -54)
      ..quadraticBezierTo(pylonBaseX + 55, -42, 160, -58);
    final outgoing2 = Path()
      ..moveTo(pylonBaseX + 15, -41)
      ..quadraticBezierTo(pylonBaseX + 58, -28, 160, -44);

    canvas
      ..drawPath(jumper1, wirePaint)
      ..drawPath(jumper2, wirePaint)
      ..drawPath(outgoing1, wirePaint)
      ..drawPath(outgoing2, wirePaint)
      ..restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GroundVillageAndTreesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Deep foreground ground earth band at the very bottom
    final floorPath = Path()
      ..moveTo(0, h * 0.56)
      ..quadraticBezierTo(w * 0.30, h * 0.48, w * 0.56, h * 0.58)
      ..quadraticBezierTo(w * 0.82, h * 0.66, w, h * 0.52)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      floorPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF059669),
            Color(0xFF047857),
            Color(0xFF065F46),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.45, w, h * 0.55)),
    );

    final unitScale = (w / 400.0).clamp(0.78, 1.35);

    // Left cluster of realistic layered trees behind & beside the jhopdi
    _drawRealisticTree(
      canvas,
      base: Offset(w * 0.08, h * 0.72),
      scale: 0.96 * unitScale,
    );
    _drawRealisticTree(
      canvas,
      base: Offset(w * 0.31, h * 0.70),
      scale: 0.74 * unitScale,
    );

    // Human Jhopdi (Rural Thatch-Roof Mud Cottage) in lower-left foreground
    _drawHumanJhopdi(
      canvas,
      base: Offset(w * 0.19, h * 0.80),
      scale: 1.02 * unitScale,
    );

    // Right foreground realistic trees balancing the ground scene
    _drawRealisticTree(
      canvas,
      base: Offset(w * 0.73, h * 0.82),
      scale: 0.78 * unitScale,
    );
    _drawRealisticTree(
      canvas,
      base: Offset(w * 0.90, h * 0.76),
      scale: 1.04 * unitScale,
    );

    // Foreground bushes & wild grass tufts along the bottom edge
    _drawBush(canvas, Offset(w * 0.04, h * 0.88), 1.0 * unitScale);
    _drawBush(canvas, Offset(w * 0.36, h * 0.87), 0.85 * unitScale);
    _drawBush(canvas, Offset(w * 0.56, h * 0.90), 0.78 * unitScale);
    _drawBush(canvas, Offset(w * 0.83, h * 0.90), 0.95 * unitScale);
    _drawGrassTufts(canvas, size, unitScale);
  }

  void _drawRealisticTree(
    Canvas canvas, {
    required Offset base,
    required double scale,
  }) {
    // Tapered trunk with root flare & shadow
    final trunkPath = Path()
      ..moveTo(-5.5, 2)
      ..quadraticBezierTo(-3.2, -10, -2.8, -28)
      ..lineTo(2.8, -28)
      ..quadraticBezierTo(3.2, -10, 6.0, 2)
      ..close();

    canvas
      ..save()
      ..translate(base.dx, base.dy)
      ..scale(scale)
      ..drawOval(
        Rect.fromCenter(center: const Offset(-6, 2), width: 46, height: 10),
        Paint()..color = const Color(0xFF022C22).withValues(alpha: 0.28),
      )
      ..drawPath(
        trunkPath,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF4E342E), Color(0xFF6D4C41), Color(0xFF3E2723)],
          ).createShader(const Rect.fromLTWH(-6, -28, 12, 30)),
      );

    // Main Y branches reaching into the canopy
    final branchPaint = Paint()
      ..color = const Color(0xFF4E342E)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(0, -20), const Offset(-10, -33), branchPaint)
      ..drawLine(const Offset(0, -22), const Offset(11, -34), branchPaint)
      ..drawLine(const Offset(0, -26), const Offset(1, -39), branchPaint);

    // Layer 1: Deep Shadow Foliage Base
    final shadowLeaf = Paint()..color = const Color(0xFF064E3B);
    canvas
      ..drawCircle(const Offset(-14, -36), 13, shadowLeaf)
      ..drawCircle(const Offset(13, -35), 13, shadowLeaf)
      ..drawCircle(const Offset(0, -45), 16, shadowLeaf)
      ..drawCircle(const Offset(-2, -33), 14, shadowLeaf);

    // Layer 2: Rich Mid-Green Leaf Clusters
    final midLeaf = Paint()..color = const Color(0xFF15803D);
    canvas
      ..drawCircle(const Offset(-11, -39), 11.5, midLeaf)
      ..drawCircle(const Offset(11, -39), 11.5, midLeaf)
      ..drawCircle(const Offset(0, -49), 13.5, midLeaf)
      ..drawCircle(const Offset(-4, -36), 11, midLeaf)
      ..drawCircle(const Offset(6, -37), 10.5, midLeaf);

    // Layer 3: Sunlit Upper-Right Foliage Highlights
    final brightLeaf = Paint()..color = const Color(0xFF22C55E);
    final highlightLeaf = Paint()..color = const Color(0xFF4ADE80);
    canvas
      ..drawCircle(const Offset(3, -52), 9.5, brightLeaf)
      ..drawCircle(const Offset(12, -42), 8.0, brightLeaf)
      ..drawCircle(const Offset(-9, -43), 7.5, brightLeaf)
      ..drawCircle(const Offset(5, -55), 5.8, highlightLeaf)
      ..drawCircle(const Offset(14, -44), 4.8, highlightLeaf)
      ..restore();
  }

  void _drawHumanJhopdi(
    Canvas canvas, {
    required Offset base,
    required double scale,
  }) {
    // Right shaded side mud wall (3D perspective)
    final sideWall = Path()
      ..moveTo(10, -28)
      ..lineTo(28, -25)
      ..lineTo(28, -3)
      ..lineTo(10, -3)
      ..close();

    // Arched wooden doorway
    final doorRect = RRect.fromRectAndCorners(
      const Rect.fromLTWH(-16, -21, 13, 18),
      topLeft: const Radius.circular(6.5),
      topRight: const Radius.circular(6.5),
    );

    canvas
      ..save()
      ..translate(base.dx, base.dy)
      ..scale(scale)
      ..drawOval(
        Rect.fromCenter(center: const Offset(-2, 3), width: 76, height: 14),
        Paint()..color = const Color(0xFF022C22).withValues(alpha: 0.30),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-34, -4, 68, 7),
          const Radius.circular(2.5),
        ),
        Paint()..color = const Color(0xFFA1887F),
      )
      ..drawRect(
        const Rect.fromLTWH(-28, -28, 38, 25),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF3E5D0), Color(0xFFE0C8A8)],
          ).createShader(const Rect.fromLTWH(-28, -28, 38, 25)),
      )
      ..drawPath(sideWall, Paint()..color = const Color(0xFFC4A47C))
      ..drawRRect(doorRect, Paint()..color = const Color(0xFF451A03))
      ..drawRRect(
        RRect.fromRectAndCorners(
          const Rect.fromLTWH(-14, -19, 9, 16),
          topLeft: const Radius.circular(4.5),
          topRight: const Radius.circular(4.5),
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF59E0B), Color(0xFF78350F)],
          ).createShader(const Rect.fromLTWH(-14, -19, 9, 16)),
      )
      ..drawRect(
        const Rect.fromLTWH(15, -20, 7.5, 7.5),
        Paint()..color = const Color(0xFF5D4037),
      )
      ..drawRect(
        const Rect.fromLTWH(16.5, -18.5, 4.5, 4.5),
        Paint()..color = const Color(0xFFFDE68A).withValues(alpha: 0.75),
      );

    // Bamboo veranda posts supporting overhanging thatch roof
    final postPaint = Paint()
      ..color = const Color(0xFF78350F)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(-28, -28), const Offset(-28, -3), postPaint)
      ..drawLine(const Offset(10, -28), const Offset(10, -3), postPaint)
      // Terracotta water pot (matka) beside the doorstep
      ..drawCircle(
        const Offset(-22, -6.5),
        3.5,
        Paint()..color = const Color(0xFFB45309),
      )
      ..drawRect(
        const Rect.fromLTWH(-23.5, -10.5, 3, 1.8),
        Paint()..color = const Color(0xFF92400E),
      );

    // Deep shadow under thatched roof eaves
    final eaveShadow = Path()
      ..moveTo(-36, -24)
      ..lineTo(12, -24)
      ..lineTo(33, -21)
      ..lineTo(29, -26)
      ..lineTo(-32, -28)
      ..close();
    canvas.drawPath(eaveShadow, Paint()..color = const Color(0xFF78350F));

    // Sloped Thatched Straw Roof (Gable + Side Hip)
    final roofMain = Path()
      ..moveTo(-37, -25)
      ..quadraticBezierTo(-24, -44, -8, -50)
      ..lineTo(14, -50)
      ..quadraticBezierTo(26, -38, 34, -22)
      ..lineTo(12, -25)
      ..close();

    canvas.drawPath(
      roofMain,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF59E0B),
            Color(0xFFD97706),
            Color(0xFFB45309),
          ],
        ).createShader(const Rect.fromLTWH(-37, -50, 71, 28)),
    );

    // Layered straw thatch texture lines
    final strawPaint = Paint()
      ..color = const Color(0xFF92400E).withValues(alpha: 0.42)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    for (var sx = -30.0; sx <= 24.0; sx += 5.5) {
      canvas.drawLine(
        Offset(sx + 4, -44),
        Offset(sx, -26),
        strawPaint,
      );
    }

    // Bamboo roof ridge cap
    canvas.drawLine(
      const Offset(-9, -50),
      const Offset(15, -50),
      Paint()
        ..color = const Color(0xFF78350F)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    // Rustic wooden fence beside the jhopdi
    final fencePaint = Paint()
      ..color = const Color(0xFF78350F)
      ..strokeWidth = 1.6;
    for (var fx = 32.0; fx <= 48.0; fx += 5.5) {
      canvas.drawLine(Offset(fx, -10), Offset(fx, -1), fencePaint);
    }
    canvas
      ..drawLine(const Offset(30, -8), const Offset(50, -8), fencePaint)
      ..drawLine(const Offset(30, -4), const Offset(50, -4), fencePaint)
      ..restore();
  }

  void _drawBush(Canvas canvas, Offset center, double scale) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale);
    final dark = Paint()..color = const Color(0xFF065F46);
    final mid = Paint()..color = const Color(0xFF15803D);
    final light = Paint()..color = const Color(0xFF22C55E);
    canvas
      ..drawCircle(const Offset(-7, 0), 6.5, dark)
      ..drawCircle(const Offset(7, 1), 6.0, dark)
      ..drawCircle(const Offset(0, -3), 7.5, mid)
      ..drawCircle(const Offset(3, -5), 4.2, light)
      ..restore();
  }

  void _drawGrassTufts(Canvas canvas, Size size, double scale) {
    final tuftPaint = Paint()
      ..color = const Color(0xFF4ADE80).withValues(alpha: 0.65)
      ..strokeWidth = 1.4 * scale
      ..strokeCap = StrokeCap.round;

    final spots = <double>[0.12, 0.28, 0.44, 0.63, 0.77, 0.94];
    for (final fx in spots) {
      final gx = size.width * fx;
      final gy = size.height * 0.93;
      canvas
        ..drawLine(Offset(gx, gy), Offset(gx - 3 * scale, gy - 7 * scale), tuftPaint)
        ..drawLine(Offset(gx, gy), Offset(gx, gy - 9 * scale), tuftPaint)
        ..drawLine(Offset(gx, gy), Offset(gx + 3 * scale, gy - 6 * scale), tuftPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ModernTowerPainter extends CustomPainter {
  final bool detailed;

  _ModernTowerPainter({required this.detailed});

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

    if (detailed) {
      // Subtle section seam rings along tower height
      final seamPaint = Paint()
        ..color = const Color(0xFF64748B).withValues(alpha: 0.32)
        ..strokeWidth = 0.8;
      for (final ratio in const [0.34, 0.66]) {
        final y = h * ratio;
        final halfInset = (1 - ratio) * (w * 0.30);
        canvas.drawLine(
          Offset(halfInset, y),
          Offset(w - halfInset, y),
          seamPaint,
        );
      }

      // Base access door & small service platform
      final doorW = math.max(3.2, w * 0.32);
      final doorH = math.max(6.0, h * 0.058);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH((w - doorW) / 2, h - doorH - 1, doorW, doorH),
          topLeft: const Radius.circular(1.5),
          topRight: const Radius.circular(1.5),
        ),
        Paint()..color = const Color(0xFF475569),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ModernTowerPainter oldDelegate) =>
      oldDelegate.detailed != detailed;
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
