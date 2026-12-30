import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/design/app_design_tokens.dart';
import '../oms/models/oms_user_profile.dart';
import '../oms/screens/oms_review_queue_screen.dart';
import '../oms/services/oms_nc_repository.dart';
import '../screens/audit_details_screen.dart';
import '../services/firestore_collection_cache.dart';
import '../utils/canonical_schema.dart';
import '../widgets/app_skeleton.dart';

enum _SiteFilter { all, inProgress, completed, notStarted }

class _SitePerformanceVm {
  final String siteName;
  final int completed;
  final int total;
  final double percentage;

  const _SitePerformanceVm({
    required this.siteName,
    required this.completed,
    required this.total,
    required this.percentage,
  });

  int get pctInt => (percentage * 100).round();
}

class _AuditCardVm {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final Map<String, dynamic> rawData;
  final String site;
  final String turbineDisplayName;
  final String dateStr;
  final DateTime? auditDate;
  final Timestamp? timestamp;
  final int ncCount;
  final String searchHaystack;

  const _AuditCardVm({
    required this.doc,
    required this.rawData,
    required this.site,
    required this.turbineDisplayName,
    required this.dateStr,
    required this.auditDate,
    required this.timestamp,
    required this.ncCount,
    required this.searchHaystack,
  });
}

class _HomeDashboardVm {
  final int totalPlanned;
  final int actualApproved;
  final int pendingCount;
  final int completionRate;
  final List<_SitePerformanceVm> sites;
  final List<_AuditCardVm> recentApprovedAudits;
  final int totalNcCount;

  const _HomeDashboardVm({
    required this.totalPlanned,
    required this.actualApproved,
    required this.pendingCount,
    required this.completionRate,
    required this.sites,
    required this.recentApprovedAudits,
    required this.totalNcCount,
  });

  static const _HomeDashboardVm empty = _HomeDashboardVm(
    totalPlanned: 0,
    actualApproved: 0,
    pendingCount: 0,
    completionRate: 0,
    sites: <_SitePerformanceVm>[],
    recentApprovedAudits: <_AuditCardVm>[],
    totalNcCount: 0,
  );
}

/// Modern, lightweight, virtualized Field Auditor & Overview dashboard.
class HomeTab extends StatefulWidget {
  final String? assignedState;
  final OmsUserProfile? omsProfile;
  final int? pendingNcCountOverride;
  final VoidCallback? onOpenNcReview;

