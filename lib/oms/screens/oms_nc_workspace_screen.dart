import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:intl/intl.dart';

import '../../screens/audit_task_screen.dart' show FastPageScrollPhysics;
import '../../services/photo_capture_service.dart';
import '../../widgets/network_stability_dialog.dart';
import '../../widgets/photo_viewer_dialog.dart';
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
  List<String> _rootCauses = [];
  List<String> _materialStatuses = [];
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
    _loadConfigs();
  }

  Future<void> _loadConfigs() async {
    final results = await Future.wait([
      OmsNcRepository.instance.fetchRootCauses(),
      OmsNcRepository.instance.fetchMaterialStatuses(),
    ]);
    if (!mounted) return;
    setState(() {
      _rootCauses = results[0];
      _materialStatuses = results[1];
    });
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
      final old = _items[index];
      _items[index] = OmsNcItem(
        auditId: old.auditId,
        taskKey: old.taskKey,
        state: old.state,
        site: old.site,
        turbine: old.turbine,
        turbineModel: old.turbineModel,
        turbineMake: old.turbineMake,
        customerName: old.customerName,
        financialYear: old.financialYear,
        auditDate: old.auditDate,
        auditorId: old.auditorId,
        auditorName: old.auditorName,
        overallScore: old.overallScore,
        workmanScore: old.workmanScore,
        overallCompliance: old.overallCompliance,
        workmanCompliance: old.workmanCompliance,
        checkpoint: old.checkpoint,
        checkpointHtml: old.checkpointHtml,
        mainCategory: old.mainCategory,
        subCategory: old.subCategory,
        referenceName: old.referenceName,
        severity: old.severity,
        observation: old.observation,
        auditPhotos: old.auditPhotos,
        stage: newStage,
        closureRemark: old.closureRemark,
        rootCause: old.rootCause,
        closurePhotos: old.closurePhotos,
        isMaterialRelated: old.isMaterialRelated,
        piStatus: old.piStatus,
        piNumber: old.piNumber,
        assignedEngineerId: old.assignedEngineerId,
        assignedEngineerName: old.assignedEngineerName,
        engineerSubmittedBy: old.engineerSubmittedBy,
        engineerSubmittedAt: old.engineerSubmittedAt,
        inchargeReviewedBy: old.inchargeReviewedBy,
        inchargeReviewedAt: old.inchargeReviewedAt,
        inchargeRemark: old.inchargeRemark,
        auditorVerifiedBy: old.auditorVerifiedBy,
        auditorVerifiedAt: old.auditorVerifiedAt,
        auditorRemark: old.auditorRemark,
        managerApprovedBy: old.managerApprovedBy,
        managerApprovedAt: old.managerApprovedAt,
        managerRemark: old.managerRemark,
        returnReason: old.returnReason,
        returnedByName: old.returnedByName,
        returnedByRole: old.returnedByRole,
        returnedAt: old.returnedAt,
        closureDate: old.closureDate,
        workflowHistory: old.workflowHistory,
      );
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
                  OmsSeverityBadge(
                    severity: currentItem.severity,
                    darkSurface: true,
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
                          rootCauses: _rootCauses,
                          materialStatuses: _materialStatuses,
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
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            16 + MediaQuery.of(context).padding.bottom,
          ),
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (_currentPage > 0)
                TextButton.icon(
                  onPressed: _previousPage,
                  icon: const Icon(Icons.arrow_back, color: Colors.grey),
                  label: const Text(
                    'Previous',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              else
                const SizedBox(width: 84),

              // Counter Pill (01/12)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A237E).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF1A237E).withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  '${(_currentPage + 1).toString().padLeft(2, '0')}/${_items.length.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A237E),
                    letterSpacing: 1.2,
                  ),
                ),
              ),

              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF00E5FF), Color(0xFF00897B)],
                  ),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _handlePrimaryAction,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          ctaLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14.5,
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

  String _resolvePrimaryCtaLabel(bool canAct) {
    if (!canAct) {
      return _currentPage == _items.length - 1 ? 'Done' : 'Next';
    }
    if (widget.userProfile.isSiteEngineer) {
      return 'Submit Closure';
    }
    return 'Submit Decision';
  }
}

class _NcWorkspacePage extends StatefulWidget {
  final OmsNcItem item;
  final OmsUserProfile userProfile;
  final List<String> rootCauses;
  final List<String> materialStatuses;
  final ValueNotifier<bool> isPageScrolling;
  final ValueNotifier<bool> isTextEditing;
  final ValueChanged<bool> onSubmittingChanged;
  final ValueChanged<NcWorkflowStage> onSubmitted;

