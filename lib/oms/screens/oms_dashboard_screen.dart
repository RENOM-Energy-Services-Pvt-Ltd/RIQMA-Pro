import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../core/auth/user_session_provider.dart';
import '../../screens/activity_log_screen.dart';
import '../../screens/settings_screen.dart';
import '../../services/activity_log_service.dart';
import '../../services/app_update_service.dart';
import '../../services/renom_auth_service.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/flipkart_bottom_nav_bar.dart';
import '../../widgets/logout_confirmation_dialog.dart';
import '../../widgets/update_dialog.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../tabs/oms_dashboard_tab.dart';
import '../tabs/oms_nc_queue_tab.dart';
import '../tabs/oms_qms_tools_tab.dart';
import '../tabs/oms_score_tab.dart';
import '../widgets/oms_page_route.dart';
import 'oms_nc_main_categories_screen.dart';

/// Main OMS team shell for Site Engineer (L1) and Site Incharge (L2).
/// Matches RIQMA-Pro's DashboardScreen AppBar & FlipkartBottomNavBar design.
class OmsDashboardScreen extends StatefulWidget {
  final OmsUserProfile userProfile;
  final Stream<OmsNcFeedSnapshot>? feedStreamOverride;

  const OmsDashboardScreen({
    required this.userProfile,
    this.feedStreamOverride,
    super.key,
  });

  @override
  State<OmsDashboardScreen> createState() => _OmsDashboardScreenState();
}

class _OmsDashboardScreenState extends State<OmsDashboardScreen> {
  int _selectedIndex = 0;
  final Set<int> _visitedTabIndices = <int>{0};
  OmsNcFeedSnapshot? _latestFeed;
  OmsQueueFilterRequest? _pendingFilterRequest;
  late Stream<OmsNcFeedSnapshot> _ncFeedStream;

  @override
  void initState() {
    super.initState();
    _ncFeedStream = widget.feedStreamOverride ??
        OmsNcRepository.instance.watchNcFeed(widget.userProfile);
    if (widget.feedStreamOverride == null) {
      _checkForStartupUpdate();
    }
  }

  @override
  void didUpdateWidget(covariant OmsDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldP = oldWidget.userProfile;
    final newP = widget.userProfile;
    final profileChanged = oldP.uid != newP.uid ||
        oldP.role != newP.role ||
        oldP.assignedState != newP.assignedState ||
        oldP.assignedStateId != newP.assignedStateId ||
        oldP.assignedSites.join(',') != newP.assignedSites.join(',') ||
        oldP.assignedSiteIds.join(',') != newP.assignedSiteIds.join(',');
    if (profileChanged ||
        oldWidget.feedStreamOverride != widget.feedStreamOverride) {
      _latestFeed = null;
      _ncFeedStream = widget.feedStreamOverride ??
          OmsNcRepository.instance.watchNcFeed(widget.userProfile);
    }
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
      debugPrint('OmsDashboardScreen startup update check error: $e');
    }
  }

  void _onItemTapped(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _visitedTabIndices.add(index);
    });
  }

  void _navigateToQueue(OmsQueueFilterRequest request) {
    setState(() {
      _pendingFilterRequest = request;
      _selectedIndex = 1;
      _visitedTabIndices.add(1);
    });
  }

  void _openTurbineNcs(List<OmsNcItem> items, String title) {
    if (items.isEmpty) return;
    final first = items.first;
    Navigator.of(context).push(
      OmsPageRoute<void>(
        builder: (_) => OmsNcMainCategoriesScreen(
          userProfile: widget.userProfile,
          site: first.site,
          turbine: first.turbine,
          initialItems: items,
        ),
      ),
    );
  }

  Future<void> _showLogoutConfirmation(BuildContext context) async {
    final shouldLogout = await LogoutConfirmationDialog.show(
      context,
      userName: widget.userProfile.name,
      roleLabel: widget.userProfile.roleDisplay,
    );

    if (shouldLogout) {
      await ActivityLogService.instance.logActivity(
        actionType: 'LOGOUT',
        description: 'User ${widget.userProfile.name} logged out',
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondTabLabel =
        widget.userProfile.isSiteIncharge ? 'NC Review' : 'NC Closure';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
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
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.transparent,
          flexibleSpace: isDark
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
                height: 30,
                semanticsLabel: 'Renom Home',
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.userProfile.name,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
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
                  MaterialPageRoute<void>(
                    builder: (_) => const ActivityLogScreen(),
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
              onPressed: () => _showLogoutConfirmation(context),
            ),
          ],
        ),
        body: StreamBuilder<OmsNcFeedSnapshot>(
          stream: _ncFeedStream,
          initialData: _latestFeed,
          builder: (context, snapshot) {
            if (snapshot.hasData) {
              _latestFeed = snapshot.data;
            }
            final feed = _latestFeed;

            Widget buildFeedError() {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Unable to load NC data: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return IndexedStack(
              index: _selectedIndex,
              children: [
                TickerMode(
                  enabled: _selectedIndex == 0,
                  child: !_visitedTabIndices.contains(0)
                      ? const SizedBox.shrink()
                      : (snapshot.hasError && feed == null
                          ? buildFeedError()
                          : (feed == null
                              ? AppSkeleton.dashboard(context)
                              : OmsDashboardTab(
                                  userProfile: widget.userProfile,
                                  feed: feed,
                                  onNavigateToQueue: _navigateToQueue,
                                  onOpenTurbineNcs: _openTurbineNcs,
                                ))),
                ),
                TickerMode(
                  enabled: _selectedIndex == 1,
                  child: !_visitedTabIndices.contains(1)
                      ? const SizedBox.shrink()
                      : (snapshot.hasError && feed == null
                          ? buildFeedError()
                          : (feed == null
                              ? AppSkeleton.list(context)
                              : OmsNcQueueTab(
                                  userProfile: widget.userProfile,
                                  feed: feed,
                                  pendingFilterRequest: _pendingFilterRequest,
                                  onFilterConsumed: () {
                                    if (_pendingFilterRequest != null) {
                                      setState(
                                        () => _pendingFilterRequest = null,
                                      );
                                    }
                                  },
                                ))),
                ),
                TickerMode(
                  enabled: _selectedIndex == 2,
                  child: !_visitedTabIndices.contains(2)
                      ? const SizedBox.shrink()
                      : (snapshot.hasError && feed == null
                          ? buildFeedError()
                          : (feed == null
                              ? AppSkeleton.analytics(context)
                              : OmsScoreTab(
                                  userProfile: widget.userProfile,
                                  feed: feed,
                                ))),
                ),
                TickerMode(
                  enabled: _selectedIndex == 3,
                  child: _visitedTabIndices.contains(3)
                      ? const OmsQmsToolsTab()
                      : const SizedBox.shrink(),
                ),
              ],
            );
          },
        ),
        bottomNavigationBar: FloatingNavDock(
          canvasColor:
              isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA),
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
              FlipkartNavItem(
                icon: Icons.assignment_turned_in_outlined,
                activeIcon: Icons.assignment_turned_in_rounded,
                label: secondTabLabel,
              ),
              const FlipkartNavItem(
                icon: Icons.speed_outlined,
                activeIcon: Icons.speed_rounded,
                label: 'Score',
              ),
              const FlipkartNavItem(
                icon: Icons.handyman_outlined,
                activeIcon: Icons.handyman_rounded,
                label: 'QMS Tools',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
