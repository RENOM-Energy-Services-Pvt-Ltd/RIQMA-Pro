import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class RenomUser {
  final String docId;
  final String name;
  final String username;
  final String email;
  final String role; // 'manager', 'auditor', 'engineer', 'incharge'
  final String rawRole; // 'superadmin', 'admin', 'auditor', 'engineer', 'incharge', etc.
  final String roleDisplay;
  final String empCode;
  final String department;
  final String designation;
  final String locationId;
  final String locationName;
  final String jwtToken;
  final String assignedState;
  final String assignedStateId;
  final String assignedSite;
  final List<String> assignedSiteIds;
  final String teamType;

  RenomUser({
    required this.docId,
    required this.name,
    required this.username,
    required this.email,
    required this.role,
    required this.rawRole,
    required this.empCode,
    required this.department,
    required this.designation,
    required this.locationId,
    required this.locationName,
    required this.jwtToken,
    required this.assignedState,
    required this.teamType,
    this.roleDisplay = '',
    this.assignedSite = '',
    this.assignedStateId = '',
    this.assignedSiteIds = const <String>[],
  });

  bool get isSuperAdmin => rawRole.toLowerCase() == 'superadmin';
  bool get isAdmin => rawRole.toLowerCase() == 'admin';
  bool get isManager => role.toLowerCase() == 'manager';
  bool get isAuditor => role.toLowerCase() == 'auditor';
  bool get isSiteEngineer {
    final r = role.toLowerCase();
    return r == 'engineer' || r == 'site_engineer';
  }
  bool get isSiteIncharge {
    final r = role.toLowerCase();
    return r == 'incharge' || r == 'site_incharge';
  }
  bool get isOmsTeam =>
      teamType.toLowerCase() == 'site_oms' || isSiteEngineer || isSiteIncharge;

  Map<String, dynamic> toJson() => {
        'docId': docId,
        'name': name,
        'username': username,
        'email': email,
        'role': role,
        'rawRole': rawRole,
        'roleDisplay': roleDisplay,
        'empCode': empCode,
        'department': department,
        'designation': designation,
        'locationId': locationId,
        'locationName': locationName,
        'jwtToken': jwtToken,
        'assignedState': assignedState,
        'assignedStateId': assignedStateId,
        'assignedSite': assignedSite,
        'assignedSiteIds': assignedSiteIds,
        'teamType': teamType,
      };

  factory RenomUser.fromJson(Map<String, dynamic> json) => RenomUser(
        docId: json['docId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        username: json['username']?.toString() ?? '',
        email: json['email']?.toString() ?? '',
        role: json['role']?.toString() ?? 'auditor',
        rawRole: json['rawRole']?.toString() ?? json['role']?.toString() ?? 'auditor',
        roleDisplay: json['roleDisplay']?.toString() ?? '',
        empCode: json['empCode']?.toString() ?? '',
        department: json['department']?.toString() ?? '',
        designation: json['designation']?.toString() ?? '',
        locationId: json['locationId']?.toString() ?? '',
        locationName: json['locationName']?.toString() ?? '',
        jwtToken: json['jwtToken']?.toString() ?? '',
        assignedState: json['assignedState']?.toString() ?? 'All',
        assignedStateId: json['assignedStateId']?.toString() ?? '',
        assignedSite: json['assignedSite']?.toString() ?? '',
        assignedSiteIds: json['assignedSiteIds'] is Iterable
            ? (json['assignedSiteIds'] as Iterable)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : const <String>[],
        teamType: json['teamType']?.toString() ?? 'auditor',
      );
}

class RenomAuthService {
  static final RenomAuthService instance = RenomAuthService._internal();
  RenomAuthService._internal();

  static const String baseUrl = String.fromEnvironment(
    'RENOM_API_BASE_URL',
    defaultValue: 'https://dev.renomportalapi.renom.in',
  );
  static const String _userPrefKey = 'renom_mobile_current_user';

  RenomUser? _currentUser;
  RenomUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null && _currentUser!.jwtToken.isNotEmpty;

  final ValueNotifier<RenomUser?> userNotifier = ValueNotifier<RenomUser?>(null);

  static String _parseAssignedStateId(Map<String, dynamic> data) {
    final raw = data['assigned_state_id'];
    if (raw is DocumentReference) return raw.id.trim();
    final str = raw?.toString().trim() ?? '';
    if (str.isEmpty || _isNonTerritorialLocation(str)) return '';
    return str;
  }

  static List<String> _parseAssignedSiteIds(Map<String, dynamic> data) {
    final ids = <String>[];
    void addVal(dynamic val) {
      if (val == null) return;
      if (val is DocumentReference) {
        final id = val.id.trim();
        if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
        return;
      }
      if (val is Iterable) {
        for (final item in val) {
          addVal(item);
        }
        return;
      }
      final s = val.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null' || s.toLowerCase() == 'all') {
        return;
      }
      for (final part in s.split(',')) {
        final clean = part.trim();
        if (clean.isNotEmpty && !ids.contains(clean)) {
          ids.add(clean);
        }
      }
    }

    addVal(data['assigned_site_ids']);
    addVal(data['assigned_site_id']);
    return ids;
  }

  static bool _isNonTerritorialLocation(String value) {
    final norm = value.trim().toLowerCase();
    return norm.isEmpty ||
        norm == 'all' ||
        norm == 'all states' ||
        norm == 'admin' ||
        norm == 'superadmin' ||
        norm == 'manager' ||
        norm == 'ho' ||
        norm == 'head office' ||
        norm == 'corporate' ||
        norm == 'none' ||
        norm == 'n/a' ||
        norm == '-';
  }

  /// Load cached user session from SharedPreferences without blocking app launch.
  Future<RenomUser?> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString(_userPrefKey);
      if (userJson != null && userJson.isNotEmpty) {
        final map =
            Map<String, dynamic>.from(jsonDecode(userJson) as Map);
        _currentUser = RenomUser.fromJson(map);
        userNotifier.value = _currentUser;

        // Run transitional Firebase auth & Firestore profile refresh in background
        // so app startup never blocks on slow/offline networks.
        unawaited(_refreshSessionInBackground(prefs));

        return _currentUser;
      }
    } catch (e) {
      debugPrint('Error loading saved Renom user session: $e');
    }
    return null;
  }

  Future<void> _refreshSessionInBackground(SharedPreferences prefs) async {
    final cached = _currentUser;
    if (cached == null) return;

    if (FirebaseAuth.instance.currentUser == null) {
      try {
        await FirebaseAuth.instance
            .signInAnonymously()
            .timeout(const Duration(seconds: 6));
        debugPrint('RenomAuthService: Anonymously signed into Firebase for transitional queries');
      } catch (e) {
        debugPrint('RenomAuthService: Anonymous Firebase Auth notice: $e');
      }
    }

    try {
      var querySnap = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: cached.email)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 6));
      if (querySnap.docs.isEmpty && cached.empCode.isNotEmpty) {
        querySnap = await FirebaseFirestore.instance
            .collection('users')
            .where('employee_id', isEqualTo: cached.empCode)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 6));
      }
      if (querySnap.docs.isNotEmpty &&
          _currentUser != null &&
          _currentUser!.email.toLowerCase() == cached.email.toLowerCase()) {
        final fData = querySnap.docs.first.data();
        final fState = fData['assigned_state']?.toString().trim() ?? '';
        final fStateId = _parseAssignedStateId(fData);
        final fSite = fData['assigned_site']?.toString().trim() ?? '';
        final fSiteIds = _parseAssignedSiteIds(fData);
        final fRole = fData['role']?.toString().trim().toLowerCase() ?? '';
        final fRoleDisplay = fData['role_display']?.toString().trim() ?? '';
        final fTeamType = fData['team_type']?.toString().trim() ?? '';
        final fName = fData['name']?.toString().trim() ?? '';

        final resolvedState =
            (fState.isNotEmpty && !_isNonTerritorialLocation(fState))
                ? fState
                : (_isNonTerritorialLocation(cached.assignedState)
                    ? 'All'
                    : cached.assignedState);
        final resolvedStateId =
            fStateId.isNotEmpty ? fStateId : cached.assignedStateId;
        final resolvedSite = fSite.isNotEmpty ? fSite : cached.assignedSite;
        final resolvedSiteIds =
            fSiteIds.isNotEmpty ? fSiteIds : cached.assignedSiteIds;
        final resolvedRole = fRole.isNotEmpty ? fRole : cached.role;
        final resolvedTeamType = fTeamType.isNotEmpty ? fTeamType : cached.teamType;
        final resolvedRoleDisplay = fRoleDisplay.isNotEmpty ? fRoleDisplay : cached.roleDisplay;
        final resolvedName = fName.isNotEmpty ? fName : cached.name;

        if (resolvedState != cached.assignedState ||
            resolvedStateId != cached.assignedStateId ||
            resolvedSite != cached.assignedSite ||
            !listEquals(resolvedSiteIds, cached.assignedSiteIds) ||
            resolvedRole != cached.role ||
            resolvedTeamType != cached.teamType ||
            resolvedRoleDisplay != cached.roleDisplay ||
            resolvedName != cached.name) {
          final updated = RenomUser(
            docId: cached.docId,
            name: resolvedName,
            username: cached.username,
            email: cached.email,
            role: resolvedRole,
            rawRole: cached.rawRole,
            roleDisplay: resolvedRoleDisplay,
            empCode: cached.empCode,
            department: cached.department,
            designation: cached.designation,
            locationId: cached.locationId,
            locationName: cached.locationName,
            jwtToken: cached.jwtToken,
            assignedState: resolvedState,
            assignedStateId: resolvedStateId,
            assignedSite: resolvedSite,
            assignedSiteIds: resolvedSiteIds,
            teamType: resolvedTeamType,
          );
          if (_currentUser == null ||
              _currentUser!.email.toLowerCase() != cached.email.toLowerCase()) {
            return;
          }
          _currentUser = updated;
          userNotifier.value = updated;
          await prefs.setString(_userPrefKey, jsonEncode(updated.toJson()));
        }
      }
    } catch (_) {}
  }

  /// Authenticate against Renom Server API
  Future<RenomUser> login({
    required String username,
    required String password,
  }) async {
    final uri = Uri.parse('$baseUrl/UserAccount/authenticate');

    final response = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username.trim(),
        'password': password.trim(),
      }),
    ).timeout(const Duration(seconds: 8));

    if (response.statusCode == 200) {
      final data =
          Map<String, dynamic>.from(jsonDecode(response.body) as Map);

      final docId = data['_DocId']?.toString() ?? '';
      final firstName = (data['_fristname']?.toString() ?? '').trim();
      final lastName = (data['_lastname']?.toString() ?? '').trim();
      final fullName = '$firstName $lastName'.trim().isNotEmpty
          ? '$firstName $lastName'.trim()
          : (data['_username']?.toString() ?? username);

      final email = data['_mailid']?.toString() ?? '';
      final roleName = (data['_rolename']?.toString() ?? 'auditor').toLowerCase();
      final token = data['jwtToken']?.toString() ?? '';
      final empCode = data['_empcode']?.toString() ?? '';
      final dept = data['_deptname']?.toString() ?? '';
      final desig = data['_desgination']?.toString() ?? '';
      final locId = data['_locationid']?.toString() ?? '';
      final locName = data['_locationname']?.toString() ?? '';

      final apiState = (data['_statename'] ??
              data['statename'] ??
              data['_state'] ??
              data['state'] ??
              data['_state_name'] ??
              '')
          .toString()
          .trim();

      var assignedState = (apiState.isNotEmpty && !_isNonTerritorialLocation(apiState))
          ? apiState
          : ((locName.isNotEmpty && !_isNonTerritorialLocation(locName))
              ? locName
              : 'All');
      var assignedSite =
          _isNonTerritorialLocation(locName) ? '' : locName;
      var assignedStateId = '';
      var assignedSiteIds = const <String>[];
      var firestoreRole = '';
      var firestoreRoleDisplay = '';
      var firestoreTeamType = '';
      var resolvedName = fullName;

      // Check Firestore users collection for role, team_type, assigned_site, assigned_state
      try {
        var userSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: email)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 4));
        if (userSnap.docs.isEmpty && empCode.isNotEmpty) {
          userSnap = await FirebaseFirestore.instance
              .collection('users')
              .where('employee_id', isEqualTo: empCode)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 4));
        }
        if (userSnap.docs.isNotEmpty) {
          final fData = userSnap.docs.first.data();
          final fState = fData['assigned_state']?.toString().trim() ?? '';
          if (fState.isNotEmpty && !_isNonTerritorialLocation(fState)) {
            assignedState = fState;
          }
          final fStateId = _parseAssignedStateId(fData);
          if (fStateId.isNotEmpty) {
            assignedStateId = fStateId;
          }
          final fSite = fData['assigned_site']?.toString().trim() ?? '';
          if (fSite.isNotEmpty) {
            assignedSite = fSite;
          } else if (fData['assigned_sites'] is Iterable) {
            final siteList = (fData['assigned_sites'] as Iterable)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty && !_isNonTerritorialLocation(e))
                .toList();
            if (siteList.isNotEmpty) {
              assignedSite = siteList.join(', ');
            }
          }
          final fSiteIds = _parseAssignedSiteIds(fData);
          if (fSiteIds.isNotEmpty) {
            assignedSiteIds = fSiteIds;
          }
          firestoreRole = fData['role']?.toString().trim().toLowerCase() ?? '';
          firestoreRoleDisplay = fData['role_display']?.toString().trim() ?? '';
          firestoreTeamType = fData['team_type']?.toString().trim() ?? '';
          final fName = fData['name']?.toString().trim() ?? '';
          if (fName.isNotEmpty) {
            resolvedName = fName;
          }
        }
      } catch (_) {}

      // Normalize role for RIQMA app, preserving exact role when admin/superadmin/oms
      var normalizedRole = 'auditor';
      if (firestoreRole == 'engineer' ||
          firestoreRole == 'site_engineer' ||
          roleName == 'engineer' ||
          roleName == 'site_engineer') {
        normalizedRole = 'engineer';
      } else if (firestoreRole == 'incharge' ||
          firestoreRole == 'site_incharge' ||
          roleName == 'incharge' ||
          roleName == 'site_incharge') {
        normalizedRole = 'incharge';
      } else if (firestoreRole == 'superadmin' ||
          firestoreRole == 'super_admin' ||
          roleName == 'superadmin' ||
          roleName == 'super_admin') {
        normalizedRole = 'superadmin';
      } else if (firestoreRole == 'admin' || roleName == 'admin') {
        normalizedRole = 'admin';
      } else if (firestoreRole == 'manager' || roleName == 'manager') {
        normalizedRole = 'manager';
      } else if (firestoreRole.isNotEmpty) {
        normalizedRole = firestoreRole;
      }

      final resolvedTeamType = firestoreTeamType.isNotEmpty
          ? firestoreTeamType
          : ((normalizedRole == 'engineer' || normalizedRole == 'incharge')
              ? 'site_oms'
              : 'auditor');

      final user = RenomUser(
        docId: docId,
        name: resolvedName,
        username: data['_username']?.toString() ?? username,
        email: email,
        role: normalizedRole,
        rawRole: roleName,
        roleDisplay: firestoreRoleDisplay,
        empCode: empCode,
        department: dept,
        designation: desig,
        locationId: locId,
        locationName: locName,
        jwtToken: token,
        assignedState: assignedState,
        assignedStateId: assignedStateId,
        assignedSite: assignedSite,
        assignedSiteIds: assignedSiteIds,
        teamType: resolvedTeamType,
      );

      _currentUser = user;
      userNotifier.value = user;

      // Save to SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userPrefKey, jsonEncode(user.toJson()));

      // Maintain anonymous Firebase Auth during transition
      if (FirebaseAuth.instance.currentUser == null) {
        try {
          await FirebaseAuth.instance.signInAnonymously();
        } catch (_) {}
      }

      return user;
    } else if (response.statusCode == 401) {
      throw Exception('Invalid Username or Password.');
    } else if (response.statusCode == 429) {
      throw Exception('Too many failed attempts. Account temporarily locked. Please try after some time.');
    } else {
      throw Exception('Server error (${response.statusCode}): ${response.body}');
    }
  }

  /// Logout and clear session
  Future<void> logout() async {
    try {
      if (_currentUser?.jwtToken != null) {
        await http.post(
          Uri.parse('$baseUrl/UserAccount/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${_currentUser!.jwtToken}',
          },
        );
      }
    } catch (_) {}

    _currentUser = null;
    userNotifier.value = null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userPrefKey);

    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }
}
