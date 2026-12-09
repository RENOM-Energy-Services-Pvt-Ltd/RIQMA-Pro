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
  final String assignedSite;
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
        'assignedSite': assignedSite,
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
        assignedSite: json['assignedSite']?.toString() ?? '',
        teamType: json['teamType']?.toString() ?? 'auditor',
      );
}

class RenomAuthService {
  static final RenomAuthService instance = RenomAuthService._internal();
  RenomAuthService._internal();

  static const String baseUrl = 'https://dev.renomportalapi.renom.in';
  static const String _userPrefKey = 'renom_mobile_current_user';

  RenomUser? _currentUser;
  RenomUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null && _currentUser!.jwtToken.isNotEmpty;

  final ValueNotifier<RenomUser?> userNotifier = ValueNotifier<RenomUser?>(null);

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
      if (querySnap.docs.isNotEmpty && _currentUser != null) {
        final fData = querySnap.docs.first.data();
        final fState = fData['assigned_state']?.toString().trim() ?? '';
        final fSite = fData['assigned_site']?.toString().trim() ?? '';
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
        final resolvedSite = fSite.isNotEmpty ? fSite : cached.assignedSite;
        final resolvedRole = fRole.isNotEmpty ? fRole : cached.role;
        final resolvedTeamType = fTeamType.isNotEmpty ? fTeamType : cached.teamType;
        final resolvedRoleDisplay = fRoleDisplay.isNotEmpty ? fRoleDisplay : cached.roleDisplay;
        final resolvedName = fName.isNotEmpty ? fName : cached.name;

        if (resolvedState != cached.assignedState ||
            resolvedSite != cached.assignedSite ||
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
            assignedSite: resolvedSite,
            teamType: resolvedTeamType,
          );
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
          final fSite = fData['assigned_site']?.toString().trim() ?? '';
          if (fSite.isNotEmpty) {
            assignedSite = fSite;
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
        assignedSite: assignedSite,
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
