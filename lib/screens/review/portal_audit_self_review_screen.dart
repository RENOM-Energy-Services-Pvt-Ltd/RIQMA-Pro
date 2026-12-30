import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/design/app_design_tokens.dart';
import '../../oms/models/oms_user_profile.dart';
import '../../services/audit_nc_id_service.dart';
import '../../services/audit_self_review_service.dart';
import '../../utils/audit_storage_path_helper.dart';
import '../../utils/canonical_schema.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/renom_loading_indicator.dart';
import 'audit_self_review_dialogs.dart';

/// Complete mobile & web equivalent of `riqma-webapp`'s `AuditorSelfReviewScreen`.
///
/// Shares the exact Firestore schema, validation rules, status transitions,
/// remarks thread, notification writes, and duplicate protection so portal and
/// mobile operate in lockstep with zero conflicts.
class PortalAuditSelfReviewScreen extends StatefulWidget {
  final String documentId;
  final Map<String, dynamic> auditData;
  final OmsUserProfile userProfile;
  final AuditSelfReviewService? serviceOverride;

  const PortalAuditSelfReviewScreen({
    required this.documentId,
    required this.auditData,
    required this.userProfile,
    this.serviceOverride,
    super.key,
  });

  @override
  State<PortalAuditSelfReviewScreen> createState() =>
      _PortalAuditSelfReviewScreenState();
}