  const _NcWorkspacePage({
    required this.item,
    required this.userProfile,
    required this.rootCauses,
    required this.materialStatuses,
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
  late final TextEditingController _piNumberController;
  late final FocusNode _closureRemarkFocusNode;
  late final FocusNode _piNumberFocusNode;
  String? _selectedRootCause;
  bool _isMaterialRelated = false;
  String? _selectedPiStatus;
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
    _piNumberController = TextEditingController(text: item.piNumber);
    _selectedRootCause =
        item.rootCause.isNotEmpty ? item.rootCause : null;
    _isMaterialRelated = item.isMaterialRelated;
    _selectedPiStatus = item.piStatus.isNotEmpty ? item.piStatus : null;
    _closurePhotos = List<String>.from(item.closurePhotos);

    _reviewRemarkController = TextEditingController();

    _closureRemarkFocusNode = FocusNode()..addListener(_syncEditingFlag);
    _piNumberFocusNode = FocusNode()..addListener(_syncEditingFlag);
    _reviewRemarkFocusNode = FocusNode()..addListener(_syncEditingFlag);

    if (widget.userProfile.isSiteEngineer && item.stage.canEngineerAct) {
      _restoreDraft();
    }
  }

  void _syncEditingFlag() {
    widget.isTextEditing.value = _closureRemarkFocusNode.hasFocus ||
        _piNumberFocusNode.hasFocus ||
        _reviewRemarkFocusNode.hasFocus;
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
      if (draft.rootCause.isNotEmpty) {
        _selectedRootCause = draft.rootCause;
      }
      _isMaterialRelated = draft.isMaterialRelated;
      if (draft.piStatus.isNotEmpty) {
        _selectedPiStatus = draft.piStatus;
      }
      if (draft.piNumber.isNotEmpty) {
        _piNumberController.text = draft.piNumber;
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
        rootCause: _selectedRootCause ?? '',
        isMaterialRelated: _isMaterialRelated,
        piStatus: _selectedPiStatus ?? '',
        piNumber: _piNumberController.text,
        photoPaths: _closurePhotos,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    if (_closureRemarkFocusNode.hasFocus ||
        _piNumberFocusNode.hasFocus ||
        _reviewRemarkFocusNode.hasFocus) {
      widget.isTextEditing.value = false;
    }
    _closureRemarkFocusNode.dispose();
    _piNumberFocusNode.dispose();
    _reviewRemarkFocusNode.dispose();
    _closureRemarkController.dispose();
    _piNumberController.dispose();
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
      if ((_selectedRootCause ?? '').isEmpty) {
        _showError('Please select a Root Cause');
        return;
      }
      if (_closurePhotos.isEmpty) {
        _showError('Please attach at least 1 Proof of Correction photo');
        return;
      }
      if (_isMaterialRelated && (_selectedPiStatus ?? '').isEmpty) {
        _showError('Please select Material / PI Status');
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
        rootCause: _selectedRootCause!,
        localPhotoPaths: _closurePhotos,
        isMaterialRelated: _isMaterialRelated,
        piStatus: _selectedPiStatus ?? '',
        piNumber: _piNumberController.text.trim(),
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
        nextStage =
            approve ? NcWorkflowStage.pendingManager : _reworkTarget.targetStage;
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
              : 'Approved and forwarded to next stage')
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

          // 2. NC Details Card (Question + Observation + Finding Photos)
          OmsElectricCard(
            sectionTitle: 'NC Details',
            tagColor: const Color(0xFF1A237E),
            trailingHeader: _buildAgingBadge(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.checkpointHtml.isNotEmpty)
                  Html(
                    data: item.checkpointHtml,
                    style: {
                      'body': Style(
                        fontSize: FontSize(14.0),
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                        margin: Margins.zero,
                        padding: HtmlPaddings.zero,
                      ),
                    },
                  )
                else
                  Text(
                    item.checkpoint,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                      height: 1.3,
                    ),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (item.ncUniqueId.isNotEmpty)
                      _buildMetaPill(
                        Icons.tag_rounded,
                        item.ncUniqueId,
                        const Color(0xFF00695C),
                      ),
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
                    if (item.auditorName.isNotEmpty)
                      _buildMetaPill(
                        Icons.person_outline,
                        item.auditorName,
                        const Color(0xFF00897B),
                      ),
                    if (item.referenceName.isNotEmpty &&
                        item.referenceName != 'N/A')
                      _buildMetaPill(
                        Icons.menu_book_outlined,
                        item.referenceName,
                        const Color(0xFF0284C7),
                      ),
                    if (item.assignedEngineerName.isNotEmpty)
                      _buildMetaPill(
                        Icons.engineering_outlined,
                        'Assigned: ${item.assignedEngineerName}',
                        const Color(0xFF6366F1),
                      ),
                  ],
                ),
                if (item.observation.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _buildObservationBox(context, item.observation),
                ],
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

          // 3. 4-Stage Cycle Progress Card
          OmsElectricCard(
            sectionTitle: 'Cycle Progress',
            tagColor: const Color(0xFF00897B),
            trailingHeader: OmsStageBadge(stage: item.stage),
            child: OmsCycleStepper(
              stage: item.stage,
              history: item.workflowHistory,
            ),
          ),
          const SizedBox(height: 10),

          // 4. Closure Details Card (Editable for Site Engineer or Read-Only + Comparison)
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
            'Auditor Observation',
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
              fontSize: 13,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rootCauseItems = List<String>.from(widget.rootCauses);
    if (_selectedRootCause != null &&
        _selectedRootCause!.isNotEmpty &&
        !rootCauseItems.contains(_selectedRootCause)) {
      rootCauseItems.insert(0, _selectedRootCause!);
    }

    final piItems = List<String>.from(widget.materialStatuses);
    if (_selectedPiStatus != null &&
        _selectedPiStatus!.isNotEmpty &&
        !piItems.contains(_selectedPiStatus)) {
      piItems.insert(0, _selectedPiStatus!);
    }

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
        const SizedBox(height: 10),

        DropdownButtonFormField<String>(
          initialValue: _selectedRootCause,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Root Cause *',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
            ),
            filled: true,
            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          ),
          items: rootCauseItems
              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
              .toList(),
          onChanged: (val) {
            setState(() => _selectedRootCause = val);
            _saveDraft();
          },
        ),
        const SizedBox(height: 12),

