import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/audit_nc_id_service.dart';
import '../../utils/canonical_schema.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../screens/oms_nc_main_categories_screen.dart';
import '../services/oms_nc_repository.dart';
import '../widgets/oms_page_route.dart';
import 'oms_dashboard_tab.dart';

/// Role-tailored NC Closure & Review queue supporting Turbine Cards and Flat List views.
class OmsNcQueueTab extends StatefulWidget {
  final OmsUserProfile userProfile;
  final OmsNcFeedSnapshot feed;
  final OmsQueueFilterRequest? pendingFilterRequest;
  final VoidCallback? onFilterConsumed;

  const OmsNcQueueTab({
    required this.userProfile,
    required this.feed,
    this.pendingFilterRequest,
    this.onFilterConsumed,
    super.key,
  });

  @override
  State<OmsNcQueueTab> createState() => _OmsNcQueueTabState();
}

class _OmsNcQueueTabState extends State<OmsNcQueueTab> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _debouncedQuery = '';
  int _selectedSegment = 0;
  String _selectedSeverity = 'All';
  bool _reworkOnly = false;
  NcWorkflowStage? _stageFilter;
  String? _selectedManagerState;
  String? _selectedManagerSite;

  OmsNcFeedSnapshot? _lastFeed;
  OmsUserRole? _lastRole;
  int? _lastSegment;
  String? _lastSeverity;
  bool? _lastReworkOnly;
  NcWorkflowStage? _lastStageFilter;
  String? _lastQuery;
  List<int> _cachedCounts = const [0, 0, 0];
  List<List<OmsNcItem>> _cachedGroupedEntries = const [];

  @override
  void initState() {
    super.initState();
    _applyPendingFilter(widget.pendingFilterRequest);
  }

  @override
  void didUpdateWidget(covariant OmsNcQueueTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pendingFilterRequest != null &&
        widget.pendingFilterRequest != oldWidget.pendingFilterRequest) {
      _applyPendingFilter(widget.pendingFilterRequest);
    }
  }

  void _applyPendingFilter(OmsQueueFilterRequest? req) {
    if (req == null) return;
    _selectedSegment = req.initialSegmentIndex;
    _stageFilter = req.stageFilter;
    _selectedSeverity = req.severityFilter ?? 'All';
    _reworkOnly = req.stageFilter?.isRework == true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onFilterConsumed?.call();
    });
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final normalized = raw.trim().toLowerCase();
      if (_debouncedQuery != normalized) {
        setState(() => _debouncedQuery = normalized);
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<String> get _segmentLabels {
    switch (widget.userProfile.role) {
      case OmsUserRole.siteEngineer:
        return const ['Open NC', 'In Review', 'Completed'];
      case OmsUserRole.siteIncharge:
        return const ['My Review', 'Site Open', 'Forwarded'];
      case OmsUserRole.auditor:
        return const ['Pending Verify', 'Returned', 'Verified'];
      case OmsUserRole.manager:
        return const ['Pending Approval', 'Returned', 'Approved'];
    }
  }

  bool _matchesSegment(OmsNcItem item, int seg) {
    switch (widget.userProfile.role) {
      case OmsUserRole.siteEngineer:
        if (seg == 0) return item.stage.canEngineerAct;
        if (seg == 1) return item.stage.isInReview;
        return item.stage.isClosed;
      case OmsUserRole.siteIncharge:
        if (seg == 0) return item.stage.canInchargeAct;
        if (seg == 1) return item.stage.canEngineerAct;
        return item.stage == NcWorkflowStage.pendingAuditor ||
            item.stage == NcWorkflowStage.pendingManager ||
            item.stage.isClosed;
      case OmsUserRole.auditor:
        if (seg == 0) return item.stage.canAuditorAct;
        if (seg == 1) {
          final retRole = item.returnedByRole.trim().toLowerCase();
          return item.stage.isRework &&
              (retRole.contains('auditor') || retRole.isEmpty);
        }
        return item.stage == NcWorkflowStage.pendingManager ||
            item.stage.isClosed;
      case OmsUserRole.manager:
        if (seg == 0) return item.stage.canManagerAct;
        if (seg == 1) {
          final retRole = item.returnedByRole.trim().toLowerCase();
          return item.stage.isRework && retRole.contains('manager');
        }
        return item.stage.isClosed;
    }
  }

  bool _matchesActiveFilters(OmsNcItem item) {
    if (!_matchesSegment(item, _selectedSegment)) return false;
    if (_stageFilter != null && item.stage != _stageFilter) return false;
    if (_selectedSeverity != 'All' &&
        item.severity.toUpperCase() != _selectedSeverity.toUpperCase()) {
      return false;
    }
    if (_reworkOnly && !item.stage.isRework) return false;
    if (_debouncedQuery.isNotEmpty) {
      final haystack =
          '${item.ncUniqueId} ${item.auditUniqueId} ${item.turbine} ${item.site} ${item.observation} ${item.ncCategory} ${item.subCategory} ${item.mainCategory}'
              .toLowerCase();
      if (!haystack.contains(_debouncedQuery)) return false;
    }
    return true;
  }

  void _refreshMemoized() {
    final feed = widget.feed;
    final role = widget.userProfile.role;
    final feedChanged = !identical(_lastFeed, feed) || _lastRole != role;
    if (feedChanged) {
      var c0 = 0;
      var c1 = 0;
      var c2 = 0;
      for (final item in feed.items) {
        if (_matchesSegment(item, 0)) c0++;
        if (_matchesSegment(item, 1)) c1++;
        if (_matchesSegment(item, 2)) c2++;
      }
      _cachedCounts = [c0, c1, c2];
    }

    if (!feedChanged &&
        _lastSegment == _selectedSegment &&
        _lastSeverity == _selectedSeverity &&
        _lastReworkOnly == _reworkOnly &&
        _lastStageFilter == _stageFilter &&
        _lastQuery == _debouncedQuery) {
      return;
    }

    final filtered = feed.items.where(_matchesActiveFilters).toList()
      ..sort((a, b) => AuditNcIdService.compareNcIdsGlobal(a.ncUniqueId, b.ncUniqueId));

    final groups = <String, List<OmsNcItem>>{};
    for (final item in filtered) {
      groups.putIfAbsent('${item.site}__${item.turbine}', () => []).add(item);
    }
    _cachedGroupedEntries = groups.values.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    _lastFeed = feed;
    _lastRole = role;
    _lastSegment = _selectedSegment;
    _lastSeverity = _selectedSeverity;
    _lastReworkOnly = _reworkOnly;
    _lastStageFilter = _stageFilter;
    _lastQuery = _debouncedQuery;
  }

  void _openMainCategories(String site, String turbine, List<OmsNcItem> list) {
    Navigator.of(context).push(
      OmsPageRoute<void>(
        builder: (_) => OmsNcMainCategoriesScreen(
          userProfile: widget.userProfile,
          site: site,
          turbine: turbine,
          initialItems: list,
          itemPredicate: _matchesActiveFilters,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _refreshMemoized();
    final counts = _cachedCounts;
    final entries = _cachedGroupedEntries;

    final managerDrilled =
        widget.userProfile.isManager && _debouncedQuery.isEmpty;

    return Column(
      children: [
        // Segment Switcher + Search + Filter Chips
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              _buildSegmentBar(counts),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 175,
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchController,
                      builder: (context, value, _) {
                        return TextField(
                          controller: _searchController,
                          onChanged: _onSearchChanged,
                          style: const TextStyle(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Search turbine, finding...',
                            hintStyle: const TextStyle(fontSize: 12),
                            prefixIcon: const Icon(Icons.search, size: 17),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 36,
                            ),
                            suffixIcon: value.text.isNotEmpty
                                ? IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () {
                                      _searchDebounce?.cancel();
                                      _searchController.clear();
                                      setState(() => _debouncedQuery = '');
                                    },
                                  )
                                : null,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            filled: true,
                            fillColor: Theme.of(context).cardColor,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: Theme.of(context)
                                    .dividerColor
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (_stageFilter != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InputChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(_stageFilter!.shortLabel),
                                selected: true,
                                onDeleted: () =>
                                    setState(() => _stageFilter = null),
                                selectedColor: const Color(0xFF00897B)
                                    .withValues(alpha: 0.16),
                              ),
                            ),
                          for (final sev in const ['All', 'CF', 'MCF', 'Aobs'])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(sev),
                                selected: _selectedSeverity == sev,
                                onSelected: (_) =>
                                    setState(() => _selectedSeverity = sev),
                                selectedColor: const Color(0xFF00897B)
                                    .withValues(alpha: 0.16),
                                labelStyle: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _selectedSeverity == sev
                                      ? const Color(0xFF00897B)
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Rework'),
                            selected: _reworkOnly,
                            onSelected: (v) => setState(() => _reworkOnly = v),
                            selectedColor:
                                const Color(0xFFD97706).withValues(alpha: 0.16),
                            labelStyle: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (managerDrilled && _selectedManagerState != null) ...[
                const SizedBox(height: 8),
                _buildManagerBreadcrumb(),
              ],
            ],
          ),
        ),

        // Manager hierarchical drill-down (State -> Site -> Turbine) or Turbine list
        Expanded(
          child: entries.isEmpty
              ? _buildEmptyState(context, totalInSegment: counts[_selectedSegment])
              : (managerDrilled
                  ? _buildManagerHierarchy(entries)
                  : _buildTurbineGroupedList(entries)),
        ),
      ],
    );
  }

  Widget _buildSegmentBar(List<int> counts) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labels = _segmentLabels;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E2430) : const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: List.generate(labels.length, (idx) {
          final selected = _selectedSegment == idx;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() {
                _selectedSegment = idx;
                _stageFilter = null;
                _reworkOnly = false;
                _selectedManagerState = null;
                _selectedManagerSite = null;
              }),
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context).cardColor
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${counts[idx]}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: selected
                            ? const Color(0xFF00897B)
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      labels[idx],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? Theme.of(context).colorScheme.onSurface
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  String _stateOf(OmsNcItem item) {
    final direct = item.state.trim();
    if (direct.isNotEmpty) return CanonicalSchema.normalizeStateName(direct);
    final resolved = CanonicalSchema.resolveStateNameForSite(
      siteId: item.siteId,
      siteName: item.site,
    );
    return resolved.isNotEmpty
        ? CanonicalSchema.normalizeStateName(resolved)
        : 'Other States';
  }

  Widget _buildManagerBreadcrumb() {
    final stateName = _selectedManagerState;
    final siteName = _selectedManagerSite;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: const Text('All States', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              onPressed: () => setState(() {
                _selectedManagerState = null;
                _selectedManagerSite = null;
              }),
            ),
            if (stateName != null) ...[
              const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey),
              ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  stateName,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                backgroundColor: siteName == null
                    ? const Color(0xFF00897B).withValues(alpha: 0.16)
                    : null,
                onPressed: () => setState(() => _selectedManagerSite = null),
              ),
            ],
            if (siteName != null) ...[
              const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  siteName,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                backgroundColor: const Color(0xFF00897B).withValues(alpha: 0.16),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildManagerHierarchy(List<List<OmsNcItem>> turbineEntries) {
    final allItems = <OmsNcItem>[
      for (final group in turbineEntries) ...group,
    ];

    if (_selectedManagerState == null) {
      final byState = <String, List<OmsNcItem>>{};
      for (final item in allItems) {
        byState.putIfAbsent(_stateOf(item), () => []).add(item);
      }
      final stateList = byState.entries.toList()
        ..sort((a, b) => b.value.length.compareTo(a.value.length));
      return _buildHierarchyGroupList(
        groups: stateList,
        icon: Icons.map_outlined,
        subtitleBuilder: (items) {
          final sites = items.map((e) => e.site).toSet().length;
          final turbines = items.map((e) => '${e.site}__${e.turbine}').toSet().length;
          return '$sites Site${sites == 1 ? '' : 's'} • $turbines Turbine${turbines == 1 ? '' : 's'}';
        },
        onTapGroup: (stateName) => setState(() {
          _selectedManagerState = stateName;
          _selectedManagerSite = null;
        }),
      );
    }

    if (_selectedManagerSite == null) {
      final stateItems = allItems
          .where((item) => _stateOf(item) == _selectedManagerState)
          .toList();
      final bySite = <String, List<OmsNcItem>>{};
      for (final item in stateItems) {
        bySite.putIfAbsent(item.site, () => []).add(item);
      }
      final siteList = bySite.entries.toList()
        ..sort((a, b) => b.value.length.compareTo(a.value.length));
      return _buildHierarchyGroupList(
        groups: siteList,
        icon: Icons.location_on_outlined,
        subtitleBuilder: (items) {
          final turbines = items.map((e) => e.turbine).toSet().length;
          return '$turbines Turbine${turbines == 1 ? '' : 's'}';
        },
        onTapGroup: (siteName) => setState(() {
          _selectedManagerSite = siteName;
        }),
      );
    }

    final scopedTurbines = turbineEntries.where((g) {
      final first = g.first;
      return _stateOf(first) == _selectedManagerState &&
          first.site == _selectedManagerSite;
    }).toList();
    return _buildTurbineGroupedList(scopedTurbines);
  }

  Widget _buildHierarchyGroupList({
    required List<MapEntry<String, List<OmsNcItem>>> groups,
    required IconData icon,
    required String Function(List<OmsNcItem> items) subtitleBuilder,
    required ValueChanged<String> onTapGroup,
  }) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        MediaQuery.paddingOf(context).bottom + 20,
      ),
      itemCount: groups.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final name = groups[idx].key;
        final list = groups[idx].value;
        var cf = 0;
        var mcf = 0;
        var aobs = 0;
        var closed = 0;
        for (final i in list) {
          if (i.severity == 'CF') cf++;
          if (i.severity == 'MCF') mcf++;
          if (i.severity == 'Aobs') aobs++;
          if (i.stage.isClosed) closed++;
        }
        final color = cf > 0
            ? const Color(0xFFEF4444)
            : (closed == list.length
                ? const Color(0xFF10B981)
                : const Color(0xFF00897B));

        return InkWell(
          onTap: () => onTapGroup(name),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: color.withValues(alpha: 0.45),
                width: 1.3,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, size: 20, color: color),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            subtitleBuilder(list),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${list.length} NCs',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: Colors.grey),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildGroupPill('CF', cf, const Color(0xFFB91C1C)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildGroupPill('MCF', mcf, const Color(0xFF1565C0)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildGroupPill('Aobs', aobs, const Color(0xFF334155)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTurbineGroupedList(List<List<OmsNcItem>> entries) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        MediaQuery.paddingOf(context).bottom + 20,
      ),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final list = entries[idx];
        final first = list.first;
        var cf = 0;
        var mcf = 0;
        var aobs = 0;
        var closed = 0;
        DateTime? latestClosure;
        for (final i in list) {
          switch (i.severity) {
            case 'CF':
              cf++;
              break;
            case 'MCF':
              mcf++;
              break;
            case 'Aobs':
              aobs++;
              break;
          }
          if (i.stage.isClosed) {
            closed++;
            final cd = i.effectiveClosureDate;
            if (cd != null && (latestClosure == null || cd.isAfter(latestClosure))) {
              latestClosure = cd;
            }
          }
        }
        final color = cf > 0
            ? const Color(0xFFEF4444)
            : (closed == list.length
                ? const Color(0xFF10B981)
                : const Color(0xFFF59E0B));

        return InkWell(
          onTap: () => _openMainCategories(first.site, first.turbine, list),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: color.withValues(alpha: 0.7),
                width: 1.6,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 4.5,
                  child: Container(color: color),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${first.turbine} (${first.site})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${list.length} NCs',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _buildGroupPill(
                              'CF',
                              cf,
                              const Color(0xFFB91C1C),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildGroupPill(
                              'MCF',
                              mcf,
                              const Color(0xFF1565C0),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildGroupPill(
                              'Aobs',
                              aobs,
                              const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                      if (latestClosure != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.event_available_rounded,
                              size: 13,
                              color: Color(0xFF15803D),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Closed: ${DateFormat('dd MMM yyyy').format(latestClosure)}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGroupPill(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, {int totalInSegment = 0}) {
    final hasActiveFilter = _selectedSeverity != 'All' ||
        _reworkOnly ||
        _stageFilter != null ||
        _debouncedQuery.isNotEmpty;
    final filteredOut = totalInSegment > 0 && hasActiveFilter;
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          28,
          28,
          28,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              filteredOut
                  ? Icons.filter_alt_off_outlined
                  : Icons.assignment_turned_in_outlined,
              size: 56,
              color: const Color(0xFF00897B).withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              filteredOut
                  ? 'No Matches for Current Filters'
                  : 'No NCs in This Queue',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              filteredOut
                  ? '$totalInSegment item(s) exist in this tab. Clear active filters to view them.'
                  : 'Try switching tabs or clearing active severity filters.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (filteredOut) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF00897B),
                ),
                onPressed: () {
                  _searchDebounce?.cancel();
                  _searchController.clear();
                  setState(() {
                    _selectedSeverity = 'All';
                    _reworkOnly = false;
                    _stageFilter = null;
                    _debouncedQuery = '';
                  });
                },
                icon: const Icon(Icons.clear_all_rounded, size: 18),
                label: const Text('Clear Filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
