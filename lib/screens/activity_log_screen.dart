import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/design/app_design_tokens.dart';
import '../widgets/app_skeleton.dart';

/// Displays recent notifications & activity trail.
/// In [isManagementMode], streams fleet-wide activity logs scoped by optional [assignedState].
class ActivityLogScreen extends StatelessWidget {
  /// Whether opened from the Management workspace.
  final bool isManagementMode;

  /// Optional assigned state to scope management logs.
  final String? assignedState;

  /// Creates an [ActivityLogScreen].
  const ActivityLogScreen({
    this.isManagementMode = false,
    this.assignedState,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Stream<QuerySnapshot<Map<String, dynamic>>> logStream;
    if (isManagementMode) {
      logStream = FirebaseFirestore.instance
          .collection('activity_logs')
          .orderBy('timestamp', descending: true)
          .limit(80)
          .snapshots();
    } else if (currentUser != null) {
      logStream = FirebaseFirestore.instance
          .collection('activity_logs')
          .where('userId', isEqualTo: currentUser.uid)
          .orderBy('timestamp', descending: true)
          .limit(50)
          .snapshots();
    } else {
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: const Center(child: Text('Please log in to view logs')),
      );
    }

    final targetState = assignedState?.trim().toLowerCase();
    final hasStateScope = isManagementMode &&
        targetState != null &&
        targetState.isNotEmpty &&
        targetState != 'all';

    return Scaffold(
      backgroundColor: AppDesignTokens.canvas(context),
      appBar: AppBar(
        title: Text(
          isManagementMode ? 'Activity Trail' : 'Notifications',
          style: TextStyle(
            color: AppDesignTokens.primaryText(context),
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        elevation: 1,
        iconTheme: IconThemeData(color: AppDesignTokens.primaryText(context)),
        systemOverlayStyle:
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: logStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return AppSkeleton.list(context);
          }

          var docs = snapshot.data?.docs ?? [];
          if (hasStateScope) {
            docs = docs.where((d) {
              final meta = d.data()['metadata'];
              if (meta is Map) {
                final s = (meta['stateName'] ?? meta['state'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
                if (s.isNotEmpty && s != targetState) return false;
              }
              return true;
            }).toList();
          }

          if (docs.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.notifications_none, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(
                    'No notifications yet',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            itemCount: docs.length,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final data = docs[index].data();
              final userName = data['userName'] as String? ?? 'Unknown User';
              final description = data['description'] as String? ?? '';
              final timestamp = data['timestamp'] as Timestamp?;
              final actionType = data['actionType'] as String? ?? 'INFO';

              var timeText = '';
              if (timestamp != null) {
                timeText = _formatTimestamp(timestamp.toDate());
              }

              final (IconData icon, Color iconColor) = switch (actionType) {
                'AUDIT_START' => (Icons.play_circle_outline, Colors.blue),
                'AUDIT_SUBMIT' => (Icons.check_circle_outline, Colors.green),
                'REPORT_APPROVE' => (
                    Icons.verified_outlined,
                    AppDesignTokens.primaryTeal,
                  ),
                'REPORT_CORRECTION' => (
                    Icons.edit_note_rounded,
                    Colors.redAccent,
                  ),
                'PLAN_APPROVE' => (
                    Icons.event_available_rounded,
                    AppDesignTokens.primaryTeal,
                  ),
                'PLAN_REJECT' => (Icons.event_busy_rounded, Colors.redAccent),
                'AUDIT_PLAN_ADD' => (Icons.calendar_today, Colors.indigo),
                'LOGIN' => (Icons.login, Colors.teal),
                'LOGOUT' => (Icons.logout, Colors.grey),
                _ => (Icons.info_outline, Colors.orange),
              };

              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: iconColor.withValues(alpha: 0.12),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                title: RichText(
                  text: TextSpan(
                    style: TextStyle(
                      color: AppDesignTokens.primaryText(context),
                      fontSize: 14,
                    ),
                    children: [
                      TextSpan(
                        text: userName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const TextSpan(text: ' '),
                      TextSpan(text: description),
                    ],
                  ),
                ),
                subtitle: Text(
                  timeText,
                  style: TextStyle(
                    color: AppDesignTokens.mutedText(context),
                    fontSize: 12,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  String _formatTimestamp(DateTime date) {
    final localDate = date.toLocal();
    final now = DateTime.now();

    if (localDate.isAfter(now)) {
      return 'Just now';
    }

    final difference = now.difference(localDate);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return DateFormat('dd MMM yyyy, hh:mm a').format(localDate);
    }
  }
}
