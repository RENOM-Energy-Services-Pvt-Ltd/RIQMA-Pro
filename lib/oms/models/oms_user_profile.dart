import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../services/renom_auth_service.dart';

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
  final List<String> assignedSites;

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

  String get scopeSummary {
    if (assignedSites.isNotEmpty) {
      return assignedSites.join(', ');
    }
    if (assignedState.isNotEmpty && assignedState.toLowerCase() != 'all') {
      return assignedState;
    }
    return 'All Sites';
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
      assignedState: stateRaw.toLowerCase() == 'all' ? '' : stateRaw,
      assignedSites: parseAssignedSites(data),
    );
  }

  factory OmsUserProfile.fromRenomUser(RenomUser user) {
    final parsedRole = parseRole(user.role, teamType: user.teamType);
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
      assignedState:
          user.assignedState.toLowerCase() == 'all' ? '' : user.assignedState,
      assignedSites: user.assignedSite.trim().isNotEmpty &&
              user.assignedSite.trim().toLowerCase() != 'all'
          ? user.assignedSite
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : const <String>[],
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