  const HomeTab({
    super.key,
    this.assignedState,
    this.omsProfile,
    this.pendingNcCountOverride,
    this.onOpenNcReview,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();

  // ==================== FINANCIAL YEAR & AUDIT HELPERS ====================

  /// Checks whether a given [DateTime] falls within the current Indian Financial Year (1 April - 31 March).
  static bool isCurrentFinancialYear(DateTime date) {
    final now = DateTime.now();
    final currentFyStartYear = now.month >= 4 ? now.year : now.year - 1;
    final fyStart = DateTime(currentFyStartYear, 4, 1, 0, 0, 0);
    final fyEnd = DateTime(currentFyStartYear + 1, 3, 31, 23, 59, 59, 999);
    return (date.isAfter(fyStart) || date.isAtSameMomentAs(fyStart)) &&
        (date.isBefore(fyEnd) || date.isAtSameMomentAs(fyEnd));
  }

  /// Returns the current Financial Year string, e.g. "FY 2026-27".
  static String getCurrentFinancialYearLabel([DateTime? referenceDate]) {
    final now = referenceDate ?? DateTime.now();
    final startYear = now.month >= 4 ? now.year : now.year - 1;
    final endYearShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return 'FY $startYear-$endYearShort';
  }

  /// Extracts the date from an audit submission document.
  static DateTime? getAuditDate(Map<String, dynamic> data) {
    return CanonicalSchema.parseDate(data['timestamp']) ??
        CanonicalSchema.parseDate(data['actual_date_maintenance']) ??
        CanonicalSchema.parseDate(data['actual_date_of_maintenance']) ??
        CanonicalSchema.parseDate(data['completed_at']) ??
        CanonicalSchema.parseDate(data['created_at']);
  }

  /// Checks if audit data belongs to the current FY.
  static bool isAuditInCurrentFY(Map<String, dynamic> data) {
    final rawFy = (data['financial_year'] ?? data['fy'])?.toString().trim();
    if (rawFy != null && rawFy.isNotEmpty) {
      final now = DateTime.now();
      final startYear = now.month >= 4 ? now.year : now.year - 1;
      final endYear = startYear + 1;
      final endYearShort = (endYear % 100).toString().padLeft(2, '0');

      final allowedFormats = {
        'FY $startYear-$endYearShort'.toUpperCase(),
        'FY $startYear-$endYear'.toUpperCase(),
        '$startYear-$endYearShort'.toUpperCase(),
        '$startYear-$endYear'.toUpperCase(),
        'FY$startYear-$endYearShort'.toUpperCase(),
        'FY$startYear$endYearShort'.toUpperCase(),
      };

      return allowedFormats.contains(rawFy.toUpperCase());
    }

    final auditDate = getAuditDate(data);
    if (auditDate != null) {
      return isCurrentFinancialYear(auditDate);
    }

    return true;
  }
}

class _HomeTabState extends State<HomeTab> {
  static const int _initialActivityLimit = 25;
  static const int _activityLimitStep = 25;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _planningSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _auditSub;
  StreamSubscription<int>? _pendingNcSub;
  Timer? _recomputeTimer;
  Timer? _searchDebounce;

  QuerySnapshot<Map<String, dynamic>>? _latestPlanningSnap;
  QuerySnapshot<Map<String, dynamic>>? _latestAuditSnap;
  Object? _planningError;
  Object? _auditError;

  OmsUserProfile? _omsProfile;
  int _pendingNcCount = 0;

  _HomeDashboardVm _vm = _HomeDashboardVm.empty;
  _SiteFilter _siteFilter = _SiteFilter.all;
  final TextEditingController _activitySearchController = TextEditingController();
  String _activitySearchQuery = '';
  int _visibleActivityLimit = _initialActivityLimit;

  final DateFormat _dateFormat = DateFormat('dd MMM yyyy');
  late final String _fyLabel;

  @override
  void initState() {
    super.initState();
    _fyLabel = HomeTab.getCurrentFinancialYearLabel();
    _bindStreams();
    unawaited(_warmLookupsAndProfile());
  }

  @override
  void didUpdateWidget(covariant HomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assignedState != widget.assignedState) {
      _recomputeNow();
    }
    if (oldWidget.omsProfile != widget.omsProfile && widget.omsProfile != null) {
      _omsProfile = widget.omsProfile;
      unawaited(_pendingNcSub?.cancel());
      _pendingNcSub = null;
    }
  }

  void _bindStreams() {
    _planningSub =
        FirestoreCollectionCache.instance.watchPlanningData().listen(
      (snap) {
        _latestPlanningSnap = snap;
        _planningError = null;
        _scheduleRecompute();
      },
      onError: (Object err) {
        debugPrint('HomeTab: planning stream error: $err');
        if (mounted) setState(() => _planningError = err);
      },
    );

    _auditSub =
        FirestoreCollectionCache.instance.watchAuditSubmissions().listen(
      (snap) {
        _latestAuditSnap = snap;
        _auditError = null;
        _scheduleRecompute();
      },
      onError: (Object err) {
        debugPrint('HomeTab: audit stream error: $err');
        if (mounted) setState(() => _auditError = err);
      },
    );
  }

  Future<void> _warmLookupsAndProfile() async {
    final beforeGen = CanonicalSchema.masterLookupsGeneration;
    await CanonicalSchema.preloadMasterLookups();
    if (mounted && CanonicalSchema.masterLookupsGeneration != beforeGen) {
      _scheduleRecompute();
    }

    // Reuse profile & pending count supplied by DashboardScreen to avoid
    // duplicate `users` queries and redundant NC count listeners at startup.
    if (widget.omsProfile != null) {
      _omsProfile = widget.omsProfile;
      return;
    }

    try {
      final profile = await OmsUserProfile.resolveCurrentUser();
      if (!mounted) return;
      if (widget.omsProfile != null) {
        _omsProfile = widget.omsProfile;
        return;
      }
      _omsProfile = profile;
      if (!profile.isOmsUser && widget.pendingNcCountOverride == null) {
        await _pendingNcSub?.cancel();
        _pendingNcSub = OmsNcRepository.instance
            .watchPendingActionCount(profile)
            .listen(
          (pendingCount) {
            if (mounted && _pendingNcCount != pendingCount) {
              setState(() => _pendingNcCount = pendingCount);
            }
          },
          onError: (Object err) {
            debugPrint('HomeTab: pending NC count error: $err');
          },
        );
      }
    } catch (_) {}
  }

  void _scheduleRecompute() {
    _recomputeTimer?.cancel();
    _recomputeTimer = Timer(const Duration(milliseconds: 40), () {
      if (!mounted) return;
      _recomputeNow();
    });
  }

  void _recomputeNow() {
    final planningSnap = _latestPlanningSnap;
    final auditSnap = _latestAuditSnap;
    if (planningSnap == null || auditSnap == null) {
      if (mounted) setState(() {});
      return;
    }

    final targetState = widget.assignedState?.trim().toLowerCase() ?? '';
    final hasStateFilter = targetState.isNotEmpty && targetState != 'all';

    // 1. Single pass over planning_data
    final plannedAuditIds = <String>{};
    final completedPlansByAuditId = <String, Map<String, dynamic>>{};
    final siteTotals = <String, int>{};
    var totalPlanned = 0;

    for (final doc in planningSnap.docs) {
      try {
        final data = doc.data();
        if (hasStateFilter) {
          final rawState =
              (data['state'] ?? data['state_name'] ?? '').toString().trim();
          final resolvedState = CanonicalSchema.readStateName(data).trim();
          final effectiveState =
              resolvedState.isNotEmpty ? resolvedState : rawState;
          if (effectiveState.toLowerCase() != targetState) continue;
        }

        final status =
            data['status']?.toString().trim().toLowerCase() ?? 'pending_approval';
        if (status == 'approved' || status == 'planned' || status == 'completed') {
          final rawCount = data['number_of_turbines'];
          final count = rawCount is num
              ? rawCount.toInt()
              : (int.tryParse(rawCount?.toString() ?? '') ?? 1);
          totalPlanned += count;

          final siteName = CanonicalSchema.firstNonEmpty([
            CanonicalSchema.readSiteName(data),
            data['site_name'],
            'Unknown Site',
          ], ignorePlaceholder: false);
          siteTotals[siteName] = (siteTotals[siteName] ?? 0) + count;
        }

        final linkedAuditId = data['linked_audit_id']?.toString().trim();
        if (linkedAuditId != null && linkedAuditId.isNotEmpty) {
          plannedAuditIds.add(linkedAuditId);
          completedPlansByAuditId[linkedAuditId] = data;
        }
      } catch (e) {
        debugPrint('HomeTab: skipping malformed planning doc ${doc.id}: $e');
      }
    }

    // 2. Single pass over audit_submissions
    final siteCompleted = <String, int>{};
    final recentApprovedAudits = <_AuditCardVm>[];
    var actualApproved = 0;
    var totalNcCount = 0;

    for (final doc in auditSnap.docs) {
      try {
        final data = doc.data();
        if (hasStateFilter) {
          final docState = (data['state'] ?? data['state_name'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          if (docState.isNotEmpty && docState != targetState) {
            continue;
          }
        }

        final linkedPlan = completedPlansByAuditId[doc.id];
        final isApproved = _isApprovedAfterManagerReview(data, linkedPlan);
        if (!isApproved) continue;

        final isPlanned = _isPlannedAudit(doc.id, data, plannedAuditIds);
        if (isPlanned) {
          actualApproved++;
          final siteName = CanonicalSchema.firstNonEmpty([
            data['site'],
            data['site_name'],
            CanonicalSchema.readSiteName(data),
            'Unknown Site',
          ], ignorePlaceholder: false);
          if (siteTotals.containsKey(siteName)) {
            siteCompleted[siteName] = (siteCompleted[siteName] ?? 0) + 1;
          }
        }

        if (HomeTab.isAuditInCurrentFY(data)) {
          final site = CanonicalSchema.firstNonEmpty([
            data['site'],
            data['site_name'],
            CanonicalSchema.readSiteName(data),
            'Unknown Site',
          ], ignorePlaceholder: false);
          final rawTurbine = CanonicalSchema.firstNonEmpty([
            data['turbine'],
            data['turbine_id'],
            'Unknown Turbine',
          ], ignorePlaceholder: false);
          final resolvedTurbine = CanonicalSchema.readTurbineName(data);
          final turbineDisplay = resolvedTurbine.isNotEmpty &&
                  !RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(resolvedTurbine)
              ? resolvedTurbine
              : rawTurbine;
          final auditDate = HomeTab.getAuditDate(data);
          final dateStr =
              auditDate != null ? _dateFormat.format(auditDate) : 'No date';
          final rawTs = data['timestamp'];
          final safeTimestamp = rawTs is Timestamp
              ? rawTs
              : (auditDate != null ? Timestamp.fromDate(auditDate) : null);
          final ncCount = _countNcPoints(data);
          totalNcCount += ncCount;

          recentApprovedAudits.add(
            _AuditCardVm(
              doc: doc,
              rawData: data,
              site: site,
              turbineDisplayName: turbineDisplay,
              dateStr: dateStr,
              auditDate: auditDate,
              timestamp: safeTimestamp,
              ncCount: ncCount,
              searchHaystack:
                  '$site $turbineDisplay $rawTurbine $dateStr'.toLowerCase(),
            ),
          );
        }
      } catch (e) {
        debugPrint('HomeTab: skipping malformed audit doc ${doc.id}: $e');
      }
    }

    recentApprovedAudits.sort((a, b) {
      if (a.auditDate == null && b.auditDate == null) return 0;
      if (a.auditDate == null) return 1;
      if (b.auditDate == null) return -1;
      return b.auditDate!.compareTo(a.auditDate!);
    });

    final sites = siteTotals.entries.map((entry) {
      final total = entry.value;
      final completed = siteCompleted[entry.key] ?? 0;
      final pct = total > 0 ? completed / total : 0.0;
      return _SitePerformanceVm(
        siteName: entry.key,
        completed: completed,
        total: total,
        percentage: pct,
      );
    }).toList()
      ..sort((a, b) {
        final pctCmp = a.percentage.compareTo(b.percentage);
        if (pctCmp != 0) return pctCmp;
        return a.siteName.compareTo(b.siteName);
      });

    final completionRate =
        totalPlanned > 0 ? (actualApproved / totalPlanned * 100).round() : 0;

    final nextVm = _HomeDashboardVm(
      totalPlanned: totalPlanned,
      actualApproved: actualApproved,
      pendingCount: math.max(0, totalPlanned - actualApproved),
      completionRate: completionRate,
      sites: sites,
      recentApprovedAudits: recentApprovedAudits,
      totalNcCount: totalNcCount,
    );

    if (mounted) {
      setState(() => _vm = nextVm);
    }
  }

  void _onActivitySearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final q = raw.trim().toLowerCase();
      if (q != _activitySearchQuery) {
        setState(() {
          _activitySearchQuery = q;
          _visibleActivityLimit = _initialActivityLimit;
        });
      }
    });
  }

