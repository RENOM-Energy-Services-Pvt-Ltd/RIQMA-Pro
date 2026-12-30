import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../services/renom_auth_service.dart';
import '../../utils/canonical_schema.dart';

/// Role classification across RIQMA-Pro unified app.
enum OmsUserRole {
  siteEngineer,
  siteIncharge,
  auditor,
  manager,
}

extension OmsUserRoleX on OmsUserRole {
  String get key {
    switch (this) {
      case OmsUserRole.siteEngineer:
        return 'engineer';
      case OmsUserRole.siteIncharge:
        return 'incharge';
      case OmsUserRole.auditor:
        return 'auditor';
      case OmsUserRole.manager:
        return 'manager';
    }
  }

  String get defaultDisplayTitle {
    switch (this) {
      case OmsUserRole.siteEngineer:
        return 'Site Engineer (L1)';
      case OmsUserRole.siteIncharge:
        return 'Site Incharge (L2)';
      case OmsUserRole.auditor:
        return 'Quality Auditor';
      case OmsUserRole.manager:
        return 'Quality Manager';
    }
  }
}

/// Resolved user profile combining Firestore `users` document and `RenomAuthService`.
class OmsUserProfile {
  final String uid;
  final String name;
  final String email;
  final String employeeId;
  final OmsUserRole role;
  final String roleDisplay;
  final String teamType;
  final String assignedState;
  final String assignedStateId;
  final List<String> assignedSites;
  final List<String> assignedSiteIds;

  const OmsUserProfile({
    required this.uid,
    required this.name,
    required this.email,
    required this.employeeId,
    required this.role,
    required this.roleDisplay,
    required this.teamType,
    required this.assignedState,
    required this.assignedSites,
    this.assignedStateId = '',
    this.assignedSiteIds = const <String>[],
  });

  bool get isOmsUser =>
      role == OmsUserRole.siteEngineer ||
      role == OmsUserRole.siteIncharge ||
      teamType.toLowerCase() == 'site_oms';

  bool get isSiteEngineer => role == OmsUserRole.siteEngineer;
  bool get isSiteIncharge => role == OmsUserRole.siteIncharge;
  bool get isAuditor => role == OmsUserRole.auditor;
  bool get isManager => role == OmsUserRole.manager;

  String get primarySite => assignedSites.isNotEmpty ? assignedSites.first : '';

  /// Returns a copy enriched with master state/site labels resolved from
  /// [CanonicalSchema] caches after master lookup preload.
  OmsUserProfile resolveMasterLabels() {
    var effectiveState = assignedState.trim();
    if (effectiveState.toLowerCase() == 'all') effectiveState = '';
    if (assignedStateId.trim().isNotEmpty) {
      final resolved = CanonicalSchema.readStateName({
        CanonicalSchema.stateId: assignedStateId.trim(),
        if (effectiveState.isNotEmpty)
          CanonicalSchema.stateName: effectiveState,
      }).trim();
      if (resolved.isNotEmpty && resolved.toLowerCase() != 'all') {
        effectiveState = resolved;
      }
    }

    final mergedSites = <String>[];
    void addSite(String value) {
      final clean = value.trim();
      if (clean.isEmpty || clean.toLowerCase() == 'all') return;
      if (!mergedSites.any((s) => s.toLowerCase() == clean.toLowerCase())) {
        mergedSites.add(clean);
      }
    }

    for (final siteId in assignedSiteIds) {
      final resolved = CanonicalSchema.readSiteName({
        CanonicalSchema.siteId: siteId,
      }).trim();
      addSite(resolved);
    }
    for (final site in assignedSites) {
      addSite(site);
    }

    return OmsUserProfile(
      uid: uid,
      name: name,
      email: email,
      employeeId: employeeId,
      role: role,
      roleDisplay: roleDisplay,
      teamType: teamType,
      assignedState: effectiveState,
      assignedStateId: assignedStateId,
      assignedSites: mergedSites,
      assignedSiteIds: assignedSiteIds,
    );
  }

