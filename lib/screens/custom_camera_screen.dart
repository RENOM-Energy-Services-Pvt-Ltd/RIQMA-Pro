import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';

import '../services/photo_processing_service.dart';
import '../widgets/renom_loading_indicator.dart';

/// Lightweight custom camera screen with zoom, flash toggle, continuous/tap autofocus,
/// compressed capture, and bottom-right timestamp + GPS watermark stamping.
class CustomCameraScreen extends StatefulWidget {
  final String filePrefix;

  const CustomCameraScreen({
    required this.filePrefix,
    super.key,
  });

  @override
  State<CustomCameraScreen> createState() => _CustomCameraScreenState();
}

class _CustomCameraScreenState extends State<CustomCameraScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  bool _isInitializing = true;
  bool _isCapturing = false;
  bool _isDisposed = false;
  String? _errorMessage;

  FlashMode _flashMode = FlashMode.off;
  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;
  double _baseZoom = 1.0;

  Offset? _focusPointNormalized;
  Offset? _focusPointScreen;
  Timer? _focusIndicatorTimer;

  Position? _position;
  String _gpsStatusLabel = 'Locating GPS...';
  Future<Position?>? _locationFuture;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
      }
    });
    _initLocation();
    unawaited(_initCamera());
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _focusIndicatorTimer?.cancel();
    _clockTimer?.cancel();
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (controller != null && controller.value.isInitialized) {
        _controller = null;
        unawaited(controller.dispose());
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_controller == null && !_isInitializing && !_isDisposed) {
        unawaited(_initCamera());
      }
    }
  }

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        await controller.dispose();
      } catch (e) {
        debugPrint('Camera dispose error: $e');
      }
    }
  }

  Future<void> _initCamera() async {
    if (_isDisposed) return;
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    await _disposeController();

    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _errorMessage = 'No camera was detected on this device.';
          });
        }
        return;
      }

      final backCamera = _cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );

      CameraController? createdController;
      try {
        createdController = CameraController(
          backCamera,
          ResolutionPreset.veryHigh,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.jpeg,
        );
        await createdController.initialize();
      } catch (e) {
        debugPrint('veryHigh preset init failed ($e), falling back to high');
        await createdController?.dispose();
        createdController = CameraController(
          backCamera,
          ResolutionPreset.high,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.jpeg,
        );
        await createdController.initialize();
      }

      if (_isDisposed) {
        await createdController.dispose();
        return;
      }

      try {
        await createdController.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        await createdController.setExposureMode(ExposureMode.auto);
      } catch (_) {}
      try {
        await createdController.setFlashMode(_flashMode);
      } catch (_) {
        _flashMode = FlashMode.off;
      }

      var minZ = 1.0;
      var maxZ = 1.0;
      try {
        minZ = await createdController.getMinZoomLevel();
        maxZ = math.min(await createdController.getMaxZoomLevel(), 8.0);
      } catch (_) {}
      if (maxZ < minZ) {
        maxZ = minZ;
      }

      if (mounted) {
        setState(() {
          _controller = createdController;
          _minZoom = minZ;
          _maxZoom = maxZ;
          _currentZoom = _currentZoom.clamp(minZ, maxZ);
          _isInitializing = false;
        });
      }
    } on CameraException catch (e) {
      debugPrint('CameraException: ${e.code} - ${e.description}');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMessage = e.code == 'CameraAccessDenied' || e.code == 'CameraAccessDeniedWithoutPrompt'
              ? 'Camera permission is denied. Please allow camera access in settings.'
              : (e.description ?? 'Unable to open camera.');
        });
      }
    } catch (e) {
      debugPrint('Camera init error: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Unable to start camera: $e';
        });
      }
    }
  }

  void _initLocation() {
    _locationFuture = _fetchLocationSilently();
  }

  Future<Position?> _fetchLocationSilently() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) setState(() => _gpsStatusLabel = 'GPS: Location Off');
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _gpsStatusLabel = 'GPS: Permission Denied');
        return null;
      }

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && mounted && _position == null) {
        setState(() {
          _position = lastKnown;
          _gpsStatusLabel =
              'Lat: ${lastKnown.latitude.toStringAsFixed(6)}, Lng: ${lastKnown.longitude.toStringAsFixed(6)}';
        });
      }

      final current = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );

      if (mounted) {
        setState(() {
          _position = current;
          _gpsStatusLabel =
              'Lat: ${current.latitude.toStringAsFixed(6)}, Lng: ${current.longitude.toStringAsFixed(6)}';
        });
      }
      return current;
    } catch (e) {
      debugPrint('GPS fetch error: $e');
      if (mounted && _position == null) {
        setState(() => _gpsStatusLabel = 'GPS: Unavailable');
      }
      return _position;
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final nextMode = _flashMode == FlashMode.off ? FlashMode.always : FlashMode.off;
    try {
      await controller.setFlashMode(nextMode);
      if (mounted) {
        setState(() => _flashMode = nextMode);
      }
    } catch (e) {
      debugPrint('Flash toggle error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Flash is not supported on this camera.'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    }
  }

  Future<void> _setZoom(double targetZoom) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final clamped = targetZoom.clamp(_minZoom, _maxZoom);
    if ((clamped - _currentZoom).abs() < 0.01) return;

    try {
      await controller.setZoomLevel(clamped);
      if (mounted) {
        setState(() => _currentZoom = clamped);
      }
    } catch (e) {
      debugPrint('Zoom error: $e');
    }
  }

  Future<void> _handleTapToFocus(TapUpDetails details, BoxConstraints constraints) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final width = constraints.maxWidth;
    final height = constraints.maxHeight;
    if (width <= 0 || height <= 0) return;

    final normalized = Offset(
      (details.localPosition.dx / width).clamp(0.0, 1.0),
      (details.localPosition.dy / height).clamp(0.0, 1.0),
    );

    _focusIndicatorTimer?.cancel();
    setState(() {
      _focusPointNormalized = normalized;
      _focusPointScreen = details.localPosition;
    });

    try {
      await controller.setFocusMode(FocusMode.auto);
    } catch (_) {}
    try {
      await controller.setFocusPoint(_focusPointNormalized);
    } catch (_) {}
    try {
      await controller.setExposurePoint(_focusPointNormalized);
    } catch (_) {}

    _focusIndicatorTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _focusPointScreen = null;
        });
      }
    });
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (_isCapturing || controller == null || !controller.value.isInitialized) return;

    setState(() => _isCapturing = true);

    try {
      var position = _position;
      if (position == null && _locationFuture != null) {
        try {
          position = await _locationFuture!.timeout(
            const Duration(milliseconds: 1200),
            onTimeout: () => _position,
          );
        } catch (_) {}
      }

      final captureTime = DateTime.now();
      final rawImage = await controller.takePicture();

      final savedPath = await PhotoProcessingService.processCapturedPhoto(
        rawImagePath: rawImage.path,
        filePrefix: widget.filePrefix,
        timestamp: captureTime,
        latitude: position?.latitude,
        longitude: position?.longitude,
      );

      if (!mounted) return;
      Navigator.of(context).pop(savedPath);
    } catch (e) {
      debugPrint('Capture error: $e');
      if (mounted) {
        setState(() => _isCapturing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to capture photo: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(child: _buildPreviewArea()),
            _buildBottomControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final flashOn = _flashMode != FlashMode.off;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.black,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: _isCapturing ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, color: Colors.white, size: 26),
            tooltip: 'Close Camera',
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${_currentZoom.toStringAsFixed(1)}x',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          InkWell(
            onTap: _isCapturing ? null : _toggleFlash,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: flashOn ? Colors.amber.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: flashOn ? Colors.amber : Colors.white24,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    flashOn ? Icons.flash_on : Icons.flash_off,
                    color: flashOn ? Colors.amber : Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    flashOn ? 'ON' : 'OFF',
                    style: TextStyle(
                      color: flashOn ? Colors.amber : Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewArea() {
    if (_isInitializing) {
      return const Center(
        child: RenomLoadingIndicator(
          size: 40,
          primaryColor: Colors.white,
          accentColor: Colors.white70,
        ),
      );
    }

    if (_errorMessage != null || _controller == null || !_controller!.value.isInitialized) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.camera_alt_outlined, color: Colors.white54, size: 52),
              const SizedBox(height: 12),
              Text(
                _errorMessage ?? 'Camera unavailable.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                    ),
                    child: const Text('Back'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _initCamera,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00897B),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;
    final formattedTime = DateFormat('dd MMM yyyy, hh:mm:ss a').format(_now);

    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _handleTapToFocus(details, constraints),
          onScaleStart: (_) {
            _baseZoom = _currentZoom;
          },
          onScaleUpdate: (details) {
            if (details.pointerCount < 2) return;
            unawaited(_setZoom(_baseZoom * details.scale));
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: CameraPreview(controller),
              ),
              if (_focusPointScreen != null)
                Positioned(
                  left: (_focusPointScreen!.dx - 30).clamp(0.0, math.max(0.0, constraints.maxWidth - 60)),
                  top: (_focusPointScreen!.dy - 30).clamp(0.0, math.max(0.0, constraints.maxHeight - 60)),
                  child: IgnorePointer(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.amberAccent, width: 2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 12,
                bottom: 12,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formattedTime,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _gpsStatusLabel,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBottomControls() {
    final hasZoomRange = _maxZoom > _minZoom + 0.05;
    final zoomSteps = <double>[1.0, 2.0, 3.0].where((z) => z >= _minZoom && z <= _maxZoom).toList();

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasZoomRange) ...[
            if (zoomSteps.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: zoomSteps.map((step) {
                  final isActive = (_currentZoom - step).abs() < 0.2;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: InkWell(
                      onTap: _isCapturing ? null : () => _setZoom(step),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isActive ? const Color(0xFF00897B) : Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '${step.toInt()}x',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            Row(
              children: [
                const Icon(Icons.zoom_out, color: Colors.white54, size: 18),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: const Color(0xFF00897B),
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    ),
                    child: Slider(
                      value: _currentZoom.clamp(_minZoom, _maxZoom),
                      min: _minZoom,
                      max: _maxZoom,
                      onChanged: _isCapturing ? null : (val) => unawaited(_setZoom(val)),
                    ),
                  ),
                ),
                const Icon(Icons.zoom_in, color: Colors.white54, size: 18),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Center(
            child: GestureDetector(
              onTap: (_isInitializing || _errorMessage != null || _isCapturing) ? null : _capturePhoto,
              child: Container(
                width: 74,
                height: 74,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3.5),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isCapturing ? Colors.grey.shade400 : Colors.white,
                  ),
                  child: _isCapturing
                      ? const Center(
                          child: SizedBox(
                            width: 26,
                            height: 26,
                            child: RenomLoadingIndicator(size: 26),
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
