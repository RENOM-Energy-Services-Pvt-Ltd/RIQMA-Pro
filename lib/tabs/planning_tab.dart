import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../screens/add_planning_screen.dart';
import '../widgets/app_skeleton.dart';

class PlanningTab extends StatefulWidget {
  final String? assignedState;

  const PlanningTab({super.key, this.assignedState});

  @override
  State<PlanningTab> createState() => _PlanningTabState();
}

class _PlanningTabState extends State<PlanningTab> {
  final TextEditingController _searchController = TextEditingController();
  
  String _searchQuery = '';
  String? _selectedState;
  String? _selectedSite;
  String? _selectedModel;
  DateTimeRange? _selectedDateRange;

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
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (context) => AddPlanningScreen(assignedState: widget.assignedState),
            ),
          );
        },
        backgroundColor: const Color(0xFF00897B),
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: Column(
        children: [
          // Modern Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, _) {
                return TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: 'Search by site, WTG model, or state...',
                    hintStyle: TextStyle(fontSize: 13.5, color: Colors.grey.shade500),
                    prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF00897B)),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18, color: Colors.grey),
                            onPressed: () {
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

          // Modern Filter Bar (1-tap clear, cascading filters, searchable sheets, date presets)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('planning_data').snapshots(),
              builder: (context, snapshot) {
                final allDocs = snapshot.data?.docs ?? [];

                // Filter docs by assigned/selected state for dependent chips (Site, Model)
                final stateDocs = _hasRestrictedState
                    ? allDocs.where((d) {
                        final s = (d.data() as Map<String, dynamic>)['state']?.toString().trim().toLowerCase() ?? '';
                        return s == widget.assignedState!.trim().toLowerCase();
                      }).toList()
                    : (_selectedState != null
                        ? allDocs.where((d) {
                            final s = (d.data() as Map<String, dynamic>)['state']?.toString().trim().toLowerCase() ?? '';
                            return s == _selectedState!.trim().toLowerCase();
                          }).toList()
                        : allDocs);

                // Further narrow WTG Model options when Site is selected
                final modelDocs = _selectedSite != null
                    ? stateDocs.where((d) {
                        final site = (d.data() as Map<String, dynamic>)['site_name']?.toString();
                        return site == _selectedSite;
                      }).toList()
                    : stateDocs;

                final hasActiveFilters = (!_hasRestrictedState && _selectedState != null) ||
                    _selectedSite != null ||
                    _selectedModel != null ||
                    _selectedDateRange != null ||
                    _searchQuery.trim().isNotEmpty;

                return Row(
                  children: [
                    if (hasActiveFilters) ...[
                      InkWell(
                        onTap: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            if (!_hasRestrictedState) _selectedState = null;
                            _selectedSite = null;
                            _selectedModel = null;
                            _selectedDateRange = null;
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
                        'site_name',
                        _selectedSite,
                        (val) => setState(() {
                          _selectedSite = val;
                          // Clear incompatible model when site changes
                          if (val != null && _selectedModel != null) {
                            final validModels = stateDocs
                                .where((d) => (d.data() as Map<String, dynamic>)['site_name'] == val)
                                .map((d) => (d.data() as Map<String, dynamic>)['turbine_model']?.toString())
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
                        'turbine_model',
                        _selectedModel,
                        (val) => setState(() => _selectedModel = val),
                      ),
                      onClear: () => setState(() => _selectedModel = null),
                    ),
                    const SizedBox(width: 8),
                    _buildDateFilterButton(),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 12),

          // List of Plans
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('planning_data')
                  .orderBy('planned_date', descending: false)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return AppSkeleton.list(context);
                }

                final docs = snapshot.data!.docs;

                // Apply Filters
                final filteredDocs = docs.where((doc) {
                   final data = doc.data() as Map<String, dynamic>;
                   
                   // 1. Search Filter
                   final searchLower = _searchQuery.toLowerCase();
                   final siteName = (data['site_name'] ?? '').toString().toLowerCase();
                   final model = (data['turbine_model'] ?? '').toString().toLowerCase();
                   final state = (data['state'] ?? '').toString().toLowerCase();
                   
                   final matchesSearch = siteName.contains(searchLower) || 
                                        model.contains(searchLower) || 
                                        state.contains(searchLower);
                   
                   // 2. Chip Filters
                   final effectiveState = _effectiveState?.trim().toLowerCase();
                   final docState = (data['state'] ?? '').toString().trim().toLowerCase();
                   final matchesState = effectiveState == null || docState == effectiveState;

                   final matchesSite = _selectedSite == null || data['site_name'] == _selectedSite;
                   final matchesModel = _selectedModel == null || data['turbine_model'] == _selectedModel;
                   
                   // 3. Date Filter
                   var matchesDate = true;
                   if (_selectedDateRange != null && data['planned_date'] != null) {
                     final date = (data['planned_date'] as Timestamp).toDate();
                     matchesDate = date.isAfter(_selectedDateRange!.start.subtract(const Duration(days: 1))) && 
                                   date.isBefore(_selectedDateRange!.end.add(const Duration(days: 1)));
                   }

                   return matchesSearch && matchesState && matchesSite && matchesModel && matchesDate;
                }).toList();

                if (filteredDocs.isEmpty) {
                  return const Center(child: Text('No plans found'));
                }

                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: filteredDocs.length,
                  itemBuilder: (context, index) {
                    return _buildPlanCard(filteredDocs[index]);
                  },
                );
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
          return Container(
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
          );
        },
      );
      return;
    }

    _showFilterDialog('State', allDocs, 'state', _selectedState, (val) {
      setState(() {
        _selectedState = val;
        // Cascading clear when State changes
        if (val == null) {
          _selectedSite = null;
          _selectedModel = null;
        } else {
          final targetState = val.trim().toLowerCase();
          final validSites = allDocs
              .where((d) => ((d.data() as Map<String, dynamic>)['state']?.toString().trim().toLowerCase() ?? '') == targetState)
              .map((d) => (d.data() as Map<String, dynamic>)['site_name']?.toString())
              .toSet();
          if (_selectedSite != null && !validSites.contains(_selectedSite)) {
            _selectedSite = null;
          }
          final validModels = allDocs
              .where((d) => ((d.data() as Map<String, dynamic>)['state']?.toString().trim().toLowerCase() ?? '') == targetState)
              .map((d) => (d.data() as Map<String, dynamic>)['turbine_model']?.toString())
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
    String field,
    String? currentValue,
    void Function(String?) onSelect,
  ) {
    final counts = <String, int>{};
    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final raw = data[field]?.toString().trim();
      if (raw != null && raw.isNotEmpty) {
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
    
    final siteName = data['site_name'] ?? 'Unknown Site';
    final turbineModel = data['turbine_model'] ?? 'Unknown Model';
    
    String mainDisplay;
    if (data.containsKey('number_of_turbines')) {
      mainDisplay = '${data['number_of_turbines']} Turbines';
    } else {
      mainDisplay = (data['turbine_id'] as String?) ?? 'Unknown ID';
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

    final auditors = (data['auditors'] as List<dynamic>?)?.join(', ') ?? 'No Auditors';
    
    DateTime? date;
    if (data['planned_date'] != null) {
      date = (data['planned_date'] as Timestamp).toDate();
    }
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
