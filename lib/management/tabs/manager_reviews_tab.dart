import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../oms/models/oms_nc_item.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../oms/services/oms_nc_repository.dart';
import '../../oms/tabs/oms_nc_queue_tab.dart';
import '../../widgets/app_skeleton.dart';
import '../screens/manager_audit_review_screen.dart';
import '../services/manager_audit_service.dart';

/// Audit Review queue tab for Manager, Admin, and SuperAdmin roles.
class ManagerReviewsTab extends StatefulWidget {
  /// Active management session.
  final UserSession session;

  /// Live list of accessible audit submissions.
  final List<AuditSubmissionItem> audits;

  /// Whether stream is still loading initial data.
  final bool isLoading;

  /// Selected segment index (`0: Pending`, `1: Correction`, `2: Approved`, `3: All`).
  final int selectedSegment;

  /// Notifies parent shell when segment changes.
  final ValueChanged<int> onSegmentChanged;

  /// Creates a [ManagerReviewsTab].
  const ManagerReviewsTab({
    required this.session,
    required this.audits,
    required this.isLoading,
    required this.selectedSegment,
    required this.onSegmentChanged,
    super.key,
  });

  @override
  State<ManagerReviewsTab> createState() => _ManagerReviewsTabState();
}

class _ManagerReviewsTabState extends State<ManagerReviewsTab> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  int _reviewMode = 0; // 0 = Audit Reviews, 1 = NC Approvals
  String _searchQuery = '';
  String? _selectedState;
  String? _selectedSite;
  String? _selectedModel;
  String? _selectedAuditor;
  late OmsUserProfile _omsProfile;
  late Stream<OmsNcFeedSnapshot> _ncFeedStream;

  List<AuditSubmissionItem>? _lastAudits;
  int? _lastSegment;
  String? _lastSearch;
  String? _lastState;
  String? _lastSite;
  String? _lastModel;
  String? _lastAuditor;
  int _cachedPendingCount = 0;
  int _cachedCorrectionCount = 0;
  int _cachedApprovedCount = 0;
  List<String> _cachedStates = const [];
  List<String> _cachedSites = const [];
  List<String> _cachedModels = const [];
  List<String> _cachedAuditors = const [];
  List<AuditSubmissionItem> _cachedFiltered = const [];

  @override
  void initState() {
    super.initState();
    _initNcFeed();
  }

  @override
  void didUpdateWidget(covariant ManagerReviewsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.actorId != widget.session.actorId ||
        oldWidget.session.assignedState != widget.session.assignedState) {
      _initNcFeed();
    }
  }

  void _initNcFeed() {
    _omsProfile = OmsUserProfile(
      uid: widget.session.actorId,
      name: widget.session.name,
      email: widget.session.email,
      employeeId: widget.session.username,
      role: OmsUserRole.manager,
      roleDisplay: widget.session.roleLabel,
      teamType: 'management',
      assignedState: widget.session.assignedState ?? '',
      assignedStateId: widget.session.assignedStateId ?? '',
      assignedSites: widget.session.assignedSites,
      assignedSiteIds: widget.session.assignedSiteIds,
    );
    _ncFeedStream = OmsNcRepository.instance.watchNcFeed(_omsProfile);
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final q = raw.trim().toLowerCase();
      if (q != _searchQuery) {
        setState(() => _searchQuery = q);
      }
    });
  }

  void _refreshMemoized() {
    final auditsChanged = !identical(_lastAudits, widget.audits);
    if (!auditsChanged &&
        _lastSegment == widget.selectedSegment &&
        _lastSearch == _searchQuery &&
        _lastState == _selectedState &&
        _lastSite == _selectedSite &&
        _lastModel == _selectedModel &&
        _lastAuditor == _selectedAuditor) {
      return;
    }

    if (auditsChanged) {
      var pending = 0;
      var correction = 0;
      var approved = 0;
      final stateSet = <String>{};
      final auditorSet = <String>{};
      for (final a in widget.audits) {
        switch (a.bucket) {
          case AuditReviewBucket.pendingReview:
            pending++;
            break;
          case AuditReviewBucket.correction:
            correction++;
            break;
          case AuditReviewBucket.approved:
            approved++;
            break;
          case AuditReviewBucket.selfReview:
            break;
        }
        if (a.state.isNotEmpty) stateSet.add(a.state);
        if (a.auditorName.isNotEmpty) auditorSet.add(a.auditorName);
      }
      _cachedPendingCount = pending;
      _cachedCorrectionCount = correction;
      _cachedApprovedCount = approved;
      _cachedStates = stateSet.toList()..sort();
      _cachedAuditors = auditorSet.toList()..sort();
    }

    final siteSet = <String>{};
    final modelSet = <String>{};
    final filtered = <AuditSubmissionItem>[];
    for (final a in widget.audits) {
      final matchesStateOpt = _selectedState == null || a.state == _selectedState;
      if (matchesStateOpt && a.site.isNotEmpty) siteSet.add(a.site);
      final matchesSiteOpt = _selectedSite == null || a.site == _selectedSite;
      if (matchesStateOpt && matchesSiteOpt && a.turbineModel.isNotEmpty) {
        modelSet.add(a.turbineModel);
      }

      switch (widget.selectedSegment) {
        case 0:
          if (a.bucket != AuditReviewBucket.pendingReview) continue;
          break;
        case 1:
          if (a.bucket != AuditReviewBucket.correction) continue;
          break;
        case 2:
          if (a.bucket != AuditReviewBucket.approved) continue;
          break;
      }

      if (!matchesStateOpt) continue;
      if (!matchesSiteOpt) continue;
      if (_selectedModel != null && a.turbineModel != _selectedModel) continue;
      if (_selectedAuditor != null && a.auditorName != _selectedAuditor) {
        continue;
      }
      if (_searchQuery.isNotEmpty) {
        final matches = a.site.toLowerCase().contains(_searchQuery) ||
            a.turbine.toLowerCase().contains(_searchQuery) ||
            a.auditorName.toLowerCase().contains(_searchQuery) ||
            a.turbineModel.toLowerCase().contains(_searchQuery) ||
            a.state.toLowerCase().contains(_searchQuery);
        if (!matches) continue;
      }
      filtered.add(a);
    }

    _cachedSites = siteSet.toList()..sort();
    _cachedModels = modelSet.toList()..sort();
    _cachedFiltered = filtered;
    _lastAudits = widget.audits;
    _lastSegment = widget.selectedSegment;
    _lastSearch = _searchQuery;
    _lastState = _selectedState;
    _lastSite = _selectedSite;
    _lastModel = _selectedModel;
    _lastAuditor = _selectedAuditor;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildModeSwitcher(int ncPendingCount) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final brand = AppDesignTokens.brandColor(context);

    Widget buildTab(String label, int idx, {int? badgeCount}) {
      final selected = _reviewMode == idx;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _reviewMode = idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? brand : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? Colors.white
                          : (isDark ? Colors.white70 : const Color(0xFF475569)),
                    ),
                  ),
                ),
                if (badgeCount != null && badgeCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.24)
                          : const Color(0xFFD32F2F),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppDesignTokens.subtleSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Row(
        children: [
          buildTab('Audit Reviews', 0),
          buildTab('NC Approvals', 1, badgeCount: ncPendingCount),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _omsProfile;
    return StreamBuilder<OmsNcFeedSnapshot>(
      stream: _ncFeedStream,
      builder: (context, ncSnap) {
        final ncFeed = ncSnap.data;
        final ncPendingCount = ncFeed == null
            ? 0
            : ncFeed.items
                .where((item) => item.stage.canRoleAct(profile.role))
                .length;

        if (_reviewMode == 1) {
          return Container(
            color: AppDesignTokens.canvas(context),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: _buildModeSwitcher(ncPendingCount),
                ),
                Expanded(
                  child: ncSnap.hasError
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Error loading NC approvals: ${ncSnap.error}',
                            ),
                          ),
                        )
                      : ncFeed == null
                          ? AppSkeleton.list(context)
                          : OmsNcQueueTab(
                              userProfile: profile,
                              feed: ncFeed,
                            ),
                ),
              ],
            ),
          );
        }

        return _buildAuditReviewsBody(context, ncPendingCount);
      },
    );
  }

  Widget _buildAuditReviewsBody(BuildContext context, int ncPendingCount) {
    if (widget.isLoading && widget.audits.isEmpty) {
      return AppSkeleton.list(context);
    }

    _refreshMemoized();
    final pendingCount = _cachedPendingCount;
    final correctionCount = _cachedCorrectionCount;
    final approvedCount = _cachedApprovedCount;
    final states = _cachedStates;
    final sites = _cachedSites;
    final models = _cachedModels;
    final auditors = _cachedAuditors;
    final filtered = _cachedFiltered;

    final hasActiveFilters = _selectedState != null ||
        _selectedSite != null ||
        _selectedModel != null ||
        _selectedAuditor != null ||
        _searchQuery.isNotEmpty;

    return Container(
      color: AppDesignTokens.canvas(context),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              children: [
                _buildModeSwitcher(ncPendingCount),
                const SizedBox(height: 10),
                CleanSegmentedBar(
                  selectedIndex: widget.selectedSegment,
                  onChanged: widget.onSegmentChanged,
                  items: [
                    CleanSegmentItem(label: 'Pending', count: pendingCount),
                    CleanSegmentItem(
                      label: 'Correction',
                      count: correctionCount,
                    ),
                    CleanSegmentItem(label: 'Approved', count: approvedCount),
                    CleanSegmentItem(label: 'All', count: widget.audits.length),
                  ],
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, value, _) {
                    return TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      decoration: InputDecoration(
                        hintText: 'Search by site, turbine, model, or auditor',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: AppDesignTokens.mutedText(context),
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: AppDesignTokens.brandColor(context),
                        ),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchDebounce?.cancel();
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: AppDesignTokens.cardSurface(context),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppDesignTokens.hairlineBorder(context),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppDesignTokens.hairlineBorder(context),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppDesignTokens.brandColor(context),
                            width: 1.5,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (hasActiveFilters) ...[
                  CleanFilterChip(
                    label: 'Reset Filters',
                    onTap: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        _selectedState = null;
                        _selectedSite = null;
                        _selectedModel = null;
                        _selectedAuditor = null;
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.session.hasAllStateAccess) ...[
                  CleanFilterChip(
                    label: 'State',
                    selectedValue: _selectedState,
                    onTap: () => _openOptionPicker(
                      title: 'Select State',
                      options: states,
                      current: _selectedState,
                      onSelected: (val) => setState(() {
                        _selectedState = val;
                        _selectedSite = null;
                        _selectedModel = null;
                      }),
                    ),
                    onClear: () => setState(() {
                      _selectedState = null;
                      _selectedSite = null;
                      _selectedModel = null;
                    }),
                  ),
                  const SizedBox(width: 8),
                ],
                CleanFilterChip(
                  label: 'Site',
                  selectedValue: _selectedSite,
                  onTap: () => _openOptionPicker(
                    title: 'Select Site',
                    options: sites,
                    current: _selectedSite,
                    onSelected: (val) => setState(() {
                      _selectedSite = val;
                      _selectedModel = null;
                    }),
                  ),
                  onClear: () => setState(() {
                    _selectedSite = null;
                    _selectedModel = null;
                  }),
                ),
                const SizedBox(width: 8),
                CleanFilterChip(
                  label: 'Model',
                  selectedValue: _selectedModel,
                  onTap: () => _openOptionPicker(
                    title: 'Select WTG Model',
                    options: models,
                    current: _selectedModel,
                    onSelected: (val) => setState(() => _selectedModel = val),
                  ),
                  onClear: () => setState(() => _selectedModel = null),
                ),
                const SizedBox(width: 8),
                CleanFilterChip(
                  label: 'Auditor',
                  selectedValue: _selectedAuditor,
                  onTap: () => _openOptionPicker(
                    title: 'Select Auditor',
                    options: auditors,
                    current: _selectedAuditor,
                    onSelected: (val) =>
                        setState(() => _selectedAuditor = val),
                  ),
                  onClear: () => setState(() => _selectedAuditor = null),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      MediaQuery.paddingOf(context).bottom + 20,
                    ),
                    children: const [
                      CleanEmptyState(title: 'No audits in this view'),
                    ],
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      MediaQuery.paddingOf(context).bottom + 20,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) =>
                        _buildAuditCard(context, filtered[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditCard(BuildContext context, AuditSubmissionItem audit) {
    final summary = audit.scoreSummary;

    final (String pillLabel, CleanBadgeTone pillTone) = switch (audit.bucket) {
      AuditReviewBucket.pendingReview => (
          'Pending Review',
          CleanBadgeTone.pending,
        ),
      AuditReviewBucket.correction => (
          'Correction',
          CleanBadgeTone.correction,
        ),
      AuditReviewBucket.approved => ('Approved', CleanBadgeTone.approved),
      AuditReviewBucket.selfReview => ('Self Review', CleanBadgeTone.neutral),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ManagerAuditReviewScreen(
                  item: audit,
                  session: widget.session,
                ),
              ),
            );
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppDesignTokens.cardSurface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppDesignTokens.hairlineBorder(context),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${audit.site} - ${audit.turbine}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.primaryText(context),
                            ),
                          ),
                          if (audit.turbineModel.isNotEmpty ||
                              audit.state.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              [audit.turbineModel, audit.state]
                                  .where((s) => s.isNotEmpty)
                                  .join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppDesignTokens.mutedText(context),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    CleanStatusPill(
                      label: pillLabel,
                      tone: pillTone,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                CleanKeyValueGrid(
                  columns: 2,
                  items: [
                    CleanKeyValue(label: 'Auditor', value: audit.auditorName),
                    CleanKeyValue(
                      label: 'Date',
                      value: DateFormat('dd MMM yyyy').format(audit.auditDate),
                    ),
                    CleanKeyValue(
                      label: 'Overall Score',
                      value:
                          '${summary.overallScore}/15 (${summary.overallCompliance.round()}%)',
                    ),
                    CleanKeyValue(
                      label: 'Workman Score',
                      value:
                          '${summary.workmanScore}/15 (${summary.workmanCompliance.round()}%)',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (summary.totalNcCount == 0)
                      const CleanStatusPill(
                        label: '0 NCs',
                        tone: CleanBadgeTone.approved,
                        compact: true,
                      )
                    else ...[
                      if (summary.cfCount > 0)
                        CleanStatusPill(
                          label: 'CF ${summary.cfCount}',
                          tone: CleanBadgeTone.cf,
                          compact: true,
                        ),
                      if (summary.mcfCount > 0)
                        CleanStatusPill(
                          label: 'MCF ${summary.mcfCount}',
                          tone: CleanBadgeTone.mcf,
                          compact: true,
                        ),
                      if (summary.aobsCount > 0)
                        CleanStatusPill(
                          label: 'Aobs ${summary.aobsCount}',
                          tone: CleanBadgeTone.aobs,
                          compact: true,
                        ),
                      if (summary.onSpotClosedCount > 0)
                        CleanStatusPill(
                          label:
                              'Closure During Audit ${summary.onSpotClosedCount}',
                          tone: CleanBadgeTone.info,
                          compact: true,
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openOptionPicker({
    required String title,
    required List<String> options,
    required String? current,
    required ValueChanged<String?> onSelected,
  }) async {
    var sheetSearch = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = sheetSearch.isEmpty
                ? options
                : options
                    .where((o) =>
                        o.toLowerCase().contains(sheetSearch.toLowerCase()))
                    .toList();
            return SizedBox(
              height: MediaQuery.of(context).size.height * 0.58,
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                      child: CleanSectionHeader(
                        title: title,
                        trailingText: current != null ? 'Clear' : null,
                        onTrailingTap: current != null
                            ? () {
                                onSelected(null);
                                Navigator.pop(sheetCtx);
                              }
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: TextField(
                        onChanged: (v) =>
                            setSheetState(() => sheetSearch = v.trim()),
                        decoration: InputDecoration(
                          hintText: 'Search...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 19),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('No options found'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (c, idx) {
                                final val = filtered[idx];
                                final isSelected = val == current;
                                return ListTile(
                                  title: Text(
                                    val,
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? AppDesignTokens.brandColor(context)
                                          : AppDesignTokens.primaryText(
                                              context,
                                            ),
                                    ),
                                  ),
                                  onTap: () {
                                    onSelected(val);
                                    Navigator.pop(sheetCtx);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
