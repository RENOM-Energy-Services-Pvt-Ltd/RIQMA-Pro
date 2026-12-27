import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../screens/add_planning_screen.dart';
import '../../widgets/app_skeleton.dart';
import '../services/manager_planning_service.dart';

/// Audit planning approval & schedule tab for Manager, Admin, and SuperAdmin roles.
class ManagerPlanningTab extends StatefulWidget {
  /// Active management session.
  final UserSession session;

  /// Live list of accessible plans.
  final List<PlanItem> plans;

  /// Whether initial snapshot is still loading.
  final bool isLoading;

  /// Selected segment (`0: Pending`, `1: Approved`, `2: Completed`, `3: Rejected`).
  final int selectedSegment;

  /// Notifies parent shell when segment changes.
  final ValueChanged<int> onSegmentChanged;

  /// Creates a [ManagerPlanningTab].
  const ManagerPlanningTab({
    required this.session,
    required this.plans,
    required this.isLoading,
    required this.selectedSegment,
    required this.onSegmentChanged,
    super.key,
  });

  @override
  State<ManagerPlanningTab> createState() => _ManagerPlanningTabState();
}

class _ManagerPlanningTabState extends State<ManagerPlanningTab> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  String? _selectedState;
  String? _selectedSite;
  String? _selectedModel;

  bool _batchMode = false;
  final Set<String> _selectedIds = <String>{};
  bool _isActionBusy = false;

  List<PlanItem>? _lastPlans;
  int? _lastSegment;
  String? _lastSearch;
  String? _lastState;
  String? _lastSite;
  String? _lastModel;
  List<PlanItem> _cachedPendingPlans = const [];
  int _cachedApprovedCount = 0;
  int _cachedCompletedCount = 0;
  int _cachedRejectedCount = 0;
  List<String> _cachedStates = const [];
  List<String> _cachedSites = const [];
  List<String> _cachedModels = const [];
  List<PlanItem> _cachedFiltered = const [];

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
    final plansChanged = !identical(_lastPlans, widget.plans);
    if (!plansChanged &&
        _lastSegment == widget.selectedSegment &&
        _lastSearch == _searchQuery &&
        _lastState == _selectedState &&
        _lastSite == _selectedSite &&
        _lastModel == _selectedModel) {
      return;
    }

    if (plansChanged) {
      final pending = <PlanItem>[];
      var approved = 0;
      var completed = 0;
      var rejected = 0;
      final stateSet = <String>{};
      for (final p in widget.plans) {
        switch (p.bucket) {
          case PlanStatusBucket.pending:
            pending.add(p);
            break;
          case PlanStatusBucket.approved:
            approved++;
            break;
          case PlanStatusBucket.completed:
            completed++;
            break;
          case PlanStatusBucket.rejected:
            rejected++;
            break;
        }
        if (p.state.isNotEmpty) stateSet.add(p.state);
      }
      _cachedPendingPlans = pending;
      _cachedApprovedCount = approved;
      _cachedCompletedCount = completed;
      _cachedRejectedCount = rejected;
      _cachedStates = stateSet.toList()..sort();
    }

    final siteSet = <String>{};
    final modelSet = <String>{};
    final filtered = <PlanItem>[];
    for (final p in widget.plans) {
      final matchesStateOption = _selectedState == null || p.state == _selectedState;
      if (matchesStateOption && p.siteName.isNotEmpty) {
        siteSet.add(p.siteName);
      }
      final matchesSiteOption = _selectedSite == null || p.siteName == _selectedSite;
      if (matchesStateOption && matchesSiteOption && p.turbineModel.isNotEmpty) {
        modelSet.add(p.turbineModel);
      }

      switch (widget.selectedSegment) {
        case 0:
          if (p.bucket != PlanStatusBucket.pending) continue;
          break;
        case 1:
          if (p.bucket != PlanStatusBucket.approved) continue;
          break;
        case 2:
          if (p.bucket != PlanStatusBucket.completed) continue;
          break;
        case 3:
          if (p.bucket != PlanStatusBucket.rejected) continue;
          break;
      }
      if (!matchesStateOption) continue;
      if (!matchesSiteOption) continue;
      if (_selectedModel != null && p.turbineModel != _selectedModel) continue;

      if (_searchQuery.isNotEmpty) {
        final matches = p.siteName.toLowerCase().contains(_searchQuery) ||
            p.turbineModel.toLowerCase().contains(_searchQuery) ||
            p.state.toLowerCase().contains(_searchQuery) ||
            p.auditorDisplay.toLowerCase().contains(_searchQuery);
        if (!matches) continue;
      }
      filtered.add(p);
    }

    _cachedSites = siteSet.toList()..sort();
    _cachedModels = modelSet.toList()..sort();
    _cachedFiltered = filtered;
    _lastPlans = widget.plans;
    _lastSegment = widget.selectedSegment;
    _lastSearch = _searchQuery;
    _lastState = _selectedState;
    _lastSite = _selectedSite;
    _lastModel = _selectedModel;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading && widget.plans.isEmpty) {
      return AppSkeleton.list(context);
    }

    _refreshMemoized();
    final pendingPlans = _cachedPendingPlans;
    final approvedCount = _cachedApprovedCount;
    final completedCount = _cachedCompletedCount;
    final rejectedCount = _cachedRejectedCount;
    final states = _cachedStates;
    final sites = _cachedSites;
    final models = _cachedModels;
    final filtered = _cachedFiltered;

    final hasActiveFilters = _selectedState != null ||
        _selectedSite != null ||
        _selectedModel != null ||
        _searchQuery.isNotEmpty;

    final isPendingTab = widget.selectedSegment == 0;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ColoredBox(
      color: AppDesignTokens.canvas(context),
      child: Stack(
        children: [
          Column(
            children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              children: [
                CleanSegmentedBar(
                  selectedIndex: widget.selectedSegment,
                  onChanged: (idx) {
                    if (idx != 0 && _batchMode) {
                      setState(() {
                        _batchMode = false;
                        _selectedIds.clear();
                      });
                    }
                    widget.onSegmentChanged(idx);
                  },
                  items: [
                    CleanSegmentItem(
                      label: 'Pending',
                      count: pendingPlans.length,
                    ),
                    CleanSegmentItem(label: 'Approved', count: approvedCount),
                    CleanSegmentItem(
                      label: 'Completed',
                      count: completedCount,
                    ),
                    CleanSegmentItem(label: 'Rejected', count: rejectedCount),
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
                        hintText: 'Search by site, WTG model, state, or auditor',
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
                      _searchDebounce?.cancel();
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        _selectedState = null;
                        _selectedSite = null;
                        _selectedModel = null;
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
              ],
            ),
          ),
          if (isPendingTab && filtered.length >= 2) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _batchMode
                        ? '${_selectedIds.length} selected'
                        : '${filtered.length} pending plans',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  GestureDetector(
                    onTap: _isActionBusy
                        ? null
                        : () {
                            setState(() {
                              _batchMode = !_batchMode;
                              _selectedIds.clear();
                            });
                          },
                    child: Text(
                      _batchMode ? 'Cancel selection' : 'Select multiple',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.brandColor(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? ListView(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 88),
                    children: const [
                      CleanEmptyState(title: 'No plans found'),
                    ],
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      (_batchMode && _selectedIds.isNotEmpty)
                          ? bottomInset + 136
                          : bottomInset + 88,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) =>
                        _buildPlanCard(context, filtered[index]),
                  ),
          ),
          if (_batchMode && _selectedIds.isNotEmpty)
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 12),
              decoration: BoxDecoration(
                color: AppDesignTokens.cardSurface(context),
                border: Border(
                  top: BorderSide(
                    color: AppDesignTokens.hairlineBorder(context),
                  ),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isActionBusy
                      ? null
                      : () => _handleBatchApprove(filtered),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppDesignTokens.primaryTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Text(
                    'Approve Selected (${_selectedIds.length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            ],
          ),
          if (!(_batchMode && _selectedIds.isNotEmpty))
            Positioned(
              right: 16,
              bottom: bottomInset + 16,
              child: FloatingActionButton(
                heroTag: 'mgmt_add_plan_fab',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => AddPlanningScreen(
                        assignedState: widget.session.assignedState,
                        autoApprove: true,
                      ),
                    ),
                  );
                },
                backgroundColor: AppDesignTokens.primaryTeal,
                foregroundColor: Colors.white,
                child: const Icon(Icons.add_rounded),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlanCard(BuildContext context, PlanItem plan) {
    final isPending = plan.bucket == PlanStatusBucket.pending;
    final isSelected = _selectedIds.contains(plan.id);
    final brand = AppDesignTokens.brandColor(context);

    final (String statusLabel, CleanBadgeTone statusTone) =
        switch (plan.bucket) {
      PlanStatusBucket.pending => ('Pending Approval', CleanBadgeTone.pending),
      PlanStatusBucket.approved => ('Approved', CleanBadgeTone.approved),
      PlanStatusBucket.completed => ('Completed', CleanBadgeTone.info),
      PlanStatusBucket.rejected => ('Rejected', CleanBadgeTone.correction),
    };

    final dateStr = plan.plannedDate != null
        ? DateFormat('dd MMM yyyy').format(plan.plannedDate!)
        : 'No Date';

    return GestureDetector(
      onTap: (_batchMode && isPending)
          ? () {
              setState(() {
                if (isSelected) {
                  _selectedIds.remove(plan.id);
                } else {
                  _selectedIds.add(plan.id);
                }
              });
            }
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppDesignTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? brand
                : AppDesignTokens.hairlineBorder(context),
            width: isSelected ? 1.8 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_batchMode && isPending) ...[
                  Checkbox(
                    value: isSelected,
                    activeColor: brand,
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedIds.add(plan.id);
                        } else {
                          _selectedIds.remove(plan.id);
                        }
                      });
                    },
                  ),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${plan.siteName} / ${plan.turbineModel}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.primaryText(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                CleanStatusPill(
                  label: statusLabel,
                  tone: statusTone,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            CleanKeyValueGrid(
              columns: 2,
              items: [
                CleanKeyValue(
                  label: 'Turbines',
                  value: '${plan.numberOfTurbines}',
                ),
                CleanKeyValue(label: 'Planned Date', value: dateStr),
                CleanKeyValue(label: 'State', value: plan.state),
                CleanKeyValue(label: 'Auditor', value: plan.auditorDisplay),
              ],
            ),
            if (plan.bucket == PlanStatusBucket.rejected &&
                plan.rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.correction,
                  ).bg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).border,
                  ),
                ),
                child: Text(
                  'Rejection reason: ${plan.rejectionReason}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).fg,
                  ),
                ),
              ),
            ],
            if (isPending && !_batchMode) ...[
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _isActionBusy ? null : () => _handleReject(plan),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppDesignTokens.badgeColors(
                          context,
                          CleanBadgeTone.correction,
                        ).fg,
                        side: BorderSide(
                          color: AppDesignTokens.badgeColors(
                            context,
                            CleanBadgeTone.correction,
                          ).border,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Reject',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed:
                          _isActionBusy ? null : () => _handleApprove(plan),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppDesignTokens.primaryTeal,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Approve',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _handleApprove(PlanItem plan) async {
    setState(() => _isActionBusy = true);
    try {
      await ManagerPlanningService.instance.approvePlan(
        plan: plan,
        reviewer: widget.session,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Plan approved for ${plan.siteName}.'),
            backgroundColor: AppDesignTokens.primaryTeal,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to approve plan: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _handleBatchApprove(List<PlanItem> visiblePlans) async {
    final targets =
        visiblePlans.where((p) => _selectedIds.contains(p.id)).toList();
    if (targets.isEmpty) return;

    setState(() => _isActionBusy = true);
    try {
      await ManagerPlanningService.instance.batchApprovePlans(
        plans: targets,
        reviewer: widget.session,
      );
      if (mounted) {
        setState(() {
          _batchMode = false;
          _selectedIds.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Approved ${targets.length} audit plans.'),
            backgroundColor: AppDesignTokens.primaryTeal,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Batch approval failed: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _handleReject(PlanItem plan) async {
    final reasonController = TextEditingController();
    String? errorText;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  MediaQuery.viewInsetsOf(ctx).bottom + 16,
                ),
                child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Reject Audit Plan',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${plan.siteName} / ${plan.turbineModel}',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    maxLines: 3,
                    onChanged: (_) {
                      if (errorText != null) {
                        setSheetState(() => errorText = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Rejection Reason',
                      errorText: errorText,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      if (reasonController.text.trim().isEmpty) {
                        setSheetState(() {
                          errorText = 'Please enter a rejection reason.';
                        });
                        return;
                      }
                      Navigator.pop(sheetCtx, true);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFB91C1C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Confirm Reject Plan',
                      style: TextStyle(fontWeight: FontWeight.w700),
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

    final reason = reasonController.text.trim();
    reasonController.dispose();

    if (confirmed == true && reason.isNotEmpty) {
      setState(() => _isActionBusy = true);
      try {
        await ManagerPlanningService.instance.rejectPlan(
          plan: plan,
          reviewer: widget.session,
          reason: reason,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Plan rejected for ${plan.siteName}.'),
              backgroundColor: const Color(0xFFB91C1C),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to reject plan: $e'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isActionBusy = false);
      }
    }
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
