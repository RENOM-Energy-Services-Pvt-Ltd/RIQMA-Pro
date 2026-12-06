import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../utils/audit_storage_path_helper.dart';

/// Handles safe Firebase Storage cleanup when previously uploaded URLs are
/// replaced or removed (e.g. OMS site team rework closure photo edits).
class StorageCleanupService {
  StorageCleanupService({FirebaseStorage? storage}) : _storage = storage;

  final FirebaseStorage? _storage;

  FirebaseStorage get _effectiveStorage => _storage ?? FirebaseStorage.instance;

  Future<bool> deleteStorageUrlSafely(String? urlOrPath) async {
    final raw = (urlOrPath ?? '').trim();
    final extracted = AuditStoragePathHelper.extractStoragePathFromUrl(raw);
    if (extracted == null || extracted.isEmpty) {
      return false;
    }

    try {
      final Reference ref;
      if (raw.startsWith('http://') ||
          raw.startsWith('https://') ||
          raw.startsWith('gs://')) {
        ref = _effectiveStorage.refFromURL(raw);
      } else {
        ref = _effectiveStorage.ref().child(extracted);
      }
      await ref.delete();
      return true;
    } on FirebaseException catch (e) {
      if (e.code == 'object-not-found' || e.code == 'not-found') {
        return true;
      }
      debugPrint('StorageCleanupService delete warning ($extracted): ${e.code}');
      return false;
    } catch (e) {
      debugPrint('StorageCleanupService delete warning ($extracted): $e');
      return false;
    }
  }

  Future<int> deleteRemovedUrls({
    required Iterable<String> previousUrls,
    required Iterable<String> survivingUrls,
  }) async {
    final surviving = survivingUrls
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final toDelete = previousUrls
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !surviving.contains(e))
        .toSet();

    var deletedCount = 0;
    for (final url in toDelete) {
      final ok = await deleteStorageUrlSafely(url);
      if (ok) deletedCount++;
    }
    return deletedCount;
  }
}
