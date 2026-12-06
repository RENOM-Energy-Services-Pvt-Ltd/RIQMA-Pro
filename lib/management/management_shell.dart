import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/screens/oms_review_queue_screen.dart';
import '../../oms/services/oms_nc_repository.dart';
import '../../screens/activity_log_screen.dart';
import '../../screens/settings_screen.dart';
import '../../services/activity_log_service.dart';
import '../../services/app_update_service.dart';
import '../../services/renom_auth_service.dart';
import '../../widgets/flipkart_bottom_nav_bar.dart';
import '../../widgets/update_dialog.dart';
import 'services/manager_audit_service.dart';
import 'services/manager_planning_service.dart';
import 'tabs/manager_analytics_tab.dart';
import 'tabs/manager_home_tab.dart';
import 'tabs/manager_planning_tab.dart';
import 'tabs/manager_reviews_tab.dart';
import 'tabs/qms_tools_tab.dart';

/// Dedicated mobile workspace shell for Manager, Admin, and SuperAdmin roles.
class ManagementShell extends StatefulWidget {
  /// Creates a [ManagementShell].
  const ManagementShell({super.key});

  @override
  State<ManagementShell> createState() => _ManagementShellState();
}

class _ManagementShellState extends State<ManagementShell> {
  int _selectedIndex = 0;
  int _reviewsSegment = 0;
  int _planningSegment = 0;

  StreamSubscription<List<AuditSubmissionItem>>? _auditSub;
  StreamSubscription<List<PlanItem>>? _planSub;

  List<AuditSubmissionItem> _audits = <AuditSubmissionItem>[];
  List<PlanItem> _plans = <PlanItem>[];
  bool _auditsLoading = true;
  bool _plansLoading = true;
  String? _subscribedState;

  @override
  void initState() {
    super.initState();
    unawaited(_checkForStartupUpdate());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = context.watch<UserSessionProvider>().session;
    final targetState = session?.assignedState;
    if (_auditSub == null || _subscribedState != targetState) {
      _subscribedState = targetState;
      _bindStreams(targetState);
    }
  }

  void _bindStreams(String? assignedState) {
    unawaited(_auditSub?.cancel());
    unawaited(_planSub?.cancel());

    _auditSub = ManagerAuditService.instance
        .watchAudits(assignedState: assignedState)
        .listen(
      (items) {
        if (!mounted) return;
        setState(() {
          _audits = items;
          _auditsLoading = false;
        });
      },
      onError: (Object err) {
        debugPrint('ManagementShell: audit stream error: $err');
        if (mounted) setState(() => _auditsLoading = false);
      },
    );

    _planSub = ManagerPlanningService.instance
        .watchPlans(assignedState: assignedState)
        .listen(
      (items) {
        if (!mounted) return;
        setState(() {
          _plans = items;
          _plansLoading = false;
        });
      },
      onError: (Object err) {
        debugPrint('ManagementShell: planning stream error: $err');
        if (mounted) setState(() => _plansLoading = false);
      },
    );
  }

