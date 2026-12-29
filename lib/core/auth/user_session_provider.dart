import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../oms/services/oms_nc_repository.dart';
import '../../services/firestore_collection_cache.dart';
import '../../services/renom_auth_service.dart';
import '../../utils/canonical_schema.dart';

/// Application role hierarchy for RIQMA-Pro.
enum AppUserRole {
  siteEngineer,
  siteIncharge,
  auditor,
  manager,
  admin,
  superadmin,
}

/// Active workspace selected at login or assigned by role.
enum AppWorkspaceMode {
  auditor,
  management,
  oms,
}

/// Thrown when an auditor account tries to sign into Management mode.
class UnauthorizedWorkspaceException implements Exception {
  /// Human-readable error message.
  final String message;

  /// Creates an [UnauthorizedWorkspaceException].
  const UnauthorizedWorkspaceException(this.message);

  @override
  String toString() => message;
}

/// Resolved user session shared across Auditor and Management shells.
class UserSession {
  /// Firebase Auth UID (or fallback docId when using Renom Auth).
  final String uid;

  /// Renom portal document ID if authenticated via Renom API.
  final String docId;

  /// Display name for headers and audit/plan approvals.
  final String name;

  /// Email address.
  final String email;

  /// Username / employee code.
  final String username;

  /// Canonical role resolved from Renom API and Firestore `users`.
  final AppUserRole role;

  /// Assigned state for territorial scoping (`null` means All States).
  final String? assignedState;

  /// Assigned state document ID for territorial scoping (`null` means unscoped).
  final String? assignedStateId;

  /// Assigned site names for OMS site-level scoping.
  final List<String> assignedSites;

  /// Assigned site document IDs for OMS site-level scoping.
  final List<String> assignedSiteIds;

  /// Team type (`site_oms` for OMS users, `auditor` otherwise).
  final String teamType;

  /// Display role title (e.g. `Site Engineer (L1)`, `Site Incharge (L2)`).
  final String roleDisplay;

  /// Active workspace mode chosen at login.
  final AppWorkspaceMode workspaceMode;

  /// Creates an immutable [UserSession].
  const UserSession({
    required this.uid,
    required this.docId,
    required this.name,
    required this.email,
    required this.username,
    required this.role,
    required this.assignedState,
    required this.workspaceMode,
    this.assignedStateId,
    this.assignedSites = const <String>[],
    this.assignedSiteIds = const <String>[],
    this.teamType = 'auditor',
    this.roleDisplay = '',
  });

  /// True for Site Engineer or Site Incharge (OMS team).
  bool get isOmsRole =>
      role == AppUserRole.siteEngineer ||
      role == AppUserRole.siteIncharge ||
      teamType.toLowerCase() == 'site_oms';

  /// True for Manager, Admin, or SuperAdmin roles.
  bool get isManagementRole =>
      role == AppUserRole.manager ||
      role == AppUserRole.admin ||
      role == AppUserRole.superadmin;

  /// True when the account can choose Auditor or Management mode on login.
  bool get canSwitchWorkspaceAtLogin =>
      role == AppUserRole.admin || role == AppUserRole.superadmin;

  /// True when the user can view data across all states without restriction.
  bool get hasAllStateAccess =>
      role == AppUserRole.admin ||
      role == AppUserRole.superadmin ||
      (UserSessionProvider.isNonTerritorialState(assignedState) &&
          (assignedStateId == null || assignedStateId!.trim().isEmpty));

  /// Uppercase short role label for header badges.
  String get roleLabel {
    switch (role) {
      case AppUserRole.siteEngineer:
        return 'ENGINEER';
      case AppUserRole.siteIncharge:
        return 'INCHARGE';
      case AppUserRole.superadmin:
        return 'SUPERADMIN';
      case AppUserRole.admin:
        return 'ADMIN';
      case AppUserRole.manager:
        return 'MANAGER';
      case AppUserRole.auditor:
        return 'AUDITOR';
    }
  }

  /// Best identifier to stamp on Firestore approval/review records.
  String get actorId => docId.isNotEmpty ? docId : uid;
}

