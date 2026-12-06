import 'package:cloud_firestore/cloud_firestore.dart';

/// Builds canonical, human-readable Firebase Storage paths under a single root:
/// `Audit Images/<State>/<Site>/<Turbine>_<Month>_<Year>/NC Observation Images/...`
/// `Audit Images/<State>/<Site>/<Turbine>_<Month>_<Year>/NC Closure Images/...`
class AuditStoragePathHelper {
  AuditStoragePathHelper._();

  static const String rootFolder = 'Audit Images';
  static const String observationSubfolder = 'NC Observation Images';
  static const String closureSubfolder = 'NC Closure Images';

  static const List<String> monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static final RegExp _reservedPathChars = RegExp(r'[/\\:*?"<>|#\[\]]+');
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _nonTurbineFolderChars = RegExp(r'[^a-zA-Z0-9_-]+');
  static final RegExp _nonCodeChars = RegExp(r'[^A-Z0-9-]+');

  static bool _isPlaceholder(String lower) =>
      lower.isEmpty ||
      lower == 'null' ||
      lower == 'n/a' ||
      lower == 'na' ||
      lower == 'unknown' ||
      lower == 'unknown state' ||
      lower == 'unknown site' ||
      lower == 'unknown turbine' ||
      lower == 'loading...';

  /// Preserves Title Case and spaces (e.g. `Madhya Pradesh`, `Betul`) while
  /// stripping characters that would break Firebase Storage paths or URLs.
  static String sanitizeFolderSegment(
    String? raw, {
    required String fallback,
  }) {
    final trimmed = (raw ?? '').trim();
    if (_isPlaceholder(trimmed.toLowerCase())) {
      return fallback;
    }
    final cleaned = trimmed
        .replaceAll(_reservedPathChars, '-')
        .replaceAll(_whitespace, ' ')
        .replaceAll(RegExp(r'-{2,}'), '-')
        .replaceAll(RegExp(r'^[\s.\-]+|[\s.\-]+$'), '');
    if (_isPlaceholder(cleaned.toLowerCase())) {
      return fallback;
    }
    return cleaned;
  }

