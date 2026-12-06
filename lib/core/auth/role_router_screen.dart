import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../dashboard_screen.dart';
import '../../management/management_shell.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/screens/oms_dashboard_screen.dart';
import '../../screens/login_screen.dart';
import '../../services/renom_auth_service.dart';
import '../design/app_design_tokens.dart';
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
  bool _resolutionAttempted = false;
  String? _resolutionError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<UserSessionProvider>();
      if (provider.session != null) {
        setState(() => _resolutionAttempted = true);
      } else if (!provider.isLoading) {
        unawaited(_resolveSafely(provider));
      }
    });
  }

  Future<void> _resolveSafely(UserSessionProvider provider) async {
    if (mounted) {
      setState(() {
        _resolutionError = null;
      });
    }
    try {
      await provider.resolveAndLoadSession();
    } on UnauthorizedWorkspaceException catch (e) {
      await _signOutToLogin(provider);
      if (mounted) {
        setState(() => _resolutionError = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _resolutionError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _resolutionAttempted = true);
      }
    }
  }

  Future<void> _signOutToLogin(UserSessionProvider provider) async {
    await RenomAuthService.instance.logout();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    await provider.clearSession();
  }

  @override
  Widget build(BuildContext context) {
    final sessionProvider = context.watch<UserSessionProvider>();
    final session = sessionProvider.session;

    if (session != null) {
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

    if (!_resolutionAttempted || sessionProvider.isLoading) {
      return Scaffold(
        backgroundColor: AppDesignTokens.canvas(context),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/images/renom_logo.svg',
                height: 44,
              ),
              const SizedBox(height: 20),
              const CircularProgressIndicator(
                color: AppDesignTokens.primaryTeal,
              ),
              const SizedBox(height: 14),
              Text(
                'Loading workspace...',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.mutedText(context),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_resolutionError == null) {
      return const LoginScreen();
    }

    return Scaffold(
      backgroundColor: AppDesignTokens.canvas(context),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppDesignTokens.cardSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppDesignTokens.hairlineBorder(context),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Unable to Load Session',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _resolutionError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              _signOutToLogin(context.read<UserSessionProvider>()),
                          child: const Text('Back to Login'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () =>
                              _resolveSafely(context.read<UserSessionProvider>()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppDesignTokens.primaryTeal,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