  Future<void> _checkForStartupUpdate() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!mounted) return;
    try {
      final info = await AppUpdateService.instance.checkForUpdate();
      if (mounted &&
          info != null &&
          info.hasUpdate &&
          info.apkUrl.isNotEmpty) {
        await UpdateDialog.show(context, info);
      }
    } catch (e) {
      debugPrint('ManagementShell: Startup update check error: $e');
    }
  }

  @override
  void dispose() {
    unawaited(_auditSub?.cancel());
    unawaited(_planSub?.cancel());
    super.dispose();
  }

  Widget _buildManagerNcApprovalAction(
    BuildContext context,
    UserSession session,
  ) {
    final profile = OmsUserProfile(
      uid: session.actorId,
      name: session.name,
      email: session.email,
      employeeId: session.username,
      role: OmsUserRole.manager,
      roleDisplay: session.roleLabel,
      teamType: 'management',
      assignedState: session.assignedState ?? '',
      assignedSites: session.assignedSites,
    );

    return StreamBuilder<int>(
      stream: OmsNcRepository.instance.watchPendingActionCount(profile),
      builder: (context, snapshot) {
        final pending = snapshot.data ?? 0;
        return IconButton(
          tooltip: 'Manager NC Approvals',
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.fact_check_outlined),
              if (pending > 0)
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
                      pending > 99 ? '99+' : '$pending',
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
                builder: (_) => OmsReviewQueueScreen(userProfile: profile),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showLogoutConfirmation(
    BuildContext context,
    UserSession session,
  ) async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      await ActivityLogService.instance.logActivity(
        actionType: 'LOGOUT',
        description: 'User ${session.name} (${session.roleLabel}) logged out',
      );
      if (context.mounted) {
        await context.read<UserSessionProvider>().clearSession();
      }
      await RenomAuthService.instance.logout();
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<UserSessionProvider>().session;
    if (session == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLoading = _auditsLoading || _plansLoading;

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
        backgroundColor: AppDesignTokens.canvas(context),
        appBar: AppBar(
          elevation: 0,
          backgroundColor:
              isDark ? const Color(0xFF1E1E1E) : Colors.transparent,
          flexibleSpace: Container(
            decoration: AppDesignTokens.appBarDecoration(context),
          ),
          foregroundColor: isDark ? Colors.white : Colors.black,
          centerTitle: false,
          systemOverlayStyle: isDark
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
            children: [
              SvgPicture.asset(
                'assets/images/renom_logo.svg',
                height: 28,
                semanticsLabel: 'Renom Home',
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  session.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CleanStatusPill(
                label: session.roleLabel,
                tone: CleanBadgeTone.info,
                compact: true,
              ),
            ],
          ),
          actions: [
            _buildManagerNcApprovalAction(context, session),
            IconButton(
              icon: const Icon(Icons.notifications_outlined),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ActivityLogScreen(
                      isManagementMode: true,
                      assignedState: session.assignedState,
                    ),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () => _showLogoutConfirmation(context, session),
            ),
          ],
        ),
        body: IndexedStack(
          index: _selectedIndex,
          children: [
            ManagerHomeTab(
              session: session,
              audits: _audits,
              plans: _plans,
              isLoading: isLoading,
              onOpenPendingReviews: () {
                setState(() {
                  _reviewsSegment = 0;
                  _selectedIndex = 1;
                });
              },
              onOpenPendingPlans: () {
                setState(() {
                  _planningSegment = 0;
                  _selectedIndex = 2;
                });
              },
            ),
            ManagerReviewsTab(
              session: session,
              audits: _audits,
              isLoading: _auditsLoading,
              selectedSegment: _reviewsSegment,
              onSegmentChanged: (idx) => setState(() => _reviewsSegment = idx),
            ),
            ManagerPlanningTab(
              session: session,
              plans: _plans,
              isLoading: _plansLoading,
              selectedSegment: _planningSegment,
              onSegmentChanged: (idx) =>
                  setState(() => _planningSegment = idx),
            ),
            ManagerAnalyticsTab(
              session: session,
              audits: _audits,
              plans: _plans,
              isLoading: isLoading,
            ),
            QmsToolsTab(session: session),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: FlipkartBottomNavBar(
              showHomeIndicator: false,
              currentIndex: _selectedIndex,
              onTap: (index) => setState(() => _selectedIndex = index),
              items: const [
                FlipkartNavItem(
                  icon: Icons.dashboard_outlined,
                  activeIcon: Icons.dashboard_rounded,
                  label: 'Home',
                ),
                FlipkartNavItem(
                  icon: Icons.fact_check_outlined,
                  activeIcon: Icons.fact_check_rounded,
                  label: 'Reviews',
                ),
                FlipkartNavItem(
                  icon: Icons.calendar_month_outlined,
                  activeIcon: Icons.calendar_month_rounded,
                  label: 'Planning',
                ),
                FlipkartNavItem(
                  icon: Icons.insights_outlined,
                  activeIcon: Icons.insights_rounded,
                  label: 'Analytics',
                ),
                FlipkartNavItem(
                  icon: Icons.grid_view_outlined,
                  activeIcon: Icons.grid_view_rounded,
                  label: 'QMS Tools',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
