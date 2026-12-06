import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../providers/app_settings_provider.dart';
import '../screens/custom_camera_screen.dart';
import 'photo_processing_service.dart';

/// Unified photo acquisition service that routes camera captures to [CustomCameraScreen]
/// and handles optional gallery import with compression.
class PhotoCaptureService {
  /// Captures a photo using the custom camera (or imports from gallery when enabled).
  /// Returns the saved local path (or web blob URL), or null if cancelled.
  static Future<String?> captureOrPickPhoto(
    BuildContext context, {
    required String filePrefix,
  }) async {
    final allowGallery = Provider.of<AppSettingsProvider>(context, listen: false).allowGalleryImport;

    if (kIsWeb) {
      ImageSource? source = ImageSource.camera;
      if (allowGallery) {
        source = await _selectPhotoSource(context);
      }
      if (source == null) return null;
      final picker = ImagePicker();
      final image = await picker.pickImage(source: source);
      return image?.path;
    }

    var source = ImageSource.camera;
    if (allowGallery) {
      final selected = await _selectPhotoSource(context);
      if (selected == null) return null;
      source = selected;
    }

    if (!context.mounted) return null;

    if (source == ImageSource.camera) {
      return Navigator.of(context).push<String?>(
        MaterialPageRoute<String?>(
          builder: (_) => CustomCameraScreen(filePrefix: filePrefix),
        ),
      );
    }

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return null;

    return PhotoProcessingService.compressGalleryPhoto(
      sourcePath: picked.path,
      filePrefix: filePrefix,
    );
  }

  static Future<ImageSource?> _selectPhotoSource(BuildContext ctx) async {
    return showModalBottomSheet<ImageSource>(
      context: ctx,
      backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Wrap(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
                child: Text(
                  'Select Photo Source',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(sheetCtx).colorScheme.onSurface,
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Color(0xFF1A237E)),
                title: const Text('Take Photo (Camera)', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: Color(0xFF00897B)),
                title: const Text('Import from Gallery', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