/// Resolves and holds the active [UserSession] for role routing.
class UserSessionProvider extends ChangeNotifier {
  static const String _workspacePrefKey = 'riqma_selected_workspace_mode';

  static const Set<String> _nonTerritorialStateValues = <String>{
    '',
    'all',
    'all states',
    'admin',
    'superadmin',
    'manager',
    'ho',
    'head office',
    'corporate',
    'none',
    'n/a',
    '-',
  };

  /// Returns true when [raw] does not represent a real state filter (e.g. `Admin`, `All`, `HO`).
  static bool isNonTerritorialState(String? raw) {
    if (raw == null) return true;
    return _nonTerritorialStateValues.contains(raw.trim().toLowerCase());
  }

  UserSession? _session;
  bool _isLoading = false;
  bool _isLoginInProgress = false;
  String? _error;

  /// Currently resolved user session, if logged in.
  UserSession? get session => _session;

  /// Whether role resolution is currently in progress.
  bool get isLoading => _isLoading;

  /// True while [LoginScreen] is running an interactive login flow.
  bool get isLoginInProgress => _isLoginInProgress;

  /// Last resolution error message, if any.
  String? get error => _error;

  /// Marks the start of an interactive login attempt so [AuthWrapper] keeps [LoginScreen] mounted.
  void beginLoginAttempt() {
    _isLoginInProgress = true;
    notifyListeners();
  }

  /// Marks the end of an interactive login attempt.
  void endLoginAttempt() {
    if (_isLoginInProgress) {
      _isLoginInProgress = false;
      notifyListeners();
    }
  }

