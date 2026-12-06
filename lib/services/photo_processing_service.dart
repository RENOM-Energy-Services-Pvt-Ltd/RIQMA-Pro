import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Processes captured and imported audit photos with lightweight compression
/// and bottom-right timestamp + GPS geocoordinate watermarking.
class PhotoProcessingService {
  static const int _maxDimension = 1280;
  static const int _primaryQuality = 72;
  static const int _secondaryQuality = 58;
  static const int _maxTargetBytes = 220 * 1024;

  /// Formats the two-line watermark string with timestamp and optional GPS coordinates.
  static String formatWatermarkText({
    required DateTime timestamp,
    double? latitude,
    double? longitude,
  }) {
    final formattedTime = DateFormat('dd MMM yyyy, hh:mm:ss a').format(timestamp);
    final coordsLine = (latitude != null && longitude != null)
        ? 'Lat: ${latitude.toStringAsFixed(6)}, Lng: ${longitude.toStringAsFixed(6)}'
        : 'GPS: Unavailable';
    return '$formattedTime\n$coordsLine';
  }

  /// Fixes orientation, stamps timestamp + geocoordinates at the bottom-right corner,
  /// compresses to lightweight JPEG, saves to app documents, and removes the temp raw file.
  static Future<String> processCapturedPhoto({
    required String rawImagePath,
    required String filePrefix,
    required DateTime timestamp,
    double? latitude,
    double? longitude,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final safePrefix = filePrefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName = '${safePrefix}_${timestamp.millisecondsSinceEpoch}.jpg';
    final targetPath = p.join(appDir.path, fileName);

    try {
      // Step A: Native orientation correction & resize to keep processing fast and memory low.
      final orientedBytes = await FlutterImageCompress.compressWithFile(
            rawImagePath,
            minWidth: _maxDimension,
            minHeight: _maxDimension,
            quality: 90,
            autoCorrectionAngle: true,
          ) ??
          await File(rawImagePath).readAsBytes();

      // Step B: Stamp watermark on bottom-right corner.
      ui.Codec? codec;
      ui.Image? originalImage;
      ui.Image? stampedImage;
      try {
        codec = await ui.instantiateImageCodec(orientedBytes);
        final frame = await codec.getNextFrame();
        originalImage = frame.image;

        final imgWidth = originalImage.width;
        final imgHeight = originalImage.height;

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..drawImage(originalImage, Offset.zero, Paint());

        final fontSize = (imgWidth * 0.022).clamp(14.0, 28.0);
        final paddingH = fontSize * 0.6;
        final paddingV = fontSize * 0.42;
        final margin = (imgWidth * 0.02).clamp(10.0, 28.0);

        final watermarkText = formatWatermarkText(
          timestamp: timestamp,
          latitude: latitude,
          longitude: longitude,
        );

        final textPainter = TextPainter(
          text: TextSpan(
            text: watermarkText,
            style: TextStyle(
              color: Colors.white,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.35,
              shadows: const [
                Shadow(
                  color: Colors.black87,
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
          textAlign: TextAlign.right,
          textDirection: ui.TextDirection.ltr,
        );

        final maxTextWidth = (imgWidth - margin * 2 - paddingH * 2).clamp(80.0, imgWidth.toDouble());
        textPainter.layout(maxWidth: maxTextWidth);

        final boxWidth = textPainter.width + paddingH * 2;
        final boxHeight = textPainter.height + paddingV * 2;
        final boxLeft = (imgWidth - margin - boxWidth).clamp(0.0, imgWidth.toDouble());
        final boxTop = (imgHeight - margin - boxHeight).clamp(0.0, imgHeight.toDouble());

        final badgeRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(boxLeft, boxTop, boxWidth, boxHeight),
          Radius.circular(fontSize * 0.45),
        );

        final bgPaint = Paint()
          ..color = Colors.black.withValues(alpha: 0.62)
          ..style = PaintingStyle.fill;
        final borderPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (fontSize * 0.07).clamp(1.0, 2.0);

        canvas
          ..drawRRect(badgeRect, bgPaint)
          ..drawRRect(badgeRect, borderPaint);

        textPainter.paint(canvas, Offset(boxLeft + paddingH, boxTop + paddingV));

        final picture = recorder.endRecording();
        stampedImage = await picture.toImage(imgWidth, imgHeight);
        final byteData = await stampedImage.toByteData(format: ui.ImageByteFormat.png);

        if (byteData == null) {
          throw StateError('Failed to encode stamped image bytes');
        }

        final pngBytes = byteData.buffer.asUint8List();

        // Step C: Lightweight JPEG compression with adaptive size guard.
        var jpegBytes = await FlutterImageCompress.compressWithList(
          pngBytes,
          minWidth: imgWidth,
          minHeight: imgHeight,
          quality: _primaryQuality,
          format: CompressFormat.jpeg,
        );

        if (jpegBytes.length > _maxTargetBytes) {
          jpegBytes = await FlutterImageCompress.compressWithList(
            pngBytes,
            minWidth: imgWidth,
            minHeight: imgHeight,
            quality: _secondaryQuality,
            format: CompressFormat.jpeg,
          );
        }

        await File(targetPath).writeAsBytes(jpegBytes, flush: true);
        await _deleteTempFile(rawImagePath, targetPath);
        return targetPath;
      } finally {
        stampedImage?.dispose();
        originalImage?.dispose();
        codec?.dispose();
      }
    } catch (e) {
      debugPrint('⚠️ Watermark processing failed, falling back to compressed copy: $e');
      try {
        final fallback = await FlutterImageCompress.compressAndGetFile(
          rawImagePath,
          targetPath,
          minWidth: _maxDimension,
          minHeight: _maxDimension,
          quality: _primaryQuality,
        );
        if (fallback != null && await File(fallback.path).exists()) {
          await _deleteTempFile(rawImagePath, fallback.path);
          return fallback.path;
        }
      } catch (compressErr) {
        debugPrint('⚠️ Fallback compression failed: $compressErr');
      }

      try {
        final rawFile = File(rawImagePath);
        if (await rawFile.exists()) {
          final copied = await rawFile.copy(targetPath);
          await _deleteTempFile(rawImagePath, copied.path);
          return copied.path;
        }
      } catch (copyErr) {
        debugPrint('⚠️ Raw copy fallback failed: $copyErr');
      }
      return rawImagePath;
    }
  }

  /// Compresses a gallery-imported photo without adding a fake live timestamp/GPS stamp.
  static Future<String> compressGalleryPhoto({
    required String sourcePath,
    required String filePrefix,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final safePrefix = filePrefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName = '${safePrefix}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final targetPath = p.join(appDir.path, fileName);

    try {
      var compressedBytes = await FlutterImageCompress.compressWithFile(
        sourcePath,
        minWidth: _maxDimension,
        minHeight: _maxDimension,
        quality: _primaryQuality,
        autoCorrectionAngle: true,
        format: CompressFormat.jpeg,
      );

      if (compressedBytes != null && compressedBytes.length > _maxTargetBytes) {
        final smallerBytes = await FlutterImageCompress.compressWithFile(
          sourcePath,
          minWidth: _maxDimension,
          minHeight: _maxDimension,
          quality: _secondaryQuality,
          autoCorrectionAngle: true,
          format: CompressFormat.jpeg,
        );
        if (smallerBytes != null) {
          compressedBytes = smallerBytes;
        }
      }

      if (compressedBytes != null && compressedBytes.isNotEmpty) {
        await File(targetPath).writeAsBytes(compressedBytes, flush: true);
        return targetPath;
      }
    } catch (e) {
      debugPrint('⚠️ Gallery compression error: $e');
    }

    try {
      final original = File(sourcePath);
      if (await original.exists()) {
        final copied = await original.copy(targetPath);
        return copied.path;
      }
    } catch (e) {
      debugPrint('⚠️ Gallery copy fallback failed: $e');
    }
    return sourcePath;
  }

  static Future<void> _deleteTempFile(String rawPath, String targetPath) async {
    if (rawPath == targetPath) return;
    try {
      final rawFile = File(rawPath);
      if (await rawFile.exists()) {
        await rawFile.delete();
      }
    } catch (e) {
      debugPrint('⚠️ Temp file cleanup skipped: $e');
    }
  }
}
