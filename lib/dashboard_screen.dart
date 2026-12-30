import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import 'core/auth/user_session_provider.dart';
import 'oms/models/oms_user_profile.dart';
import 'oms/screens/oms_review_queue_screen.dart';
import 'oms/services/oms_nc_repository.dart';
import 'screens/activity_log_screen.dart';
import 'screens/add_planning_screen.dart';
import 'screens/audit/unplanned_audit_screen.dart';
import 'screens/review/auditor_review_hub_screen.dart';
import 'screens/settings_screen.dart';
import 'services/activity_log_service.dart';
import 'services/app_update_service.dart';
import 'services/audit_manager.dart';
import 'services/audit_self_review_service.dart';
import 'services/renom_auth_service.dart';
import 'services/sync_service.dart';
import 'tabs/audit_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/planning_tab.dart';
import 'widgets/app_skeleton.dart';
import 'widgets/flipkart_bottom_nav_bar.dart';
import 'widgets/logout_confirmation_dialog.dart';
import 'widgets/update_dialog.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;
  final Set<int> _visitedTabIndices = <int>{0};
  String? _assignedState;
  String? _userName;
  String? _userRole;
  OmsUserProfile? _omsProfile;
  int _pendingNcCount = 0;
  int _pendingAuditReviewCount = 0;
  StreamSubscription<int>? _pendingNcSub;
  StreamSubscription<int>? _pendingAuditReviewSub;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    // Clear any stale audit session when returning to dashboard
    // This prevents cross-contamination between audits
    AuditManager.instance.clearSession();
    _loadUserName();
    _checkForStartupUpdate();
  }

  @override
  void dispose() {
    _pendingNcSub?.cancel();
    _pendingAuditReviewSub?.cancel();
    super.dispose();
  }

  Future<void> _checkForStartupUpdate() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!mounted) return;
    try {
      final info = await AppUpdateService.instance.checkForUpdate();
      if (mounted && info != null && info.hasUpdate && info.apkUrl.isNotEmpty) {
        await UpdateDialog.show(context, info);
      }
    } catch (e) {
      debugPrint('Dashboard: Startup update check error: $e');
    }
  }

  OmsUserProfile _profileFromSession(UserSession session) {
    final parsedRole = OmsUserProfile.parseRole(
      session.roleLabel.toLowerCase(),
      teamType: session.teamType,
    );
    final rawState = session.assignedState ?? '';
    final cleanState =
        UserSessionProvider.isNonTerritorialState(rawState) ? '' : rawState;
    return OmsUserProfile(
      uid: session.actorId,
      name: session.name,
      email: session.email,
      employeeId: session.username,
      role: parsedRole,
      roleDisplay: session.roleDisplay.isNotEmpty
          ? session.roleDisplay
          : parsedRole.defaultDisplayTitle,
      teamType: session.teamType,
      assignedState: cleanState,
      assignedStateId: session.assignedStateId ?? '',
      assignedSites: session.assignedSites,
      assignedSiteIds: session.assignedSiteIds,
    );
  }

  void _subscribePendingNcCount(OmsUserProfile profile) {
    _pendingNcSub?.cancel();
    _pendingNcSub = OmsNcRepository.instance
        .watchPendingActionCount(profile)
        .listen(
      (pendingCount) {
        if (mounted && _pendingNcCount != pendingCount) {
          setState(() => _pendingNcCount = pendingCount);
        }
      },
      onError: (Object err) {
        debugPrint('Dashboard: pending NC count error: $err');
      },
    );

    _pendingAuditReviewSub?.cancel();
    final auditorId = AuditSelfReviewService.resolveEffectiveAuditorId(
      fallbackUid: profile.uid,
    );
    _pendingAuditReviewSub = AuditSelfReviewService.instance
        .watchActionNeededCount(
          auditorId: auditorId,
          assignedState: profile.assignedState,
          assignedStateId: profile.assignedStateId,
          assignedSites: profile.assignedSites,
          assignedSiteIds: profile.assignedSiteIds,
        )
        .listen(
      (auditCount) {
        if (mounted && _pendingAuditReviewCount != auditCount) {
          setState(() => _pendingAuditReviewCount = auditCount);
        }
      },
      onError: (Object err) {
        debugPrint('Dashboard: pending audit review count error: $err');
      },
    );
  }

  Future<void> _resolveFallbackOmsProfile() async {
    OmsUserProfile profile;
    try {
      profile = await OmsUserProfile.resolveCurrentUser();
    } catch (_) {
      final parsedRole = OmsUserProfile.parseRole(_userRole);
      final rawState = _assignedState ?? '';
      final cleanState =
          UserSessionProvider.isNonTerritorialState(rawState) ? '' : rawState;
      final firebaseUser = FirebaseAuth.instance.currentUser;
      profile = OmsUserProfile(
        uid: firebaseUser?.uid ?? '',
        name: _getDisplayName(),
        email: firebaseUser?.email ?? '',
        employeeId: '',
        role: parsedRole,
        roleDisplay: parsedRole.defaultDisplayTitle,
        teamType: 'auditor',
        assignedState: cleanState,
        assignedSites: const <String>[],
      );
    }
    if (!mounted) return;
    setState(() => _omsProfile = profile);
    _subscribePendingNcCount(profile);
  }

  Future<void> _loadUserName() async {
    final session = context.read<UserSessionProvider>().session;
    if (session != null) {
      final profile = _profileFromSession(session);
      if (mounted) {
        setState(() {
          _userRole = session.roleLabel.toLowerCase();
          _assignedState = session.assignedState;
          _userName = session.name;
          _omsProfile = profile;
          _isLoading = false;
        });
      }
      _subscribePendingNcCount(profile);
      SyncService.instance.startSync();
      return;
    }

    final renomUser = RenomAuthService.instance.currentUser;
    if (renomUser != null) {
      String? assignedState;
      if (renomUser.assignedState.isNotEmpty &&
          renomUser.assignedState.toLowerCase() != 'all') {
        assignedState = renomUser.assignedState;
      }

      // Check Firestore users collection to see if user has a specific assigned_state
      try {
        var userSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: renomUser.email)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 6));
        if (userSnap.docs.isEmpty && renomUser.username.isNotEmpty) {
          userSnap = await FirebaseFirestore.instance
              .collection('users')
              .where('username', isEqualTo: renomUser.username)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 6));
        }
        if (userSnap.docs.isNotEmpty) {
          final fData = userSnap.docs.first.data();
          final fState = fData['assigned_state']?.toString().trim();
          if (fState != null && fState.isNotEmpty && fState.toLowerCase() != 'all') {
            assignedState = fState;
          }
        }
      } catch (e) {
        debugPrint('Error checking firestore for user state: $e');
      }

      if (mounted) {
        setState(() {
          _userRole = renomUser.role;
          _assignedState = assignedState;
          _userName = renomUser.name;
          _isLoading = false;
        });
      }
      unawaited(_resolveFallbackOmsProfile());
      SyncService.instance.startSync();
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        // Fetch user document from Firestore
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get()
            .timeout(const Duration(seconds: 6));

        if (userDoc.exists) {
          final data = userDoc.data() ?? <String, dynamic>{};
          setState(() {
            // Check for manager role to allow full access
            _userRole = data['role']?.toString();
            if (_userRole == 'manager') {
              _assignedState = null; // Manager sees data from all states
            } else {
              _assignedState = data['assigned_state']?.toString();
            }

            if (data.containsKey('name') && data['name'] != null) {
              _userName = data['name']?.toString();
            }
          });

          // Start Offline Sync after profile is ready
          SyncService.instance.startSync();
        }
      } catch (e) {
        debugPrint('Error fetching user profile: $e');
      }
    }

    unawaited(_resolveFallbackOmsProfile());

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }



  void _onItemTapped(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _visitedTabIndices.add(index);
    });
  }

  Future<void> _showLogoutConfirmation(BuildContext context) async {
    final session = context.read<UserSessionProvider>().session;
    final shouldLogout = await LogoutConfirmationDialog.show(
      context,
      userName: _getDisplayName(),
      roleLabel: session?.roleLabel,
    );

    if (shouldLogout) {
      // Log logout event before signing out
      await ActivityLogService.instance.logActivity(
        actionType: 'LOGOUT',
        description: 'User ${_userName ?? 'Unknown'} logged out',
      );
      if (context.mounted) {
        await context.read<UserSessionProvider>().clearSession();
      }
      await RenomAuthService.instance.logout();
      // Navigation is handled by ValueListenableBuilder in main.dart
    }
  }

  String _getDisplayName() {
    final renomUser = RenomAuthService.instance.currentUser;
    if (renomUser != null && renomUser.name.isNotEmpty) {
      return renomUser.name;
    }
    if (_userName != null && _userName!.isNotEmpty) {
      return _userName!;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user?.displayName != null && user!.displayName!.isNotEmpty) {
      return user.displayName!;
    }
    return user?.email?.split('@')[0] ?? 'Auditor';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Use mobile home button to exit.'),
            duration: Duration(seconds: 2),
          ),
        );
      },
      child: Scaffold(
      extendBody: true,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF1E1E1E)
            : Colors.transparent,
        flexibleSpace: Theme.of(context).brightness == Brightness.dark
            ? null
            : Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFE0F7FA), Color(0xFFE8F5E9)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFCCFBF1), width: 1),
                  ),
                ),
              ),
        foregroundColor: Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : Colors.black,
        centerTitle: false,
        systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
            ? const SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: Brightness.light,
                statusBarBrightness: Brightness.dark,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarIconBrightness: Brightness.light,
              )
            : const SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: Brightness.dark,
                statusBarBrightness: Brightness.light,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarIconBrightness: Brightness.dark,
              ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/images/renom_logo.svg',
              height: 30,
              semanticsLabel: 'Renom Home',
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                _getDisplayName(),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (context) => const ActivityLogScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (context) => const SettingsScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _showLogoutConfirmation(context),
          ),
        ],
      ),
      body: _buildBody(),
      floatingActionButton: _buildFloatingActionButton(),
      bottomNavigationBar: FloatingNavDock(
        canvasColor: Theme.of(context).scaffoldBackgroundColor,
        child: FlipkartBottomNavBar(
          showHomeIndicator: false,
          currentIndex: _selectedIndex,
          onTap: _onItemTapped,
          items: [
            const FlipkartNavItem(
              icon: Icons.dashboard_outlined,
              activeIcon: Icons.dashboard_rounded,
              label: 'Dashboard',
            ),
            const FlipkartNavItem(
              icon: Icons.verified_user_outlined,
              activeIcon: Icons.verified_user_rounded,
              label: 'Audit',
            ),
            FlipkartNavItem(
              icon: Icons.rate_review_outlined,
              activeIcon: Icons.rate_review_rounded,
              label: 'Review',
              badgeCount: _pendingNcCount + _pendingAuditReviewCount,
            ),
            const FlipkartNavItem(
              icon: Icons.calendar_month_outlined,
              activeIcon: Icons.calendar_month_rounded,
              label: 'Planning',
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget? _buildFloatingActionButton() {
    if (_isLoading) return null;
    if (_selectedIndex == 1) {
      return FloatingActionButton.extended(
        heroTag: 'auditor_unplanned_audit_fab',
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => UnplannedAuditScreen(
                assignedState: _assignedState,
              ),
            ),
          );
        },
        label: const Text('Unplanned Audit'),
        icon: const Icon(Icons.add_task),
        backgroundColor: const Color(0xFF00897B),
        foregroundColor: Colors.white,
      );
    }
    if (_selectedIndex == 3) {
      return FloatingActionButton(
        heroTag: 'auditor_add_planning_fab',
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => AddPlanningScreen(
                assignedState: _assignedState,
              ),
            ),
          );
        },
        backgroundColor: const Color(0xFF00897B),
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      );
    }
    return null;
  }

  Widget _buildBody() {
    if (_isLoading) {
      return AppSkeleton.dashboard(context);
    }

    return IndexedStack(
      index: _selectedIndex,
      children: [
        TickerMode(
          enabled: _selectedIndex == 0,
          child: _visitedTabIndices.contains(0)
              ? HomeTab(
                  assignedState: _assignedState,
                  omsProfile: _omsProfile,
                  pendingNcCountOverride: _pendingNcCount,
                  onOpenNcReview: () {
                    final profile = _omsProfile;
                    if (profile != null) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              OmsReviewQueueScreen(userProfile: profile),
                        ),
                      );
                    } else {
                      _onItemTapped(2);
                    }
                  },
                )
              : const SizedBox.shrink(),
        ),
        TickerMode(
          enabled: _selectedIndex == 1,
          child: _visitedTabIndices.contains(1)
              ? AuditTab(assignedState: _assignedState)
              : const SizedBox.shrink(),
        ),
        TickerMode(
          enabled: _selectedIndex == 2,
          child: _visitedTabIndices.contains(2)
              ? (_omsProfile != null
                  ? AuditorReviewHubScreen(
                      userProfile: _omsProfile!,
                      pendingNcCount: _pendingNcCount,
                      pendingAuditCount: _pendingAuditReviewCount,
                    )
                  : AppSkeleton.list(context))
              : const SizedBox.shrink(),
        ),
        TickerMode(
          enabled: _selectedIndex == 3,
          child: _visitedTabIndices.contains(3)
              ? PlanningTab(assignedState: _assignedState)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