  /// Reads the last persisted workspace mode preference.
  Future<AppWorkspaceMode?> getSavedWorkspaceMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_workspacePrefKey);
      if (raw == 'auditor') return AppWorkspaceMode.auditor;
      if (raw == 'management') return AppWorkspaceMode.management;
      if (raw == 'oms') return AppWorkspaceMode.oms;
    } catch (_) {}
    return null;
  }

  /// Persists the workspace mode selected on the Login screen.
  Future<void> _saveWorkspaceMode(AppWorkspaceMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String modeKey;
      switch (mode) {
        case AppWorkspaceMode.auditor:
          modeKey = 'auditor';
          break;
        case AppWorkspaceMode.management:
          modeKey = 'management';
          break;
        case AppWorkspaceMode.oms:
          modeKey = 'oms';
          break;
      }
      await prefs.setString(_workspacePrefKey, modeKey);
    } catch (_) {}
  }

  /// Resolves role, territorial scope, and workspace mode from auth + Firestore.
  Future<UserSession?> resolveAndLoadSession({
    AppWorkspaceMode? requestedMode,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final rawRenomUser = RenomAuthService.instance.currentUser;
      final fbUser = FirebaseAuth.instance.currentUser;

      // Guard against a stale cached RenomUser bleeding into a different Firebase Auth user.
      final renomUser = (rawRenomUser != null &&
              fbUser != null &&
              !fbUser.isAnonymous &&
              rawRenomUser.email.trim().isNotEmpty &&
              fbUser.email != null &&
              rawRenomUser.email.trim().toLowerCase() !=
                  fbUser.email!.trim().toLowerCase())
          ? null
          : rawRenomUser;

      if (renomUser == null && (fbUser == null || fbUser.isAnonymous)) {
        _session = null;
        _isLoading = false;
        notifyListeners();
        return null;
      }

      // Warm master lookups in parallel with Firestore user profile lookup.
      unawaited(CanonicalSchema.preloadMasterLookups());

      Map<String, dynamic>? firestoreUserData;
      var uid = fbUser?.uid ?? '';
      final docId = renomUser?.docId ?? '';
      var email = renomUser?.email ?? fbUser?.email ?? '';
      var username = renomUser?.username ?? '';
      var name = renomUser?.name ?? fbUser?.displayName ?? '';

      // Fetch Firestore user record for authoritative role & assigned_state
      // (multi-key + case-insensitive email fallback).
      try {
        final usersCol = FirebaseFirestore.instance.collection('users');
        if (fbUser != null && !fbUser.isAnonymous) {
          final docSnap = await usersCol
              .doc(fbUser.uid)
              .get()
              .timeout(const Duration(seconds: 6));
          if (docSnap.exists && docSnap.data() != null) {
            firestoreUserData = Map<String, dynamic>.from(docSnap.data()!);
          }
        }

        if (firestoreUserData == null && email.isNotEmpty) {
          final q = await usersCol
              .where('email', isEqualTo: email)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
          if (q.docs.isNotEmpty) {
            firestoreUserData = Map<String, dynamic>.from(q.docs.first.data());
            if (uid.isEmpty) uid = q.docs.first.id;
          }
        }

        if (firestoreUserData == null &&
            email.isNotEmpty &&
            email != email.toLowerCase()) {
          final q = await usersCol
              .where('email', isEqualTo: email.toLowerCase())
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
          if (q.docs.isNotEmpty) {
            firestoreUserData = Map<String, dynamic>.from(q.docs.first.data());
            if (uid.isEmpty) uid = q.docs.first.id;
          }
        }

        if (firestoreUserData == null && username.isNotEmpty) {
          final q = await usersCol
              .where('username', isEqualTo: username)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
          if (q.docs.isNotEmpty) {
            firestoreUserData = Map<String, dynamic>.from(q.docs.first.data());
            if (uid.isEmpty) uid = q.docs.first.id;
          }
        }

        final empLookup = (renomUser?.empCode.isNotEmpty == true)
            ? renomUser!.empCode
            : (username.isNotEmpty
                ? username
                : (email.contains('@') ? email.split('@').first : ''));

        if (firestoreUserData == null && empLookup.isNotEmpty) {
          final q = await usersCol
              .where('employee_id', isEqualTo: empLookup)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
          if (q.docs.isNotEmpty) {
            firestoreUserData = Map<String, dynamic>.from(q.docs.first.data());
            if (uid.isEmpty) uid = q.docs.first.id;
          }
        }

        if (firestoreUserData == null && empLookup.isNotEmpty) {
          final q = await usersCol
              .where('emp_code', isEqualTo: empLookup)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
          if (q.docs.isNotEmpty) {
            firestoreUserData = Map<String, dynamic>.from(q.docs.first.data());
            if (uid.isEmpty) uid = q.docs.first.id;
          }
        }
      } catch (e) {
        debugPrint('UserSessionProvider: Firestore profile lookup notice: $e');
      }

      if (firestoreUserData != null) {
        final fName = firestoreUserData['name']?.toString().trim() ?? '';
        if (name.isEmpty && fName.isNotEmpty) name = fName;
        final fEmail = firestoreUserData['email']?.toString().trim() ?? '';
        if (email.isEmpty && fEmail.isNotEmpty) email = fEmail;
        final fUsername = (firestoreUserData['username'] ??
                firestoreUserData['employee_id'] ??
                '')
            .toString()
            .trim();
        if (username.isEmpty && fUsername.isNotEmpty) username = fUsername;
      }

      if (name.isEmpty) {
        name = email.contains('@')
            ? email.split('@').first
            : (username.isNotEmpty ? username : 'User');
      }
      if (uid.isEmpty) uid = docId;

      final teamType = (firestoreUserData?['team_type']?.toString().trim() ??
              renomUser?.teamType ??
              'auditor')
          .trim();
      final roleDisplay = (firestoreUserData?['role_display']?.toString().trim() ??
              renomUser?.roleDisplay ??
              '')
          .trim();

      final resolvedRole = tryParseRole(
        renomRawRole: renomUser?.rawRole,
        renomRole: renomUser?.role,
        firestoreRole: firestoreUserData?['role']?.toString(),
        teamType: teamType,
        roleDisplay: roleDisplay,
      );
      if (resolvedRole == null) {
        throw const UnauthorizedWorkspaceException(
          'Unable to verify your account role. Please try again or contact Admin.',
        );
      }

      String? assignedStateId;
      String? assignedState;
      if (resolvedRole != AppUserRole.admin &&
          resolvedRole != AppUserRole.superadmin) {
        final rawStateIdVal = firestoreUserData?['assigned_state_id'];
        final fStateId = rawStateIdVal is DocumentReference
            ? rawStateIdVal.id.trim()
            : (rawStateIdVal?.toString().trim() ?? '');
        final rStateId = renomUser?.assignedStateId.trim() ?? '';
        final candidateStateId = fStateId.isNotEmpty ? fStateId : rStateId;
        if (!isNonTerritorialState(candidateStateId)) {
          assignedStateId = candidateStateId;
        }

        final fState = firestoreUserData?['assigned_state']?.toString().trim();
        final rState = renomUser?.assignedState.trim();
        final candidate = (fState != null && fState.isNotEmpty) ? fState : rState;
        if (assignedStateId != null) {
          final resolvedFromCache = CanonicalSchema.readStateName({
            CanonicalSchema.stateId: assignedStateId,
            if (candidate != null && !isNonTerritorialState(candidate))
              CanonicalSchema.stateName: candidate,
          }).trim();
          if (!isNonTerritorialState(resolvedFromCache)) {
            assignedState = resolvedFromCache;
          }
        }
        if (assignedState == null && !isNonTerritorialState(candidate)) {
          assignedState = candidate!.trim();
        }
      }

      final assignedSiteIds = <String>[];
      void addSiteIdCandidate(dynamic rawVal) {
        if (rawVal == null) return;
        if (rawVal is DocumentReference) {
          final id = rawVal.id.trim();
          if (id.isNotEmpty && !assignedSiteIds.contains(id)) {
            assignedSiteIds.add(id);
          }
          return;
        }
        if (rawVal is Iterable) {
          for (final item in rawVal) {
            addSiteIdCandidate(item);
          }
          return;
        }
        final s = rawVal.toString().trim();
        if (s.isEmpty || s.toLowerCase() == 'all' || s.toLowerCase() == 'null') {
          return;
        }
        for (final part in s.split(',')) {
          final clean = part.trim();
          if (clean.isNotEmpty && !assignedSiteIds.contains(clean)) {
            assignedSiteIds.add(clean);
          }
        }
      }

      addSiteIdCandidate(firestoreUserData?['assigned_site_ids']);
      addSiteIdCandidate(firestoreUserData?['assigned_site_id']);
      if (assignedSiteIds.isEmpty && renomUser != null) {
        addSiteIdCandidate(renomUser.assignedSiteIds);
      }

      final assignedSites = <String>[];
      void addSiteCandidate(dynamic rawVal) {
        if (rawVal == null) return;
        if (rawVal is Iterable) {
          for (final item in rawVal) {
            addSiteCandidate(item);
          }
          return;
        }
        final s = rawVal.toString().trim();
        if (s.isEmpty || s.toLowerCase() == 'all' || s.toLowerCase() == 'null') {
          return;
        }
        for (final part in s.split(',')) {
          final clean = part.trim();
          if (clean.isNotEmpty &&
              !assignedSites.any((e) => e.toLowerCase() == clean.toLowerCase())) {
            assignedSites.add(clean);
          }
        }
      }

      final resolvedSitesFromIds = assignedSiteIds
          .map((id) =>
              CanonicalSchema.readSiteName({CanonicalSchema.siteId: id}).trim())
          .where((name) => name.isNotEmpty)
          .toList();
      if (assignedSiteIds.isNotEmpty &&
          resolvedSitesFromIds.length == assignedSiteIds.length) {
        addSiteCandidate(resolvedSitesFromIds);
      } else {
        addSiteCandidate(firestoreUserData?['assigned_sites']);
        addSiteCandidate(firestoreUserData?['assigned_site']);
        if (assignedSites.isEmpty) {
          addSiteCandidate(resolvedSitesFromIds);
        }
        if (assignedSites.isEmpty) {
          addSiteCandidate(renomUser?.assignedSite);
        }
      }

      final AppWorkspaceMode effectiveMode;
      if (resolvedRole == AppUserRole.siteEngineer ||
          resolvedRole == AppUserRole.siteIncharge ||
          teamType.toLowerCase() == 'site_oms' ||
          teamType.toLowerCase() == 'oms') {
        effectiveMode = AppWorkspaceMode.oms;
        await _saveWorkspaceMode(effectiveMode);
      } else if (resolvedRole == AppUserRole.auditor) {
        if (requestedMode == AppWorkspaceMode.management) {
          throw const UnauthorizedWorkspaceException(
            'This account does not have Manager or Admin access. Please login in Auditor mode.',
          );
        }
        effectiveMode = AppWorkspaceMode.auditor;
        await _saveWorkspaceMode(effectiveMode);
      } else {
        // Manager, Admin, or SuperAdmin: defaults to Management workspace when no mode toggle is used
        effectiveMode = requestedMode ?? AppWorkspaceMode.management;
        await _saveWorkspaceMode(effectiveMode);
      }

      final resolved = UserSession(
        uid: uid,
        docId: docId,
        name: name,
        email: email,
        username: username,
        role: resolvedRole,
        assignedState: assignedState,
        assignedStateId: assignedStateId,
        assignedSites: assignedSites,
        assignedSiteIds: assignedSiteIds,
        teamType: teamType,
        roleDisplay: roleDisplay,
        workspaceMode: effectiveMode,
      );

      _session = resolved;
      _isLoading = false;
      notifyListeners();
      return resolved;
    } on UnauthorizedWorkspaceException catch (e) {
      _error = e.message;
      _session = null;
      _isLoading = false;
      notifyListeners();
      rethrow;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Clears in-memory session and persisted workspace mode on logout.
  Future<void> clearSession() async {
    _session = null;
    _error = null;
    _isLoading = false;
    FirestoreCollectionCache.instance.reset();
    try {
      OmsNcRepository.instance.clearCache();
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_workspacePrefKey);
    } catch (_) {}
    notifyListeners();
  }

  /// Strictly parses role from Firestore `users` and Renom auth fields.
  /// Returns `null` when no verifiable role exists (never silently falls back to auditor).
  @visibleForTesting
  static AppUserRole? tryParseRole({
    String? renomRawRole,
    String? renomRole,
    String? firestoreRole,
    String? teamType,
    String? roleDisplay,
  }) {
    final normTeam = (teamType ?? '').trim().toLowerCase();
    final normDisplay = (roleDisplay ?? '').trim().toLowerCase();

    final candidates = [
      firestoreRole,
      renomRawRole,
      renomRole,
    ];
    for (final raw in candidates) {
      final norm = (raw ?? '').trim().toLowerCase().replaceAll(' ', '_');
      if (norm.isEmpty) continue;
      if (norm == 'engineer' ||
          norm == 'site_engineer' ||
          norm == 'oms_engineer') {
        return AppUserRole.siteEngineer;
      }
      if (norm == 'incharge' ||
          norm == 'site_incharge' ||
          norm == 'oms_incharge') {
        return AppUserRole.siteIncharge;
      }
      if (norm == 'superadmin' || norm == 'super_admin') {
        return AppUserRole.superadmin;
      }
      if (norm == 'admin') {
        return AppUserRole.admin;
      }
      if (norm == 'manager') {
        return AppUserRole.manager;
      }
      if (norm == 'auditor' ||
          norm == 'quality_auditor' ||
          norm == 'field_auditor') {
        // Explicit OMS team/display wins if role field was stale/defaulted.
        if (normTeam == 'site_oms' || normTeam == 'oms') {
          return normDisplay.contains('incharge')
              ? AppUserRole.siteIncharge
              : AppUserRole.siteEngineer;
        }
        return AppUserRole.auditor;
      }
    }

    if (normTeam == 'site_oms' || normTeam == 'oms') {
      return normDisplay.contains('incharge')
          ? AppUserRole.siteIncharge
          : AppUserRole.siteEngineer;
    }
    if (normDisplay.contains('site incharge') ||
        normDisplay.contains('oms incharge')) {
      return AppUserRole.siteIncharge;
    }
    if (normDisplay.contains('site engineer') ||
        normDisplay.contains('oms engineer')) {
      return AppUserRole.siteEngineer;
    }
    if (normDisplay.contains('superadmin') ||
        normDisplay.contains('super admin')) {
      return AppUserRole.superadmin;
    }
    if (normDisplay.contains('manager')) {
      return AppUserRole.manager;
    }
    if (normDisplay.contains('auditor')) {
      return AppUserRole.auditor;
    }
    return null;
  }
}