  @override
  void dispose() {
    _recomputeTimer?.cancel();
    _searchDebounce?.cancel();
    unawaited(_planningSub?.cancel());
    unawaited(_auditSub?.cancel());
    unawaited(_pendingNcSub?.cancel());
    _activitySearchController.dispose();
    super.dispose();
  }

  bool _isPlannedAudit(
    String docId,
    Map<String, dynamic> data,
    Set<String> plannedAuditIds,
  ) {
    if (data['is_unplanned'] == true || data['plan_id'] == 'unplanned') {
      return false;
    }
    final planId = data['plan_id']?.toString().trim();
    final hasValidPlanId =
        planId != null && planId.isNotEmpty && planId != 'unplanned';
    final isMarkedPlanned = data['is_planned'] == true;
    final isLinkedToPlan = plannedAuditIds.contains(docId);
    return hasValidPlanId || isMarkedPlanned || isLinkedToPlan;
  }

  bool _isApprovedAfterManagerReview(
    Map<String, dynamic> data,
    Map<String, dynamic>? linkedPlan,
  ) {
    final adminStatus = data['admin_status']?.toString().trim().toLowerCase();
    final managerStatus = data['manager_status']?.toString().trim().toLowerCase();
    final reviewStatus =
        data['manager_review_status']?.toString().trim().toLowerCase();
    final docStatus = data['status']?.toString().trim().toLowerCase();

    if (adminStatus == 'approved' ||
        managerStatus == 'approved' ||
        reviewStatus == 'approved' ||
        docStatus == 'approved' ||
        docStatus == 'manager_approved' ||
        docStatus == 'completed_approved') {
      return true;
    }

    if (linkedPlan != null) {
      final planAdminStatus =
          linkedPlan['admin_status']?.toString().trim().toLowerCase();
      final planManagerStatus =
          linkedPlan['manager_status']?.toString().trim().toLowerCase();
      final planStatus = linkedPlan['status']?.toString().trim().toLowerCase();
      if (planAdminStatus == 'approved' ||
          planManagerStatus == 'approved' ||
          planStatus == 'approved') {
        return true;
      }
    }

    final auditData = data['audit_data'];
    if (auditData is Map && auditData.isNotEmpty) {
      var hasManagerDecision = false;
      var allDecisionsApproved = true;
      for (final taskEntry in auditData.values) {
        if (taskEntry is Map) {
          final tAdminStatus =
              taskEntry['admin_status']?.toString().trim().toLowerCase();
          if (tAdminStatus != null && tAdminStatus.isNotEmpty) {
            hasManagerDecision = true;
            if (tAdminStatus != 'approved') {
              allDecisionsApproved = false;
            }
          }
        }
      }
      if (hasManagerDecision && allDecisionsApproved) {
        return true;
      }
    }

    return false;
  }

