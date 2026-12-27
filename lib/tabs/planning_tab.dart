import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/auth/user_session_provider.dart';
import '../services/firestore_collection_cache.dart';
import '../services/renom_auth_service.dart';
import '../utils/canonical_schema.dart';
import '../widgets/app_skeleton.dart';

class PlanningTab extends StatefulWidget {
  final String? assignedState;

  const PlanningTab({super.key, this.assignedState});

  @override
  State<PlanningTab> createState() => _PlanningTabState();
}

class _PlanningTabState extends State<PlanningTab> {
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _planningSub;
  Timer? _searchDebounce;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _allDocs = const [];
  bool _hasLoaded = false;
  Object? _streamError;

  String _searchQuery = '';
  String? _selectedState;
  String? _selectedSite;
  String? _selectedModel;
  DateTimeRange? _selectedDateRange;
  bool _myPlansOnly = false;

  // Memoized filter results
  int _lastDocsVersion = -1;
  int _docsVersion = 0;
  String? _lastSearch;
  String? _lastState;
  String? _lastSite;
  String? _lastModel;
  DateTimeRange? _lastDateRange;
  bool? _lastMyPlansOnly;
  String? _lastAssignedState;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _cachedStateDocs = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _cachedModelDocs = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _cachedFilteredDocs = const [];

  bool get _hasRestrictedState =>
      widget.assignedState != null &&
      widget.assignedState!.trim().isNotEmpty &&
      widget.assignedState!.trim().toLowerCase() != 'all';

  String? get _effectiveState =>
      _hasRestrictedState ? widget.assignedState!.trim() : _selectedState;

