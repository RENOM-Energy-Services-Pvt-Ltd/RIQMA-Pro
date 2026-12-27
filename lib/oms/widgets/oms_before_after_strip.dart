import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../widgets/photo_viewer_dialog.dart';

/// Side-by-side Before (Audit Finding) and After (Closure Proof) visual comparison.
class OmsBeforeAfterStrip extends StatelessWidget {
  final List<String> beforePhotos;
  final List<String> afterPhotos;

  const OmsBeforeAfterStrip({
    required this.beforePhotos,
    required this.afterPhotos,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _buildColumn(
            context: context,
            title: 'Before (Finding)',
            photos: beforePhotos,
            accentColor: const Color(0xFFD32F2F),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildColumn(
            context: context,
            title: 'After (Proof)',
            photos: afterPhotos,
            accentColor: const Color(0xFF059669),
          ),
        ),
      ],
    );
  }

  Widget _buildColumn({
    required BuildContext context,
    required String title,
    required List<String> photos,
    required Color accentColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 6),
          if (photos.isEmpty)
            Container(
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isDark ? Colors.black26 : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.2),
                ),
              ),
              child: Text(
                'No photo',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
              ),
            )
          else
            SizedBox(
              height: 58,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final path = photos[idx];
                  return GestureDetector(
                    onTap: () => PhotoViewerDialog.show(
                      context,
                      photos: photos,
                      initialIndex: idx,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: (kIsWeb || path.startsWith('http'))
                          ? Image.network(
                              path,
                              width: 58,
                              height: 58,
                              fit: BoxFit.cover,
                              cacheWidth: 200,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, _, _) => Container(
                                width: 58,
                                height: 58,
                                color: Colors.grey.shade200,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                  color: Colors.grey,
                                ),
                              ),
                            )
                          : Image.file(
                              File(path),
                              width: 58,
                              height: 58,
                              fit: BoxFit.cover,
                              cacheWidth: 200,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, _, _) => Container(
                                width: 58,
                                height: 58,
                                color: Colors.grey.shade200,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
