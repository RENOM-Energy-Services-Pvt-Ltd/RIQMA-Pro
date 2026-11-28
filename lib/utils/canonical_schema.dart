import 'package:cloud_firestore/cloud_firestore.dart';

/// Canonical Firestore schema helper shared between RIQMA-Pro mobile and web.
class CanonicalSchema {
  CanonicalSchema._();

  static const String closureRemark = 'closure_remark';
  static const String closureDate = 'closure_date';
  static const String closurePhotos = 'closure_photos';
  static const String photos = 'photos';
  static const String severity = 'severity';
  static const String auditDate = 'audit_date';
  static const String checkpoint = 'checkpoint';
  static const String observation = 'observation';
  static const String rootCause = 'root_cause';
  static const String actionPlan = 'action_plan';
  static const String category = 'category';
  static const String subCategory = 'sub_category';
  static const String ncCategory = 'nc_category';
  static const String referenceName = 'reference_name';

  static String firstNonEmpty(Iterable<dynamic> values) {
    for (final v in values) {
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') continue;
      return s;
    }
    return '';
  }

  static List<String> _extractUrls(Map<String, dynamic> map, List<String> keys) {
    final out = <String>[];
    void add(dynamic val) {
      if (val == null) return;
      if (val is String) {
        final t = val.trim();
        if (t.isNotEmpty && !out.contains(t)) out.add(t);
      } else if (val is Iterable) {
        for (final item in val) {
          add(item);
        }
      }
    }

    for (final k in keys) {
      add(map[k]);
    }
    return out;
  }

  static List<String> readAuditPhotos(Map<String, dynamic> map) => _extractUrls(
        map,
        const [
          photos,
          'audit_photos',
          'evidence_photos',
          'photo_urls',
          'finding_photos',
          'images',
          'image_urls',
          'nc_photos',
          'photo',
          'photo_url',
          'evidence_photo_url',
        ],
      );

  static List<String> readClosurePhotos(Map<String, dynamic> map) =>
      _extractUrls(
        map,
        const [
          closurePhotos,
          'closure_photo',
          'closure_photo_url',
          'closure_photo_urls',
          'closing_photo',
          'closing_photos',
          'closure_evidence',
          'action_photo',
          'action_photos',
        ],
      );

  static String readClosureRemark(Map<String, dynamic> map) => firstNonEmpty([
        map[closureRemark],
        map['action_remark'],
        map['action_taken'],
        map['closure_remarks'],
        map['closing_remark'],
      ]);

  static String readCheckpoint(Map<String, dynamic> map) => firstNonEmpty([
        map[checkpoint],
        map['checkpoint_title'],
        map['task_name'],
        map['title'],
        map['question'],
        map['checkpoint_name'],
        map['task'],
      ]);

  static String readObservation(Map<String, dynamic> map) => firstNonEmpty([
        map[observation],
        map['problem_description'],
        map['finding'],
        map['description'],
        map['comment'],
        map['remarks'],
      ]);

  static String readSubCategory(Map<String, dynamic> map) => firstNonEmpty([
        map[subCategory],
        map['sub_category_name'],
        map['subCategory'],
        map['subcategory'],
        map[category],
        map['main_category_name'],
      ]);

  static String readSeverity(Map<String, dynamic> map) => firstNonEmpty([
        map[severity],
        map['sub_status'],
        map['nc_criticality'],
        map['level'],
      ]);

  static DateTime? parseDate(dynamic val) {
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is String) return DateTime.tryParse(val.trim());
    return null;
  }
}
