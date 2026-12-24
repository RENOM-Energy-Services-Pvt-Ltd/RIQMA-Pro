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
  int _reviewMode = 0; // 0 = Audit Reviews, 1 = NC Approvals
  String _searchQuery = '';
  String? _selectedState;
  String? _selectedSite;
  String? _selectedModel;
  String? _selectedAuditor;
  late OmsUserProfile _omsProfile;
  late Stream<OmsNcFeedSnapshot> _ncFeedStream;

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
      assignedSites: widget.session.assignedSites,
    );
    _ncFeedStream = OmsNcRepository.instance.watchNcFeed(_omsProfile);
  }

  @override
  void dispose() {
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

    final pendingCount = widget.audits
        .where((a) => a.bucket == AuditReviewBucket.pendingReview)
        .length;
    final correctionCount = widget.audits
        .where((a) => a.bucket == AuditReviewBucket.correction)
        .length;
    final approvedCount = widget.audits
        .where((a) => a.bucket == AuditReviewBucket.approved)
        .length;

    final states = widget.audits
        .map((a) => a.state)
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final sites = widget.audits
        .where((a) => _selectedState == null || a.state == _selectedState)
        .map((a) => a.site)
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final models = widget.audits
        .where((a) =>
            (_selectedState == null || a.state == _selectedState) &&
            (_selectedSite == null || a.site == _selectedSite))
        .map((a) => a.turbineModel)
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final auditors = widget.audits
        .map((a) => a.auditorName)
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filtered = widget.audits.where((a) {
      switch (widget.selectedSegment) {
        case 0:
          if (a.bucket != AuditReviewBucket.pendingReview) return false;
          break;
        case 1:
          if (a.bucket != AuditReviewBucket.correction) return false;
          break;
        case 2:
          if (a.bucket != AuditReviewBucket.approved) return false;
          break;
        default:
          break;
      }

      if (_selectedState != null && a.state != _selectedState) return false;
      if (_selectedSite != null && a.site != _selectedSite) return false;
      if (_selectedModel != null && a.turbineModel != _selectedModel) {
        return false;
      }
      if (_selectedAuditor != null && a.auditorName != _selectedAuditor) {
        return false;
      }

      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final matches = a.site.toLowerCase().contains(q) ||
            a.turbine.toLowerCase().contains(q) ||
            a.auditorName.toLowerCase().contains(q) ||
            a.turbineModel.toLowerCase().contains(q) ||
            a.state.toLowerCase().contains(q);
        if (!matches) return false;
      }
      return true;
    }).toList();

    final hasActiveFilters = _selectedState != null ||
        _selectedSite != null ||
        _selectedModel != null ||
        _selectedAuditor != null ||
        _searchQuery.trim().isNotEmpty;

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
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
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
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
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
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
                    children: const [
                      CleanEmptyState(title: 'No audits in this view'),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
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
