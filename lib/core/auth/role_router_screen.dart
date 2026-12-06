import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../dashboard_screen.dart';
import '../../management/management_shell.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/screens/oms_dashboard_screen.dart';
import '../../services/renom_auth_service.dart';
import 'user_session_provider.dart';

/// Resolves the authenticated user's role & workspace mode and routes
/// to [OmsDashboardScreen], [ManagementShell], or Field Auditor [DashboardScreen].
class RoleRouterScreen extends StatefulWidget {
  /// Creates a [RoleRouterScreen].
  const RoleRouterScreen({super.key});

  @override
  State<RoleRouterScreen> createState() => _RoleRouterScreenState();
}

class _RoleRouterScreenState extends State<RoleRouterScreen> {
  bool _initiated = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initiated) {
      _initiated = true;
      final provider = context.read<UserSessionProvider>();
      if (provider.session == null && !provider.isLoading) {
        unawaited(_resolveSafely(provider));
      }
    }
  }

  Future<void> _resolveSafely(UserSessionProvider provider) async {
    try {
      await provider.resolveAndLoadSession();
    } on UnauthorizedWorkspaceException {
      await RenomAuthService.instance.logout();
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
      await provider.clearSession();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final sessionProvider = context.watch<UserSessionProvider>();
    final session = sessionProvider.session;

    if (sessionProvider.isLoading || session == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (session.isOmsRole) {
      final omsRole = session.role == AppUserRole.siteIncharge
          ? OmsUserRole.siteIncharge
          : OmsUserRole.siteEngineer;
      final profile = OmsUserProfile(
        uid: session.actorId,
        name: session.name,
        email: session.email,
        employeeId: session.username,
        role: omsRole,
        roleDisplay: session.roleDisplay.isNotEmpty
            ? session.roleDisplay
            : omsRole.defaultDisplayTitle,
        teamType: session.teamType,
        assignedState: session.assignedState ?? '',
        assignedSites: session.assignedSites,
      );
      return OmsDashboardScreen(userProfile: profile);
    }

    if (session.workspaceMode == AppWorkspaceMode.management &&
        session.isManagementRole) {
      return const ManagementShell();
    }

    return const DashboardScreen();
  }
}