  /// Counts Not OK items without allocating or cloning task maps.
  int _countNcPoints(Map<String, dynamic> auditDocData) {
    final auditData = auditDocData['audit_data'];
    if (auditData is! Map) return 0;
    var count = 0;
    for (final value in auditData.values) {
      if (value is Map) {
        final status = value['status']?.toString().trim().toLowerCase();
        if (status == 'not ok') count++;
      }
    }
    return count;
  }

  List<_SitePerformanceVm> _filteredSites(List<_SitePerformanceVm> allSites) {
    switch (_siteFilter) {
      case _SiteFilter.all:
        return allSites;
      case _SiteFilter.inProgress:
        return allSites.where((s) => s.pctInt > 0 && s.pctInt < 100).toList();
      case _SiteFilter.completed:
        return allSites.where((s) => s.pctInt >= 100).toList();
      case _SiteFilter.notStarted:
        return allSites.where((s) => s.pctInt == 0).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _planningError ?? _auditError;
    if (error != null && (_latestPlanningSnap == null || _latestAuditSnap == null)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Error loading dashboard: $error', textAlign: TextAlign.center),
        ),
      );
    }

    if (_latestPlanningSnap == null || _latestAuditSnap == null) {
      return AppSkeleton.dashboard(context);
    }

    final vm = _vm;
    final filteredSites = _filteredSites(vm.sites);
    final filteredAudits = _activitySearchQuery.isEmpty
        ? vm.recentApprovedAudits
        : vm.recentApprovedAudits
            .where((a) => a.searchHaystack.contains(_activitySearchQuery))
            .toList();
    final visibleAudits = filteredAudits.length > _visibleActivityLimit
        ? filteredAudits.sublist(0, _visibleActivityLimit)
        : filteredAudits;
    final remainingAudits = filteredAudits.length - visibleAudits.length;

