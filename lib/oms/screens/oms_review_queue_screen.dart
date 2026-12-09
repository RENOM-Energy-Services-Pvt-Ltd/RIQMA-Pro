import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/app_skeleton.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../widgets/oms_page_route.dart';
import '../tabs/oms_dashboard_tab.dart';
import '../tabs/oms_nc_queue_tab.dart';
import '../tabs/oms_score_tab.dart';
import 'oms_nc_main_categories_screen.dart';

/// Dedicated NC Review Queue & OMS Overview screen opened from Auditor/Manager Dashboard.
class OmsReviewQueueScreen extends StatefulWidget {
  final OmsUserProfile userProfile;
  final int initialTabIndex;

  const OmsReviewQueueScreen({
    required this.userProfile,
    this.initialTabIndex = 0,
    super.key,
  });

  @override
  State<OmsReviewQueueScreen> createState() => _OmsReviewQueueScreenState();
}

class _OmsReviewQueueScreenState extends State<OmsReviewQueueScreen> {
  late int _selectedTab;
  OmsQueueFilterRequest? _pendingFilterRequest;
  late Stream<OmsNcFeedSnapshot> _ncFeedStream;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex;
    _ncFeedStream = OmsNcRepository.instance.watchNcFeed(widget.userProfile);
  }

  @override
  void didUpdateWidget(covariant OmsReviewQueueScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userProfile.uid != widget.userProfile.uid ||
        oldWidget.userProfile.assignedState != widget.userProfile.assignedState) {
      _ncFeedStream = OmsNcRepository.instance.watchNcFeed(widget.userProfile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isManager = widget.userProfile.isManager;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA),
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
                    child: Row(
                      children: [
                        _buildModeChip('NC Queue', 0),
                        const SizedBox(width: 8),
                        _buildModeChip('OMS Dashboard', 1),
                        const SizedBox(width: 8),
                        _buildModeChip('Scorecard', 2),
                      ],
                    ),
                  ),
                )
              : null,
        ),
        body: StreamBuilder<OmsNcFeedSnapshot>(
          stream: _ncFeedStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Error loading NC queue: ${snapshot.error}'),
                ),
              );
            }
            if (!snapshot.hasData) {
              return AppSkeleton.list(context);
            }

            final feed = snapshot.data!;
            if (!isManager || _selectedTab == 0) {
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
            if (_selectedTab == 1) {
              return OmsDashboardTab(
                userProfile: widget.userProfile,
                feed: feed,
                onNavigateToQueue: (req) {
                  setState(() {
                    _pendingFilterRequest = req;
                    _selectedTab = 0;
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
              );
            }
            return OmsScoreTab(
              userProfile: widget.userProfile,
              feed: feed,
            );
          },
        ),
      ),
    );
  }

  Widget _buildModeChip(String label, int index) {
    final selected = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedTab = index),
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
