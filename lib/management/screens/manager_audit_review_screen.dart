import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/renom_loading_indicator.dart';
import '../services/manager_audit_service.dart';
import '../services/manager_mis_sync_service.dart';

enum _TaskViewFilter {
  ncsOnly,
  openNcs,
  onSpotClosed,
  isMarked,
}

class _IsSeverityDialogResult {
  final bool isMarked;
  final String isNote;

  const _IsSeverityDialogResult({
    required this.isMarked,
    required this.isNote,
  });
}

/// Mobile-optimized audit inspection screen with inline Manager editing
/// (Observation, NC Category, Root Cause, Severity), Manager-only IS marking,
/// Approve, Send for Correction, live score preview, and MIS sync on approval.
class ManagerAuditReviewScreen extends StatefulWidget {
  /// Audit submission to inspect.
  final AuditSubmissionItem item;

  /// Active management session.
  final UserSession session;

  /// Optional Firestore override for widget testing.
  final FirebaseFirestore? firestoreOverride;

  /// Optional override controlling IS button visibility in tests.
  final bool? canAccessIsSeverityOverride;

  /// Optional override supplying dropdown catalogs in tests.
  final MasterReviewOptions? masterOptionsOverride;

  /// Creates a [ManagerAuditReviewScreen].
  const ManagerAuditReviewScreen({
    required this.item,
    required this.session,
    this.firestoreOverride,
    this.canAccessIsSeverityOverride,
    this.masterOptionsOverride,
    super.key,
  });

  @override
  State<ManagerAuditReviewScreen> createState() =>
      _ManagerAuditReviewScreenState();
}

class _ManagerAuditReviewScreenState extends State<ManagerAuditReviewScreen> {
  static const List<String> _quickCorrectionChips = <String>[
    'Incomplete photo evidence',
    'Root cause mismatch',
    'Action plan missing',
    'Severity needs revision',
    'Closure proof unclear',
  ];

  static const List<String> _severityOptions = <String>['CF', 'MCF', 'Aobs'];

  _TaskViewFilter _taskFilter = _TaskViewFilter.ncsOnly;
  String? _selectedCategory;
  bool _detailsExpanded = false;
  bool _isSubmitting = false;

  // Manager-only IS severity state
  bool _canAccessIsSeverity = false;
  final Map<String, ({bool isMarked, String isNote, String isMarkedBy})>
      _localIsState =
      <String, ({bool isMarked, String isNote, String isMarkedBy})>{};
  final Set<String> _togglingIsKeys = <String>{};

  // Master dropdown catalogs & live scoring config
  List<NcCategoryOption> _ncCategories = const <NcCategoryOption>[];
  List<RootCauseOption> _rootCauses = const <RootCauseOption>[];
  MisScoringConfig _scoringConfig =
      ManagerMisSyncService.instance.cachedScoringConfig;
  Map<String, bool> _workmanPenaltyMap =
      ManagerMisSyncService.instance.cachedWorkmanPenaltyMap;

  // Inline editable state per task key
  final Map<String, ManagerTaskEdit> _taskEdits = <String, ManagerTaskEdit>{};
  final Map<String, TextEditingController> _obsControllers =
      <String, TextEditingController>{};
  final Map<String, FocusNode> _obsFocusNodes = <String, FocusNode>{};
  final Map<String, Timer> _obsDebounceTimers = <String, Timer>{};
  final Map<String, String> _taskSaveStatus = <String, String>{};

  /// Local overrides before final Approve / Correction decision.
  final Map<String, ({String status, String remarks})> _pendingTaskMarks =
      <String, ({String status, String remarks})>{};

  bool get _canDecide {
    if (widget.item.bucket == AuditReviewBucket.pendingReview) return true;
    if (widget.session.role == AppUserRole.admin ||
        widget.session.role == AppUserRole.superadmin) {
      return widget.item.bucket == AuditReviewBucket.correction;
    }
    return false;
  }

  bool get _canEditTasks => _canDecide ||
      widget.session.role == AppUserRole.admin ||
      widget.session.role == AppUserRole.superadmin ||
      widget.session.role == AppUserRole.manager;

  bool get _isAlreadyApproved => widget.item.bucket == AuditReviewBucket.approved;

  @override
  void initState() {
    super.initState();
    for (final t in widget.item.tasks) {
      if (t.isNotOk) {
        _localIsState[t.key] = (
          isMarked: t.isMarked,
          isNote: t.isNote,
          isMarkedBy: t.isMarkedBy,
        );
      }
    }
    if (widget.canAccessIsSeverityOverride != null) {
      _canAccessIsSeverity = widget.canAccessIsSeverityOverride!;
    } else {
      unawaited(_loadIsAccess());
    }
    if (widget.masterOptionsOverride != null) {
      _ncCategories = widget.masterOptionsOverride!.ncCategories;
      _rootCauses = widget.masterOptionsOverride!.rootCauses;
    } else {
      unawaited(_loadMasterOptions());
    }
  }