    final hasStateSubtitle = widget.assignedState != null &&
        widget.assignedState!.trim().isNotEmpty &&
        widget.assignedState!.trim().toLowerCase() != 'all';

    return ColoredBox(
      color: AppDesignTokens.canvas(context),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dashboard Overview',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: AppDesignTokens.primaryText(context),
                              ),
                            ),
                            if (hasStateSubtitle) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.assignedState!.trim(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppDesignTokens.mutedText(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      _buildFyBadge(context),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Contextual Pending NC Banner (shown only when actionable NCs exist)
                  if ((widget.pendingNcCountOverride ?? _pendingNcCount) > 0 &&
                      (widget.omsProfile ?? _omsProfile) != null) ...[
                    _buildPendingNcBanner(
                      context,
                      widget.omsProfile ?? _omsProfile!,
                      widget.pendingNcCountOverride ?? _pendingNcCount,
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Modern Hero Summary Card
                  _buildHeroSummaryCard(context, vm),
                  const SizedBox(height: 22),

                  // Site Performance Section Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Site Performance',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: AppDesignTokens.primaryText(context),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppDesignTokens.subtleSurface(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppDesignTokens.hairlineBorder(context),
                          ),
                        ),
                        child: Text(
                          '${filteredSites.length} Site${filteredSites.length == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.mutedText(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (vm.sites.length >= 3) ...[
                    const SizedBox(height: 10),
                    _buildSiteFilterStrip(context),
                  ],
                  const SizedBox(height: 12),
                  if (filteredSites.isEmpty)
                    _buildEmptyCard(
                      context,
                      icon: Icons.wind_power_outlined,
                      title: 'No sites match this filter',
                      subtitle: 'Try selecting "All" to view every planned site.',
                    ),
                ],
              ),
            ),
          ),

          // Lazy Site Performance List
          if (filteredSites.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: filteredSites.length,
                itemBuilder: (context, index) => _buildSitePerformanceRow(
                  context: context,
                  site: filteredSites[index],
                ),
              ),
            ),

          // Recent Activity Section Header + Optional Search
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Recent Activity',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: AppDesignTokens.primaryText(context),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppDesignTokens.brandColor(context)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${filteredAudits.length} Audit${filteredAudits.length == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.brandColor(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Approved audits & NC summary for $_fyLabel (${vm.totalNcCount} NC points)',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  if (vm.recentApprovedAudits.length > 5) ...[
                    const SizedBox(height: 12),
                    _buildActivitySearchField(context),
                  ],
                  const SizedBox(height: 12),
                  if (visibleAudits.isEmpty)
                    _buildEmptyCard(
                      context,
                      icon: Icons.assignment_turned_in_outlined,
                      title: _activitySearchQuery.isNotEmpty
                          ? 'No matching audits found'
                          : 'No approved audits found for $_fyLabel',
                      subtitle: _activitySearchQuery.isNotEmpty
                          ? 'Try a different site, turbine, or date keyword.'
                          : 'Approved audits and their NC points will appear here once reviewed by the manager.',
                    ),
                ],
              ),
            ),
          ),

          // Lazy Recent Activity List
          if (visibleAudits.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: visibleAudits.length,
                itemBuilder: (context, index) => _ExpandableAuditCard(
                  vm: visibleAudits[index],
                ),
              ),
            ),

          if (remainingAudits > 0)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              sliver: SliverToBoxAdapter(
                child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _visibleActivityLimit += _activityLimitStep;
                    });
                  },
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text('Show more ($remainingAudits remaining)'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppDesignTokens.brandColor(context),
                    side: BorderSide(
                      color: AppDesignTokens.brandColor(context)
                          .withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),

          // Floating bottom navigation bar clearance
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 20),
          ),
        ],
      ),
    );
  }

  Widget _buildFyBadge(BuildContext context) {
    final brand = AppDesignTokens.brandColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: brand.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: brand.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.calendar_today_rounded, size: 13, color: brand),
          const SizedBox(width: 5),
          Text(
            _fyLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: brand,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingNcBanner(
    BuildContext context,
    OmsUserProfile profile,
    int count,
  ) {
    const color = AppDesignTokens.primaryTeal;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (widget.onOpenNcReview != null) {
            widget.onOpenNcReview!();
            return;
          }
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => OmsReviewQueueScreen(userProfile: profile),
            ),
          );
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.fact_check_outlined,
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count NC Closures Pending Verification',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    Text(
                      profile.isManager
                          ? 'Tap to open Manager NC Approvals'
                          : 'Tap to verify OMS site closures',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroSummaryCard(BuildContext context, _HomeDashboardVm vm) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progress = (vm.completionRate / 100.0).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF0F3D3E), Color(0xFF164E63)]
              : const [Color(0xFF00897B), Color(0xFF0E7490)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00897B).withValues(alpha: isDark ? 0.20 : 0.24),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          // Circular Completion Ring (no truncated "Completion R..." label)
          Expanded(
            flex: 5,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RepaintBoundary(
                  child: SizedBox(
                    width: 100,
                    height: 100,
                    child: CustomPaint(
                      painter: _CompletionRingPainter(
                        progress: progress,
                        trackColor: Colors.white.withValues(alpha: 0.20),
                        progressColor: Colors.white,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${vm.completionRate}%',
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -0.6,
                              ),
                            ),
                            Text(
                              'Done',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Completion Rate',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 112,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: Colors.white.withValues(alpha: 0.20),
          ),
          // Planned / Approved / Pending breakdown
          Expanded(
            flex: 6,
            child: Column(
              children: [
                _buildHeroStatRow(
                  icon: Icons.assignment_outlined,
                  label: 'Total Planned',
                  value: '${vm.totalPlanned}',
                ),
                const SizedBox(height: 10),
                _buildHeroStatRow(
                  icon: Icons.check_circle_outline_rounded,
                  label: 'Approved',
                  value: '${vm.actualApproved}',
                ),
                const SizedBox(height: 10),
                _buildHeroStatRow(
                  icon: Icons.schedule_rounded,
                  label: 'Pending',
                  value: '${vm.pendingCount}',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStatRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 17),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.90),
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteFilterStrip(BuildContext context) {
    final brand = AppDesignTokens.brandColor(context);
    const filters = [
      (_SiteFilter.all, 'All'),
      (_SiteFilter.inProgress, 'In Progress'),
      (_SiteFilter.completed, 'Completed'),
      (_SiteFilter.notStarted, 'Not Started'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < filters.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoiceChip(
              label: Text(filters[i].$2),
              selected: _siteFilter == filters[i].$1,
              onSelected: (_) {
                if (_siteFilter != filters[i].$1) {
                  setState(() => _siteFilter = filters[i].$1);
                }
              },
              visualDensity: VisualDensity.compact,
              selectedColor: brand.withValues(alpha: 0.15),
              backgroundColor: AppDesignTokens.cardSurface(context),
              side: BorderSide(
                color: _siteFilter == filters[i].$1
                    ? brand
                    : AppDesignTokens.hairlineBorder(context),
              ),
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _siteFilter == filters[i].$1
                    ? brand
                    : AppDesignTokens.mutedText(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSitePerformanceRow({
    required BuildContext context,
    required _SitePerformanceVm site,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pctInt = site.pctInt;
    final Color statusColor;
    if (pctInt >= 80) {
      statusColor = const Color(0xFF10B981);
    } else if (pctInt >= 40) {
      statusColor = const Color(0xFFF59E0B);
    } else {
      statusColor = const Color(0xFF0284C7);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.wind_power_rounded, color: statusColor, size: 17),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      site.siteName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${site.completed} of ${site.total} audits completed',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: statusColor.withValues(alpha: 0.30)),
                ),
                child: Text(
                  '$pctInt%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: site.percentage.clamp(0.0, 1.0),
              backgroundColor: statusColor.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivitySearchField(BuildContext context) {
    final brand = AppDesignTokens.brandColor(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _activitySearchController,
      builder: (context, value, _) {
        return TextField(
          controller: _activitySearchController,
          onChanged: _onActivitySearchChanged,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Filter audits by site, turbine, or date...',
            hintStyle: TextStyle(
              fontSize: 12.5,
              color: AppDesignTokens.mutedText(context),
            ),
            prefixIcon: Icon(Icons.search_rounded, size: 19, color: brand),
            suffixIcon: value.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _searchDebounce?.cancel();
                      _activitySearchController.clear();
                      setState(() {
                        _activitySearchQuery = '';
                        _visibleActivityLimit = _initialActivityLimit;
                      });
                    },
                  )
                : null,
            isDense: true,
            filled: true,
            fillColor: AppDesignTokens.cardSurface(context),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: brand, width: 1.5),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 38, color: AppDesignTokens.mutedText(context)),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.primaryText(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: AppDesignTokens.mutedText(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompletionRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;

  _CompletionRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 9.0;
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (!radius.isFinite || radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    final safeProgress = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    if (safeProgress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * safeProgress,
        false,
        Paint()
          ..color = progressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CompletionRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

class _ExpandableAuditCard extends StatefulWidget {
  final _AuditCardVm vm;

  const _ExpandableAuditCard({required this.vm});

  @override
  State<_ExpandableAuditCard> createState() => _ExpandableAuditCardState();
}

class _ExpandableAuditCardState extends State<_ExpandableAuditCard> {
  bool _isExpanded = false;
  List<Map<String, dynamic>>? _cachedNcPoints;

  @override
  void didUpdateWidget(covariant _ExpandableAuditCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.vm.rawData, widget.vm.rawData)) {
      _cachedNcPoints = null;
    }
  }

  /// Lazily extracts and caches NC point maps only when the card is expanded.
  List<Map<String, dynamic>> _getNcPoints() {
    if (_cachedNcPoints != null) return _cachedNcPoints!;
    final ncList = <Map<String, dynamic>>[];
    final auditData = widget.vm.rawData['audit_data'];
    if (auditData is Map) {
      for (final entry in auditData.entries) {
        final raw = entry.value;
        if (raw is! Map) continue;
        final status = raw['status']?.toString().trim().toLowerCase();
        if (status != 'not ok') continue;

        final task = Map<String, dynamic>.from(raw);
        final photoList = <String>[];
        if (task['photos'] is List) {
          for (final p in task['photos'] as List) {
            final url = p?.toString().trim() ?? '';
            if (url.isNotEmpty && !photoList.contains(url)) {
              photoList.add(url);
            }
          }
        }
        for (final url in CanonicalSchema.readClosurePhotos(task)) {
          if (!photoList.contains(url)) photoList.add(url);
        }
        for (final url in CanonicalSchema.readAuditPhotos(task)) {
          if (!photoList.contains(url)) photoList.add(url);
        }
        task['taskId'] = entry.key;
        task['collected_photos'] = photoList;
        ncList.add(task);
      }
    }
    _cachedNcPoints = ncList;
    return ncList;
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final hasNc = vm.ncCount > 0;
    final borderColor = hasNc
        ? const Color(0xFFEF4444).withValues(alpha: 0.30)
        : const Color(0xFF10B981).withValues(alpha: 0.30);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _isExpanded = !_isExpanded),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppDesignTokens.brandColor(context)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.wind_power_rounded,
                        color: AppDesignTokens.brandColor(context),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${vm.site} - ${vm.turbineDisplayName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.primaryText(context),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 12,
                                color: AppDesignTokens.mutedText(context),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                vm.dateStr,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppDesignTokens.mutedText(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppDesignTokens.badgeColors(
                                  context,
                                  CleanBadgeTone.approved,
                                ).bg,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: AppDesignTokens.badgeColors(
                                    context,
                                    CleanBadgeTone.approved,
                                  ).border,
                                ),
                              ),
                              child: Text(
                                'Approved',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppDesignTokens.badgeColors(
                                    context,
                                    CleanBadgeTone.approved,
                                  ).fg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _isExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: AppDesignTokens.mutedText(context),
                              size: 20,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: hasNc
                                ? AppDesignTokens.badgeColors(
                                    context,
                                    CleanBadgeTone.correction,
                                  ).bg
                                : AppDesignTokens.badgeColors(
                                    context,
                                    CleanBadgeTone.approved,
                                  ).bg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: hasNc
                                  ? AppDesignTokens.badgeColors(
                                      context,
                                      CleanBadgeTone.correction,
                                    ).border
                                  : AppDesignTokens.badgeColors(
                                      context,
                                      CleanBadgeTone.approved,
                                    ).border,
                            ),
                          ),
                          child: Text(
                            hasNc
                                ? '${vm.ncCount} NC Point${vm.ncCount > 1 ? 's' : ''}'
                                : 'All OK (0 NC)',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: hasNc
                                  ? AppDesignTokens.badgeColors(
                                      context,
                                      CleanBadgeTone.correction,
                                    ).fg
                                  : AppDesignTokens.badgeColors(
                                      context,
                                      CleanBadgeTone.approved,
                                    ).fg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (_isExpanded) ..._buildExpandedContent(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildExpandedContent(BuildContext context) {
    final vm = widget.vm;
    final ncPoints = _getNcPoints();
    final hasNc = ncPoints.isNotEmpty;

    return [
      const SizedBox(height: 12),
      Divider(height: 1, color: AppDesignTokens.hairlineBorder(context)),
      const SizedBox(height: 12),
      if (hasNc) ...[
        Text(
          'Non-Conformance Points:',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.badgeColors(
              context,
              CleanBadgeTone.correction,
            ).fg,
          ),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < ncPoints.length; i++)
          _buildNcPointItem(context, ncPoints[i], i),
      ] else
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: AppDesignTokens.badgeColors(
              context,
              CleanBadgeTone.approved,
            ).bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                color: AppDesignTokens.badgeColors(
                  context,
                  CleanBadgeTone.approved,
                ).fg,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'No non-conformance points found. This audit is 100% compliant.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.approved,
                    ).fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () {
            final rawAuditData = vm.rawData['audit_data'];
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (context) => AuditDetailsScreen(
                  auditData: rawAuditData is Map
                      ? Map<String, dynamic>.from(rawAuditData)
                      : <String, dynamic>{},
                  siteName: vm.site,
                  turbineName: vm.turbineDisplayName,
                  timestamp: vm.timestamp,
                ),
              ),
            );
          },
          icon: const Icon(Icons.visibility_outlined, size: 16),
          label: const Text(
            'View Full Audit Details',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
    ];
  }

  Widget _buildNcPointItem(
    BuildContext context,
    Map<String, dynamic> nc,
    int index,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subCategory = CanonicalSchema.readSubCategory(nc);
    final observation = CanonicalSchema.readObservation(nc);
    final displayObservation =
        observation.isNotEmpty ? observation : 'No NC observation recorded.';
    final remarks = (nc['remarks'] ?? '').toString().trim();
    final photos = (nc['collected_photos'] as List<String>?) ?? const [];
    final isCorrected = CanonicalSchema.isClosedDuringAudit(nc);
    final closureRemark = CanonicalSchema.readClosureRemark(nc);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF262A33) : const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(color: Colors.red.shade600, width: 3.5),
          top: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
          right: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
          bottom: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.correction,
                  ).bg,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).border,
                  ),
                ),
                child: Text(
                  'NC #${index + 1}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).fg,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  displayObservation,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.primaryText(context),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.correction,
                  ).bg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).border,
                  ),
                ),
                child: Text(
                  'Not OK',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).fg,
                  ),
                ),
              ),
            ],
          ),
          if (subCategory.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.folder_outlined,
                  size: 13,
                  color: AppDesignTokens.brandColor(context),
                ),
                const SizedBox(width: 4),
                Text(
                  subCategory,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppDesignTokens.brandColor(context),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
          if (remarks.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Remarks: ',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  TextSpan(
                    text: remarks,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (isCorrected) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppDesignTokens.badgeColors(
                  context,
                  CleanBadgeTone.approved,
                ).bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.approved,
                  ).border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 14,
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.approved,
                    ).fg,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      closureRemark.isNotEmpty
                          ? 'Closure During Audit: $closureRemark'
                          : 'Closure During Audit',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppDesignTokens.badgeColors(
                          context,
                          CleanBadgeTone.approved,
                        ).fg,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: 13,
                  color: AppDesignTokens.mutedText(context),
                ),
                const SizedBox(width: 4),
                Text(
                  'Photos (${photos.length}) - Tap to enlarge',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppDesignTokens.mutedText(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (context, idx) => const SizedBox(width: 8),
                itemBuilder: (context, photoIndex) {
                  final photoUrl = photos[photoIndex];
                  return GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (context) => PhotoViewerScreen(
                            photos: photos,
                            initialIndex: photoIndex,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppDesignTokens.hairlineBorder(context),
                        ),
                        color: AppDesignTokens.subtleSurface(context),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildPhotoImage(photoUrl),
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Icon(
                                  Icons.zoom_in,
                                  size: 13,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhotoImage(String photoUrl) {
    if (photoUrl.startsWith('http://') || photoUrl.startsWith('https://')) {
      return Image.network(
        photoUrl,
        fit: BoxFit.cover,
        cacheWidth: 200,
        filterQuality: FilterQuality.low,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: AppDesignTokens.subtleSurface(context),
            child: const Center(
              child: Icon(Icons.broken_image, size: 22, color: Colors.grey),
            ),
          );
        },
      );
    }
    return Container(
      color: AppDesignTokens.subtleSurface(context),
      child: const Center(
        child: Icon(Icons.image, size: 22, color: Colors.grey),
      ),
    );
  }
}
