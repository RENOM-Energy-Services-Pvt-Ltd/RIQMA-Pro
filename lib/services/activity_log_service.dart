import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'renom_auth_service.dart';

/// Singleton service for logging user activities to Firestore.
/// Syncs with Web Dashboard's activity_logs collection.
class ActivityLogService {
  ActivityLogService._();

  /// Shared singleton instance.
  static final ActivityLogService instance = ActivityLogService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String? _appVersion;

  /// Initialize the service with app version info.
  Future<void> init() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      _appVersion = packageInfo.version;
    } catch (e) {
      _appVersion = 'unknown';
      debugPrint('ActivityLogService: Failed to get package info: $e');
    }
  }

  /// Log an activity event to Firestore.
  ///
  /// [actionType] - Type of action (LOGIN, LOGOUT, AUDIT_START, AUDIT_SUBMIT,
  /// AUDIT_PLAN_ADD, REPORT_APPROVE, REPORT_CORRECTION, PLAN_APPROVE, PLAN_REJECT)
  /// [description] - Human-readable description of the action
  /// [metadata] - Additional context data (turbineId, siteId, etc.)
  Future<void> logActivity({
    required String actionType,
    required String description,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final renomUser = RenomAuthService.instance.currentUser;
      if (user == null && renomUser == null) {
        debugPrint('ActivityLogService: No authenticated user, skipping log');
        return;
      }

      final actorId = user?.uid ?? renomUser?.docId ?? '';
      var userName = renomUser != null && renomUser.name.isNotEmpty
          ? renomUser.name
          : (user?.displayName ?? user?.email?.split('@')[0] ?? 'Unknown');
      var userRole = renomUser != null && renomUser.rawRole.isNotEmpty
          ? renomUser.rawRole
          : 'Auditor';

      if (user != null && !user.isAnonymous) {
        try {
          final userDoc = await _firestore
              .collection('users')
              .doc(user.uid)
              .get()
              .timeout(const Duration(seconds: 4));
          if (userDoc.exists) {
            final userData = userDoc.data();
            if (userData != null) {
              final fName = userData['name']?.toString().trim() ?? '';
              final fRole = userData['role']?.toString().trim() ?? '';
              if (fName.isNotEmpty && (renomUser == null || renomUser.name.isEmpty)) {
                userName = fName;
              }
              if (fRole.isNotEmpty && (renomUser == null || renomUser.rawRole.isEmpty)) {
                userRole = fRole;
              }
            }
          }
        } catch (e) {
          debugPrint('ActivityLogService: Failed to fetch user details: $e');
        }
      }

      final logId = _firestore.collection('activity_logs').doc().id;

      final enrichedMetadata = <String, dynamic>{
        'platform': 'mobile',
        'appVersion': _appVersion ?? 'unknown',
        if (renomUser != null && renomUser.docId.isNotEmpty)
          'renomDocId': renomUser.docId,
        ...?metadata,
      };

      await _firestore.collection('activity_logs').doc(logId).set({
        'logId': logId,
        'actionType': actionType,
        'description': description,
        'userId': actorId,
        'userName': userName,
        'userRole': userRole,
        'timestamp': FieldValue.serverTimestamp(),
        'metadata': enrichedMetadata,
      });

      debugPrint('ActivityLogService: Logged $actionType - $description');
    } catch (e) {
      debugPrint('ActivityLogService: Failed to log activity: $e');
    }
  }
}