  @override
  void dispose() {
    for (final timer in _obsDebounceTimers.values) {
      timer.cancel();
    }
    for (final ctrl in _obsControllers.values) {
      ctrl.dispose();
    }
    for (final node in _obsFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _loadIsAccess() async {
    final allowed = await ManagerAuditService.instance.canUserAccessIsSeverity(
      role: widget.session.role,
      email: widget.session.email,
      firestore: widget.firestoreOverride,
    );
    if (mounted) {
      setState(() => _canAccessIsSeverity = allowed);
    }
  }

  Future<void> _loadMasterOptions() async {
    final results = await Future.wait<Object>([
      ManagerAuditService.instance.loadMasterReviewOptions(
        firestore: widget.firestoreOverride,
      ),
      ManagerMisSyncService.instance.loadScoringConfig(
        firestore: widget.firestoreOverride,
      ),
      ManagerMisSyncService.instance.loadWorkmanPenaltyMap(
        firestore: widget.firestoreOverride,
      ),
    ]);
    if (mounted) {
      final options = results[0] as MasterReviewOptions;
      final cfg = results[1] as MisScoringConfig;
      final wMap = results[2] as Map<String, bool>;
      setState(() {
        _ncCategories = options.ncCategories;
        _rootCauses = options.rootCauses;
        _scoringConfig = cfg;
        _workmanPenaltyMap = wMap;
      });
    }
  }

  TextEditingController _obsControllerFor(AuditTaskEntry task) {
    return _obsControllers.putIfAbsent(
      task.key,
      () => TextEditingController(text: _effectiveObservation(task)),
    );
  }

  FocusNode _obsFocusNodeFor(AuditTaskEntry task) {
    return _obsFocusNodes.putIfAbsent(task.key, () {
      final node = FocusNode();
      node.addListener(() {
        if (!node.hasFocus) {
          _flushObservationSave(task.key);
        }
      });
      return node;
    });
  }

  String _effectiveObservation(AuditTaskEntry task) {
    return _taskEdits[task.key]?.observation ?? task.observation;
  }

  String _effectiveSeverity(AuditTaskEntry task) {
    final raw = _taskEdits[task.key]?.severity ?? task.severity;
    return ManagerMisSyncService.normalizeSeverity(raw);
  }

  String _effectiveNcCategory(AuditTaskEntry task) {
    return _taskEdits[task.key]?.ncCategory ?? task.ncCategory;
  }

  String _effectiveRootCause(AuditTaskEntry task) {
    return _taskEdits[task.key]?.rootCause ?? task.rootCause;
  }

  ({bool isMarked, String isNote, String isMarkedBy}) _effectiveIs(
    AuditTaskEntry task,
  ) {
    return _localIsState[task.key] ??
        (
          isMarked: task.isMarked,
          isNote: task.isNote,
          isMarkedBy: task.isMarkedBy,
        );
  }

  ({String? status, String? remarks}) _effectiveTaskMark(AuditTaskEntry task) {
    final pending = _pendingTaskMarks[task.key];
    if (pending != null) {
      return (status: pending.status, remarks: pending.remarks);
    }
    return (status: task.adminStatus, remarks: task.adminRemarks);
  }

  AuditScoreSummary _computeLiveScoreSummary() {
    final rawAuditData = widget.item.raw['audit_data'];
    final auditDataCopy = <String, dynamic>{};
    if (rawAuditData is Map) {
      rawAuditData.forEach((k, v) {
        if (v is Map) {
          final taskMap = Map<String, dynamic>.from(v);
          final edit = _taskEdits[k.toString()];
          if (edit != null) {
            if (edit.severity != null) {
              taskMap['severity'] = edit.severity;
              taskMap['sub_status'] = edit.severity;
            }
            if (edit.ncCategory != null) {
              taskMap['nc_category'] = edit.ncCategory;
            }
            if (edit.ncCategoryId != null) {
              taskMap['nc_category_id'] = edit.ncCategoryId;
            }
            if (edit.rootCause != null) {
              taskMap['root_cause'] = edit.rootCause;
            }
            if (edit.observation != null) {
              taskMap['observation'] = edit.observation;
            }
          }
          auditDataCopy[k.toString()] = taskMap;
        }
      });
    } else {
      return widget.item.scoreSummary;
    }

    final workmanMap = <String, bool>{
      ..._workmanPenaltyMap,
      for (final cat in _ncCategories) ...{
        if (cat.id.isNotEmpty) cat.id.toLowerCase(): cat.isWorkmanPenalty,
        if (cat.name.isNotEmpty) cat.name.toLowerCase(): cat.isWorkmanPenalty,
      },
    };

    return ManagerMisSyncService.computeScoreSummary(
      auditData: auditDataCopy,
      workmanPenaltyByNcCategory: workmanMap,
      scoringConfig: _scoringConfig,
    );
  }

  void _onObservationChanged(AuditTaskEntry task, String value) {
    final prev = _taskEdits[task.key] ?? const ManagerTaskEdit();
    _taskEdits[task.key] = prev.copyWith(observation: value);
    _obsDebounceTimers[task.key]?.cancel();
    setState(() => _taskSaveStatus[task.key] = 'editing');
    _obsDebounceTimers[task.key] = Timer(
      const Duration(milliseconds: 700),
      () => _persistTaskEdit(task.key, observation: value),
    );
  }

  void _flushObservationSave(String taskKey) {
    final timer = _obsDebounceTimers.remove(taskKey);
    if (timer != null && timer.isActive) {
      timer.cancel();
      final obs = _obsControllers[taskKey]?.text;
      if (obs != null) {
        unawaited(_persistTaskEdit(taskKey, observation: obs));
      }
    }
  }

  void _flushAllPendingObservations() {
    final keys = List<String>.from(_obsDebounceTimers.keys);
    for (final k in keys) {
      _flushObservationSave(k);
    }
  }

  Future<void> _persistTaskEdit(
    String taskKey, {
    String? observation,
    String? severity,
    String? ncCategory,
    String? ncCategoryId,
    String? rootCause,
    String? rootCauseId,
  }) async {
    if (!mounted) return;
    setState(() => _taskSaveStatus[taskKey] = 'saving');
    try {
      await ManagerAuditService.instance.updateTaskDetails(
        auditId: widget.item.id,
        taskKey: taskKey,
        observation: observation,
        severity: severity,
        ncCategory: ncCategory,
        ncCategoryId: ncCategoryId,
        rootCause: rootCause,
        rootCauseId: rootCauseId,
        alsoSyncApprovedNc: _isAlreadyApproved,
        firestore: widget.firestoreOverride,
      );
      if (mounted) {
        setState(() => _taskSaveStatus[taskKey] = 'saved');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _taskSaveStatus[taskKey] = 'error');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save change: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    }
  }

  ({Color fg, Color bg, Color border}) _severityColors(
    BuildContext context,
    String severity,
  ) {
    switch (ManagerMisSyncService.normalizeSeverity(severity)) {
      case 'CF':
        return AppDesignTokens.badgeColors(context, CleanBadgeTone.cf);
      case 'MCF':
        return AppDesignTokens.badgeColors(context, CleanBadgeTone.mcf);
      default:
        return AppDesignTokens.badgeColors(context, CleanBadgeTone.aobs);
    }
  }

  Future<void> _handleToggleIsSeverity(AuditTaskEntry task) async {
    if (!_canAccessIsSeverity || _togglingIsKeys.contains(task.key)) return;
    final current = _effectiveIs(task);
    final result = await _showIsSeverityDialog(
      currentIsMarked: current.isMarked,
      currentIsNote: current.isNote,
    );
    if (result == null || !mounted) return;

    final previous = current;
    final actorName = widget.session.name.trim().isNotEmpty
        ? widget.session.name.trim()
        : widget.session.email.trim();

    setState(() {
      _togglingIsKeys.add(task.key);
      _localIsState[task.key] = (
        isMarked: result.isMarked,
        isNote: result.isMarked ? result.isNote.trim() : '',
        isMarkedBy: result.isMarked ? actorName : '',
      );
    });

    try {
      await ManagerAuditService.instance.toggleTaskIsSeverity(
        auditId: widget.item.id,
        taskKey: task.key,
        isMarked: result.isMarked,
        isNote: result.isNote,
        actor: widget.session,
        firestore: widget.firestoreOverride,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.isMarked
                ? 'Task marked as IS severity.'
                : 'IS severity removed from task.',
          ),
          backgroundColor: result.isMarked
              ? const Color(0xFFBE123C)
              : AppDesignTokens.primaryTeal,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _localIsState[task.key] = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update IS severity: $e'),
          backgroundColor: Colors.red[800],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingIsKeys.remove(task.key));
      }
    }
  }