  /// Cleans turbine identifiers for `<Turbine>_<Month>_<Year>` folder segments.
  static String sanitizeTurbineForFolder(
    String? raw, {
    String fallback = 'Unknown_Turbine',
  }) {
    final trimmed = (raw ?? '').trim();
    if (_isPlaceholder(trimmed.toLowerCase())) {
      return fallback;
    }
    final cleaned = trimmed
        .replaceAll(_whitespace, '_')
        .replaceAll(_nonTurbineFolderChars, '_')
        .replaceAll(RegExp(r'_{2,}'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? fallback : cleaned;
  }

  /// Uppercase alphanumeric/hyphen code token for IDs (`BWFBT33`, `AUD-...`).
  static String sanitizeCodeToken(
    String? raw, {
    String fallback = 'UNK',
  }) {
    final cleaned = (raw ?? '')
        .trim()
        .toUpperCase()
        .replaceAll(_nonCodeChars, '')
        .replaceAll(RegExp(r'-{2,}'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? fallback : cleaned;
  }

  /// Returns `<FullMonth>_<YYYY>`, e.g. `March_2026`.
  static String formatMonthYear(DateTime auditDate) {
    final month = monthNames[auditDate.month - 1];
    return '${month}_${auditDate.year}';
  }

  /// Returns `<MM><YY>`, e.g. `0326` for March 2026.
  static String formatMmYy(DateTime auditDate) {
    final mm = auditDate.month.toString().padLeft(2, '0');
    final yy = (auditDate.year % 100).toString().padLeft(2, '0');
    return '$mm$yy';
  }

  /// Builds `Audit Images/<State>/<Site>/<Turbine>_<Month>_<Year>`.
  static String buildAuditBasePath({
    required String? stateName,
    required String? siteName,
    required String? turbineName,
    required DateTime auditDate,
  }) {
    final cleanState = sanitizeFolderSegment(
      stateName,
      fallback: 'Unknown State',
    );
    final cleanSite = sanitizeFolderSegment(
      siteName,
      fallback: 'Unknown Site',
    );
    final cleanTurbine = sanitizeTurbineForFolder(
      turbineName,
      fallback: 'Unknown_Turbine',
    );
    final monthYear = formatMonthYear(auditDate);
    return '$rootFolder/$cleanState/$cleanSite/${cleanTurbine}_$monthYear';
  }

  static String _normalizeBasePath(String basePath) {
    final trimmed = basePath.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.startsWith('$rootFolder/')) {
      return trimmed;
    }
    final fallbackMonth = formatMonthYear(DateTime.now());
    return '$rootFolder/Unknown State/Unknown Site/Unknown_Turbine_$fallbackMonth';
  }

  static String _fileToken({
    String? ncUniqueId,
    required String auditUniqueId,
    required String taskKey,
  }) {
    final cleanNc = (ncUniqueId ?? '').trim();
    if (cleanNc.isNotEmpty) {
      return sanitizeCodeToken(cleanNc, fallback: 'NC');
    }
    final cleanAudit = sanitizeCodeToken(auditUniqueId, fallback: 'AUD');
    final cleanTask = sanitizeTurbineForFolder(taskKey, fallback: 'task');
    return '${cleanAudit}_TASK_$cleanTask';
  }

  /// Builds `<basePath>/NC Observation Images/<id>_obs_<index>_<ts>.jpg`.
  static String buildObservationPhotoPath({
    required String basePath,
    String? ncUniqueId,
    required String auditUniqueId,
    required String taskKey,
    required int index,
    int? timestampMs,
  }) {
    final normBase = _normalizeBasePath(basePath);
    final token = _fileToken(
      ncUniqueId: ncUniqueId,
      auditUniqueId: auditUniqueId,
      taskKey: taskKey,
    );
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    return '$normBase/$observationSubfolder/${token}_obs_${index}_$ts.jpg';
  }

  /// Builds `<basePath>/NC Closure Images/<id>_<suffix>_<index>_<ts>.jpg`.
  static String buildClosurePhotoPath({
    required String basePath,
    String? ncUniqueId,
    required String auditUniqueId,
    required String taskKey,
    required int index,
    int? timestampMs,
    String suffix = 'closure',
  }) {
    final normBase = _normalizeBasePath(basePath);
    final token = _fileToken(
      ncUniqueId: ncUniqueId,
      auditUniqueId: auditUniqueId,
      taskKey: taskKey,
    );
    final cleanSuffix = sanitizeTurbineForFolder(suffix, fallback: 'closure');
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    return '$normBase/$closureSubfolder/${token}_${cleanSuffix}_${index}_$ts.jpg';
  }

  /// Extracts a bucket-relative object path from a Firebase download URL,
  /// `gs://` URI, or relative path. Returns `null` for non-Storage local paths.
  static String? extractStoragePathFromUrl(String? urlOrPath) {
    final raw = (urlOrPath ?? '').trim();
    if (raw.isEmpty) return null;

    if (raw.startsWith('gs://')) {
      final withoutScheme = raw.substring(5);
      final slash = withoutScheme.indexOf('/');
      if (slash < 0 || slash + 1 >= withoutScheme.length) return null;
      return withoutScheme.substring(slash + 1);
    }

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final uri = Uri.tryParse(raw);
      if (uri == null) return null;
      if (uri.host.contains('firebasestorage.googleapis.com')) {
        final oIndex = uri.pathSegments.indexOf('o');
        if (oIndex != -1 && oIndex + 1 < uri.pathSegments.length) {
          final encoded = uri.pathSegments.sublist(oIndex + 1).join('/');
          return Uri.decodeComponent(encoded);
        }
      }
      if (uri.host.contains('storage.googleapis.com') &&
          uri.pathSegments.length >= 2) {
        return uri.pathSegments.sublist(1).map(Uri.decodeComponent).join('/');
      }
      return null;
    }

    if (raw.startsWith('/') ||
        raw.startsWith('file://') ||
        raw.startsWith('blob:') ||
        RegExp(r'^[a-zA-Z]:\\').hasMatch(raw)) {
      return null;
    }

    return raw.replaceAll(RegExp(r'^/+'), '');
  }

  static bool isManagedAuditImagePath(String? urlOrPath) {
    final path = extractStoragePathFromUrl(urlOrPath);
    return path != null && path.startsWith('$rootFolder/');
  }

  /// Resolves the canonical state name from [currentStateName] or Firestore
  /// `sites -> state_ref -> states` lookup when empty/placeholder.
  static Future<String> resolveStateNameFromFirestore({
    required FirebaseFirestore firestore,
    String? currentStateName,
    String? siteId,
    DocumentReference? siteRef,
    String? siteName,
  }) async {
    final cleanCurrent = (currentStateName ?? '').trim();
    if (!_isPlaceholder(cleanCurrent.toLowerCase())) {
      return sanitizeFolderSegment(cleanCurrent, fallback: 'Unknown State');
    }

    try {
      Map<String, dynamic>? siteData;
      if (siteRef != null) {
        final snap = await siteRef.get();
        siteData = snap.data() as Map<String, dynamic>?;
      }
      if (siteData == null && siteId != null && siteId.trim().isNotEmpty) {
        final snap =
            await firestore.collection('sites').doc(siteId.trim()).get();
        siteData = snap.data();
      }
      if (siteData == null && siteName != null && siteName.trim().isNotEmpty) {
        final q = await firestore
            .collection('sites')
            .where('site_name', isEqualTo: siteName.trim())
            .limit(1)
            .get();
        if (q.docs.isNotEmpty) {
          siteData = q.docs.first.data();
        }
      }

      if (siteData != null) {
        final stateRef = siteData['state_ref'];
        if (stateRef is DocumentReference) {
          final stSnap = await stateRef.get();
          final stData = stSnap.data() as Map<String, dynamic>?;
          final fromRef = (stData?['state'] ??
                  stData?['state_name'] ??
                  stData?['name'] ??
                  '')
              .toString()
              .trim();
          if (!_isPlaceholder(fromRef.toLowerCase())) {
            return sanitizeFolderSegment(fromRef, fallback: 'Unknown State');
          }
        }
        final directState =
            (siteData['state'] ?? siteData['state_name'] ?? '')
                .toString()
                .trim();
        if (!_isPlaceholder(directState.toLowerCase())) {
          return sanitizeFolderSegment(directState, fallback: 'Unknown State');
        }
      }
    } catch (_) {
      // Offline / lookup fallback below.
    }

    return 'Unknown State';
  }
}
