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
import '../../widgets/flipkart_bottom_nav_bar.dart';
import '../../widgets/update_dialog.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../tabs/oms_dashboard_tab.dart';
import '../tabs/oms_nc_queue_tab.dart';
import '../tabs/oms_qms_tools_tab.dart';
import '../tabs/oms_score_tab.dart';
import 'oms_nc_workspace_screen.dart';

/// Main OMS team shell for Site Engineer (L1) and Site Incharge (L2).
/// Matches RIQMA-Pro's DashboardScreen AppBar & FlipkartBottomNavBar design.
class OmsDashboardScreen extends StatefulWidget {
  final OmsUserProfile userProfile;

  const OmsDashboardScreen({
    required this.userProfile,
    super.key,
  });

  @override
  State<OmsDashboardScreen> createState() => _OmsDashboardScreenState();
}

class _OmsDashboardScreenState extends State<OmsDashboardScreen> {
  int _selectedIndex = 0;
  OmsQueueFilterRequest? _pendingFilterRequest;

  @override
  void initState() {
    super.initState();
    _checkForStartupUpdate();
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
    setState(() {
      _selectedIndex = index;
    });
  }

  void _navigateToQueue(OmsQueueFilterRequest request) {
    setState(() {
      _pendingFilterRequest = request;
      _selectedIndex = 1;
    });
  }

  void _openTurbineNcs(List<OmsNcItem> items, String title) {
    if (items.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OmsNcWorkspaceScreen(
          items: items,
          userProfile: widget.userProfile,
          titleOverride: title,
        ),
      ),
    );
  }

  Future<void> _showLogoutConfirmation(BuildContext context) async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.userProfile.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      widget.userProfile.roleDisplay,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.tealAccent.shade200
                            : const Color(0xFF00796B),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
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
        body: _selectedIndex == 3
            ? const OmsQmsToolsTab()
            : StreamBuilder<OmsNcFeedSnapshot>(
                stream: OmsNcRepository.instance.watchNcFeed(widget.userProfile),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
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
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final feed = snapshot.data!;
                  switch (_selectedIndex) {
                    case 0:
                      return OmsDashboardTab(
                        userProfile: widget.userProfile,
                        feed: feed,
                        onNavigateToQueue: _navigateToQueue,
                        onOpenTurbineNcs: _openTurbineNcs,
                      );
                    case 1:
                      return OmsNcQueueTab(
                        userProfile: widget.userProfile,
                        feed: feed,
                        pendingFilterRequest: _pendingFilterRequest,
                        onFilterConsumed: () {
                          if (_pendingFilterRequest != null) {
                            setState(() => _pendingFilterRequest = null);
                          }
                        },
                      );
                    case 2:
                      return OmsScoreTab(
                        userProfile: widget.userProfile,
                        feed: feed,
                      );
                    default:
                      return const OmsQmsToolsTab();
                  }
                },
              ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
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
      ),
    );
  }
}