  @override
  void initState() {
    super.initState();
    if (_hasRestrictedState) {
      _selectedState = widget.assignedState!.trim();
    }
    _planningSub = FirestoreCollectionCache.instance
        .watchPlanningData()
        .listen(
      (snapshot) {
        final sorted = List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
          snapshot.docs,
        )..sort((a, b) {
            final dA = CanonicalSchema.parseDate(a.data()['planned_date']);
            final dB = CanonicalSchema.parseDate(b.data()['planned_date']);
            if (dA == null && dB == null) return 0;
            if (dA == null) return 1;
            if (dB == null) return -1;
            return dA.compareTo(dB);
          });
        if (!mounted) return;
        setState(() {
          _allDocs = sorted;
          _hasLoaded = true;
          _streamError = null;
          _docsVersion++;
        });
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _streamError = err;
          _hasLoaded = true;
        });
      },
    );
    CanonicalSchema.preloadMasterLookups().then((_) {
      if (mounted) {
        setState(() {
          _docsVersion++;
        });
      }
    });
  }

  void _onSearchChanged(String val) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final normalized = val.trim().toLowerCase();
      if (normalized != _searchQuery) {
        setState(() => _searchQuery = normalized);
      }
    });
  }

  void _refreshMemoized(BuildContext context) {
    if (_lastDocsVersion == _docsVersion &&
        _lastSearch == _searchQuery &&
        _lastState == _selectedState &&
        _lastSite == _selectedSite &&
        _lastModel == _selectedModel &&
        _lastDateRange == _selectedDateRange &&
        _lastMyPlansOnly == _myPlansOnly &&
        _lastAssignedState == widget.assignedState) {
      return;
    }

    final effectiveStateLower = _effectiveState?.trim().toLowerCase();
    final stateDocs = effectiveStateLower != null && effectiveStateLower.isNotEmpty
        ? _allDocs.where((d) {
            final s = _resolveStateName(d.data()).trim().toLowerCase();
            return s == effectiveStateLower;
          }).toList()
        : _allDocs;

    final modelDocs = _selectedSite != null
        ? stateDocs.where((d) {
            return _resolveSiteName(d.data()) == _selectedSite;
          }).toList()
        : stateDocs;

    final auditorIdentity =
        _myPlansOnly ? _currentAuditorIdentity(context) : null;

    final filteredDocs = stateDocs.where((doc) {
      final data = doc.data();

      if (_myPlansOnly &&
          auditorIdentity != null &&
          !matchesAuditorPlan(
            data,
            auditorIds: auditorIdentity.ids,
            auditorName: auditorIdentity.name,
          )) {
        return false;
      }

      final resolvedSite = _resolveSiteName(data);
      final resolvedModel = _resolveModelName(data);
      if (_selectedSite != null && resolvedSite != _selectedSite) return false;
      if (_selectedModel != null && resolvedModel != _selectedModel) {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final resolvedState = _resolveStateName(data);
        final resolvedAuditor = _resolveAuditorDisplay(data);
        final matchesSearch =
            resolvedSite.toLowerCase().contains(_searchQuery) ||
                resolvedModel.toLowerCase().contains(_searchQuery) ||
                resolvedState.toLowerCase().contains(_searchQuery) ||
                resolvedAuditor.toLowerCase().contains(_searchQuery);
        if (!matchesSearch) return false;
      }

      if (_selectedDateRange != null) {
        final date = CanonicalSchema.parseDate(
          data['planned_date'] ??
              data['plan_date'] ??
              data['date'] ??
              data['created_at'],
        );
        if (date != null) {
          final inRange = date.isAfter(
                _selectedDateRange!.start.subtract(const Duration(days: 1)),
              ) &&
              date.isBefore(
                _selectedDateRange!.end.add(const Duration(days: 1)),
              );
          if (!inRange) return false;
        }
      }

      return true;
    }).toList();

    _cachedStateDocs = stateDocs;
    _cachedModelDocs = modelDocs;
    _cachedFilteredDocs = filteredDocs;
    _lastDocsVersion = _docsVersion;
    _lastSearch = _searchQuery;
    _lastState = _selectedState;
    _lastSite = _selectedSite;
    _lastModel = _selectedModel;
    _lastDateRange = _selectedDateRange;
    _lastMyPlansOnly = _myPlansOnly;
    _lastAssignedState = widget.assignedState;
  }

  String _resolveStateName(Map<String, dynamic> data) =>
      CanonicalSchema.readStateName(data);

  String _resolveSiteName(Map<String, dynamic> data) {
    final name = CanonicalSchema.readSiteName(data);
    return name.isNotEmpty ? name : 'Unknown Site';
  }

  String _resolveModelName(Map<String, dynamic> data) {
    final model = CanonicalSchema.readTurbineModel(data);
    return model.isNotEmpty ? model : 'Unknown Model';
  }

  String _resolveAuditorDisplay(Map<String, dynamic> data) {
    final rawAuditors = data['auditors'];
    final auditorsJoined = rawAuditors is List
        ? rawAuditors
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : '';
    return CanonicalSchema.firstNonEmpty([
      auditorsJoined,
      data['auditor_name'],
      'No Auditors',
    ], ignorePlaceholder: false);
  }

  /// Matches a `planning_data` document against the current auditor using
  /// `auditor_id` / `auditor_uids` first, falling back to `auditors` /
  /// `auditor_name` only when no UID identifiers are present on the plan.
  static bool matchesAuditorPlan(
    Map<String, dynamic> data, {
    required Iterable<String> auditorIds,
    String? auditorName,
  }) {
    final userIds = auditorIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    final docAuditorId = CanonicalSchema.readAuditorId(data);
    final rawUids = data['auditor_uids'];
    final docAuditorUids = rawUids is Iterable
        ? rawUids
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toSet()
        : <String>{};
    final planIds = <String>{
      if (docAuditorId.isNotEmpty) docAuditorId,
      ...docAuditorUids,
    };

    if (planIds.isNotEmpty) {
      if (userIds.isEmpty) return false;
      return userIds.any(planIds.contains);
    }

    final targetName = (auditorName ?? '').trim().toLowerCase();
    if (targetName.isEmpty) return false;

    final rawAuditors = data['auditors'];
    if (rawAuditors is List) {
      for (final entry in rawAuditors) {
        if (entry.toString().trim().toLowerCase() == targetName) {
          return true;
        }
      }
    }
    final singleName =
        (data['auditor_name'] ?? '').toString().trim().toLowerCase();
    return singleName.isNotEmpty && singleName == targetName;
  }

  ({Set<String> ids, String name}) _currentAuditorIdentity(BuildContext context) {
    UserSession? session;
    try {
      session = Provider.of<UserSessionProvider>(context, listen: false).session;
    } catch (_) {}
    final renomUser = RenomAuthService.instance.currentUser;
    final fbUser = FirebaseAuth.instance.currentUser;

    final ids = <String>{
      if (session != null && session.uid.trim().isNotEmpty) session.uid.trim(),
      if (session != null && session.docId.trim().isNotEmpty) session.docId.trim(),
      if (renomUser != null && renomUser.docId.trim().isNotEmpty)
        renomUser.docId.trim(),
      if (fbUser != null && fbUser.uid.trim().isNotEmpty) fbUser.uid.trim(),
    };
    final name = CanonicalSchema.firstNonEmpty([
      session?.name,
      renomUser?.name,
      fbUser?.displayName,
    ], ignorePlaceholder: false);
    return (ids: ids, name: name);
  }

  @override
  void didUpdateWidget(PlanningTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.assignedState != oldWidget.assignedState) {
      if (_hasRestrictedState) {
        _selectedState = widget.assignedState!.trim();
      }
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    unawaited(_planningSub?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _refreshMemoized(context);
    final allDocs = _allDocs;
    final stateDocs = _cachedStateDocs;
    final modelDocs = _cachedModelDocs;
    final filteredDocs = _cachedFilteredDocs;

    final hasActiveFilters = (!_hasRestrictedState && _selectedState != null) ||
        _selectedSite != null ||
        _selectedModel != null ||
        _selectedDateRange != null ||
        _myPlansOnly ||
        _searchQuery.isNotEmpty;

    return ColoredBox(
      color: Colors.grey[100]!,
      child: Column(
        children: [
          // Modern Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, _) {
                return TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Search by site, WTG model, or state...',
                    hintStyle: TextStyle(fontSize: 13.5, color: Colors.grey.shade500),
                    prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF00897B)),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18, color: Colors.grey),
                            onPressed: () {
                              _searchDebounce?.cancel();
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.6),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                  ),
                );
              },
            ),
          ),

          // Modern Filter Bar (driven by the same single cached snapshot)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                if (hasActiveFilters) ...[
                  InkWell(
                    onTap: () {
                      _searchDebounce?.cancel();
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        if (!_hasRestrictedState) _selectedState = null;
                        _selectedSite = null;
                        _selectedModel = null;
                        _selectedDateRange = null;
                        _myPlansOnly = false;
                      });
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh_rounded, size: 14, color: Colors.red.shade700),
                          const SizedBox(width: 4),
                          Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.red.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                _buildFilterButton(
                  label: 'State',
                  icon: Icons.map_outlined,
                  selectedValue: _effectiveState,
                  onTap: () => _showStateFilterDialog(allDocs),
                  onClear: _hasRestrictedState
                      ? null
                      : () => setState(() {
                            _selectedState = null;
                            _selectedSite = null;
                            _selectedModel = null;
                          }),
                  isLocked: _hasRestrictedState,
                ),
                const SizedBox(width: 8),
                _buildFilterButton(
                  label: 'Site',
                  icon: Icons.location_on_outlined,
                  selectedValue: _selectedSite,
                  onTap: () => _showFilterDialog(
                    'Site',
                    stateDocs,
                    _resolveSiteName,
                    _selectedSite,
                    (val) => setState(() {
                      _selectedSite = val;
                      if (val != null && _selectedModel != null) {
                        final validModels = stateDocs
                            .where((d) => _resolveSiteName(d.data()) == val)
                            .map((d) => _resolveModelName(d.data()))
                            .toSet();
                        if (!validModels.contains(_selectedModel)) {
                          _selectedModel = null;
                        }
                      }
                    }),
                  ),
                  onClear: () => setState(() {
                    _selectedSite = null;
                  }),
                ),
                const SizedBox(width: 8),
                _buildFilterButton(
                  label: 'WTG Model',
                  icon: Icons.wind_power_outlined,
                  selectedValue: _selectedModel,
                  onTap: () => _showFilterDialog(
                    'WTG Model',
                    modelDocs,
                    _resolveModelName,
                    _selectedModel,
                    (val) => setState(() => _selectedModel = val),
                  ),
                  onClear: () => setState(() => _selectedModel = null),
                ),
                const SizedBox(width: 8),
                _buildDateFilterButton(),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('My Plans', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  selected: _myPlansOnly,
                  selectedColor: const Color(0xFF00897B),
                  checkmarkColor: Colors.white,
                  labelStyle: TextStyle(
                    color: _myPlansOnly ? Colors.white : const Color(0xFF1E293B),
                  ),
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: _myPlansOnly ? const Color(0xFF00897B) : const Color(0xFFE2E8F0),
                  ),
                  onSelected: (val) => setState(() => _myPlansOnly = val),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // List of Plans
          Expanded(
            child: _streamError != null && _allDocs.isEmpty
                ? Center(child: Text('Error: $_streamError'))
                : !_hasLoaded
                    ? AppSkeleton.list(context)
                    : filteredDocs.isEmpty
                        ? const Center(child: Text('No plans found'))
                        : ListView.builder(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              8,
                              16,
                              MediaQuery.paddingOf(context).bottom + 88,
                            ),
                            itemCount: filteredDocs.length,
                            itemBuilder: (context, index) {
                              return _buildPlanCard(filteredDocs[index]);
                            },
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterButton({
    required String label,
    required IconData icon,
    required String? selectedValue,
    required VoidCallback onTap,
    VoidCallback? onClear,
    bool isLocked = false,
  }) {
    final isSelected = selectedValue != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.fromLTRB(12, 7, isSelected && !isLocked && onClear != null ? 8 : 10, 7),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF00897B) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isSelected ? const Color(0xFF00897B) : const Color(0xFFE2E8F0),
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? const Color(0xFF00897B).withValues(alpha: 0.22)
                    : Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? Colors.white : const Color(0xFF00897B),
              ),
              const SizedBox(width: 6),
              Text(
                isSelected ? selectedValue : label,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isSelected ? Colors.white : const Color(0xFF1E293B),
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              if (isLocked)
                Icon(
                  Icons.lock_outline,
                  size: 13,
                  color: isSelected ? Colors.white70 : Colors.grey,
                )
              else if (isSelected && onClear != null)
                GestureDetector(
                  onTap: onClear,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded, size: 12, color: Colors.white),
                  ),
                )
              else
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17,
                  color: isSelected ? Colors.white : Colors.grey.shade500,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateFilterButton() {
    final isSelected = _selectedDateRange != null;
    var label = 'Date';
    if (isSelected) {
      label = '${DateFormat('MMM d').format(_selectedDateRange!.start)} - ${DateFormat('MMM d').format(_selectedDateRange!.end)}';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _showDatePresetsSheet,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.fromLTRB(12, 7, isSelected ? 8 : 12, 7),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF00897B) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isSelected ? const Color(0xFF00897B) : const Color(0xFFE2E8F0),
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? const Color(0xFF00897B).withValues(alpha: 0.22)
                    : Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.calendar_month_outlined,
                size: 15,
                color: isSelected ? Colors.white : const Color(0xFF00897B),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isSelected ? Colors.white : const Color(0xFF1E293B),
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => setState(() => _selectedDateRange = null),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded, size: 12, color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showDatePresetsSheet() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(Duration(days: todayStart.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 6));
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    final next30End = todayStart.add(const Duration(days: 30));

    final presets = <(String, DateTimeRange?)>[
      ('All Dates', null),
      ('Today', DateTimeRange(start: todayStart, end: todayStart)),
      ('This Week', DateTimeRange(start: weekStart, end: weekEnd)),
      ('This Month', DateTimeRange(start: monthStart, end: monthEnd)),
      ('Next 30 Days', DateTimeRange(start: todayStart, end: next30End)),
    ];

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Filter by Date',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: presets.map((p) {
                    final range = p.$2;
                    final isActive = (range == null && _selectedDateRange == null) ||
                        (range != null &&
                            _selectedDateRange != null &&
                            range.start == _selectedDateRange!.start &&
                            range.end == _selectedDateRange!.end);
                    return ChoiceChip(
                      label: Text(p.$1),
                      selected: isActive,
                      selectedColor: const Color(0xFF00897B),
                      labelStyle: TextStyle(
                        color: isActive ? Colors.white : const Color(0xFF1E293B),
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                      onSelected: (_) {
                        setState(() => _selectedDateRange = range);
                        Navigator.pop(sheetCtx);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetCtx);
                    _selectDateRange();
                  },
                  icon: const Icon(Icons.date_range_rounded, color: Color(0xFF00897B)),
                  label: const Text(
                    'Custom Date Range',
                    style: TextStyle(color: Color(0xFF00897B), fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF00897B)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _selectDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      initialDateRange: _selectedDateRange,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF00897B),
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedDateRange = picked;
      });
    }
  }

  void _showStateFilterDialog(List<QueryDocumentSnapshot> allDocs) {
    if (_hasRestrictedState) {
      showModalBottomSheet<void>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (context) {
          return SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Select State',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.lock, color: Color(0xFF00897B)),
                    title: Text(
                      widget.assignedState!,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    subtitle: const Text('State locked to your assigned region'),
                    trailing: const Icon(Icons.check_circle, color: Color(0xFF00897B)),
                    onTap: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          );
        },
      );
      return;
    }

    _showFilterDialog('State', allDocs, _resolveStateName, _selectedState, (val) {
      setState(() {
        _selectedState = val;
        // Cascading clear when State changes
        if (val == null) {
          _selectedSite = null;
          _selectedModel = null;
        } else {
          final targetState = val.trim().toLowerCase();
          final validSites = allDocs
              .where((d) => _resolveStateName(d.data() as Map<String, dynamic>).trim().toLowerCase() == targetState)
              .map((d) => _resolveSiteName(d.data() as Map<String, dynamic>))
              .toSet();
          if (_selectedSite != null && !validSites.contains(_selectedSite)) {
            _selectedSite = null;
          }
          final validModels = allDocs
              .where((d) => _resolveStateName(d.data() as Map<String, dynamic>).trim().toLowerCase() == targetState)
              .map((d) => _resolveModelName(d.data() as Map<String, dynamic>))
              .toSet();
          if (_selectedModel != null && !validModels.contains(_selectedModel)) {
            _selectedModel = null;
          }
        }
      });
    });
  }

  void _showFilterDialog(
    String title,
    List<QueryDocumentSnapshot> docs,
    String Function(Map<String, dynamic>) valueExtractor,
    String? currentValue,
    void Function(String?) onSelect,
  ) {
    final counts = <String, int>{};
    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final raw = valueExtractor(data).trim();
      if (raw.isNotEmpty) {
        counts[raw] = (counts[raw] ?? 0) + 1;
      }
    }
    final sortedValues = counts.keys.toList()..sort();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        var sheetSearch = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final filteredValues = sheetSearch.isEmpty
                ? sortedValues
                : sortedValues
                    .where((v) => v.toLowerCase().contains(sheetSearch.toLowerCase()))
                    .toList();

            return SizedBox(
              height: MediaQuery.of(context).size.height * 0.62,
              child: SafeArea(
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(top: 10, bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: Row(
                        children: [
                          Text(
                            'Select $title',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          const Spacer(),
                          if (currentValue != null)
                            TextButton(
                              onPressed: () {
                                onSelect(null);
                                Navigator.pop(sheetCtx);
                              },
                              child: const Text('Clear', style: TextStyle(color: Colors.red)),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        onChanged: (val) => setSheetState(() => sheetSearch = val.trim()),
                        decoration: InputDecoration(
                          hintText: 'Filter ${title.toLowerCase()}...',
                          prefixIcon: const Icon(Icons.search, size: 19),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: filteredValues.isEmpty
                          ? Center(child: Text('No ${title.toLowerCase()} options available'))
                          : ListView.builder(
                              itemCount: filteredValues.length,
                              itemBuilder: (context, index) {
                                final value = filteredValues[index];
                                final count = counts[value] ?? 0;
                                final isSelected = currentValue == value;
                                return ListTile(
                                  leading: Icon(
                                    isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                                    color: isSelected ? const Color(0xFF00897B) : Colors.grey.shade400,
                                    size: 20,
                                  ),
                                  title: Text(
                                    value,
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                      color: isSelected ? const Color(0xFF00897B) : Colors.black87,
                                    ),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? const Color(0xFF00897B).withValues(alpha: 0.14)
                                          : Colors.grey.shade100,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '$count',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: isSelected ? const Color(0xFF00897B) : Colors.grey.shade700,
                                      ),
                                    ),
                                  ),
                                  onTap: () {
                                    onSelect(value);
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


  Widget _buildPlanCard(QueryDocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    
    final siteName = _resolveSiteName(data);
    final turbineModel = _resolveModelName(data);
    
    String mainDisplay;
    if (data.containsKey('number_of_turbines')) {
      mainDisplay = '${data['number_of_turbines']} Turbines';
    } else {
      final turbineLabel = CanonicalSchema.readTurbineId(data);
      mainDisplay = turbineLabel.isNotEmpty ? turbineLabel : 'Unknown ID';
    }

    // Status Logic
    final status = (data['status'] as String?) ?? 'pending_approval'; // Default to pending if missing
    
    // Normalize status for display and logic
    final isApproved = status == 'approved' || status == 'Planned'; // 'Planned' is legacy for Approved
    final isCompleted = status == 'completed';

    String statusText;
    Color statusColor;
    Color statusBgColor;

    if (isCompleted) {
      statusText = 'Completed';
      statusColor = Colors.green[800]!;
      statusBgColor = Colors.green[50]!;
    } else if (isApproved) {
      statusText = 'Approved';
      statusColor = Colors.blue[800]!;
      statusBgColor = Colors.blue[50]!;
    } else {
      // Pending
      statusText = 'Pending Approval';
      statusColor = Colors.orange[800]!;
      statusBgColor = Colors.orange[50]!;
    }

    final auditors = _resolveAuditorDisplay(data);
    
    final date = CanonicalSchema.parseDate(
      data['planned_date'] ?? data['plan_date'] ?? data['date'] ?? data['created_at'],
    );
    final dateStr = date != null ? DateFormat('dd MMM yyyy').format(date) : 'No Date';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isCompleted ? const BorderSide(color: Colors.green, width: 2) : BorderSide.none,
      ),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '$siteName / $turbineModel',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBgColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              mainDisplay,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isCompleted ? Colors.green[700] : const Color(0xFF00897B),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.calendar_today, size: 16, color: Colors.grey),
                const SizedBox(width: 4),
                Text(dateStr, style: const TextStyle(color: Colors.grey)),
                const SizedBox(width: 16),
                const Icon(Icons.person_outline, size: 16, color: Colors.grey),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    auditors,
                    style: const TextStyle(color: Colors.grey),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
