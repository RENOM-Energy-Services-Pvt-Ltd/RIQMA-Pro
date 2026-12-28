import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/audit_nc_id_service.dart';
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
        if (seg == 1) return item.stage.isRework;
        return item.stage == NcWorkflowStage.pendingManager ||
            item.stage.isClosed;
      case OmsUserRole.manager:
        if (seg == 0) return item.stage.canManagerAct;
        if (seg == 1) return item.stage.isRework;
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
            ],
          ),
        ),

        // Always render Turbine Cards
        Expanded(
          child: entries.isEmpty
              ? _buildEmptyState(context)
              : _buildTurbineGroupedList(entries),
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
          if (i.stage.isClosed) closed++;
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

  Widget _buildEmptyState(BuildContext context) {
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
              Icons.assignment_turned_in_outlined,
              size: 56,
              color: const Color(0xFF00897B).withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            const Text(
              'No NCs in This Queue',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Try switching tabs or clearing active severity filters.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
