import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/services/photo_processing_service.dart';

void main() {
  group('PhotoProcessingService.formatWatermarkText', () {
    test('formats timestamp and GPS coordinates to 6 decimal places', () {
      final timestamp = DateTime(2026, 12, 6, 11, 35, 12);
      final text = PhotoProcessingService.formatWatermarkText(
        timestamp: timestamp,
        latitude: 23.0225054,
        longitude: 72.5713621,
      );

      expect(
        text,
        '06 Dec 2026, 11:35:12 AM\nLat: 23.022505, Lng: 72.571362',
      );
    });

    test('falls back to GPS: Unavailable when coordinates are missing', () {
      final timestamp = DateTime(2026, 12, 6, 18, 5, 3);
      final text = PhotoProcessingService.formatWatermarkText(
        timestamp: timestamp,
      );

      expect(
        text,
        '06 Dec 2026, 06:05:03 PM\nGPS: Unavailable',
      );
    });
  });
}
