import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Offline-first local draft model for an engineer's NC closure in progress.
class OmsClosureDraft {
  final String compositeId;
  final String closureRemark;
  final String rootCause;
  final bool isMaterialRelated;
  final String piStatus;
  final String piNumber;
  final List<String> photoPaths;
  final DateTime updatedAt;

  const OmsClosureDraft({
    required this.compositeId,
    required this.closureRemark,
    required this.rootCause,
    required this.isMaterialRelated,
    required this.piStatus,
    required this.piNumber,
    required this.photoPaths,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'compositeId': compositeId,
        'closureRemark': closureRemark,
        'rootCause': rootCause,
        'isMaterialRelated': isMaterialRelated,
        'piStatus': piStatus,
        'piNumber': piNumber,
        'photoPaths': photoPaths,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory OmsClosureDraft.fromJson(Map<String, dynamic> json) {
    final rawPhotos = json['photoPaths'];
    final photos = <String>[];
    if (rawPhotos is Iterable) {
      for (final p in rawPhotos) {
        final s = p?.toString().trim() ?? '';
        if (s.isNotEmpty) photos.add(s);
      }
    }
    return OmsClosureDraft(
      compositeId: json['compositeId']?.toString() ?? '',
      closureRemark: json['closureRemark']?.toString() ?? '',
      rootCause: json['rootCause']?.toString() ?? '',
      isMaterialRelated: json['isMaterialRelated'] == true,
      piStatus: json['piStatus']?.toString() ?? '',
      piNumber: json['piNumber']?.toString() ?? '',
      photoPaths: photos,
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
              DateTime.now(),
    );
  }
}

/// Manages local offline drafts for NC closure items using SharedPreferences.
class OmsClosureDraftManager {
  OmsClosureDraftManager._();
  static final OmsClosureDraftManager instance = OmsClosureDraftManager._();

  static const String _prefPrefix = 'oms_nc_draft_';

  Future<OmsClosureDraft?> loadDraft(String compositeId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefPrefix$compositeId');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return OmsClosureDraft.fromJson(decoded);
      }
      if (decoded is Map) {
        return OmsClosureDraft.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveDraft(OmsClosureDraft draft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefPrefix${draft.compositeId}',
        jsonEncode(draft.toJson()),
      );
    } catch (_) {}
  }

  Future<void> clearDraft(String compositeId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_prefPrefix$compositeId');
    } catch (_) {}
  }
}
