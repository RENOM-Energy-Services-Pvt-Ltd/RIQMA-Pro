import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../screens/activity_log_screen.dart';
import '../../screens/settings_screen.dart';
import '../../services/activity_log_service.dart';
import '../../services/app_update_service.dart';
import '../../services/renom_auth_service.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/flipkart_bottom_nav_bar.dart';
import '../../widgets/logout_confirmation_dialog.dart';
import '../../widgets/update_dialog.dart';
import 'services/manager_analytics_service.dart';
import 'services/manager_audit_service.dart';
import 'services/manager_mis_sync_service.dart';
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
  final Set<int> _visitedTabIndices = <int>{0};
  int _reviewsSegment = 0;
  int _planningSegment = 0;

  StreamSubscription<List<AuditSubmissionItem>>? _auditSub;
  StreamSubscription<List<PlanItem>>? _planSub;
  Timer? _recomputeTimer;

  List<AuditSubmissionItem> _audits = <AuditSubmissionItem>[];
  List<PlanItem> _plans = <PlanItem>[];
  ManagementAnalyticsReport? _cachedReport;
  bool _auditsLoading = true;
  bool _plansLoading = true;
  String? _subscribedState;

  void _recomputeReport() {
    final currentFy = ManagerMisSyncService.getFinancialYearLabel(DateTime.now());
    _cachedReport = ManagerAnalyticsService.compute(
      plans: _plans,
      audits: _audits,
      filter: AnalyticsFilter(
        financialYear: currentFy,
        period: AnalyticsPeriod.ytd,
      ),
    );
  }

  void _scheduleRecompute() {
    _recomputeTimer?.cancel();
    _recomputeTimer = Timer(const Duration(milliseconds: 40), () {
      if (!mounted) return;
      setState(() {
        _recomputeReport();
      });
    });
  }

  void _selectTab(int index) {
    if (index == _selectedIndex && _visitedTabIndices.contains(index)) return;
    setState(() {
      _selectedIndex = index;
      _visitedTabIndices.add(index);
    });
  }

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
        _audits = items;
        _auditsLoading = false;
        _scheduleRecompute();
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
        _plans = items;
        _plansLoading = false;
        _scheduleRecompute();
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
    _recomputeTimer?.cancel();
    unawaited(_auditSub?.cancel());
    unawaited(_planSub?.cancel());
    super.dispose();
  }

  Future<void> _showLogoutConfirmation(
    BuildContext context,
    UserSession session,
  ) async {
    final shouldLogout = await LogoutConfirmationDialog.show(
      context,
      userName: session.name,
      roleLabel: session.roleLabel,
    );

    if (shouldLogout) {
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
      return Scaffold(
        body: Builder(builder: (ctx) => AppSkeleton.dashboard(ctx)),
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
            mainAxisSize: MainAxisSize.min,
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
            ],
          ),
          actions: [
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
            _visitedTabIndices.contains(0) ? ManagerHomeTab(
              session: session,
              audits: _audits,
              plans: _plans,
              report: _cachedReport,
              isLoading: isLoading,
              onOpenPendingReviews: () {
                setState(() {
                  _reviewsSegment = 0;
                  _visitedTabIndices.add(1);
                  _selectedIndex = 1;
                });
              },
              onOpenPendingPlans: () {
                setState(() {
                  _planningSegment = 0;
                  _visitedTabIndices.add(2);
                  _selectedIndex = 2;
                });
              },
            ) : const SizedBox.shrink(),
            _visitedTabIndices.contains(1) ? ManagerReviewsTab(
              session: session,
              audits: _audits,
              isLoading: _auditsLoading,
              selectedSegment: _reviewsSegment,
              onSegmentChanged: (idx) => setState(() => _reviewsSegment = idx),
            ) : const SizedBox.shrink(),
            _visitedTabIndices.contains(2) ? ManagerPlanningTab(
              session: session,
              plans: _plans,
              isLoading: _plansLoading,
              selectedSegment: _planningSegment,
              onSegmentChanged: (idx) =>
                  setState(() => _planningSegment = idx),
            ) : const SizedBox.shrink(),
            _visitedTabIndices.contains(3) ? ManagerAnalyticsTab(
              session: session,
              audits: _audits,
              plans: _plans,
              isLoading: isLoading,
            ) : const SizedBox.shrink(),
            _visitedTabIndices.contains(4)
                ? QmsToolsTab(session: session)
                : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: FloatingNavDock(
          horizontalPadding: 12,
          canvasColor: AppDesignTokens.canvas(context),
          child: FlipkartBottomNavBar(
              showHomeIndicator: false,
              currentIndex: _selectedIndex,
              onTap: _selectTab,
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
    );
  }
}
