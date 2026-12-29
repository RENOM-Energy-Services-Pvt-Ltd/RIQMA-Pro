import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../screens/audit_task_screen.dart' show FastPageScrollPhysics;
import '../../services/photo_capture_service.dart';
import '../../widgets/network_stability_dialog.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/renom_loading_indicator.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_closure_draft_manager.dart';
import '../services/oms_nc_repository.dart';
import '../widgets/oms_before_after_strip.dart';
import '../widgets/oms_cycle_stepper.dart';
import '../widgets/oms_electric_card.dart';

/// Swipeable Task-Screen-style workspace for NC closure (Site Engineer)
/// and 3-tier verification (Site Incharge, Auditor, Manager).
class OmsNcWorkspaceScreen extends StatefulWidget {
  final List<OmsNcItem> items;
  final OmsUserProfile userProfile;
  final int initialIndex;
  final String? titleOverride;

  const OmsNcWorkspaceScreen({
    required this.items,
    required this.userProfile,
    this.initialIndex = 0,
    this.titleOverride,
    super.key,
  });

  @override
  State<OmsNcWorkspaceScreen> createState() => _OmsNcWorkspaceScreenState();
}

class _OmsNcWorkspaceScreenState extends State<OmsNcWorkspaceScreen> {
  late final PageController _pageController;
  final ValueNotifier<bool> _isPageScrolling = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isTextEditing = ValueNotifier<bool>(false);

  late List<OmsNcItem> _items;
  late int _currentPage;
  bool _isSubmitting = false;

  // Per-page keys so bottom CTA can validate and submit the active page cleanly.
  final Map<String, GlobalKey<_NcWorkspacePageState>> _pageKeys = {};

  @override
  void initState() {
    super.initState();
    _items = List<OmsNcItem>.from(widget.items);
    _currentPage =
        _items.isEmpty ? 0 : widget.initialIndex.clamp(0, _items.length - 1);
    _pageController = PageController(initialPage: _currentPage);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _isPageScrolling.dispose();
    _isTextEditing.dispose();
    super.dispose();
  }

  GlobalKey<_NcWorkspacePageState> _keyFor(String compositeId) {
    return _pageKeys.putIfAbsent(
      compositeId,
      () => GlobalKey<_NcWorkspacePageState>(),
    );
  }

