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
import 'screens/reports/auditor_reports_screen.dart';
import 'screens/settings_screen.dart';
import 'services/activity_log_service.dart';
import 'services/app_update_service.dart';
import 'services/audit_manager.dart';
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
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    // Clear any stale audit session when returning to dashboard
    // This prevents cross-contamination between audits
    AuditManager.instance.clearSession();
    _loadUserName();
    _loadOmsProfile();
    _checkForStartupUpdate();
  }

  Future<void> _loadOmsProfile() async {
    try {
      final profile = await OmsUserProfile.resolveCurrentUser();
      if (mounted) {
        setState(() => _omsProfile = profile);
      }
    } catch (_) {}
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

  Future<void> _loadUserName() async {
    final session = context.read<UserSessionProvider>().session;
    if (session != null) {
      if (mounted) {
        setState(() {
          _userRole = session.roleLabel.toLowerCase();
          _assignedState = session.assignedState;
          _userName = session.name;
          _isLoading = false;
        });
      }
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
          final data = userDoc.data() as Map<String, dynamic>;
          setState(() {
            // Check for manager role to allow full access
            _userRole = data['role'] as String?;
            if (_userRole == 'manager') {
              _assignedState = null; // Manager sees data from all states
            } else {
              _assignedState = data['assigned_state'] as String?;
            }

            if (data.containsKey('name')) {
              _userName = data['name'] as String?;
            }
          });

          // Start Offline Sync after profile is ready
          SyncService.instance.startSync();
        }
      } catch (e) {
        debugPrint('Error fetching user profile: $e');
      }
    }
    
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
          if (_omsProfile != null)
            StreamBuilder<int>(
              stream: OmsNcRepository.instance.watchPendingActionCount(_omsProfile!),
              builder: (context, countSnap) {
                final pendingCount = countSnap.data ?? 0;
                return IconButton(
                  tooltip: _omsProfile!.isManager
                      ? 'Manager NC Approvals'
                      : 'Auditor NC Verification',
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.fact_check_outlined),
                      if (pendingCount > 0)
                        Positioned(
                          right: -6,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD32F2F),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              pendingCount > 99 ? '99+' : '$pendingCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            OmsReviewQueueScreen(userProfile: _omsProfile!),
                      ),
                    );
                  },
                );
              },
            ),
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
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: FlipkartBottomNavBar(
            showHomeIndicator: false,
            currentIndex: _selectedIndex,
            onTap: _onItemTapped,
            items: const [
              FlipkartNavItem(
                icon: Icons.dashboard_outlined,
                activeIcon: Icons.dashboard_rounded,
                label: 'Dashboard',
              ),
              FlipkartNavItem(
                icon: Icons.verified_user_outlined,
                activeIcon: Icons.verified_user_rounded,
                label: 'Audit',
              ),
              FlipkartNavItem(
                icon: Icons.bar_chart_outlined,
                activeIcon: Icons.bar_chart_rounded,
                label: 'Statistics',
              ),
              FlipkartNavItem(
                icon: Icons.calendar_month_outlined,
                activeIcon: Icons.calendar_month_rounded,
                label: 'Planning',
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return AppSkeleton.dashboard(context);
    }

    return IndexedStack(
      index: _selectedIndex,
      children: [
        _visitedTabIndices.contains(0)
            ? HomeTab(assignedState: _assignedState)
            : const SizedBox.shrink(),
        _visitedTabIndices.contains(1)
            ? AuditTab(assignedState: _assignedState)
            : const SizedBox.shrink(),
        _visitedTabIndices.contains(2)
            ? AuditorReportsScreen(isManager: _userRole == 'manager')
            : const SizedBox.shrink(),
        _visitedTabIndices.contains(3)
            ? PlanningTab(assignedState: _assignedState)
            : const SizedBox.shrink(),
      ],
    );
  }
}
