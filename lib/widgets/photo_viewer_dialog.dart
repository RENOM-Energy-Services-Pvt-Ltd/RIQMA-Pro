import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Full-screen interactive photo viewer supporting swipe paging and pinch/double-tap zoom.
class PhotoViewerDialog extends StatefulWidget {
  final List<String> photos;
  final int initialIndex;

  const PhotoViewerDialog({
    required this.photos,
    this.initialIndex = 0,
    super.key,
  });

  /// Opens the full-screen viewer for a list of photos starting at [initialIndex].
  static Future<void> show(
    BuildContext context, {
    required List<String> photos,
    int initialIndex = 0,
  }) async {
    if (photos.isEmpty) return;
    final safeIndex = initialIndex.clamp(0, photos.length - 1);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => PhotoViewerDialog(
        photos: photos,
        initialIndex: safeIndex,
      ),
    );
  }

  /// Convenience helper to open a single photo in the full-screen viewer.
  static Future<void> showSingle(BuildContext context, String path) async {
    if (path.isEmpty) return;
    await show(context, photos: [path]);
  }

  @override
  State<PhotoViewerDialog> createState() => _PhotoViewerDialogState();
}

class _PhotoViewerDialogState extends State<PhotoViewerDialog> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.photos.length,
            onPageChanged: (index) {
              setState(() => _currentIndex = index);
            },
            itemBuilder: (context, index) {
              return _ZoomablePhotoPage(path: widget.photos[index]);
            },
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (widget.photos.length > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          '${_currentIndex + 1} / ${widget.photos.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.close, color: Colors.white, size: 24),
                        onPressed: () => Navigator.of(context).pop(),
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
  }
}

class _ZoomablePhotoPage extends StatefulWidget {
  final String path;

  const _ZoomablePhotoPage({required this.path});

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage> {
  final TransformationController _transformationController = TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final currentScale = _transformationController.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      _transformationController.value = Matrix4.identity();
      return;
    }

    final position = _doubleTapDetails?.localPosition ?? Offset.zero;
    const zoomScale = 2.5;
    _transformationController.value = Matrix4.identity()
      ..translateByDouble(-position.dx * (zoomScale - 1), -position.dy * (zoomScale - 1), 0.0, 1.0)
      ..scaleByDouble(zoomScale, zoomScale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final isRemote = kIsWeb || widget.path.startsWith('http');
    final imageWidget = isRemote
        ? Image.network(
            widget.path,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Icon(Icons.broken_image, color: Colors.white70, size: 48),
            ),
          )
        : Image.file(
            File(widget.path),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Icon(Icons.broken_image, color: Colors.white70, size: 48),
            ),
          );

    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapDetails = details,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformationController,
        panEnabled: true,
        minScale: 0.8,
        maxScale: 5.0,
        child: Center(child: imageWidget),
      ),
    );
  }
}