  String get scopeSummary {
    if (assignedSites.isNotEmpty) {
      return assignedSites.join(', ');
    }
    if (assignedSiteIds.isNotEmpty) {
      final resolved = assignedSiteIds
          .map((id) => CanonicalSchema.readSiteName({CanonicalSchema.siteId: id}))
          .where((name) => name.isNotEmpty)
          .toList();
      if (resolved.isNotEmpty) return resolved.join(', ');
    }
    if (assignedState.isNotEmpty && assignedState.toLowerCase() != 'all') {
      return assignedState;
    }
    if (assignedStateId.isNotEmpty) {
      final resolved = CanonicalSchema.readStateName({
        CanonicalSchema.stateId: assignedStateId,
      });
      if (resolved.isNotEmpty) return resolved;
    }
    return 'All Sites';
  }

  /// Returns true when the given site/state scope matches this user's assigned
  /// scope (ID-first, with exact trimmed lowercase name fallback).
  bool matchesScope({
    String? siteId,
    String? siteName,
    String? stateId,
    String? stateName,
  }) {
    if (isManager) return true;

    final cleanSiteId = (siteId ?? '').trim();
    final cleanSiteName = (siteName ?? '').trim().toLowerCase();
    final cleanStateId = (stateId ?? '').trim();
    final cleanStateName = (stateName ?? '').trim().toLowerCase();

    // Derive missing state from site master mapping (supports historical NCs & legacy audits).
    final effectiveStateId = cleanStateId.isNotEmpty
        ? cleanStateId
        : CanonicalSchema.resolveStateIdForSite(
            siteId: cleanSiteId,
            siteName: cleanSiteName,
          );
    final resolvedSiteStateName = CanonicalSchema.resolveStateNameForSite(
      siteId: cleanSiteId,
      siteName: cleanSiteName,
    );
    final effectiveStateNameRaw = cleanStateName.isNotEmpty
        ? cleanStateName
        : resolvedSiteStateName;
    final normalizedDocState = effectiveStateNameRaw.isNotEmpty
        ? CanonicalSchema.normalizeStateName(effectiveStateNameRaw).toLowerCase()
        : '';

    if (isSiteEngineer || isSiteIncharge) {
      if (assignedSiteIds.isNotEmpty && cleanSiteId.isNotEmpty) {
        return assignedSiteIds.contains(cleanSiteId);
      }
      if (assignedSites.isNotEmpty || assignedSiteIds.isNotEmpty) {
        final effectiveSiteName = cleanSiteName.isNotEmpty
            ? cleanSiteName
            : (cleanSiteId.isNotEmpty
                ? CanonicalSchema.readSiteName({
                    CanonicalSchema.siteId: cleanSiteId,
                  }).trim().toLowerCase()
                : '');
        if (effectiveSiteName.isNotEmpty) {
          if (assignedSites.any(
            (s) => s.trim().toLowerCase() == effectiveSiteName,
          )) {
            return true;
          }
          return assignedSiteIds.any(
            (id) =>
                CanonicalSchema.readSiteName({CanonicalSchema.siteId: id})
                    .trim()
                    .toLowerCase() ==
                effectiveSiteName,
          );
        }
      }
      if (assignedStateId.isNotEmpty && effectiveStateId.isNotEmpty) {
        return assignedStateId == effectiveStateId;
      }
      final effectiveAssignedState = assignedState.trim().isNotEmpty
          ? CanonicalSchema.normalizeStateName(assignedState).toLowerCase()
          : (assignedStateId.isNotEmpty
              ? CanonicalSchema.normalizeStateName(
                  CanonicalSchema.readStateName({
                    CanonicalSchema.stateId: assignedStateId,
                  }),
                ).toLowerCase()
              : '');
      if (effectiveAssignedState.isNotEmpty && normalizedDocState.isNotEmpty) {
        return effectiveAssignedState == normalizedDocState;
      }
      return true;
    }

    // Auditor territorial scope (site-level OR state-level; ID-first with normalized name fallback)
    if (assignedSiteIds.isNotEmpty && cleanSiteId.isNotEmpty) {
      if (assignedSiteIds.contains(cleanSiteId)) return true;
    }
    if (assignedSites.isNotEmpty && cleanSiteName.isNotEmpty) {
      if (assignedSites.any((s) => s.trim().toLowerCase() == cleanSiteName)) {
        return true;
      }
    }
    if (assignedStateId.isNotEmpty && effectiveStateId.isNotEmpty) {
      return assignedStateId == effectiveStateId;
    }
    final targetState = (assignedState.trim().isNotEmpty &&
            assignedState.trim().toLowerCase() != 'all')
        ? CanonicalSchema.normalizeStateName(assignedState).toLowerCase()
        : (assignedStateId.isNotEmpty
            ? CanonicalSchema.normalizeStateName(
                CanonicalSchema.readStateName({
                  CanonicalSchema.stateId: assignedStateId,
                }),
              ).toLowerCase()
            : '');
    if (targetState.isNotEmpty) {
      final effectiveStateName = normalizedDocState.isNotEmpty
          ? normalizedDocState
          : (effectiveStateId.isNotEmpty
              ? CanonicalSchema.normalizeStateName(
                  CanonicalSchema.readStateName({
                    CanonicalSchema.stateId: effectiveStateId,
                  }),
                ).toLowerCase()
              : '');
      if (effectiveStateName.isNotEmpty) {
        return effectiveStateName == targetState;
      }
      // Doc has no resolvable state and no matching site when auditor IS state-scoped.
      return false;
    }
    return true;
  }

