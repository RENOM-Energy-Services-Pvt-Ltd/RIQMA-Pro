import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/app_skeleton.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../tabs/oms_dashboard_tab.dart';
import '../tabs/oms_nc_queue_tab.dart';
import '../tabs/oms_score_tab.dart';
import '../widgets/oms_page_route.dart';
import 'oms_nc_main_categories_screen.dart';

/// Dedicated NC Review Queue & OMS Overview screen opened from Auditor/Manager Dashboard.
class OmsReviewQueueScreen extends StatefulWidget {
  final OmsUserProfile userProfile;
  final int initialTabIndex;
  final bool embedded;
  final Stream<OmsNcFeedSnapshot>? feedStreamOverride;

  const OmsReviewQueueScreen({
    required this.userProfile,
    this.initialTabIndex = 0,
    this.embedded = false,
    this.feedStreamOverride,
    super.key,
  });

  @override
  State<OmsReviewQueueScreen> createState() => _OmsReviewQueueScreenState();
}

class _OmsReviewQueueScreenState extends State<OmsReviewQueueScreen> {
  late int _selectedTab;
  late Set<int> _visitedSubTabs;
  OmsNcFeedSnapshot? _latestFeed;
  OmsQueueFilterRequest? _pendingFilterRequest;
  late Stream<OmsNcFeedSnapshot> _ncFeedStream;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex;
    _visitedSubTabs = <int>{widget.initialTabIndex};
    _ncFeedStream = widget.feedStreamOverride ??
        OmsNcRepository.instance.watchNcFeed(widget.userProfile);
  }

  @override
  void didUpdateWidget(covariant OmsReviewQueueScreen oldWidget) {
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

  Widget _buildFeedBody(BuildContext context, bool isManager) {
    return StreamBuilder<OmsNcFeedSnapshot>(
      stream: _ncFeedStream,
      initialData: _latestFeed,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _latestFeed = snapshot.data;
        }
        final feed = _latestFeed;
        if (snapshot.hasError && feed == null) {
          return Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                24,
                24,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Text('Error loading NC queue: ${snapshot.error}'),
            ),
          );
        }
        if (feed == null) {
          return AppSkeleton.list(context);
        }

        if (!isManager) {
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
        }

        return IndexedStack(
          index: _selectedTab,
          children: [
            TickerMode(
              enabled: _selectedTab == 0,
              child: _visitedSubTabs.contains(0)
                  ? OmsNcQueueTab(
                      userProfile: widget.userProfile,
                      feed: feed,
                      pendingFilterRequest: _pendingFilterRequest,
                      onFilterConsumed: () {
                        if (_pendingFilterRequest != null) {
                          setState(() => _pendingFilterRequest = null);
                        }
                      },
                    )
                  : const SizedBox.shrink(),
            ),
            TickerMode(
              enabled: _selectedTab == 1,
              child: _visitedSubTabs.contains(1)
                  ? OmsDashboardTab(
                      userProfile: widget.userProfile,
                      feed: feed,
                      onNavigateToQueue: (req) {
                        setState(() {
                          _pendingFilterRequest = req;
                          _selectedTab = 0;
                          _visitedSubTabs.add(0);
                        });
                      },
                      onOpenTurbineNcs: (items, title) {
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
                      },
                    )
                  : const SizedBox.shrink(),
            ),
            TickerMode(
              enabled: _selectedTab == 2,
              child: _visitedSubTabs.contains(2)
                  ? OmsScoreTab(
                      userProfile: widget.userProfile,
                      feed: feed,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildModeChipRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildModeChip('NC Queue', 0),
          const SizedBox(width: 8),
          _buildModeChip('OMS Dashboard', 1),
          const SizedBox(width: 8),
          _buildModeChip('Scorecard', 2),
        ],
      ),
    );
  }

  Widget _buildEmbeddedManagerBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF00897B), Color(0xFF1565C0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: _buildModeChipRow(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isManager = widget.userProfile.isManager;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor =
        isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA);
    final feedBody = _buildFeedBody(context, isManager);

    if (widget.embedded) {
      return ColoredBox(
        color: backgroundColor,
        child: isManager
            ? Column(
                children: [
                  _buildEmbeddedManagerBar(),
                  Expanded(child: feedBody),
                ],
              )
            : feedBody,
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          elevation: 0,
          foregroundColor: Colors.white,
          flexibleSpace: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF00897B), Color(0xFF1565C0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          title: Text(
            isManager ? 'Manager NC Approvals' : 'Auditor NC Verification',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          bottom: isManager
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(44),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _buildModeChipRow(),
                    ),
                  ),
                )
              : null,
        ),
        body: feedBody,
      ),
    );
  }

  Widget _buildModeChip(String label, int index) {
    final selected = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() {
        _selectedTab = index;
        _visitedSubTabs.add(index);
      }),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? const Color(0xFF00897B) : Colors.white,
          ),
        ),
      ),
    );
  }
}
