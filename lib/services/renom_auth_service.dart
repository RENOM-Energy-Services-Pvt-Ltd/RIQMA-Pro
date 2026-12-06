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

  /// Load cached user session from SharedPreferences
  Future<RenomUser?> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString(_userPrefKey);
      if (userJson != null && userJson.isNotEmpty) {
        final map =
            Map<String, dynamic>.from(jsonDecode(userJson) as Map);
        _currentUser = RenomUser.fromJson(map);
        userNotifier.value = _currentUser;

        // Maintain anonymous Firebase Auth during transition so remaining Firestore queries don't fail
        if (FirebaseAuth.instance.currentUser == null) {
          try {
            await FirebaseAuth.instance.signInAnonymously();
            debugPrint('RenomAuthService: Anonymously signed into Firebase for transitional queries');
          } catch (e) {
            debugPrint('RenomAuthService: Anonymous Firebase Auth notice: $e');
          }
        }

        // Verify if Firestore users collection has updated role, site, or assigned_state
        try {
          var querySnap = await FirebaseFirestore.instance
              .collection('users')
              .where('email', isEqualTo: _currentUser!.email)
              .limit(1)
              .get();
          if (querySnap.docs.isEmpty && _currentUser!.empCode.isNotEmpty) {
            querySnap = await FirebaseFirestore.instance
                .collection('users')
                .where('employee_id', isEqualTo: _currentUser!.empCode)
                .limit(1)
                .get();
          }
          if (querySnap.docs.isNotEmpty) {
            final fData = querySnap.docs.first.data();
            final fState = fData['assigned_state']?.toString().trim() ?? '';
            final fSite = fData['assigned_site']?.toString().trim() ?? '';
            final fRole = fData['role']?.toString().trim().toLowerCase() ?? '';
            final fRoleDisplay = fData['role_display']?.toString().trim() ?? '';
            final fTeamType = fData['team_type']?.toString().trim() ?? '';
            final fName = fData['name']?.toString().trim() ?? '';

            final resolvedState = (fState.isNotEmpty && fState.toLowerCase() != 'all')
                ? fState
                : _currentUser!.assignedState;
            final resolvedSite = fSite.isNotEmpty ? fSite : _currentUser!.assignedSite;
            final resolvedRole = fRole.isNotEmpty ? fRole : _currentUser!.role;
            final resolvedTeamType = fTeamType.isNotEmpty ? fTeamType : _currentUser!.teamType;
            final resolvedRoleDisplay = fRoleDisplay.isNotEmpty ? fRoleDisplay : _currentUser!.roleDisplay;
            final resolvedName = fName.isNotEmpty ? fName : _currentUser!.name;

            if (resolvedState != _currentUser!.assignedState ||
                resolvedSite != _currentUser!.assignedSite ||
                resolvedRole != _currentUser!.role ||
                resolvedTeamType != _currentUser!.teamType ||
                resolvedRoleDisplay != _currentUser!.roleDisplay ||
                resolvedName != _currentUser!.name) {
              final updated = RenomUser(
                docId: _currentUser!.docId,
                name: resolvedName,
                username: _currentUser!.username,
                email: _currentUser!.email,
                role: resolvedRole,
                rawRole: _currentUser!.rawRole,
                roleDisplay: resolvedRoleDisplay,
                empCode: _currentUser!.empCode,
                department: _currentUser!.department,
                designation: _currentUser!.designation,
                locationId: _currentUser!.locationId,
                locationName: _currentUser!.locationName,
                jwtToken: _currentUser!.jwtToken,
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

        return _currentUser;
      }
    } catch (e) {
      debugPrint('Error loading saved Renom user session: $e');
    }
    return null;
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
    );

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

      var assignedState = apiState.isNotEmpty
          ? apiState
          : (locName.isNotEmpty ? locName : 'All');
      var assignedSite = locName;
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
            .get();
        if (userSnap.docs.isEmpty && empCode.isNotEmpty) {
          userSnap = await FirebaseFirestore.instance
              .collection('users')
              .where('employee_id', isEqualTo: empCode)
              .limit(1)
              .get();
        }
        if (userSnap.docs.isNotEmpty) {
          final fData = userSnap.docs.first.data();
          final fState = fData['assigned_state']?.toString().trim() ?? '';
          if (fState.isNotEmpty && fState.toLowerCase() != 'all') {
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

      // Normalize role for RIQMA app, preserving OMS roles ('engineer', 'incharge')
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
      } else if (firestoreRole == 'manager' ||
          firestoreRole == 'admin' ||
          firestoreRole == 'superadmin' ||
          roleName == 'superadmin' ||
          roleName == 'admin' ||
          roleName == 'manager') {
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