  /// Parses role string from Firestore `users.role` / `users.team_type`.
  static OmsUserRole parseRole(String? rawRole, {String? teamType}) {
    final normalized = (rawRole ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'engineer':
      case 'site_engineer':
      case 'oms_engineer':
        return OmsUserRole.siteEngineer;
      case 'incharge':
      case 'site_incharge':
      case 'oms_incharge':
        return OmsUserRole.siteIncharge;
      case 'manager':
      case 'admin':
      case 'superadmin':
        return OmsUserRole.manager;
      case 'auditor':
        return OmsUserRole.auditor;
      default:
        if ((teamType ?? '').trim().toLowerCase() == 'site_oms') {
          return OmsUserRole.siteEngineer;
        }
        return OmsUserRole.auditor;
    }
  }

  /// Parses `assigned_site` (String or comma-separated) and `assigned_sites` (List).
  static List<String> parseAssignedSites(Map<String, dynamic> data) {
    final sites = <String>[];
    void addSite(dynamic value) {
      if (value == null) return;
      final str = value.toString().trim();
      if (str.isEmpty || str.toLowerCase() == 'null' || str.toLowerCase() == 'all') {
        return;
      }
      for (final part in str.split(',')) {
        final clean = part.trim();
        if (clean.isNotEmpty &&
            !sites.any((s) => s.toLowerCase() == clean.toLowerCase())) {
          sites.add(clean);
        }
      }
    }

    final listVal = data['assigned_sites'];
    if (listVal is Iterable) {
      for (final item in listVal) {
        addSite(item);
      }
    }
    addSite(data['assigned_site']);
    addSite(data['site']);
    return sites;
  }

  static String _extractStringId(dynamic value) {
    if (value == null) return '';
    if (value is DocumentReference) return value.id.trim();
    final str = value.toString().trim();
    if (str.isEmpty ||
        str.toLowerCase() == 'null' ||
        str.toLowerCase() == 'all') {
      return '';
    }
    return str;
  }

  /// Parses `assigned_site_ids` (List) and `assigned_site_id` (String or comma-separated).
  static List<String> parseAssignedSiteIds(Map<String, dynamic> data) {
    final ids = <String>[];
    void addId(dynamic value) {
      if (value == null) return;
      if (value is DocumentReference) {
        final id = value.id.trim();
        if (id.isNotEmpty && !ids.contains(id)) {
          ids.add(id);
        }
        return;
      }
      if (value is Iterable) {
        for (final item in value) {
          addId(item);
        }
        return;
      }
      final str = value.toString().trim();
      if (str.isEmpty ||
          str.toLowerCase() == 'null' ||
          str.toLowerCase() == 'all') {
        return;
      }
      for (final part in str.split(',')) {
        final clean = part.trim();
        if (clean.isNotEmpty && !ids.contains(clean)) {
          ids.add(clean);
        }
      }
    }

    addId(data['assigned_site_ids']);
    addId(data['assigned_site_id']);
    return ids;
  }