  Future<_IsSeverityDialogResult?> _showIsSeverityDialog({
    required bool currentIsMarked,
    required String currentIsNote,
  }) {
    return showDialog<_IsSeverityDialogResult>(
      context: context,
      builder: (_) => _IsSeverityDialog(
        currentIsMarked: currentIsMarked,
        currentIsNote: currentIsNote,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final liveSummary = _computeLiveScoreSummary();

    // Only show Not OK (NC) points — OK and N/A are hidden completely.
    final ncTasks = item.tasks.where((t) => t.isNotOk).toList();
    final categories = ncTasks
        .map((t) => t.mainCategory)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filteredTasks = ncTasks.where((t) {
      if (_selectedCategory != null && t.mainCategory != _selectedCategory) {
        return false;
      }
      switch (_taskFilter) {
        case _TaskViewFilter.ncsOnly:
          return true;
        case _TaskViewFilter.openNcs:
          return !t.isCorrected;
        case _TaskViewFilter.onSpotClosed:
          return t.isCorrected;
        case _TaskViewFilter.isMarked:
          return _effectiveIs(t).isMarked;
      }
    }).toList();

    final isMarkedCount = ncTasks.where((t) => _effectiveIs(t).isMarked).length;

    return Scaffold(
      backgroundColor: AppDesignTokens.canvas(context),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.transparent,
        flexibleSpace: Container(
          decoration: AppDesignTokens.appBarDecoration(context),
        ),
        foregroundColor: AppDesignTokens.primaryText(context),
        systemOverlayStyle:
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.site} - ${item.turbine}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              DateFormat('dd MMM yyyy').format(item.auditDate),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: _buildBucketPill(item.bucket),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                _buildSummaryHeaderCard(context, liveSummary),
                const SizedBox(height: 14),
                if (item.managerComment.isNotEmpty) ...[
                  _buildManagerCommentBanner(context, item.managerComment),
                  const SizedBox(height: 14),
                ],
                _buildTaskFilterStrip(context, categories, isMarkedCount),
                const SizedBox(height: 12),
                CleanSectionHeader(
                  title: 'NC Checkpoints',
                  trailingText: '${filteredTasks.length} shown',
                ),
                const SizedBox(height: 10),
                if (filteredTasks.isEmpty)
                  const CleanEmptyState(title: 'No matching NC checkpoints')
                else
                  ...filteredTasks.map((t) => _buildTaskCard(context, t)),
              ],
            ),
          ),
          _buildBottomActionBar(context, liveSummary),
        ],
      ),
    );
  }

  Widget _buildBucketPill(AuditReviewBucket bucket) {
    switch (bucket) {
      case AuditReviewBucket.pendingReview:
        return const CleanStatusPill(
          label: 'Pending Review',
          tone: CleanBadgeTone.pending,
          compact: true,
        );
      case AuditReviewBucket.correction:
        return const CleanStatusPill(
          label: 'Correction',
          tone: CleanBadgeTone.correction,
          compact: true,
        );
      case AuditReviewBucket.approved:
        return const CleanStatusPill(
          label: 'Approved',
          tone: CleanBadgeTone.approved,
          compact: true,
        );
      case AuditReviewBucket.selfReview:
        return const CleanStatusPill(
          label: 'Self Review',
          tone: CleanBadgeTone.neutral,
          compact: true,
        );
    }
  }

  Widget _buildSummaryHeaderCard(
    BuildContext context,
    AuditScoreSummary summary,
  ) {
    final item = widget.item;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'OVERALL SCORE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${summary.overallScore} / 15.0',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.brandColor(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '${summary.overallCompliance}% compliance',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WORKMAN SCORE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${summary.workmanScore} / 15.0',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.primaryText(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '${summary.workmanCompliance}% compliance',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CleanStatusPill(
                label: 'Open NC ${summary.openNcCount}',
                tone: summary.openNcCount > 0
                    ? CleanBadgeTone.cf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'Closure During Audit ${summary.onSpotClosedCount}',
                tone: CleanBadgeTone.info,
                compact: true,
              ),
              CleanStatusPill(
                label: 'CF ${summary.cfCount}',
                tone: summary.cfCount > 0
                    ? CleanBadgeTone.cf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'MCF ${summary.mcfCount}',
                tone: summary.mcfCount > 0
                    ? CleanBadgeTone.mcf
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
              CleanStatusPill(
                label: 'Aobs ${summary.aobsCount}',
                tone: summary.aobsCount > 0
                    ? CleanBadgeTone.aobs
                    : CleanBadgeTone.neutral,
                compact: true,
              ),
            ],
          ),
          const Divider(height: 24),
          CleanKeyValueGrid(
            columns: 3,
            items: [
              CleanKeyValue(label: 'Auditor', value: item.auditorName),
              CleanKeyValue(label: 'State', value: item.state),
              CleanKeyValue(label: 'Model', value: item.turbineModel),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
            child: Text(
              _detailsExpanded ? 'Hide audit metadata' : 'View audit metadata',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.brandColor(context),
              ),
            ),
          ),
          if (_detailsExpanded) ...[
            const SizedBox(height: 12),
            CleanKeyValueGrid(
              columns: 2,
              items: [
                CleanKeyValue(label: 'Customer', value: item.customerName),
                CleanKeyValue(
                  label: 'WTG Rating',
                  value: item.ratingKw.isNotEmpty ? item.ratingKw : '-',
                ),
                CleanKeyValue(
                  label: 'Maintenance Type',
                  value: item.maintenanceType,
                ),
                CleanKeyValue(
                  label: 'Assessment Stage',
                  value: item.assessmentStage,
                ),
                CleanKeyValue(label: 'PM Lead', value: item.pmLead),
                CleanKeyValue(label: 'PM Team', value: item.pmTeam),
                CleanKeyValue(
                  label: 'Plan Maint. Date',
                  value: item.planMaintenanceDate != null
                      ? DateFormat('dd MMM yyyy')
                          .format(item.planMaintenanceDate!)
                      : '-',
                ),
                CleanKeyValue(
                  label: 'Actual Maint. Date',
                  value: item.actualMaintenanceDate != null
                      ? DateFormat('dd MMM yyyy')
                          .format(item.actualMaintenanceDate!)
                      : '-',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildManagerCommentBanner(BuildContext context, String comment) {
    final colors = AppDesignTokens.badgeColors(
      context,
      widget.item.bucket == AuditReviewBucket.correction
          ? CleanBadgeTone.correction
          : CleanBadgeTone.info,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'MANAGER REVIEW COMMENT',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            comment,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskFilterStrip(
    BuildContext context,
    List<String> categories,
    int isMarkedCount,
  ) {
    final filterLabels = <(_TaskViewFilter, String)>[
      (_TaskViewFilter.ncsOnly, 'All NCs'),
      (_TaskViewFilter.openNcs, 'Open NCs'),
      (_TaskViewFilter.onSpotClosed, 'Closure During Audit'),
      if (_canAccessIsSeverity)
        (_TaskViewFilter.isMarked, 'IS Marked ($isMarkedCount)'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < filterLabels.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _buildChip(
                  context: context,
                  label: filterLabels[i].$2,
                  selected: _taskFilter == filterLabels[i].$1,
                  accentColor: filterLabels[i].$1 == _TaskViewFilter.isMarked
                      ? const Color(0xFFBE123C)
                      : null,
                  onTap: () =>
                      setState(() => _taskFilter = filterLabels[i].$1),
                ),
              ],
            ],
          ),
        ),
        if (categories.length > 1) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                CleanFilterChip(
                  label: 'Category',
                  selectedValue: _selectedCategory,
                  onTap: () => _showCategoryPicker(categories),
                  onClear: () => setState(() => _selectedCategory = null),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildChip({
    required BuildContext context,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color? accentColor,
  }) {
    final brand = accentColor ?? AppDesignTokens.brandColor(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? brand : AppDesignTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? brand : AppDesignTokens.hairlineBorder(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected
                ? Colors.white
                : (accentColor ?? AppDesignTokens.primaryText(context)),
          ),
        ),
      ),
    );
  }

  Future<void> _showCategoryPicker(List<String> categories) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: CleanSectionHeader(
                  title: 'Filter by Category',
                  trailingText: _selectedCategory != null ? 'Clear' : null,
                  onTrailingTap: _selectedCategory != null
                      ? () {
                          setState(() => _selectedCategory = null);
                          Navigator.pop(sheetCtx);
                        }
                      : null,
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: categories.length,
                  itemBuilder: (ctx, idx) {
                    final cat = categories[idx];
                    final isSelected = cat == _selectedCategory;
                    return ListTile(
                      title: Text(
                        cat,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? AppDesignTokens.brandColor(context)
                              : AppDesignTokens.primaryText(context),
                        ),
                      ),
                      onTap: () {
                        setState(() => _selectedCategory = cat);
                        Navigator.pop(sheetCtx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTaskCard(BuildContext context, AuditTaskEntry task) {
    final mark = _effectiveTaskMark(task);
    final isFlagged = mark.status?.toLowerCase() == 'correction';
    final isAccepted = mark.status?.toLowerCase() == 'approved';
    final sev = _effectiveSeverity(task);
    final sevColors = _severityColors(context, sev);
    final isState = _effectiveIs(task);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAccent = isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C);
    final saveState = _taskSaveStatus[task.key];

    final borderColor = isFlagged
        ? AppDesignTokens.badgeColors(context, CleanBadgeTone.correction).fg
        : (isState.isMarked
            ? isAccent.withValues(alpha: 0.7)
            : AppDesignTokens.hairlineBorder(context));

    final ncCategoryValue = _effectiveNcCategory(task);
    final rootCauseValue = _effectiveRootCause(task);

    final ncCatItems = <String>{
      for (final c in _ncCategories) c.name,
      if (ncCategoryValue.trim().isNotEmpty) ncCategoryValue.trim(),
    }.toList();

    final rcItems = <String>{
      for (final r in _rootCauses) r.label,
      if (rootCauseValue.trim().isNotEmpty) rootCauseValue.trim(),
    }.toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: (isFlagged || isState.isMarked) ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row: Category + small Checkpoint + [IS] [Severity Dropdown]
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.subCategory.isNotEmpty
                          ? '${task.mainCategory} / ${task.subCategory}'
                          : task.mainCategory,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.brandColor(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    // Small Checkpoint font as requested
                    Text(
                      task.question,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // IS button to the LEFT of Severity dropdown
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_canAccessIsSeverity) ...[
                    _buildIsToggleButton(
                      context: context,
                      task: task,
                      isMarked: isState.isMarked,
                      isLoading: _togglingIsKeys.contains(task.key),
                      accent: isAccent,
                    ),
                    const SizedBox(width: 6),
                  ],
                  _buildSeverityDropdown(
                    context: context,
                    task: task,
                    currentSeverity: sev,
                    colors: sevColors,
                  ),
                ],
              ),
            ],
          ),

          if (isState.isMarked && isState.isNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isAccent.withValues(alpha: isDark ? 0.16 : 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: isAccent.withValues(alpha: 0.35)),
              ),
              child: Text(
                'IS Note: ${isState.isNote}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isAccent,
                ),
              ),
            ),
          ],

          // Big, Bordered, Fully Editable Observation
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'OBSERVATION',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: AppDesignTokens.mutedText(context),
                ),
              ),
              const Spacer(),
              if (saveState == 'saving')
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RenomLoadingIndicator(size: 12),
                    SizedBox(width: 4),
                    Text(
                      'Saving...',
                      style: TextStyle(fontSize: 10.5, color: Colors.grey),
                    ),
                  ],
                )
              else if (saveState == 'saved')
                const Text(
                  'Saved',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF059669),
                  ),
                )
              else if (saveState == 'error')
                const Text(
                  'Save failed',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          TextField(
            key: ValueKey('obs_${task.key}'),
            controller: _obsControllerFor(task),
            focusNode: _obsFocusNodeFor(task),
            readOnly: !_canEditTasks || _isSubmitting,
            minLines: 2,
            maxLines: null,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: AppDesignTokens.primaryText(context),
            ),
            onChanged: (val) => _onObservationChanged(task, val),
            decoration: InputDecoration(
              hintText: 'Enter observation...',
              hintStyle: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: AppDesignTokens.mutedText(context),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              filled: true,
              fillColor: AppDesignTokens.subtleSurface(context)
                  .withValues(alpha: 0.55),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppDesignTokens.hairlineBorder(context),
                  width: 1.2,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppDesignTokens.primaryText(context)
                      .withValues(alpha: 0.22),
                  width: 1.2,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppDesignTokens.brandColor(context),
                  width: 1.8,
                ),
              ),
            ),
          ),

          if (task.remarks.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildTextBlock(context, 'Auditor Remarks', task.remarks),
          ],

          // Editable NC Category & Root Cause dropdowns
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildEditableDropdownField(
                  context: context,
                  key: ValueKey('nc_cat_${task.key}'),
                  label: 'NC Category',
                  value: ncCategoryValue.trim().isNotEmpty
                      ? ncCategoryValue.trim()
                      : null,
                  items: ncCatItems,
                  enabled: _canEditTasks && !_isSubmitting,
                  onChanged: (selected) {
                    if (selected == null) return;
                    final matched = _ncCategories.where(
                      (c) => c.name == selected,
                    );
                    final catId = matched.isNotEmpty ? matched.first.id : '';
                    setState(() {
                      final prev =
                          _taskEdits[task.key] ?? const ManagerTaskEdit();
                      _taskEdits[task.key] = prev.copyWith(
                        ncCategory: selected,
                        ncCategoryId: catId,
                      );
                    });
                    unawaited(
                      _persistTaskEdit(
                        task.key,
                        ncCategory: selected,
                        ncCategoryId: catId,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildEditableDropdownField(
                  context: context,
                  key: ValueKey('root_cause_${task.key}'),
                  label: 'Root Cause',
                  value: rootCauseValue.trim().isNotEmpty
                      ? rootCauseValue.trim()
                      : null,
                  items: rcItems,
                  enabled: _canEditTasks && !_isSubmitting,
                  onChanged: (selected) {
                    if (selected == null) return;
                    final matched = _rootCauses.where(
                      (r) => r.label == selected,
                    );
                    final rcId = matched.isNotEmpty ? matched.first.id : '';
                    setState(() {
                      final prev =
                          _taskEdits[task.key] ?? const ManagerTaskEdit();
                      _taskEdits[task.key] = prev.copyWith(
                        rootCause: selected,
                        rootCauseId: rcId,
                      );
                    });
                    unawaited(
                      _persistTaskEdit(
                        task.key,
                        rootCause: selected,
                        rootCauseId: rcId,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          if (task.actionPlan.isNotEmpty ||
              task.targetDate != null ||
              task.piStatus.isNotEmpty ||
              task.piNumber.isNotEmpty) ...[
            const SizedBox(height: 10),
            CleanKeyValueGrid(
              columns: 2,
              items: [
                if (task.actionPlan.isNotEmpty)
                  CleanKeyValue(label: 'Action Plan', value: task.actionPlan),
                if (task.targetDate != null)
                  CleanKeyValue(
                    label: 'Target Date',
                    value: DateFormat('dd MMM yyyy').format(task.targetDate!),
                  ),
                if (task.piStatus.isNotEmpty || task.piNumber.isNotEmpty)
                  CleanKeyValue(
                    label: 'PI Details',
                    value: [task.piStatus, task.piNumber]
                        .where((s) => s.isNotEmpty)
                        .join(' '),
                  ),
              ],
            ),
          ],

          if (task.photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'EVIDENCE PHOTOS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: AppDesignTokens.mutedText(context),
              ),
            ),
            const SizedBox(height: 6),
            _buildPhotoStrip(context, task.photos),
          ],

          if (task.isCorrected) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppDesignTokens.badgeColors(
                  context,
                  CleanBadgeTone.approved,
                ).bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppDesignTokens.badgeColors(
                    context,
                    CleanBadgeTone.approved,
                  ).border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Closure During Audit',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: AppDesignTokens.badgeColors(
                            context,
                            CleanBadgeTone.approved,
                          ).fg,
                        ),
                      ),
                      const CleanStatusPill(
                        label: 'Closed',
                        tone: CleanBadgeTone.approved,
                        compact: true,
                      ),
                    ],
                  ),
                  if (task.closureRemark.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      task.closureRemark,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                  ],
                  if (task.closurePhotos.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildPhotoStrip(context, task.closurePhotos),
                  ],
                ],
              ),
            ),
          ],

          if (mark.status != null && mark.status!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                CleanStatusPill(
                  label: isFlagged ? 'Flagged' : 'Accepted',
                  tone: isFlagged
                      ? CleanBadgeTone.correction
                      : CleanBadgeTone.approved,
                  compact: true,
                ),
                if (mark.remarks != null && mark.remarks!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      mark.remarks!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],

          if (_canDecide) ...[
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => _openTaskFlagDialog(task, mark.remarks ?? ''),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppDesignTokens.badgeColors(
                        context,
                        CleanBadgeTone.correction,
                      ).fg,
                      side: BorderSide(
                        color: isFlagged
                            ? AppDesignTokens.badgeColors(
                                context,
                                CleanBadgeTone.correction,
                              ).fg
                            : AppDesignTokens.hairlineBorder(context),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text(
                      isFlagged ? 'Edit Flag' : 'Flag',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () {
                            setState(() {
                              _pendingTaskMarks[task.key] = (
                                status: 'Approved',
                                remarks: '',
                              );
                            });
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppDesignTokens.brandColor(context),
                      backgroundColor: isAccepted
                          ? AppDesignTokens.brandColor(context)
                              .withValues(alpha: 0.10)
                          : null,
                      side: BorderSide(
                        color: isAccepted
                            ? AppDesignTokens.brandColor(context)
                            : AppDesignTokens.hairlineBorder(context),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text(
                      isAccepted ? 'Accepted' : 'Accept NC',
                      style: const TextStyle(
                        fontSize: 12,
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
    );
  }

  Widget _buildIsToggleButton({
    required BuildContext context,
    required AuditTaskEntry task,
    required bool isMarked,
    required bool isLoading,
    required Color accent,
  }) {
    return Material(
      color: isMarked ? accent : accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        key: ValueKey('is_btn_${task.key}'),
        onTap: (_isSubmitting || isLoading)
            ? null
            : () => _handleToggleIsSeverity(task),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isMarked ? accent : accent.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          alignment: Alignment.center,
          child: isLoading
              ? RenomLoadingIndicator(
                  size: 14,
                  primaryColor: isMarked ? Colors.white : accent,
                  accentColor: isMarked ? Colors.white70 : accent,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.stop_circle_rounded,
                      size: 13,
                      color: isMarked ? Colors.white : accent,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'IS',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: isMarked ? Colors.white : accent,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildSeverityDropdown({
    required BuildContext context,
    required AuditTaskEntry task,
    required String currentSeverity,
    required ({Color fg, Color bg, Color border}) colors,
  }) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border, width: 1.2),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: ValueKey('sev_dd_${task.key}'),
          value: _severityOptions.contains(currentSeverity)
              ? currentSeverity
              : 'Aobs',
          isDense: true,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: colors.fg,
          ),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: colors.fg,
          ),
          dropdownColor: AppDesignTokens.cardSurface(context),
          items: _severityOptions.map((sev) {
            final c = _severityColors(context, sev);
            return DropdownMenuItem<String>(
              value: sev,
              child: Text(
                sev,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: c.fg,
                ),
              ),
            );
          }).toList(),
          onChanged: (!_canEditTasks || _isSubmitting)
              ? null
              : (selected) {
                  if (selected == null || selected == currentSeverity) return;
                  setState(() {
                    final prev =
                        _taskEdits[task.key] ?? const ManagerTaskEdit();
                    _taskEdits[task.key] = prev.copyWith(severity: selected);
                  });
                  unawaited(_persistTaskEdit(task.key, severity: selected));
                },
        ),
      ),
    );
  }

  Widget _buildEditableDropdownField({
    required BuildContext context,
    required Key key,
    required String label,
    required String? value,
    required List<String> items,
    required bool enabled,
    required ValueChanged<String?> onChanged,
  }) {
    final effectiveValue =
        (value != null && items.contains(value)) ? value : null;

    return DropdownButtonFormField<String>(
      key: key,
      initialValue: effectiveValue,
      isExpanded: true,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppDesignTokens.primaryText(context),
      ),
      dropdownColor: AppDesignTokens.cardSurface(context),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppDesignTokens.mutedText(context),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
        filled: true,
        fillColor: AppDesignTokens.subtleSurface(context)
            .withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: AppDesignTokens.hairlineBorder(context),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: AppDesignTokens.primaryText(context).withValues(alpha: 0.2),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: AppDesignTokens.brandColor(context),
            width: 1.5,
          ),
        ),
      ),
      hint: Text(
        'Select $label',
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          color: AppDesignTokens.mutedText(context),
        ),
      ),
      items: items
          .map(
            (opt) => DropdownMenuItem<String>(
              value: opt,
              child: Text(
                opt,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: enabled ? onChanged : null,
    );
  }

  Widget _buildTextBlock(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: AppDesignTokens.mutedText(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: AppDesignTokens.primaryText(context),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoStrip(BuildContext context, List<String> photos) {
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final url = photos[index];
          return GestureDetector(
            onTap: () => PhotoViewerDialog.show(
              context,
              photos: photos,
              initialIndex: index,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: AppDesignTokens.subtleSurface(context),
                  border: Border.all(
                    color: AppDesignTokens.hairlineBorder(context),
                  ),
                ),
                child: Image.network(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  filterQuality: FilterQuality.low,
                  errorBuilder: (ctx, err, st) => Center(
                    child: Text(
                      'Image',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openTaskFlagDialog(
    AuditTaskEntry task,
    String initialRemark,
  ) async {
    final controller = TextEditingController(text: initialRemark);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Flag Checkpoint',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Specify what needs correction on this checkpoint',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
              foregroundColor: Colors.white,
            ),
            child: const Text('Flag'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (result != null && result.isNotEmpty && mounted) {
      setState(() {
        _pendingTaskMarks[task.key] = (
          status: 'Correction',
          remarks: result,
        );
      });
    }
  }

  Widget _buildBottomActionBar(
    BuildContext context,
    AuditScoreSummary liveSummary,
  ) {
    final item = widget.item;
    if (!_canDecide) {
      if (item.bucket != AuditReviewBucket.approved) {
        return const SizedBox.shrink();
      }
      final approvedDate = item.approvedAt != null
          ? DateFormat('dd MMM yyyy').format(item.approvedAt!)
          : '';
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppDesignTokens.cardSurface(context),
          border: Border(
            top: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              item.approvedByName.isNotEmpty
                  ? 'Approved by ${item.approvedByName}${approvedDate.isNotEmpty ? ' on $approvedDate' : ''}'
                  : 'Audit Approved',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.badgeColors(
                  context,
                  CleanBadgeTone.approved,
                ).fg,
              ),
            ),
          ),
        ),
      );
    }

    final hasFlaggedTasks = _pendingTaskMarks.values
        .any((m) => m.status.toLowerCase() == 'correction');

    return Container(
      decoration: BoxDecoration(
        color: AppDesignTokens.cardSurface(context),
        border: Border(
          top: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          _flushAllPendingObservations();
                          _showCorrectionSheet();
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppDesignTokens.badgeColors(
                      context,
                      CleanBadgeTone.correction,
                    ).fg,
                    side: BorderSide(
                      color: AppDesignTokens.badgeColors(
                        context,
                        CleanBadgeTone.correction,
                      ).fg,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: const Text(
                    'Send for Correction',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: (_isSubmitting || hasFlaggedTasks)
                      ? null
                      : () {
                          _flushAllPendingObservations();
                          _showApproveSheet(liveSummary);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppDesignTokens.primaryTeal,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        AppDesignTokens.primaryTeal.withValues(alpha: 0.45),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: _isSubmitting
                      ? const RenomLoadingIndicator(
                          size: 18,
                          primaryColor: Colors.white,
                          accentColor: Colors.white70,
                        )
                      : const Text(
                          'Approve Audit',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showCorrectionSheet() async {
    final commentController = TextEditingController();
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
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Send Audit for Correction',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.primaryText(context),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _quickCorrectionChips.map((chip) {
                          return GestureDetector(
                            onTap: () {
                              final current = commentController.text.trim();
                              commentController.text = current.isEmpty
                                  ? chip
                                  : '$current; $chip';
                              setSheetState(() => errorText = null);
                            },
                            child: CleanStatusPill(
                              label: chip,
                              tone: CleanBadgeTone.neutral,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: commentController,
                        maxLines: 3,
                        onChanged: (_) {
                          if (errorText != null) {
                            setSheetState(() => errorText = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Manager Correction Comment',
                          errorText: errorText,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () {
                          if (commentController.text.trim().isEmpty) {
                            setSheetState(() {
                              errorText = 'Please enter a correction comment.';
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
                          'Confirm Return for Correction',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    final comment = commentController.text.trim();
    commentController.dispose();

    if (confirmed == true && comment.isNotEmpty) {
      setState(() => _isSubmitting = true);
      try {
        await ManagerAuditService.instance.sendForCorrection(
          item: widget.item,
          reviewer: widget.session,
          managerComment: comment,
          taskReviewUpdates:
              _pendingTaskMarks.isNotEmpty ? _pendingTaskMarks : null,
          taskFieldEdits: _taskEdits.isNotEmpty ? _taskEdits : null,
          firestoreOverride: widget.firestoreOverride,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Audit returned for correction.'),
            backgroundColor: Color(0xFFB91C1C),
          ),
        );
        Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to send for correction: $e'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _showApproveSheet(AuditScoreSummary summary) async {
    final remarkController = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(sheetCtx).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Approve Audit',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.subtleSurface(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppDesignTokens.hairlineBorder(context),
                      ),
                    ),
                    child: CleanKeyValueGrid(
                      columns: 3,
                      items: [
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
                        CleanKeyValue(
                          label: 'Total NCs',
                          value: '${summary.totalNcCount}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: remarkController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Approval Remark (Optional)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(sheetCtx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppDesignTokens.primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Confirm Approve Audit',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    final remark = remarkController.text.trim();
    remarkController.dispose();

    if (confirmed == true) {
      setState(() => _isSubmitting = true);
      try {
        await ManagerAuditService.instance.approveAudit(
          item: widget.item,
          reviewer: widget.session,
          managerComment: remark,
          taskReviewUpdates:
              _pendingTaskMarks.isNotEmpty ? _pendingTaskMarks : null,
          taskFieldEdits: _taskEdits.isNotEmpty ? _taskEdits : null,
          firestoreOverride: widget.firestoreOverride,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Audit approved and synced to SQA RIQMA MIS.'),
            backgroundColor: AppDesignTokens.primaryTeal,
          ),
        );
        Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to approve audit: $e'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }
  }
}

class _IsSeverityDialog extends StatefulWidget {
  final bool currentIsMarked;
  final String currentIsNote;

  const _IsSeverityDialog({
    required this.currentIsMarked,
    required this.currentIsNote,
  });

  @override
  State<_IsSeverityDialog> createState() => _IsSeverityDialogState();
}

class _IsSeverityDialogState extends State<_IsSeverityDialog> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.currentIsNote);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C);

    return Dialog(
      backgroundColor: AppDesignTokens.cardSurface(context),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppDesignTokens.hairlineBorder(context)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.stop_circle_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.currentIsMarked ? 'IS Severity' : 'Mark as IS',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 28,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppDesignTokens.mutedText(context),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteController,
                autofocus: true,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 13,
                  color: AppDesignTokens.primaryText(context),
                ),
                decoration: InputDecoration(
                  labelText: 'Comment (Optional)',
                  hintText: 'Add internal note (optional)...',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  filled: true,
                  fillColor: AppDesignTokens.subtleSurface(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: AppDesignTokens.hairlineBorder(context),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: accent, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (widget.currentIsMarked)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(
                        const _IsSeverityDialogResult(
                          isMarked: false,
                          isNote: '',
                        ),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.red.shade600,
                      ),
                      child: const Text(
                        'Remove IS',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(
                      _IsSeverityDialogResult(
                        isMarked: true,
                        isNote: _noteController.text.trim(),
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      widget.currentIsMarked ? 'Save' : 'Mark IS',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