  void _previousPage() {
    if (_isPageScrolling.value || _isSubmitting) return;
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _nextPage() {
    if (_isPageScrolling.value || _isSubmitting) return;
    if (_currentPage < _items.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _advanceOrFinish() {
    if (_currentPage < _items.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    } else {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _handlePrimaryAction() async {
    if (_items.isEmpty || _isSubmitting) return;
    final currentItem = _items[_currentPage];
    final canAct = currentItem.stage.canRoleAct(widget.userProfile.role);

    if (!canAct) {
      _advanceOrFinish();
      return;
    }

    final pageState = _pageKeys[currentItem.compositeId]?.currentState;
    if (pageState == null) return;

    await pageState.validateAndSubmit();
  }

  void _onItemSubmitted(int index, NcWorkflowStage newStage) {
    if (!mounted) return;
    setState(() {
      _items[index] = _items[index].copyWithStage(newStage);
    });
    _advanceOrFinish();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.titleOverride ?? 'NC Workspace')),
        body: const Center(child: Text('No NC items to display.')),
      );
    }

    final currentItem = _items[_currentPage];
    final canAct = currentItem.stage.canRoleAct(widget.userProfile.role);
    final ctaLabel = _resolvePrimaryCtaLabel(canAct);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA),
        body: Column(
          children: [
            // Top Gradient Header matching AuditTaskScreen
            Container(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 6,
                bottom: 8,
                left: 8,
                right: 14,
              ),
              constraints: BoxConstraints(
                minHeight: MediaQuery.of(context).padding.top + 52.0,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF00897B), Color(0xFF1565C0)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${currentItem.site} | ${currentItem.turbine}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          currentItem.subCategory,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => OmsCycleStepper.showHistorySheet(
                      context,
                      stage: currentItem.stage,
                      history: currentItem.workflowHistory,
                      requiresManagerApproval:
                          currentItem.requiresManagerApproval,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Cycle History',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Swipeable PageView matching AuditTaskScreen
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.horizontal) {
                    if (notification is ScrollStartNotification) {
                      _isPageScrolling.value = true;
                    } else if (notification is ScrollEndNotification) {
                      _isPageScrolling.value = false;
                    }
                  }
                  return false;
                },
                child: ValueListenableBuilder<bool>(
                  valueListenable: _isTextEditing,
                  builder: (context, isEditing, _) {
                    return PageView.builder(
                      controller: _pageController,
                      physics: isEditing
                          ? const NeverScrollableScrollPhysics()
                          : const FastPageScrollPhysics(),
                      onPageChanged: (index) {
                        setState(() => _currentPage = index);
                      },
                      itemCount: _items.length,
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return _NcWorkspacePage(
                          key: _keyFor(item.compositeId),
                          item: item,
                          userProfile: widget.userProfile,
                          isPageScrolling: _isPageScrolling,
                          isTextEditing: _isTextEditing,
                          onSubmittingChanged: (val) {
                            if (mounted) setState(() => _isSubmitting = val);
                          },
                          onSubmitted: (newStage) =>
                              _onItemSubmitted(index, newStage),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.3)
                    : Colors.black.withValues(alpha: 0.05),
                blurRadius: 20,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A237E).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF1A237E).withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      '${(_currentPage + 1).toString().padLeft(2, '0')}/${_items.length.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A237E),
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: (_currentPage > 0 && !_isSubmitting)
                                ? _previousPage
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded, size: 18),
                            label: const Text(
                              'Previous',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (canAct) ...[
                        const SizedBox(width: 8),
                        Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF00E5FF), Color(0xFF00897B)],
                            ),
                            borderRadius: BorderRadius.circular(26),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF00E5FF)
                                    .withValues(alpha: 0.28),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            onPressed:
                                _isSubmitting ? null : _handlePrimaryAction,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(26),
                              ),
                            ),
                            child: _isSubmitting
                                ? const RenomLoadingIndicator(
                                    size: 18,
                                    primaryColor: Colors.white,
                                    accentColor: Colors.white70,
                                  )
                                : Text(
                                    ctaLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton(
                            onPressed: _isSubmitting
                                ? null
                                : (!canAct && _currentPage >= _items.length - 1
                                    ? () => Navigator.of(context).pop(true)
                                    : (_currentPage < _items.length - 1
                                        ? _nextPage
                                        : null)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  (!canAct && _currentPage >= _items.length - 1)
                                      ? 'Done'
                                      : 'Next',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (canAct || _currentPage < _items.length - 1)
                                  const Icon(Icons.chevron_right_rounded, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _resolvePrimaryCtaLabel(bool canAct) {
    if (!canAct) {
      return _currentPage == _items.length - 1 ? 'Done' : 'Next';
    }
    if (widget.userProfile.isSiteEngineer) {
      return 'Submit';
    }
    return 'Submit';
  }
}

class _NcWorkspacePage extends StatefulWidget {
  final OmsNcItem item;
  final OmsUserProfile userProfile;
  final ValueNotifier<bool> isPageScrolling;
  final ValueNotifier<bool> isTextEditing;
  final ValueChanged<bool> onSubmittingChanged;
  final ValueChanged<NcWorkflowStage> onSubmitted;

  const _NcWorkspacePage({
    required this.item,
    required this.userProfile,
    required this.isPageScrolling,
    required this.isTextEditing,
    required this.onSubmittingChanged,
    required this.onSubmitted,
    super.key,
  });

  @override
  State<_NcWorkspacePage> createState() => _NcWorkspacePageState();
}

class _NcWorkspacePageState extends State<_NcWorkspacePage>
    with AutomaticKeepAliveClientMixin {
  // Engineer closure form state
  late final TextEditingController _closureRemarkController;
  late final FocusNode _closureRemarkFocusNode;
  List<String> _closurePhotos = [];
  bool _draftLoaded = false;

  // Reviewer decision state
  bool? _approveDecision; // true = Approve, false = Return
  NcReworkTarget _reworkTarget = NcReworkTarget.engineer;
  late final TextEditingController _reviewRemarkController;
  late final FocusNode _reviewRemarkFocusNode;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _closureRemarkController = TextEditingController(text: item.closureRemark);
    _closurePhotos = List<String>.from(item.closurePhotos);

    _reviewRemarkController = TextEditingController();

    _closureRemarkFocusNode = FocusNode()..addListener(_syncEditingFlag);
    _reviewRemarkFocusNode = FocusNode()..addListener(_syncEditingFlag);

    if (widget.userProfile.isSiteEngineer && item.stage.canEngineerAct) {
      _restoreDraft();
    }
  }

  void _syncEditingFlag() {
    widget.isTextEditing.value =
        _closureRemarkFocusNode.hasFocus || _reviewRemarkFocusNode.hasFocus;
  }

  Future<void> _restoreDraft() async {
    final draft = await OmsClosureDraftManager.instance.loadDraft(
      widget.item.compositeId,
    );
    if (!mounted || draft == null) return;
    setState(() {
      if (draft.closureRemark.isNotEmpty) {
        _closureRemarkController.text = draft.closureRemark;
      }
      if (draft.photoPaths.isNotEmpty) {
        _closurePhotos = List<String>.from(draft.photoPaths);
      }
      _draftLoaded = true;
    });
  }

  void _saveDraft() {
    if (!widget.userProfile.isSiteEngineer || !widget.item.stage.canEngineerAct) {
      return;
    }
    OmsClosureDraftManager.instance.saveDraft(
      OmsClosureDraft(
        compositeId: widget.item.compositeId,
        closureRemark: _closureRemarkController.text,
        rootCause: '',
        isMaterialRelated: false,
        piStatus: '',
        piNumber: '',
        photoPaths: _closurePhotos,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    if (_closureRemarkFocusNode.hasFocus || _reviewRemarkFocusNode.hasFocus) {
      widget.isTextEditing.value = false;
    }
    _closureRemarkFocusNode.dispose();
    _reviewRemarkFocusNode.dispose();
    _closureRemarkController.dispose();
    _reviewRemarkController.dispose();
    super.dispose();
  }

  Future<void> _captureClosurePhoto() async {
    final path = await PhotoCaptureService.captureOrPickPhoto(
      context,
      filePrefix: '${widget.item.taskKey}_oms_closure',
    );
    if (path == null || !mounted) return;
    setState(() {
      _closurePhotos.add(path);
      _draftLoaded = true;
    });
    _saveDraft();
  }

  Future<void> _confirmRemoveClosurePhoto(String path) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Photo'),
        content: const Text('Remove this closure proof photo?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Remove',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _closurePhotos.remove(path);
    });
    _saveDraft();
    if (!kIsWeb && !path.startsWith('http')) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> validateAndSubmit() async {
    FocusScope.of(context).unfocus();
    final item = widget.item;
    final profile = widget.userProfile;

    if (profile.isSiteEngineer && item.stage.canEngineerAct) {
      final remark = _closureRemarkController.text.trim();
      if (remark.isEmpty) {
        _showError('Please enter Action Taken / Closure Remark');
        return;
      }
      if (_closurePhotos.isEmpty) {
        _showError('Please attach at least 1 Proof of Correction photo');
        return;
      }

      final hasLocalPhoto =
          _closurePhotos.any((p) => !p.startsWith('http://') && !p.startsWith('https://'));

      if (hasLocalPhoto) {
        await NetworkStabilityDialog.show(
          context: context,
          onStabilityConfirmed: _executeEngineerSubmit,
        );
      } else {
        await _executeEngineerSubmit();
      }
      return;
    }

    if (item.stage.canRoleAct(profile.role)) {
      if (_approveDecision == null) {
        _showError('Please select Approve or Return for Rework');
        return;
      }
      final remark = _reviewRemarkController.text.trim();
      if (_approveDecision == false && remark.isEmpty) {
        _showError('Reviewer remark is mandatory when returning for rework');
        return;
      }
      await _executeReviewerDecision(
        approve: _approveDecision!,
        remark: remark,
      );
    }
  }

  Future<void> _executeEngineerSubmit() async {
    widget.onSubmittingChanged(true);
    try {
      await OmsNcRepository.instance.submitEngineerClosure(
        item: widget.item,
        actor: widget.userProfile,
        closureRemark: _closureRemarkController.text.trim(),
        localPhotoPaths: _closurePhotos,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Closure submitted to Site Incharge for review'),
          backgroundColor: Color(0xFF00897B),
        ),
      );
      widget.onSubmitted(NcWorkflowStage.pendingSiteIncharge);
    } catch (e) {
      if (mounted) {
        _showError(e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      widget.onSubmittingChanged(false);
    }
  }

  Future<void> _executeReviewerDecision({
    required bool approve,
    required String remark,
  }) async {
    widget.onSubmittingChanged(true);
    try {
      final profile = widget.userProfile;
      final item = widget.item;
      late final NcWorkflowStage nextStage;

      if (profile.isSiteIncharge) {
        await OmsNcRepository.instance.reviewBySiteIncharge(
          item: item,
          actor: profile,
          approve: approve,
          remark: remark,
        );
        nextStage = approve
            ? NcWorkflowStage.pendingAuditor
            : NcWorkflowStage.reworkEngineer;
      } else if (profile.isAuditor) {
        await OmsNcRepository.instance.reviewByAuditor(
          item: item,
          actor: profile,
          approve: approve,
          remark: remark,
          reworkTarget: _reworkTarget,
        );
        nextStage = approve
            ? (item.requiresManagerApproval
                ? NcWorkflowStage.pendingManager
                : NcWorkflowStage.closedApproved)
            : _reworkTarget.targetStage;
      } else {
        await OmsNcRepository.instance.reviewByManager(
          item: item,
          actor: profile,
          approve: approve,
          remark: remark,
          reworkTarget: _reworkTarget,
        );
        nextStage =
            approve ? NcWorkflowStage.closedApproved : _reworkTarget.targetStage;
      }

      if (!mounted) return;
      final successText = approve
          ? (profile.isManager
              ? 'NC Final Approved and cycle completed'
              : (profile.isAuditor && !item.requiresManagerApproval
                  ? 'NC Approved & Closed (${item.severity})'
                  : 'Approved and forwarded to next stage'))
          : 'Returned for rework';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successText),
          backgroundColor:
              approve ? const Color(0xFF388E3C) : const Color(0xFFD97706),
        ),
      );
      widget.onSubmitted(nextStage);
    } catch (e) {
      if (mounted) {
        _showError(e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      widget.onSubmittingChanged(false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final item = widget.item;
    final profile = widget.userProfile;
    final isEngineerEditable =
        profile.isSiteEngineer && item.stage.canEngineerAct;
    final isReviewerActive =
        !profile.isSiteEngineer && item.stage.canRoleAct(profile.role);

    final auditDateStr = item.auditDate != null
        ? DateFormat('dd MMM yyyy').format(item.auditDate!)
        : 'Unknown Date';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Rework Alert Card (when returned)
          if (item.stage.isRework || item.returnReason.isNotEmpty) ...[
            _buildReworkAlertCard(context, item),
            const SizedBox(height: 10),
          ],

          // 2. NC Details Card (Only NC Observation + Metadata + Finding Photos)
          OmsElectricCard(
            sectionTitle: 'NC Details',
            tagColor: const Color(0xFF1A237E),
            trailingHeader: _buildAgingBadge(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildObservationBox(
                  context,
                  item.observation.isNotEmpty
                      ? item.observation
                      : 'No NC observation recorded.',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildMetaPill(
                      Icons.folder_outlined,
                      item.mainCategory,
                      const Color(0xFF1A237E),
                    ),
                    _buildMetaPill(
                      Icons.calendar_today_outlined,
                      auditDateStr,
                      const Color(0xFF475569),
                    ),
                    OmsSeverityBadge(severity: item.severity),
                    if (item.ncCategory.isNotEmpty)
                      _buildMetaPill(
                        Icons.category_outlined,
                        item.ncCategory,
                        const Color(0xFF0284C7),
                      ),
                    if (item.effectiveClosureDate != null)
                      _buildMetaPill(
                        Icons.event_available_rounded,
                        'Closed: ${DateFormat('dd MMM yyyy').format(item.effectiveClosureDate!)}',
                        const Color(0xFF15803D),
                      ),
                    if (item.assignedEngineerName.isNotEmpty)
                      _buildMetaPill(
                        Icons.engineering_outlined,
                        'Assigned: ${item.assignedEngineerName}',
                        const Color(0xFF6366F1),
                      ),
                  ],
                ),
                if (item.auditPhotos.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Finding Photos',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _buildPhotoStrip(context, item.auditPhotos),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 3. Closure Details Card (Editable for Site Engineer or Read-Only + Comparison)
          OmsElectricCard(
            sectionTitle: 'Closure Details',
            tagColor: item.stage.isClosed
                ? const Color(0xFF388E3C)
                : const Color(0xFF00897B),
            child: isEngineerEditable
                ? _buildEngineerClosureForm(context)
                : _buildReadOnlyClosureSummary(context, item),
          ),

          // 5. Review Decision Card (for Site Incharge, Auditor, Manager when active)
          if (isReviewerActive) ...[
            const SizedBox(height: 10),
            OmsElectricCard(
              sectionTitle: 'Review Decision',
              tagColor: const Color(0xFF1565C0),
              child: _buildReviewerDecisionForm(context, profile),
            ),
          ],

          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildReworkAlertCard(BuildContext context, OmsNcItem item) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final retDate = item.returnedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(item.returnedAt!)
        : '';

    return OmsElectricCard(
      sectionTitle: 'Rework Required',
      tagColor: const Color(0xFFD32F2F),
      borderColorOverride: const Color(0xFFEF4444),
      trailingHeader: retDate.isNotEmpty
          ? Text(
              retDate,
              style: TextStyle(fontSize: 10, color: Colors.red.shade700),
            )
          : null,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFD32F2F).withValues(alpha: isDark ? 0.16 : 0.06),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.replay_rounded, size: 16, color: Colors.red.shade700),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.returnedByName.isNotEmpty
                        ? 'Returned by ${item.returnedByName} (${item.returnedByRole})'
                        : 'Returned for Rework',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.red.shade700,
                    ),
                  ),
                ),
              ],
            ),
            if (item.returnReason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.returnReason,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurface,
                  height: 1.35,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAgingBadge(OmsNcItem item) {
    final color = item.stage.isClosed
        ? const Color(0xFF059669)
        : (item.isOverdue ? const Color(0xFFD32F2F) : const Color(0xFF475569));
    final text = item.stage.isClosed
        ? 'Closed in ${item.daysOpen}d'
        : '${item.daysOpen}d Open';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildMetaPill(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildObservationBox(BuildContext context, String observation) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFFC62828);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'NC Observation',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            observation,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
              height: 1.38,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoStrip(BuildContext context, List<String> photos) {
    return SizedBox(
      height: 58,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final path = photos[idx];
          return GestureDetector(
            onTap: () => PhotoViewerDialog.show(
              context,
              photos: photos,
              initialIndex: idx,
            ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: (kIsWeb || path.startsWith('http'))
                    ? Image.network(
                        path,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        cacheWidth: 200,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (_, _, _) => Container(
                          width: 56,
                          height: 56,
                          color: Colors.grey.shade200,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.grey,
                            size: 20,
                          ),
                        ),
                      )
                    : Image.file(
                        File(path),
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        cacheWidth: 200,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (_, _, _) => Container(
                          width: 56,
                          height: 56,
                          color: Colors.grey.shade200,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.grey,
                            size: 20,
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

  Widget _buildEngineerClosureForm(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmsModernTextField(
          controller: _closureRemarkController,
          focusNode: _closureRemarkFocusNode,
          label: 'Action Taken / Closure Remark',
          hintText: 'Describe the corrective work performed...',
          isMandatory: true,
          onChanged: (_) => _saveDraft(),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Proof of Correction Photos *',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${_closurePhotos.length}/3 Attached',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ..._closurePhotos.asMap().entries.map((entry) {
                final idx = entry.key;
                final path = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(right: 10, top: 4, bottom: 2),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => PhotoViewerDialog.show(
                          context,
                          photos: _closurePhotos,
                          initialIndex: idx,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: (kIsWeb || path.startsWith('http'))
                                ? Image.network(
                                    path,
                                    width: 62,
                                    height: 62,
                                    fit: BoxFit.cover,
                                    cacheWidth: 200,
                                    filterQuality: FilterQuality.low,
                                  )
                                : Image.file(
                                    File(path),
                                    width: 62,
                                    height: 62,
                                    fit: BoxFit.cover,
                                    cacheWidth: 200,
                                    filterQuality: FilterQuality.low,
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: -5,
                        right: -5,
                        child: GestureDetector(
                          onTap: () => _confirmRemoveClosurePhoto(path),
                          child: Container(
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              color: Colors.red.shade600,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              if (_closurePhotos.length < 3)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: GestureDetector(
                    onTap: _captureClosurePhoto,
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDFA),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF00897B).withValues(alpha: 0.45),
                          width: 1.3,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.add_a_photo_outlined,
                            color: Color(0xFF00897B),
                            size: 20,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Add Proof',
                            style: TextStyle(
                              fontSize: 8.5,
                              color: Colors.grey.shade800,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(
              _draftLoaded ? Icons.check_circle : Icons.sync,
              size: 13,
              color: _draftLoaded ? const Color(0xFF00897B) : Colors.grey[600],
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _draftLoaded
                    ? 'Offline draft saved on this device'
                    : 'Changes save locally for offline work',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color:
                      _draftLoaded ? const Color(0xFF00897B) : Colors.grey[600],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReadOnlyClosureSummary(BuildContext context, OmsNcItem item) {
    final submittedDate = item.engineerSubmittedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(item.engineerSubmittedAt!)
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.closureRemark.isEmpty && item.closurePhotos.isEmpty)
          Text(
            'Awaiting Site Engineer closure submission.',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else ...[
          if (item.engineerSubmittedBy.isNotEmpty) ...[
            Text(
              submittedDate.isNotEmpty
                  ? 'Submitted by ${item.engineerSubmittedBy} on $submittedDate'
                  : 'Submitted by ${item.engineerSubmittedBy}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (item.effectiveClosureDate != null) ...[
            _buildInfoRow(
              'NC Closure Date',
              DateFormat('dd MMM yyyy').format(item.effectiveClosureDate!),
            ),
            const SizedBox(height: 8),
          ],
          _buildInfoRow('Action Taken', item.closureRemark),
          const SizedBox(height: 12),
          OmsBeforeAfterStrip(
            beforePhotos: item.auditPhotos,
            afterPhotos: item.closurePhotos,
          ),
          if (item.inchargeRemark.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildInfoRow('Site Incharge Remark', item.inchargeRemark),
          ],
          if (item.auditorRemark.isNotEmpty) ...[
            const SizedBox(height: 6),
            _buildInfoRow('Auditor Remark', item.auditorRemark),
          ],
          if (item.managerRemark.isNotEmpty) ...[
            const SizedBox(height: 6),
            _buildInfoRow('Manager Remark', item.managerRemark),
          ],
        ],
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.grey.shade600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _buildReviewerDecisionForm(
    BuildContext context,
    OmsUserProfile profile,
  ) {
    final String approveLabel;
    if (profile.isSiteIncharge) {
      approveLabel = 'Approve to Auditor';
    } else if (profile.isAuditor) {
      approveLabel = widget.item.requiresManagerApproval
          ? 'Verify to Manager'
          : 'Approve & Close NC';
    } else {
      approveLabel = 'Final Approve';
    }

    final supportsTargetChoice = profile.isAuditor || profile.isManager;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (profile.isAuditor && !widget.item.requiresManagerApproval) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF00897B).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFF00897B).withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              '${widget.item.severity} closures are approved & closed directly by Auditor (no Manager step required).',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF00695C),
              ),
            ),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: OmsDiagonalActionButton(
                label: approveLabel,
                isSelected: _approveDecision == true,
                color: const Color(0xFF388E3C),
                icon: Icons.check_circle_outline,
                isPageScrolling: widget.isPageScrolling,
                onTap: () => setState(() => _approveDecision = true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OmsDiagonalActionButton(
                label: 'Return for Rework',
                isSelected: _approveDecision == false,
                color: const Color(0xFFD32F2F),
                icon: Icons.replay_rounded,
                isPageScrolling: widget.isPageScrolling,
                onTap: () => setState(() => _approveDecision = false),
              ),
            ),
          ],
        ),
        if (_approveDecision == false) ...[
          const SizedBox(height: 12),
          if (supportsTargetChoice) ...[
            const Text(
              'Send Rework To *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OmsDiagonalActionButton(
                    label: 'Site Engineer',
                    isSelected: _reworkTarget == NcReworkTarget.engineer,
                    color: const Color(0xFFD97706),
                    icon: Icons.engineering_outlined,
                    compact: true,
                    isPageScrolling: widget.isPageScrolling,
                    onTap: () => setState(
                      () => _reworkTarget = NcReworkTarget.engineer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OmsDiagonalActionButton(
                    label: 'Site Incharge',
                    isSelected: _reworkTarget == NcReworkTarget.incharge,
                    color: const Color(0xFF0284C7),
                    icon: Icons.supervisor_account_outlined,
                    compact: true,
                    isPageScrolling: widget.isPageScrolling,
                    onTap: () => setState(
                      () => _reworkTarget = NcReworkTarget.incharge,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFD97706).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFD97706).withValues(alpha: 0.35),
                ),
              ),
              child: const Text(
                'Returned NC will be sent back to Site Engineer for correction.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ],
        const SizedBox(height: 12),
        OmsModernTextField(
          controller: _reviewRemarkController,
          focusNode: _reviewRemarkFocusNode,
          label: 'Reviewer Remark',
          hintText: _approveDecision == false
              ? 'Explain what needs to be corrected...'
              : 'Add verification notes (optional)...',
          isMandatory: _approveDecision == false,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) {},
        ),
      ],
    );
  }
}