  factory OmsUserProfile.fromFirestoreMap(
    Map<String, dynamic> data, {
    String fallbackUid = '',
    String fallbackEmail = '',
    String fallbackName = '',
  }) {
    final roleRaw = data['role']?.toString();
    final teamType = data['team_type']?.toString().trim() ?? '';
    final parsedRole = parseRole(roleRaw, teamType: teamType);
    final roleDisplayRaw = data['role_display']?.toString().trim() ?? '';
    final nameRaw = data['name']?.toString().trim() ?? '';
    final emailRaw = data['email']?.toString().trim() ?? '';
    final empIdRaw = data['employee_id']?.toString().trim() ?? '';
    final uidRaw = data['uid']?.toString().trim() ?? '';
    final stateRaw = data['assigned_state']?.toString().trim() ?? '';
    final cleanRawState = stateRaw.toLowerCase() == 'all' ? '' : stateRaw;
    final assignedStateId = _extractStringId(data['assigned_state_id']);
    final resolvedState = assignedStateId.isNotEmpty
        ? CanonicalSchema.readStateName({
            CanonicalSchema.stateId: assignedStateId,
            CanonicalSchema.stateName: cleanRawState,
          })
        : cleanRawState;

    final assignedSiteIds = parseAssignedSiteIds(data);
    final rawSites = parseAssignedSites(data);
    final resolvedSitesFromIds = <String>[];
    for (final siteId in assignedSiteIds) {
      final resolvedName = CanonicalSchema.readSiteName({
        CanonicalSchema.siteId: siteId,
      }).trim();
      if (resolvedName.isNotEmpty &&
          !resolvedSitesFromIds
              .any((s) => s.toLowerCase() == resolvedName.toLowerCase())) {
        resolvedSitesFromIds.add(resolvedName);
      }
    }
    final resolvedSites = (assignedSiteIds.isNotEmpty &&
            resolvedSitesFromIds.length == assignedSiteIds.length)
        ? resolvedSitesFromIds
        : (rawSites.isNotEmpty ? rawSites : resolvedSitesFromIds);

    return OmsUserProfile(
      uid: uidRaw.isNotEmpty ? uidRaw : fallbackUid,
      name: nameRaw.isNotEmpty ? nameRaw : fallbackName,
      email: emailRaw.isNotEmpty ? emailRaw : fallbackEmail,
      employeeId: empIdRaw,
      role: parsedRole,
      roleDisplay: roleDisplayRaw.isNotEmpty
          ? roleDisplayRaw
          : parsedRole.defaultDisplayTitle,
      teamType: teamType.isNotEmpty
          ? teamType
          : ((parsedRole == OmsUserRole.siteEngineer ||
                  parsedRole == OmsUserRole.siteIncharge)
              ? 'site_oms'
              : 'auditor'),
      assignedState: resolvedState,
      assignedStateId: assignedStateId,
      assignedSites: resolvedSites,
      assignedSiteIds: assignedSiteIds,
    );
  }