class _PortalAuditSelfReviewScreenState
    extends State<PortalAuditSelfReviewScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  final ScrollController _scrollController = ScrollController();

  late Map<String, dynamic> _localDoc;
  AuditSelfReviewConfigs _configs = AuditSelfReviewConfigs.empty();
  MasterOrderingCatalog? _masterCatalog;

  final TextEditingController _makeCtrl = TextEditingController();
  final TextEditingController _ratingCtrl = TextEditingController();
  final TextEditingController _customerCtrl = TextEditingController();
  final TextEditingController _taskSearchCtrl = TextEditingController();

  final Map<String, TextEditingController> _obsCtrls = <String, TextEditingController>{};
  final Map<String, TextEditingController> _closureCtrls = <String, TextEditingController>{};
  final Map<String, GlobalKey> _taskCardKeys = <String, GlobalKey>{};

  DateTime? _commissioningDate;
  DateTime? _takeoverDate;
  DateTime? _planMaintenanceDate;
  DateTime? _actualMaintenanceDate;
  DateTime? _auditDate;

  String _taskFilter = 'Not OK'; // 'Not OK' | 'All' | 'OK' | 'Missing'
  bool _metadataExpanded = true;
  bool _loadingConfigs = true;
  bool _isSaving = false;
  bool _isSubmitting = false;
  bool _hasUnsavedChanges = false;
  final Set<String> _uploadingTaskKeys = <String>{};
  final Set<String> _expandedClosureKeys = <String>{};

  AuditSelfReviewService get _service =>
      widget.serviceOverride ?? AuditSelfReviewService.instance;

  bool get _isEditable {
    final s = (_localDoc['status'] ?? '').toString().trim().toLowerCase();
    return s == 'pending_self_review' || s == 'correction';
  }

  List<Map<String, dynamic>> get _masterRemarks {
    final raw = _localDoc['master_remarks'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  bool get _hasUnseenManagerRemark {
    if (_localDoc['manager_remark_seen'] != false) return false;
    return _masterRemarks.any(
      (r) => (r['authorRole'] ?? '').toString().toLowerCase() == 'manager',
    );
  }

  @override
  void initState() {
    super.initState();
    _localDoc = AuditSelfReviewService.deepCopyDoc(widget.auditData);
    _hydrateControllersFromDoc();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _makeCtrl.dispose();
    _ratingCtrl.dispose();
    _customerCtrl.dispose();
    _taskSearchCtrl.dispose();
    for (final c in _obsCtrls.values) {
      c.dispose();
    }
    for (final c in _closureCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _hydrateControllersFromDoc() {
    _makeCtrl.text = (_localDoc['turbine_make'] ?? '').toString().trim();
    _ratingCtrl.text = (_localDoc['wtg_rating'] ?? '').toString().trim();
    _customerCtrl.text = (_localDoc['customer_name'] ?? '').toString().trim();
    _commissioningDate = CanonicalSchema.parseDate(_localDoc['commissioning_date']);
    _takeoverDate = CanonicalSchema.parseDate(_localDoc['date_of_take_over']);
    _planMaintenanceDate = CanonicalSchema.parseDate(
      _localDoc['plan_date_of_maintenance'] ?? _localDoc['plan_date_maintenance'],
    );
    _actualMaintenanceDate = CanonicalSchema.parseDate(
      _localDoc['actual_date_of_maintenance'] ?? _localDoc['actual_date_maintenance'],
    );
    _auditDate = CanonicalSchema.readAuditDate(
      _localDoc,
      preferTimestampFirst: true,
      extraKeys: const <String>['actual_date_of_maintenance'],
    );
  }

  Future<void> _bootstrap() async {
    final configsFuture = _service.fetchConfigs();
    final defaultsFuture = _service.fetchModelDefaults(_localDoc);
    final catalogFuture = _service.loadMasterCatalog(_localDoc);

    final results = await Future.wait<dynamic>([
      configsFuture,
      defaultsFuture,
      catalogFuture,
    ]);
    if (!mounted) return;

    final loadedConfigs = results[0] as AuditSelfReviewConfigs;
    final modelDefaults = results[1] as ({String make, String rating});
    final catalog = results[2] as MasterOrderingCatalog?;

    setState(() {
      _configs = loadedConfigs;
      _masterCatalog = catalog;
      _loadingConfigs = false;
      if (_makeCtrl.text.trim().isEmpty && modelDefaults.make.isNotEmpty) {
        _makeCtrl.text = modelDefaults.make;
        _localDoc['turbine_make'] = modelDefaults.make;
      }
      if (_ratingCtrl.text.trim().isEmpty && modelDefaults.rating.isNotEmpty) {
        _ratingCtrl.text = modelDefaults.rating;
        _localDoc['wtg_rating'] = modelDefaults.rating;
      }
    });

    if (_hasUnseenManagerRemark) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openRemarksHistory();
      });
    }
  }

  void _syncControllersToLocalDoc() {
    _localDoc['turbine_make'] = _makeCtrl.text.trim();
    _localDoc['wtg_rating'] = _ratingCtrl.text.trim();
    _localDoc['customer_name'] = _customerCtrl.text.trim();
    _localDoc['commissioning_date'] = _commissioningDate != null
        ? Timestamp.fromDate(_commissioningDate!)
        : null;
    _localDoc['date_of_take_over'] =
        _takeoverDate != null ? Timestamp.fromDate(_takeoverDate!) : null;
    _localDoc['plan_date_of_maintenance'] = _planMaintenanceDate != null
        ? Timestamp.fromDate(_planMaintenanceDate!)
        : null;
    _localDoc['actual_date_of_maintenance'] = _actualMaintenanceDate != null
        ? Timestamp.fromDate(_actualMaintenanceDate!)
        : null;
    if (_auditDate != null) {
      final ts = Timestamp.fromDate(_auditDate!);
      _localDoc['timestamp'] = ts;
      _localDoc['audit_date'] = ts;
    }

    for (final entry in _obsCtrls.entries) {
      final task = AuditSelfReviewService.writableTaskMap(_localDoc, entry.key);
      if (task != null) task['observation'] = entry.value.text;
    }
    for (final entry in _closureCtrls.entries) {
      final task = AuditSelfReviewService.writableTaskMap(_localDoc, entry.key);
      if (task != null) task['closure_remark'] = entry.value.text;
    }
  }

  TextEditingController _obsControllerFor(String taskKey, Map<String, dynamic> task) {
    return _obsCtrls.putIfAbsent(
      taskKey,
      () => TextEditingController(text: CanonicalSchema.readObservation(task)),
    );
  }

  TextEditingController _closureControllerFor(
    String taskKey,
    Map<String, dynamic> task,
  ) {
    return _closureCtrls.putIfAbsent(
      taskKey,
      () => TextEditingController(text: CanonicalSchema.readClosureRemark(task)),
    );
  }

  GlobalKey _keyForTask(String taskKey) =>
      _taskCardKeys.putIfAbsent(taskKey, () => GlobalKey());

  AuditSelfReviewValidationReport _computeValidation() {
    _syncControllersToLocalDoc();
    return AuditSelfReviewService.validateSubmission(
      auditDoc: _localDoc,
      configs: _configs,
      auditDate: _auditDate,
    );
  }

  Future<void> _openRemarksHistory() async {
    final remarks = _masterRemarks;
    if (_hasUnseenManagerRemark) {
      unawaited(_service.markManagerRemarksSeen(widget.documentId));
      setState(() => _localDoc['manager_remark_seen'] = true);
    }
    await showMasterRemarksHistorySheet(context, remarks: remarks);
  }

  Future<void> _pickMetadataDate(String field) async {
    if (!_isEditable) return;
    DateTime? current;
    String label;
    switch (field) {
      case 'commissioning':
        current = _commissioningDate;
        label = 'Commissioning Date';
        break;
      case 'takeover':
        current = _takeoverDate;
        label = 'Date of Take Over';
        break;
      case 'plan':
        current = _planMaintenanceDate;
        label = 'Plan Date of Maintenance';
        break;
      case 'actual':
        current = _actualMaintenanceDate;
        label = 'Actual Date of Maintenance';
        break;
      default:
        current = _auditDate;
        label = 'Audit Date';
        break;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      helpText: 'Select $label',
    );
    if (picked == null || !mounted) return;

    final err = AuditSelfReviewService.firstDateSequenceError(
      commissioning: field == 'commissioning' ? picked : _commissioningDate,
      takeover: field == 'takeover' ? picked : _takeoverDate,
      plan: field == 'plan' ? picked : _planMaintenanceDate,
      actual: field == 'actual' ? picked : _actualMaintenanceDate,
      audit: field == 'audit' ? picked : _auditDate,
    );
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: Colors.red.shade700),
      );
      return;
    }

    setState(() {
      _hasUnsavedChanges = true;
      switch (field) {
        case 'commissioning':
          _commissioningDate = picked;
          break;
        case 'takeover':
          _takeoverDate = picked;
          break;
        case 'plan':
          _planMaintenanceDate = picked;
          break;
        case 'actual':
          _actualMaintenanceDate = picked;
          break;
        default:
          _auditDate = picked;
          break;
      }
      _syncControllersToLocalDoc();
    });
  }

  Future<void> _editMaintenanceDetails() async {
    if (!_isEditable) return;
    final res = await showMaintenanceDetailsDialog(
      context,
      stages: _configs.assessmentStages,
      types: _configs.maintenanceTypes,
      initialStageId: _localDoc['assessment_stage_id']?.toString(),
      initialStageLabel: _localDoc['assessment_stage']?.toString(),
      initialTypeId: _localDoc['maintenance_type_id']?.toString(),
      initialTypeLabel: _localDoc['maintenance_type']?.toString(),
    );
    if (res == null || !mounted) return;

    setState(() {
      _localDoc['assessment_stage'] = res.stageLabel;
      _localDoc['assessment_stage_id'] = res.stageId;
      _localDoc['maintenance_type'] = res.typeLabel;
      _localDoc['maintenance_type_id'] = res.typeId;
    });

    try {
      await _service.updateMaintenanceDetails(
        documentId: widget.documentId,
        stageId: res.stageId,
        stageLabel: res.stageLabel,
        typeId: res.typeId,
        typeLabel: res.typeLabel,
      );
      if (mounted) {
        _showSnack('Maintenance details saved.');
      }
    } catch (e) {
      if (mounted) _showSnack('Error saving maintenance details: $e', isError: true);
    }
  }

  Future<void> _editPmTeam() async {
    if (!_isEditable) return;
    final existingMembers = _localDoc['pm_team_members'] is List
        ? List<String>.from(
            (_localDoc['pm_team_members'] as List).map((e) => e.toString()),
          )
        : <String>[];
    final res = await showPmTeamDialog(
      context,
      initialLeader: (_localDoc['pm_team_leader'] ?? '').toString(),
      initialMembers: existingMembers,
    );
    if (res == null || !mounted) return;

    setState(() {
      _localDoc['pm_team_leader'] = res.leader;
      _localDoc['pm_team_members'] = res.members;
    });

    try {
      await _service.updatePmTeam(
        documentId: widget.documentId,
        leader: res.leader,
        members: res.members,
      );
      if (mounted) _showSnack('PM Team details saved.');
    } catch (e) {
      if (mounted) _showSnack('Error saving PM team: $e', isError: true);
    }
  }

  Future<void> _pickCustomer() async {
    if (!_isEditable) return;
    final selected = await showCustomerPickerSheet(
      context,
      customers: _configs.customers,
      currentValue: _customerCtrl.text.trim(),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _customerCtrl.text = selected;
      _localDoc['customer_name'] = selected;
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _pickReferenceForTask(String taskKey, Map<String, dynamic> task) async {
    if (!_isEditable) return;
    final selected = await showReferencePickerSheet(
      context,
      references: _configs.references,
      currentReferenceId: (task['reference_id'] ?? '').toString().trim(),
    );
    if (selected == null || !mounted) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap == null) return;
    setState(() {
      taskMap['reference_id'] = (selected['id'] ?? '').toString();
      taskMap['reference_name'] = (selected['name'] ?? '').toString();
      if (selected['ref'] != null) taskMap['reference_ref'] = selected['ref'];
      _hasUnsavedChanges = true;
    });
  }

  void _selectNcCategory(String taskKey, Map<String, dynamic> categoryItem) {
    if (!_isEditable) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap == null) return;
    final label = (categoryItem['name'] ?? categoryItem['label'] ?? '').toString();
    final id = (categoryItem['id'] ?? '').toString().trim();
    setState(() {
      taskMap['nc_category'] = label;
      if (id.isNotEmpty) {
        taskMap[CanonicalSchema.ncCategoryId] = id;
      } else {
        taskMap.remove(CanonicalSchema.ncCategoryId);
      }
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _openActionPlanForTask(String taskKey) async {
    if (!_isEditable) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap == null) return;
    final res = await showActionPlanSheet(
      context,
      taskMap: taskMap,
      configs: _configs,
      auditDate: _auditDate ?? DateTime.now(),
    );
    if (res == null || !mounted) return;

    setState(() {
      taskMap['action_plan'] = res.actionPlan;
      taskMap['root_cause'] = res.rootCause;
      if (res.rootCauseId.isNotEmpty) {
        taskMap[CanonicalSchema.rootCauseId] = res.rootCauseId;
      } else {
        taskMap.remove(CanonicalSchema.rootCauseId);
      }
      taskMap['target_date'] = res.targetDate;
      taskMap['material_status'] = res.materialStatus;
      if (res.materialStatusId.isNotEmpty) {
        taskMap[CanonicalSchema.materialStatusId] = res.materialStatusId;
      } else {
        taskMap.remove(CanonicalSchema.materialStatusId);
      }
      taskMap['pi_number'] = res.piNumber;
      taskMap['pi_date'] = res.piDate;
    });

    try {
      await _service.updateTaskActionPlan(
        documentId: widget.documentId,
        taskKey: taskKey,
        actionPlan: res.actionPlan,
        rootCause: res.rootCause,
        rootCauseId: res.rootCauseId,
        targetDate: res.targetDate,
        materialStatus: res.materialStatus,
        materialStatusId: res.materialStatusId,
        piNumber: res.piNumber,
        piDate: res.piDate,
      );
      if (mounted) _showSnack('Action plan saved.');
    } catch (e) {
      if (mounted) _showSnack('Error saving action plan: $e', isError: true);
    }
  }

  Future<void> _deleteActionPlanForTask(String taskKey) async {
    if (!_isEditable) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Delete Action Plan?'),
        content: const Text(
          'Remove the Action Plan, Root Cause, Target Date, and Material/PI details for this NC?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap != null) {
      setState(() {
        taskMap
          ..remove('action_plan')
          ..remove('actionPlan')
          ..remove('root_cause')
          ..remove('root_cause_id')
          ..remove('target_date')
          ..remove('material_status')
          ..remove('material_status_id')
          ..remove('pi_number')
          ..remove('pi_date');
      });
    }
    try {
      await _service.deleteTaskActionPlan(documentId: widget.documentId, taskKey: taskKey);
      if (mounted) _showSnack('Action plan deleted.');
    } catch (e) {
      if (mounted) _showSnack('Error deleting action plan: $e', isError: true);
    }
  }

  Future<XFile?> _pickImageWithChoice() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take Photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return null;
    return _imagePicker.pickImage(source: source, imageQuality: 82, maxWidth: 1600);
  }

  Future<void> _addObservationPhoto(String taskKey) async {
    if (!_isEditable || _uploadingTaskKeys.contains(taskKey)) return;
    final picked = await _pickImageWithChoice();
    if (picked == null || !mounted) return;

    setState(() => _uploadingTaskKeys.add(taskKey));
    try {
      final bytes = await picked.readAsBytes();
      final ctx = await _service.ensureStorageAndIds(
        _localDoc,
        auditDate: _auditDate,
        catalog: _masterCatalog,
      );
      final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
      if (taskMap == null) return;
      final photos = List<String>.from(CanonicalSchema.readAuditPhotos(taskMap));
      final path = AuditStoragePathHelper.buildObservationPhotoPath(
        basePath: ctx.basePath,
        ncUniqueId: CanonicalSchema.readNcUniqueId(taskMap),
        auditUniqueId: ctx.auditUniqueId,
        taskKey: taskKey,
        index: photos.length + 1,
      );
      final url = await _service.uploadAuditPhoto(bytes: bytes, storagePath: path);
      photos.add(url);
      taskMap['photos'] = photos;
      await _service.updateTaskObservationPhotos(
        documentId: widget.documentId,
        taskKey: taskKey,
        photos: photos,
        storageBasePath: ctx.basePath,
        auditUniqueId: ctx.auditUniqueId,
        taskMap: taskMap,
      );
      if (mounted) _showSnack('Photo uploaded.');
    } catch (e) {
      if (mounted) _showSnack('Photo upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploadingTaskKeys.remove(taskKey));
    }
  }

  Future<void> _removeObservationPhoto(String taskKey, int index) async {
    if (!_isEditable) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap == null) return;
    final photos = List<String>.from(CanonicalSchema.readAuditPhotos(taskMap));
    if (index < 0 || index >= photos.length) return;
    photos.removeAt(index);
    setState(() => taskMap['photos'] = photos);
    try {
      final ctx = await _service.ensureStorageAndIds(
        _localDoc,
        auditDate: _auditDate,
        catalog: _masterCatalog,
      );
      await _service.updateTaskObservationPhotos(
        documentId: widget.documentId,
        taskKey: taskKey,
        photos: photos,
        storageBasePath: ctx.basePath,
        auditUniqueId: ctx.auditUniqueId,
        taskMap: taskMap,
      );
      if (mounted) _showSnack('Photo removed.');
    } catch (e) {
      if (mounted) _showSnack('Error removing photo: $e', isError: true);
    }
  }

  Future<void> _uploadClosurePhoto(String taskKey) async {
    if (!_isEditable || _uploadingTaskKeys.contains(taskKey)) return;
    final picked = await _pickImageWithChoice();
    if (picked == null || !mounted) return;
    setState(() => _uploadingTaskKeys.add(taskKey));
    try {
      final bytes = await picked.readAsBytes();
      final ctx = await _service.ensureStorageAndIds(
        _localDoc,
        auditDate: _auditDate,
        catalog: _masterCatalog,
      );
      final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
      if (taskMap == null) return;
      final path = AuditStoragePathHelper.buildClosurePhotoPath(
        basePath: ctx.basePath,
        ncUniqueId: CanonicalSchema.readNcUniqueId(taskMap),
        auditUniqueId: ctx.auditUniqueId,
        taskKey: taskKey,
        index: 1,
      );
      final url = await _service.uploadAuditPhoto(bytes: bytes, storagePath: path);
      taskMap['closure_photos'] = <String>[url];
      taskMap['closure_photo'] = url;
      await _service.updateTaskClosurePhoto(
        documentId: widget.documentId,
        taskKey: taskKey,
        downloadUrl: url,
        storageBasePath: ctx.basePath,
        auditUniqueId: ctx.auditUniqueId,
        taskMap: taskMap,
      );
      if (mounted) _showSnack('Closure photo uploaded.');
    } catch (e) {
      if (mounted) _showSnack('Closure photo upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploadingTaskKeys.remove(taskKey));
    }
  }

  Future<void> _saveClosureForTask(String taskKey) async {
    if (!_isEditable) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap == null) return;
    final remark = _closureControllerFor(taskKey, taskMap).text.trim();
    final photos = CanonicalSchema.readClosurePhotos(taskMap);
    final photoUrl = photos.isNotEmpty ? photos.first : '';
    if (remark.isEmpty || photoUrl.isEmpty) {
      _showSnack('Enter closure remark and upload a closure photo.', isError: true);
      return;
    }

    final closureDate = _auditDate ?? DateTime.now();
    setState(() {
      taskMap[CanonicalSchema.closedDuringAudit] = false;
      taskMap[CanonicalSchema.isClosed] = true;
      taskMap.remove('is_corrected');
      taskMap['closure_status'] = 'Closed';
      taskMap[CanonicalSchema.closureWorkflowStage] = 'closed_approved';
      taskMap['closure_remark'] = remark;
      taskMap['closure_date'] = Timestamp.fromDate(closureDate);
      taskMap['closing_date'] = Timestamp.fromDate(closureDate);
    });

    try {
      await _service.saveTaskClosure(
        documentId: widget.documentId,
        taskKey: taskKey,
        remark: remark,
        photoUrl: photoUrl,
        closureDate: closureDate,
      );
      if (mounted) _showSnack('NC closure saved.');
    } catch (e) {
      if (mounted) _showSnack('Error saving closure: $e', isError: true);
    }
  }

  Future<void> _deleteClosureForTask(String taskKey) async {
    if (!_isEditable) return;
    final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
    if (taskMap != null) {
      setState(() {
        taskMap[CanonicalSchema.closedDuringAudit] = false;
        taskMap[CanonicalSchema.isClosed] = false;
        taskMap['is_corrected'] = false;
        taskMap
          ..remove('closure_status')
          ..remove(CanonicalSchema.closureWorkflowStage)
          ..remove('closure_remark')
          ..remove('closure_photo')
          ..remove('closure_photos')
          ..remove('closure_date')
          ..remove('closing_date');
        _closureCtrls[taskKey]?.clear();
      });
    }
    try {
      await _service.deleteTaskClosure(documentId: widget.documentId, taskKey: taskKey);
      if (mounted) _showSnack('Closure deleted.');
    } catch (e) {
      if (mounted) _showSnack('Error deleting closure: $e', isError: true);
    }
  }

  Future<void> _saveDraft() async {
    if (_isSaving || _isSubmitting || !_isEditable) return;
    if (_uploadingTaskKeys.isNotEmpty) {
      _showSnack('Please wait for photo uploads to finish.');
      return;
    }
    setState(() => _isSaving = true);
    try {
      _syncControllersToLocalDoc();
      await _service.saveDraft(
        documentId: widget.documentId,
        localAuditData: _localDoc,
        auditDate: _auditDate,
        catalog: _masterCatalog,
      );
      if (mounted) {
        setState(() => _hasUnsavedChanges = false);
        _showSnack('Draft saved & synced with RIQMA Portal.');
      }
    } catch (e) {
      if (mounted) _showSnack('Failed to save draft: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _resolveMissingItem(AuditMissingDetail item) {
    if (item.category == AuditMissingDetailCategory.metadata) {
      setState(() => _metadataExpanded = true);
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
      _showSnack('Please complete ${item.metadataField ?? 'Audit Metadata'}.');
      return;
    }
    if (item.category == AuditMissingDetailCategory.pmTeam) {
      unawaited(_editPmTeam());
      return;
    }
    if (item.category == AuditMissingDetailCategory.classification) {
      unawaited(_editMaintenanceDetails());
      return;
    }
    if (item.taskKey != null) {
      final tk = item.taskKey!;
      if (_taskFilter != 'All' && _taskFilter != 'Missing' && _taskFilter != 'Not OK') {
        setState(() => _taskFilter = 'All');
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _taskCardKeys[tk]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            alignment: 0.15,
          );
        }
        if (item.fieldKey?.opensActionPlan == true) {
          unawaited(_openActionPlanForTask(tk));
        } else {
          _showSnack('Complete ${item.fieldKey?.label ?? 'task details'}.');
        }
      });
    }
  }

  Future<void> _startSubmitToManager() async {
    if (_isSubmitting || _isSaving || !_isEditable) return;
    if (_uploadingTaskKeys.isNotEmpty) {
      _showSnack('Please wait for photo uploads to finish.');
      return;
    }

    // 1. Strict validation matching riqma-webapp
    final report = _computeValidation();
    if (!report.isComplete) {
      await showMissingDetailsSheet(
        context,
        report: report,
        onResolve: _resolveMissingItem,
      );
      return;
    }

    // 2. Duplicate guard for pending_self_review
    final auditorId = AuditSelfReviewService.resolveEffectiveAuditorId(
      fallbackUid: widget.userProfile.uid,
    );
    var extraPendingDuplicates = const <AuditorSubmissionRecord>[];
    final currentStatus =
        (_localDoc['status'] ?? '').toString().trim().toLowerCase();
    if (currentStatus == 'pending_self_review') {
      try {
        final peers = await _service.findDuplicatePeers(
          auditorId: auditorId,
          documentId: widget.documentId,
          localAuditData: _localDoc,
          auditDate: _auditDate,
        );
        extraPendingDuplicates = peers.extraPendingDuplicates;
        if (peers.alreadySubmittedPeers.isNotEmpty && mounted) {
          final peer = peers.alreadySubmittedPeers.first;
          final proceedDup = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
                  SizedBox(width: 8),
                  Expanded(child: Text('Duplicate Audit Detected')),
                ],
              ),
              content: Text(
                'Another report for ${peer.turbineName} is already in ${peer.status.replaceAll('_', ' ').toUpperCase()} (ID: ${peer.docId}).\n\nSubmitting this copy sends a duplicate to the Manager.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Submit Anyway'),
                ),
              ],
            ),
          );
          if (proceedDup != true || !mounted) return;
        }
      } catch (e) {
        debugPrint('Duplicate check warning: $e');
      }
    }

    if (!mounted) return;

    // 3. Audit Summary & Score preview
    final proceedSummary = await showAuditSummaryPreviewDialog(
      context,
      auditDoc: _localDoc,
      configs: _configs,
      showSendButton: true,
    );
    if (proceedSummary != true || !mounted) return;

    // 4. Mandatory Submission Remark dialog
    final remark = await showSubmissionRemarkDialog(context);
    if (remark == null || remark.trim().isEmpty || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      _syncControllersToLocalDoc();
      final nextStatus = await _service.submitToManager(
        documentId: widget.documentId,
        localAuditData: _localDoc,
        remark: remark,
        actorName: widget.userProfile.name,
        auditDate: _auditDate,
        catalog: _masterCatalog,
      );
      if (!mounted) return;
      setState(() {
        _localDoc['status'] = nextStatus;
        _hasUnsavedChanges = false;
      });

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: AppDesignTokens.primaryTeal),
              SizedBox(width: 8),
              Text('Sent to Manager!'),
            ],
          ),
          content: const Text(
            'Your audit has been submitted for Manager review and is synced live with RIQMA Web Portal.',
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppDesignTokens.primaryTeal),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );

      // Offer one-tap cleanup of duplicate pending_self_review drafts
      if (extraPendingDuplicates.isNotEmpty && mounted) {
        final cleanup = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Text('Clean Up Duplicate Draft?'),
            content: Text(
              'Found ${extraPendingDuplicates.length} extra unsubmitted duplicate copy for this turbine/date. Delete it now? Your submitted report stays 100% safe.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete Duplicate'),
              ),
            ],
          ),
        );
        if (cleanup == true) {
          for (final dup in extraPendingDuplicates) {
            await _service.deletePendingAuditSubmission(
              auditId: dup.docId,
              auditData: dup.data,
              reason: 'Auto-cleanup duplicate on mobile submit',
            );
          }
        }
      }

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _showSnack('Submission failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : AppDesignTokens.primaryTeal,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<bool> _confirmLeaveIfUnsaved() async {
    if (!_hasUnsavedChanges || !_isEditable) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Unsaved Changes'),
        content: const Text(
          'You have unsaved edits. Leave without saving draft?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA);
    final site = CanonicalSchema.readSiteName(_localDoc);
    final turbine = CanonicalSchema.readTurbineId(_localDoc);
    final validation = _computeValidation();
    final incompleteKeys = validation.incompleteTaskKeys;

    final allEntries = AuditSelfReviewService.sortedTaskEntries(_localDoc);
    final searchQ = _taskSearchCtrl.text.trim().toLowerCase();
    final visibleEntries = allEntries.where((entry) {
      final task = entry.value;
      final status = (task['status'] ?? '').toString().trim().toLowerCase();
      final isNotOk = CanonicalSchema.isGenuineNcTask(task);
      final isOk = status == 'ok';
      final filterOk = _taskFilter == 'All'
          ? true
          : _taskFilter == 'Not OK'
              ? isNotOk
              : _taskFilter == 'OK'
                  ? isOk
                  : incompleteKeys.contains(entry.key);
      if (!filterOk) return false;
      if (searchQ.isEmpty) return true;
      return CanonicalSchema.readCheckpoint(task).toLowerCase().contains(searchQ) ||
          CanonicalSchema.readCategory(task).toLowerCase().contains(searchQ) ||
          CanonicalSchema.readSubCategory(task).toLowerCase().contains(searchQ) ||
          CanonicalSchema.readObservation(task).toLowerCase().contains(searchQ) ||
          CanonicalSchema.readNcUniqueId(task).toLowerCase().contains(searchQ);
    }).toList();

    return PopScope(
      canPop: !_hasUnsavedChanges || !_isEditable,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeaveIfUnsaved();
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness:
              isDark ? Brightness.light : Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            elevation: 0,
            foregroundColor: Colors.white,
            titleSpacing: 0,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1E40AF), Color(0xFF00897B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  turbine.isNotEmpty ? turbine : 'Audit Review',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  site.isNotEmpty ? site : widget.documentId,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Review Remarks',
                onPressed: _openRemarksHistory,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.forum_outlined),
                    if (_hasUnseenManagerRemark)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: Colors.amberAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Audit Summary',
                onPressed: () {
                  _syncControllersToLocalDoc();
                  unawaited(showAuditSummaryPreviewDialog(
                    context,
                    auditDoc: _localDoc,
                    configs: _configs,
                    showSendButton: false,
                  ));
                },
                icon: const Icon(Icons.analytics_outlined),
              ),
            ],
          ),
          body: _loadingConfigs
              ? const Center(child: RenomLoadingIndicator(size: 42))
              : ListView(
                  controller: _scrollController,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    14,
                    16,
                    _isEditable ? 100 : 28 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    if (!_isEditable)
                      _buildReadOnlyBanner(),
                    _buildReadinessCard(validation),
                    const SizedBox(height: 12),
                    _buildQuickSetupPills(),
                    const SizedBox(height: 12),
                    _buildMetadataCard(),
                    const SizedBox(height: 16),
                    _buildTaskFilterStrip(
                      allCount: allEntries.length,
                      ncCount: validation.totalNcTasks,
                      okCount: allEntries
                          .where((e) => (e.value['status'] ?? '').toString().trim().toLowerCase() == 'ok')
                          .length,
                      missingCount: incompleteKeys.length,
                    ),
                    const SizedBox(height: 12),
                    if (visibleEntries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                            'No checkpoints match this filter.',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 13.5),
                          ),
                        ),
                      )
                    else
                      ...visibleEntries.map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildTaskCard(
                            entry.key,
                            entry.value,
                            hasMissing: incompleteKeys.contains(entry.key),
                          ),
                        ),
                      ),
                  ],
                ),
          bottomNavigationBar: _isEditable ? _buildBottomBar() : null,
        ),
      ),
    );
  }

  Widget _buildReadOnlyBanner() {
    final statusLabel =
        (_localDoc['status'] ?? '').toString().replaceAll('_', ' ').toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0369A1).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF0369A1).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF0369A1)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'View Only • Status: $statusLabel',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0369A1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadinessCard(AuditSelfReviewValidationReport report) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ok = report.isComplete;
    final accent = ok ? const Color(0xFF15803D) : const Color(0xFFC2410C);
    return Material(
      color: isDark ? const Color(0xFF1C2026) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: report.isComplete
            ? null
            : () => showMissingDetailsSheet(
                  context,
                  report: report,
                  onResolve: _resolveMissingItem,
                ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.32)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  ok ? Icons.verified_rounded : Icons.pending_actions_rounded,
                  color: accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ok
                          ? 'Ready to Send to Manager'
                          : '${report.missingDetails.length} Required Field(s) Remaining',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${report.readyNcTasks}/${report.totalNcTasks} NCs complete • Tap to view checklist',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
              if (!ok) const Icon(Icons.chevron_right_rounded, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSetupPills() {
    final hasMaint = (_localDoc['maintenance_type'] ?? '').toString().trim().isNotEmpty &&
        (_localDoc['assessment_stage'] ?? '').toString().trim().isNotEmpty;
    final hasPm = (_localDoc['pm_team_leader'] ?? '').toString().trim().isNotEmpty;
    final maintLabel = hasMaint
        ? (_localDoc['maintenance_type'] ?? '').toString()
        : 'Maintenance';
    final pmLabel = hasPm
        ? (_localDoc['pm_team_leader'] ?? '').toString()
        : 'PM Team';

    return Row(
      children: [
        Expanded(
          child: _quickPill(
            icon: Icons.build_outlined,
            label: maintLabel,
            completed: hasMaint,
            onTap: _editMaintenanceDetails,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _quickPill(
            icon: Icons.groups_outlined,
            label: pmLabel,
            completed: hasPm,
            onTap: _editPmTeam,
          ),
        ),
      ],
    );
  }

  Widget _quickPill({
    required IconData icon,
    required String label,
    required bool completed,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = completed ? const Color(0xFF15803D) : const Color(0xFFC2410C);
    return Material(
      color: isDark ? const Color(0xFF1C2026) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: _isEditable ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(completed ? Icons.check_circle_rounded : icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetadataCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C2026) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _metadataExpanded = !_metadataExpanded),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: AppDesignTokens.primaryTeal, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Audit Metadata & Dates',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Icon(
                    _metadataExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                  ),
                ],
              ),
            ),
          ),
          if (_metadataExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                children: [
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _makeCtrl,
                          enabled: _isEditable,
                          decoration: InputDecoration(
                            labelText: 'Turbine Make *',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (_) => setState(() => _hasUnsavedChanges = true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ratingCtrl,
                          enabled: _isEditable,
                          decoration: InputDecoration(
                            labelText: 'WTG Rating *',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (_) => setState(() => _hasUnsavedChanges = true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: _isEditable ? _pickCustomer : null,
                    borderRadius: BorderRadius.circular(10),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Customer Name *',
                        isDense: true,
                        suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(
                        _customerCtrl.text.trim().isNotEmpty
                            ? _customerCtrl.text.trim()
                            : 'Select customer',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: _customerCtrl.text.trim().isNotEmpty ? null : Colors.grey.shade500,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _dateChip('Commissioning *', _commissioningDate, () => _pickMetadataDate('commissioning')),
                      _dateChip('Take Over *', _takeoverDate, () => _pickMetadataDate('takeover')),
                      _dateChip('Plan Maint. *', _planMaintenanceDate, () => _pickMetadataDate('plan')),
                      _dateChip('Actual Maint. *', _actualMaintenanceDate, () => _pickMetadataDate('actual')),
                      _dateChip('Audit Date *', _auditDate, () => _pickMetadataDate('audit')),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dateChip(String label, DateTime? value, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filled = value != null;
    final color = filled ? AppDesignTokens.primaryTeal : const Color(0xFFC2410C);
    return InkWell(
      onTap: _isEditable ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
            ),
            const SizedBox(height: 2),
            Text(
              value != null ? DateFormat('dd/MM/yyyy').format(value) : 'Select date',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskFilterStrip({
    required int allCount,
    required int ncCount,
    required int okCount,
    required int missingCount,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget chip(String key, String label) {
      final selected = _taskFilter == key;
      return ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        selected: selected,
        selectedColor: AppDesignTokens.primaryTeal.withValues(alpha: 0.2),
        onSelected: (_) => setState(() => _taskFilter = key),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              chip('Not OK', 'Not OK ($ncCount)'),
              const SizedBox(width: 8),
              chip('Missing', 'Missing Info ($missingCount)'),
              const SizedBox(width: 8),
              chip('All', 'All ($allCount)'),
              const SizedBox(width: 8),
              chip('OK', 'OK ($okCount)'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _taskSearchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search checkpoint, observation, NC ID...',
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 19),
            filled: true,
            fillColor: isDark ? const Color(0xFF1C2026) : Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTaskCard(
    String taskKey,
    Map<String, dynamic> task, {
    required bool hasMissing,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1C2026) : Colors.white;
    final status = (task['status'] ?? '').toString().trim();
    final isNotOk = CanonicalSchema.isGenuineNcTask(task);
    final checkpoint = CanonicalSchema.readCheckpoint(task).isNotEmpty
        ? CanonicalSchema.readCheckpoint(task)
        : 'Checkpoint $taskKey';
    final category = CanonicalSchema.readCategory(task);
    final subCat = CanonicalSchema.readSubCategory(task);
    final ncId = CanonicalSchema.readNcUniqueId(task);
    final severity = CanonicalSchema.readSeverityRaw(task).toUpperCase();
    final ncCategory = CanonicalSchema.readNcCategory(task);
    final refName = CanonicalSchema.readReferenceName(task);
    final actionPlan = CanonicalSchema.readActionPlan(task);
    final rootCause = CanonicalSchema.readRootCause(task);
    final targetDate = CanonicalSchema.parseDate(task['target_date']);
    final matStatus = (task['material_status'] ?? '').toString().trim();
    final piNum = (task['pi_number'] ?? '').toString().trim();
    final photos = CanonicalSchema.readAuditPhotos(task);
    final closurePhotos = CanonicalSchema.readClosurePhotos(task);
    final isClosed = CanonicalSchema.isNcClosed(task) || CanonicalSchema.isClosedDuringAudit(task);
    final adminStatus = (task['admin_status'] ?? '').toString().trim();
    final adminRemarks = CanonicalSchema.readManagerRemark(task);
    final isUploading = _uploadingTaskKeys.contains(taskKey);
    final showClosure = _expandedClosureKeys.contains(taskKey) || isClosed;

    return Container(
      key: _keyForTask(taskKey),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasMissing
              ? Colors.orange.shade400
              : (isNotOk
                  ? const Color(0xFFDC2626).withValues(alpha: 0.28)
                  : (isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0))),
          width: hasMissing ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              if (ncId.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E40AF).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    ncId,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E40AF),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  [category, subCat].where((s) => s.isNotEmpty).join(' • '),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey.shade600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasMissing)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Incomplete',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.orange.shade900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            checkpoint,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),

          if (adminStatus.isNotEmpty || adminRemarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: adminStatus.toLowerCase() == 'correction'
                    ? Colors.red.withValues(alpha: 0.08)
                    : Colors.green.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                adminStatus.isNotEmpty
                    ? 'Manager ($adminStatus): ${adminRemarks.isNotEmpty ? adminRemarks : 'No comment'}'
                    : 'Manager Comment: $adminRemarks',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: adminStatus.toLowerCase() == 'correction'
                      ? Colors.red.shade700
                      : Colors.green.shade800,
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Status chips
          Wrap(
            spacing: 8,
            children: ['OK', 'Not OK', 'NA'].map((opt) {
              final selected = status.toLowerCase() == opt.toLowerCase();
              final col = opt == 'OK'
                  ? const Color(0xFF15803D)
                  : opt == 'Not OK'
                      ? const Color(0xFFC62828)
                      : Colors.blueGrey;
              return ChoiceChip(
                label: Text(opt, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                selected: selected,
                selectedColor: col.withValues(alpha: 0.2),
                onSelected: _isEditable
                    ? (_) {
                        final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
                        if (taskMap != null) {
                          setState(() {
                            taskMap['status'] = opt;
                            _hasUnsavedChanges = true;
                          });
                        }
                      }
                    : null,
              );
            }).toList(),
          ),

          if (isNotOk) ...[
            const SizedBox(height: 10),
            // Severity
            Row(
              children: [
                Text('Severity: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey.shade600)),
                const SizedBox(width: 4),
                ...['Aobs', 'MCF', 'CF'].map((sev) {
                  final selected = severity == sev.toUpperCase();
                  final col = sev == 'CF'
                      ? const Color(0xFFC62828)
                      : sev == 'MCF'
                          ? const Color(0xFF1565C0)
                          : Colors.amber.shade800;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(sev, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      selected: selected,
                      selectedColor: col.withValues(alpha: 0.2),
                      onSelected: _isEditable
                          ? (_) {
                              final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
                              if (taskMap != null) {
                                setState(() {
                                  taskMap['severity'] = sev;
                                  _hasUnsavedChanges = true;
                                });
                              }
                            }
                          : null,
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 8),

            // NC Category picker
            Text('NC Category *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey.shade700)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _configs.ncCategories.map((c) {
                final label = (c['name'] ?? c['label'] ?? '').toString();
                final selected = ncCategory.trim().toLowerCase() == label.trim().toLowerCase();
                return ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 11.5)),
                  selected: selected,
                  selectedColor: AppDesignTokens.primaryTeal.withValues(alpha: 0.2),
                  onSelected: _isEditable ? (_) => _selectNcCategory(taskKey, c) : null,
                );
              }).toList(),
            ),
            const SizedBox(height: 10),

            // Reference picker
            InkWell(
              onTap: _isEditable ? () => _pickReferenceForTask(taskKey, task) : null,
              borderRadius: BorderRadius.circular(10),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Reference *',
                  isDense: true,
                  suffixIcon: const Icon(Icons.search_rounded, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  refName.isNotEmpty ? refName : 'Select reference',
                  style: TextStyle(
                    fontSize: 13,
                    color: refName.isNotEmpty ? null : Colors.grey.shade500,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Observation field
            TextField(
              controller: _obsControllerFor(taskKey, task),
              enabled: _isEditable,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Observation / NC Summary *',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (v) {
                final taskMap = AuditSelfReviewService.writableTaskMap(_localDoc, taskKey);
                if (taskMap != null) taskMap['observation'] = v;
                _hasUnsavedChanges = true;
              },
            ),
            const SizedBox(height: 10),

            // Observation Photos
            Row(
              children: [
                Text(
                  'Audit Photos (${photos.length}) *',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey.shade700),
                ),
                const Spacer(),
                if (_isEditable)
                  TextButton.icon(
                    onPressed: isUploading ? null : () => _addObservationPhoto(taskKey),
                    icon: isUploading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: RenomLoadingIndicator(size: 14),
                          )
                        : const Icon(Icons.add_a_photo_outlined, size: 16),
                    label: const Text('Add Photo', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            if (photos.isNotEmpty)
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final url = photos[idx];
                    return Stack(
                      children: [
                        GestureDetector(
                          onTap: () => PhotoViewerDialog.show(
                            context,
                            photos: photos,
                            initialIndex: idx,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              url,
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                width: 76,
                                height: 76,
                                color: Colors.grey.shade200,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                        ),
                        if (_isEditable)
                          Positioned(
                            right: 2,
                            top: 2,
                            child: InkWell(
                              onTap: () => _removeObservationPhoto(taskKey, idx),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close, size: 14, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            const SizedBox(height: 10),

            // Action Plan Box
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppDesignTokens.primaryTeal.withValues(alpha: isDark ? 0.12 : 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppDesignTokens.primaryTeal.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.assignment_outlined, size: 16, color: AppDesignTokens.primaryTeal),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Action Plan & Root Cause',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppDesignTokens.primaryTeal,
                          ),
                        ),
                      ),
                      if (_isEditable && actionPlan.isNotEmpty)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _deleteActionPlanForTask(taskKey),
                          icon: Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red.shade600),
                        ),
                      if (_isEditable)
                        TextButton(
                          onPressed: () => _openActionPlanForTask(taskKey),
                          child: Text(actionPlan.isNotEmpty ? 'Edit' : 'Fill'),
                        ),
                    ],
                  ),
                  if (actionPlan.isNotEmpty || rootCause.isNotEmpty) ...[
                    if (actionPlan.isNotEmpty)
                      Text('Plan: $actionPlan', style: const TextStyle(fontSize: 12.5)),
                    if (rootCause.isNotEmpty)
                      Text('Root Cause: $rootCause', style: const TextStyle(fontSize: 12)),
                    if (targetDate != null)
                      Text(
                        'Target Date: ${DateFormat('dd/MM/yyyy').format(targetDate)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    if (matStatus.isNotEmpty)
                      Text(
                        'Material: $matStatus${piNum.isNotEmpty ? ' • PI: $piNum' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                  ] else
                    Text(
                      'Tap Fill to add Action Plan, Root Cause, Target Date & PI details.',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                ],
              ),
            ),

            // Closure During Audit / Close NC collapsible section
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() {
                if (_expandedClosureKeys.contains(taskKey)) {
                  _expandedClosureKeys.remove(taskKey);
                } else {
                  _expandedClosureKeys.add(taskKey);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      isClosed ? Icons.check_circle_rounded : Icons.task_alt_outlined,
                      size: 16,
                      color: isClosed ? Colors.green.shade700 : Colors.grey.shade600,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isClosed ? 'Closure Details (Closed)' : 'Optional: Close NC / Closure During Audit',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isClosed ? Colors.green.shade700 : Colors.grey.shade700,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      showClosure
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
            if (showClosure) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _closureControllerFor(taskKey, task),
                enabled: _isEditable,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Closure Remark',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (closurePhotos.isNotEmpty)
                    GestureDetector(
                      onTap: () => PhotoViewerDialog.show(context, photos: closurePhotos),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          closurePhotos.first,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  if (_isEditable) ...[
                    TextButton.icon(
                      onPressed: isUploading ? null : () => _uploadClosurePhoto(taskKey),
                      icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
                      label: Text(closurePhotos.isEmpty ? 'Closure Photo' : 'Replace'),
                    ),
                    const Spacer(),
                    if (isClosed)
                      TextButton(
                        onPressed: () => _deleteClosureForTask(taskKey),
                        child: Text('Delete', style: TextStyle(color: Colors.red.shade600)),
                      ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _saveClosureForTask(taskKey),
                      child: const Text('Save Closure'),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1F26) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_isSaving || _isSubmitting) ? null : _saveDraft,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: RenomLoadingIndicator(size: 16),
                        )
                      : const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save Draft', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: (_isSaving || _isSubmitting) ? null : _startSubmitToManager,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.primaryTeal,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: RenomLoadingIndicator(
                            size: 16,
                            primaryColor: Colors.white,
                            accentColor: Colors.white70,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: const Text(
                    'Review & Send',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