        const Text(
          'Material / Spare Required?',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OmsDiagonalActionButton(
                label: 'No',
                isSelected: !_isMaterialRelated,
                color: const Color(0xFF475569),
                icon: Icons.check_circle_outline,
                compact: true,
                isPageScrolling: widget.isPageScrolling,
                onTap: () {
                  setState(() => _isMaterialRelated = false);
                  _saveDraft();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OmsDiagonalActionButton(
                label: 'Yes',
                isSelected: _isMaterialRelated,
                color: const Color(0xFF1565C0),
                icon: Icons.inventory_2_outlined,
                compact: true,
                isPageScrolling: widget.isPageScrolling,
                onTap: () {
                  setState(() => _isMaterialRelated = true);
                  _saveDraft();
                },
              ),
            ),
          ],
        ),

        if (_isMaterialRelated) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _selectedPiStatus,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Material / PI Status *',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                  width: 1.2,
                ),
              ),
              filled: true,
              fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            ),
            items: piItems
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: (val) {
              setState(() => _selectedPiStatus = val);
              _saveDraft();
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _piNumberController,
            focusNode: _piNumberFocusNode,
            onChanged: (_) => _saveDraft(),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            decoration: InputDecoration(
              labelText: 'PI / PR Number (Optional)',
              hintText: 'Enter indent or PO reference',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                  width: 1.2,
                ),
              ),
              filled: true,
              fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            ),
          ),
        ],

        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Proof of Correction Photos *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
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
                                  )
                                : Image.file(
                                    File(path),
                                    width: 62,
                                    height: 62,
                                    fit: BoxFit.cover,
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
          _buildInfoRow('Action Taken', item.closureRemark),
          if (item.rootCause.isNotEmpty) ...[
            const SizedBox(height: 6),
            _buildInfoRow('Root Cause', item.rootCause),
          ],
          if (item.isMaterialRelated) ...[
            const SizedBox(height: 6),
            _buildInfoRow(
              'Material / PI',
              item.piNumber.isNotEmpty
                  ? '${item.piStatus} (PI: ${item.piNumber})'
                  : item.piStatus,
            ),
          ],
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
      approveLabel = 'Verify to Manager';
    } else {
      approveLabel = 'Final Approve';
    }

    final supportsTargetChoice = profile.isAuditor || profile.isManager;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