  factory OmsUserProfile.fromRenomUser(RenomUser user) {
    final parsedRole = parseRole(user.role, teamType: user.teamType);
    final cleanRawState =
        user.assignedState.toLowerCase() == 'all' ? '' : user.assignedState;
    final resolvedState = user.assignedStateId.isNotEmpty
        ? CanonicalSchema.readStateName({
            CanonicalSchema.stateId: user.assignedStateId,
            CanonicalSchema.stateName: cleanRawState,
          })
        : cleanRawState;
    final rawSites = user.assignedSite.trim().isNotEmpty &&
            user.assignedSite.trim().toLowerCase() != 'all'
        ? user.assignedSite
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final resolvedSitesFromIds = user.assignedSiteIds
        .map((id) =>
            CanonicalSchema.readSiteName({CanonicalSchema.siteId: id}).trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final resolvedSites = (user.assignedSiteIds.isNotEmpty &&
            resolvedSitesFromIds.length == user.assignedSiteIds.length)
        ? resolvedSitesFromIds
        : (rawSites.isNotEmpty ? rawSites : resolvedSitesFromIds);

    return OmsUserProfile(
      uid: user.docId,
      name: user.name,
      email: user.email,
      employeeId: user.empCode.isNotEmpty ? user.empCode : user.username,
      role: parsedRole,
      roleDisplay: user.roleDisplay.isNotEmpty
          ? user.roleDisplay
          : parsedRole.defaultDisplayTitle,
      teamType: user.teamType,
      assignedState: resolvedState,
      assignedStateId: user.assignedStateId,
      assignedSites: resolvedSites,
      assignedSiteIds: user.assignedSiteIds,
    );
  }

  /// Resolves the active user profile from Firestore `users` and `RenomAuthService`.
  static Future<OmsUserProfile> resolveCurrentUser() async {
    final renomUser = RenomAuthService.instance.currentUser;
    final firebaseUser = FirebaseAuth.instance.currentUser;

    final lookupEmail = (renomUser?.email.isNotEmpty == true)
        ? renomUser!.email
        : (firebaseUser?.email ?? '');
    final lookupEmpId = (renomUser?.empCode.isNotEmpty == true)
        ? renomUser!.empCode
        : (renomUser?.username ?? '');

    try {
      final usersRef = FirebaseFirestore.instance.collection('users');

      if (firebaseUser != null && !firebaseUser.isAnonymous) {
        final doc = await usersRef
            .doc(firebaseUser.uid)
            .get()
            .timeout(const Duration(seconds: 6));
        if (doc.exists && doc.data() != null) {
          return OmsUserProfile.fromFirestoreMap(
            doc.data()!,
            fallbackUid: doc.id,
            fallbackEmail: firebaseUser.email ?? lookupEmail,
            fallbackName: firebaseUser.displayName ?? renomUser?.name ?? 'User',
          );
        }
      }

      if (lookupEmail.isNotEmpty) {
        final snap = await usersRef
            .where('email', isEqualTo: lookupEmail)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 6));
        if (snap.docs.isNotEmpty) {
          final doc = snap.docs.first;
          return OmsUserProfile.fromFirestoreMap(
            doc.data(),
            fallbackUid: doc.id,
            fallbackEmail: lookupEmail,
            fallbackName: renomUser?.name ?? 'User',
          );
        }
      }

      if (lookupEmpId.isNotEmpty) {
        final snap = await usersRef
            .where('employee_id', isEqualTo: lookupEmpId)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 6));
        if (snap.docs.isNotEmpty) {
          final doc = snap.docs.first;
          return OmsUserProfile.fromFirestoreMap(
            doc.data(),
            fallbackUid: doc.id,
            fallbackEmail: lookupEmail,
            fallbackName: renomUser?.name ?? 'User',
          );
        }
      }
    } catch (_) {
      // Fall back to cached RenomUser / FirebaseAuth metadata offline
    }

    if (renomUser != null) {
      return OmsUserProfile.fromRenomUser(renomUser);
    }

    final fallbackName = (firebaseUser?.displayName?.isNotEmpty == true)
        ? firebaseUser!.displayName!
        : (firebaseUser?.email?.split('@').first ?? 'User');

    return OmsUserProfile(
      uid: firebaseUser?.uid ?? '',
      name: fallbackName,
      email: firebaseUser?.email ?? '',
      employeeId: '',
      role: OmsUserRole.auditor,
      roleDisplay: OmsUserRole.auditor.defaultDisplayTitle,
      teamType: 'auditor',
      assignedState: '',
      assignedSites: const <String>[],
    );
  }
}
