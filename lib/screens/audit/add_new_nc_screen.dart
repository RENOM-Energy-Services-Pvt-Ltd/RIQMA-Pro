import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../providers/app_settings_provider.dart';
import '../../services/audit_manager.dart';
import '../../services/photo_capture_service.dart';
import '../../utils/canonical_schema.dart';
import '../../widgets/photo_viewer_dialog.dart';

class AddNewNcScreen extends StatefulWidget {
  final String mainCategoryName;
  final DocumentReference mainCategoryRef;
  final String? initialSubCategoryName;
  final DocumentReference? initialSubCategoryRef;
  final String? initialReference;
  final String? turbineId;
  final DocumentReference? turbineModelRef;
  final String? draftId;
  final String? initialTaskId;
  final Map<String, dynamic>? initialData;

  const AddNewNcScreen({
    required this.mainCategoryName,
    required this.mainCategoryRef,
    super.key,
    this.initialSubCategoryName,
    this.initialSubCategoryRef,
    this.initialReference,
    this.turbineId,
    this.turbineModelRef,
    this.draftId,
    this.initialTaskId,
    this.initialData,
  });

  @override
  State<AddNewNcScreen> createState() => _AddNewNcScreenState();
}

class _AddNewNcScreenState extends State<AddNewNcScreen> {
  late final String _taskId;
  late TextEditingController _subCategoryController;
  late TextEditingController _titleController;
  late TextEditingController _observationController;
  late TextEditingController _closureRemarkController;

  String? _selectedReference;
  String? _selectedReferenceId;
  final List<String> _references = [];
  final Map<String, String> _referenceIds = {};
  bool _isLoadingReferences = true;

  // Status is null by default: Neither OK nor Not OK is pre-selected
  String? _status;
  String? _subStatus;
  String? _selectedRootCause;
  String? _selectedRootCauseId;
  String? _selectedNcCategory;
  String? _selectedNcCategoryId;
  final List<String> _photos = [];
  bool _isCorrected = false;
  String? _closurePhotoPath;

  List<Map<String, dynamic>> _rootCauses = [];
  List<Map<String, String>> _ncCategories = [];
  bool _isClosureFormOpen = false;
  late FocusNode _observationFocusNode;

  @override
  void initState() {
    super.initState();
    if (widget.draftId != null) {
      AuditManager.instance.init(draftId: widget.draftId);
    }
    _taskId = widget.initialTaskId ?? 'custom_nc_${DateTime.now().millisecondsSinceEpoch}';

    final data = widget.initialData ?? AuditManager.instance.getAnswer(_taskId) ?? {};

    _subCategoryController = TextEditingController(
      text: (data['sub_category_name'] as String?) ?? widget.initialSubCategoryName ?? '',
    );
    _titleController = TextEditingController(
      text: (data['question'] as String?) ?? (data['title'] as String?) ?? 'New Checkpoint',
    );
    _observationController = TextEditingController(
      text: (data['observation'] as String?) ?? '',
    );
    _observationFocusNode = FocusNode()..addListener(() {
      if (mounted) setState(() {});
    });
    _closureRemarkController = TextEditingController(
      text: CanonicalSchema.readClosureRemark(data),
    );

    final initialRefName = CanonicalSchema.readReferenceName(data);
    _selectedReference = initialRefName.isNotEmpty
        ? initialRefName
        : widget.initialReference;
    final initialRefId = CanonicalSchema.readReferenceId(data);
    _selectedReferenceId = initialRefId.isNotEmpty ? initialRefId : null;

    if (data.containsKey('status') && data['status'] != null && data['status'].toString().isNotEmpty) {
      _status = data['status'].toString();
    } else {
      _status = null; // Unselected by default
    }

    final rawSeverity = CanonicalSchema.readSeverity(data);
    _subStatus = rawSeverity.isNotEmpty
        ? CanonicalSchema.normalizeSeverityCode(rawSeverity, fallback: rawSeverity)
        : null;

    final rcId = CanonicalSchema.readRootCauseId(data);
    final rcName = CanonicalSchema.readRootCause(data);
    _selectedRootCauseId = rcId.isNotEmpty ? rcId : null;
    _selectedRootCause = rcName.isNotEmpty ? rcName : null;

    final ncId = CanonicalSchema.readNcCategoryId(data);
    final ncName = CanonicalSchema.readNcCategory(data);
    _selectedNcCategoryId = ncId.isNotEmpty ? ncId : null;
    _selectedNcCategory = ncName.isNotEmpty ? ncName : null;

    if (data.containsKey('photos') && data['photos'] is List) {
      _photos.addAll(List<String>.from(data['photos'] as List));
    }
    _isCorrected = CanonicalSchema.isClosedDuringAudit(data);
    final existingClosurePhotos = CanonicalSchema.readClosurePhotos(data);
    _closurePhotoPath = (data['closure_photo_local_path'] as String?) ??
        (existingClosurePhotos.isNotEmpty ? existingClosurePhotos.first : null);
    _isClosureFormOpen = _isCorrected ||
        _closureRemarkController.text.trim().isNotEmpty ||
        (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty);

    _fetchReferences();
    _fetchRootCauses();
    _fetchNcCategories();
  }

  @override
  void dispose() {
    _subCategoryController.dispose();
    _titleController.dispose();
    _observationFocusNode.dispose();
    _observationController.dispose();
    _closureRemarkController.dispose();
    super.dispose();
  }

  Future<void> _fetchReferences() async {
    try {
      final snap = await FirebaseFirestore.instance.collection('references').get();
      if (mounted) {
        final list = <String>[];
        final idMap = <String, String>{};
        final reverseMap = <String, String>{};
        for (var doc in snap.docs) {
          final name = (doc.data()['name'] as String?)?.trim();
          if (name != null && name.isNotEmpty) {
            idMap[name] = doc.id;
            reverseMap[doc.id] = name;
            CanonicalSchema.registerMasterLabel('reference', doc.id, name);
            if (!list.contains(name)) {
              list.add(name);
            }
          }
        }
        list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        setState(() {
          _references
            ..clear()
            ..addAll(list);
          _referenceIds
            ..clear()
            ..addAll(idMap);
          if (_selectedReferenceId != null && reverseMap.containsKey(_selectedReferenceId)) {
            _selectedReference = reverseMap[_selectedReferenceId];
          } else if (_selectedReference != null && idMap.containsKey(_selectedReference)) {
            _selectedReferenceId = idMap[_selectedReference];
          }
          _isLoadingReferences = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching references: $e');
      if (mounted) {
        setState(() => _isLoadingReferences = false);
      }
    }
  }

  Future<void> _fetchRootCauses() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('audit_configs')
          .doc('root_causes')
          .get();
      if (doc.exists && mounted) {
        final data = doc.data();
        if (data != null) {
          final parsed = <Map<String, dynamic>>[];
          final items = data['items'];
          if (items is List && items.isNotEmpty) {
            for (final raw in items) {
              if (raw is Map) {
                final id = CanonicalSchema.firstNonEmpty([
                  raw['id'],
                  raw['root_cause_id'],
                ], ignorePlaceholder: false);
                final label = CanonicalSchema.firstNonEmpty([
                  raw['label'],
                  raw['name'],
                ], ignorePlaceholder: false);
                if (label.isNotEmpty) {
                  if (id.isNotEmpty) {
                    CanonicalSchema.registerMasterLabel('root_cause', id, label);
                  }
                  parsed.add({
                    'id': id,
                    'label': label,
                    'is_material': raw['is_material'] == true,
                  });
                }
              } else if (raw != null) {
                final label = raw.toString().trim();
                if (label.isNotEmpty) {
                  parsed.add({'id': '', 'label': label, 'is_material': false});
                }
              }
            }
          } else if (data['values'] is List) {
            for (final raw in (data['values'] as List)) {
              final label = (raw ?? '').toString().trim();
              if (label.isNotEmpty) {
                parsed.add({'id': '', 'label': label, 'is_material': false});
              }
            }
          }
          if (parsed.isNotEmpty) {
            setState(() {
              _rootCauses = parsed;
              if (_selectedRootCauseId != null && _selectedRootCauseId!.isNotEmpty) {
                final match = parsed.cast<Map<String, dynamic>?>().firstWhere(
                  (c) => c != null && c['id']?.toString() == _selectedRootCauseId,
                  orElse: () => null,
                );
                if (match != null) {
                  _selectedRootCause = match['label']?.toString();
                }
              }
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching root causes: $e');
    }
  }

  Future<void> _fetchNcCategories() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('audit_configs')
          .doc('nc_categories')
          .get();
      if (doc.exists && mounted) {
        final data = doc.data();
        if (data != null) {
          final parsed = <Map<String, String>>[];
          final items = data['items'];
          if (items is List && items.isNotEmpty) {
            for (final raw in items) {
              if (raw is Map) {
                final id = CanonicalSchema.firstNonEmpty([
                  raw['id'],
                  raw['nc_category_id'],
                ], ignorePlaceholder: false);
                final label = CanonicalSchema.firstNonEmpty([
                  raw['name'],
                  raw['label'],
                ], ignorePlaceholder: false);
                if (label.isNotEmpty) {
                  if (id.isNotEmpty) {
                    CanonicalSchema.registerMasterLabel('nc_category', id, label);
                  }
                  parsed.add({'id': id, 'label': label});
                }
              } else if (raw != null) {
                final label = raw.toString().trim();
                if (label.isNotEmpty) {
                  parsed.add({'id': '', 'label': label});
                }
              }
            }
          } else if (data['values'] is List) {
            for (final raw in (data['values'] as List)) {
              final label = (raw ?? '').toString().trim();
              if (label.isNotEmpty) {
                parsed.add({'id': '', 'label': label});
              }
            }
          }
          if (parsed.isNotEmpty) {
            setState(() {
              _ncCategories = parsed;
              if (_selectedNcCategoryId != null && _selectedNcCategoryId!.isNotEmpty) {
                final match = parsed.cast<Map<String, String>?>().firstWhere(
                  (c) => c != null && c['id'] == _selectedNcCategoryId,
                  orElse: () => null,
                );
                if (match != null) {
                  _selectedNcCategory = match['label'];
                }
              }
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching NC categories: $e');
    }
  }

  void _openReferencePicker() {
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _ReferencePickerSheet(
        references: _references,
        selectedReference: _selectedReference,
        onSelected: (ref) {
          setState(() {
            _selectedReference = ref;
            _selectedReferenceId = _referenceIds[ref];
          });
          _autoSyncExistingNc();
        },
      ),
    );
  }

  Future<void> _capturePhoto() async {
    try {
      final finalPath = await PhotoCaptureService.captureOrPickPhoto(
        context,
        filePrefix: '${_taskId}_obs_${_photos.length}',
      );
      if (finalPath == null || !mounted) return;

      setState(() {
        _photos.add(finalPath);
      });
      _autoSyncExistingNc();
    } catch (e) {
      debugPrint('❌ Error capturing photo: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to attach photo: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _syncClosureState({bool rebuild = true}) {
    final remark = _closureRemarkController.text.trim();
    final hasPhoto = _closurePhotoPath != null && _closurePhotoPath!.isNotEmpty;
    final isComplete = remark.isNotEmpty && hasPhoto;
    final statusChanged = isComplete != _isCorrected;

    if (rebuild || statusChanged) {
      setState(() {
        _isCorrected = isComplete;
        if (isComplete) {
          _status = 'Not OK';
        }
      });
    } else {
      _isCorrected = isComplete;
    }

    _autoSyncExistingNc();
  }

  Future<void> _pickClosurePhoto() async {
    final savedPath = await PhotoCaptureService.captureOrPickPhoto(
      context,
      filePrefix: '${_taskId}_closure',
    );
    if (savedPath == null || !mounted) return;

    final previousPath = _closurePhotoPath;
    if (!kIsWeb && previousPath != null && previousPath != savedPath && !previousPath.startsWith('http')) {
      try {
        final oldFile = File(previousPath);
        if (await oldFile.exists()) {
          await oldFile.delete();
        }
      } catch (e) {
        debugPrint('Error deleting previous closure photo: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _closurePhotoPath = savedPath;
    });
    _syncClosureState();
  }

  Future<void> _removeClosurePhoto() async {
    final existingPath = _closurePhotoPath;
    if (!kIsWeb && existingPath != null && existingPath.isNotEmpty && !existingPath.startsWith('http')) {
      try {
        final file = File(existingPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('Error deleting closure photo: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _closurePhotoPath = null;
    });
    _syncClosureState();
  }

  void _autoSyncExistingNc() {
    if (widget.initialTaskId == null) return;
    final existing = AuditManager.instance.getAnswer(_taskId);
    if (existing == null) return;

    final subCatName = _subCategoryController.text.trim();
    final existingSubCatId = CanonicalSchema.readSubCategoryId(existing);
    final subCatId = existingSubCatId.isNotEmpty
        ? existingSubCatId
        : (widget.initialSubCategoryRef?.id ??
            'custom_sub_${subCatName.replaceAll(RegExp(r'\s+'), '_').toLowerCase()}');
    final severityVal = _status == 'Not OK' ? _subStatus : null;

    final updated = Map<String, dynamic>.from(existing)
      ..['task_id'] = _taskId
      ..['main_category_id'] = widget.mainCategoryRef.id
      ..['sub_category_id'] = subCatId
      ..['reference_id'] = _selectedReferenceId ?? ''
      ..['reference_name'] = _selectedReference ?? 'General'
      ..['observation'] = _observationController.text.trim()
      ..['photos'] = List<String>.from(_photos)
      ..['status'] = _status
      ..['severity'] = severityVal
      ..['sub_status'] = severityVal
      ..['closed_during_audit'] = _isCorrected
      ..['is_closed'] = _isCorrected
      ..['is_corrected'] = _isCorrected
      ..['closure_remark'] = _closureRemarkController.text.trim();

    if (_selectedRootCause != null && _selectedRootCause!.isNotEmpty) {
      updated['root_cause'] = _selectedRootCause;
      if (_selectedRootCauseId != null && _selectedRootCauseId!.isNotEmpty) {
        updated['root_cause_id'] = _selectedRootCauseId;
      } else {
        updated.remove('root_cause_id');
      }
    } else {
      updated
        ..remove('root_cause')
        ..remove('root_cause_id');
    }

    if (_selectedNcCategory != null && _selectedNcCategory!.isNotEmpty) {
      updated['nc_category'] = _selectedNcCategory;
      if (_selectedNcCategoryId != null && _selectedNcCategoryId!.isNotEmpty) {
        updated['nc_category_id'] = _selectedNcCategoryId;
      } else {
        updated.remove('nc_category_id');
      }
    } else {
      updated
        ..remove('nc_category')
        ..remove('nc_category_id');
    }

    if (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty) {
      if (_closurePhotoPath!.startsWith('http')) {
        updated.remove('closure_photo_local_path');
        updated['closure_photos'] = <String>[_closurePhotoPath!];
      } else {
        updated['closure_photo_local_path'] = _closurePhotoPath;
        updated['closure_photos'] = <String>[_closurePhotoPath!];
      }
    } else {
      updated
        ..remove('closure_photo_local_path')
        ..['closure_photos'] = <String>[];
    }

    if (_isCorrected) {
      updated['closure_status'] = 'Closed';
      updated['closure_workflow_stage'] = 'closed_approved';
    } else {
      updated
        ..remove('closure_status')
        ..remove('closure_workflow_stage');
    }

    AuditManager.instance.saveAnswer(_taskId, updated);
  }

  Future<void> _confirmAndRemovePhoto(String path) async {
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Photo'),
        content: const Text('Are you sure you want to remove this photo?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('REMOVE', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (shouldRemove == true) {
      setState(() {
        _photos.remove(path);
      });
      _autoSyncExistingNc();
    }
  }

  bool _validateForm() {
    final subCatName = _subCategoryController.text.trim();
    if (subCatName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter Sub-Category name'), backgroundColor: Colors.red),
      );
      return false;
    }

    if (_selectedReference == null || _selectedReference!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a Reference'), backgroundColor: Colors.red),
      );
      return false;
    }

    if (_titleController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Checkpoint title is required'), backgroundColor: Colors.red),
      );
      return false;
    }

    if (_status == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select status (OK / NOT OK / NA)'), backgroundColor: Colors.red),
      );
      return false;
    }

    final appSettings = Provider.of<AppSettingsProvider>(context, listen: false);
    final observation = _observationController.text.trim();

    if (appSettings.mandatoryObservationText && observation.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Observation is mandatory'), backgroundColor: Colors.red),
      );
      return false;
    }

    if (_status == 'Not OK') {
      if (_photos.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please attach at least one photo for "Not OK" status'), backgroundColor: Colors.red),
        );
        return false;
      }

      if (_subStatus == null || _subStatus!.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select severity level (Aobs, MCF, CF)'), backgroundColor: Colors.red),
        );
        return false;
      }

      if (appSettings.restrictNavWithoutDetails && observation.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Observation is required for "Not OK" status'), backgroundColor: Colors.red),
        );
        return false;
      }

      if (_isCorrected && (_closurePhotoPath == null || _closurePhotoPath!.isEmpty)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please attach proof photo for Closure During Audit'), backgroundColor: Colors.red),
        );
        return false;
      }
    }

    return true;
  }

  Future<void> _saveCheckpoint() async {
    if (!_validateForm()) return;

    final subCatName = _subCategoryController.text.trim();
    final subCatId = widget.initialSubCategoryRef?.id ??
        'custom_sub_${subCatName.replaceAll(RegExp(r'\s+'), '_').toLowerCase()}';
    final resolvedRefId = (_selectedReferenceId != null && _selectedReferenceId!.isNotEmpty)
        ? _selectedReferenceId!
        : (_referenceIds[_selectedReference] ?? '');
    final severityVal = _status == 'Not OK' ? _subStatus : null;

    final dataToSave = <String, dynamic>{
      'id': _taskId,
      'task_id': _taskId,
      'is_custom_nc': true,
      'question': _titleController.text.trim(),
      'title': _titleController.text.trim(),
      'description': '',
      'main_category_name': widget.mainCategoryName,
      'main_category_id': widget.mainCategoryRef.id,
      'main_category_ref': widget.mainCategoryRef.path,
      'sub_category_name': subCatName,
      'sub_category_id': subCatId,
      if (widget.initialSubCategoryRef != null) 'sub_categories_ref': widget.initialSubCategoryRef!.path,
      'reference_id': resolvedRefId,
      if (resolvedRefId.isNotEmpty) 'reference_ref': 'references/$resolvedRefId',
      'reference_name': _selectedReference ?? 'General',
      'referenceoftask': _selectedReference ?? 'General',
      'status': _status,
      'severity': severityVal,
      'sub_status': severityVal,
      'observation': _observationController.text.trim(),
      'remarks': '',
      if (_selectedRootCause != null && _selectedRootCause!.isNotEmpty)
        'root_cause': _selectedRootCause,
      if (_selectedRootCauseId != null && _selectedRootCauseId!.isNotEmpty)
        'root_cause_id': _selectedRootCauseId,
      if (_selectedNcCategory != null && _selectedNcCategory!.isNotEmpty)
        'nc_category': _selectedNcCategory,
      if (_selectedNcCategoryId != null && _selectedNcCategoryId!.isNotEmpty)
        'nc_category_id': _selectedNcCategoryId,
      'photos': _photos,
      'closed_during_audit': _isCorrected,
      'is_closed': _isCorrected,
      'is_corrected': _isCorrected,
      if (widget.turbineId != null) 'turbine_id': widget.turbineId,
      'timestamp': DateTime.now().toIso8601String(),
    };

    if (_isCorrected) {
      dataToSave['closure_status'] = 'Closed';
      dataToSave['closure_workflow_stage'] = 'closed_approved';
      dataToSave['closure_remark'] = _closureRemarkController.text.trim();
      if (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty) {
        if (_closurePhotoPath!.startsWith('http')) {
          dataToSave['closure_photos'] = <String>[_closurePhotoPath!];
        } else {
          dataToSave['closure_photo_local_path'] = _closurePhotoPath;
          dataToSave['closure_photos'] = <String>[_closurePhotoPath!];
        }
      }
    } else if (_closureRemarkController.text.trim().isNotEmpty ||
        (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty)) {
      dataToSave['closure_remark'] = _closureRemarkController.text.trim();
      if (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty) {
        if (_closurePhotoPath!.startsWith('http')) {
          dataToSave['closure_photos'] = <String>[_closurePhotoPath!];
        } else {
          dataToSave['closure_photo_local_path'] = _closurePhotoPath;
          dataToSave['closure_photos'] = <String>[_closurePhotoPath!];
        }
      }
    }

    // Save into AuditManager (Local persistent file)
    AuditManager.instance.saveAnswer(_taskId, dataToSave);
    await AuditManager.instance.flush();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Checkpoint / NC Saved Successfully!'),
        backgroundColor: Color(0xFF00897B),
        duration: Duration(seconds: 2),
      ),
    );

    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
      body: Column(
        children: [
          // Header Bar (Matches AuditTaskScreen header gradient & layout)
          Container(
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 4,
              bottom: 6,
              left: 8,
              right: 16,
            ),
            constraints: BoxConstraints(
              minHeight: MediaQuery.of(context).padding.top + 48.0,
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
                        widget.mainCategoryName,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontFamily: 'Outfit',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _subCategoryController.text.trim().isNotEmpty
                            ? _subCategoryController.text.trim()
                            : 'Add New Checkpoint',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Outfit',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Form Content (Matches AuditTaskScreen 1-to-1)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Card 1: Checkpoint Details
                  _buildElectricCard(
                    sectionTitle: 'Checkpoint Details',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _subCategoryController,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'Outfit',
                          ),
                          decoration: InputDecoration(
                            labelText: 'Sub-Category Name',
                            hintText: 'Enter sub-category name',
                            labelStyle: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                            floatingLabelStyle: const TextStyle(
                              color: Color(0xFF00897B),
                              fontWeight: FontWeight.w600,
                            ),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
                            ),
                            filled: true,
                            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Reference Selection Field
                        InkWell(
                          onTap: _openReferencePicker,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Reference',
                                        style: TextStyle(color: Colors.grey.shade700, fontSize: 11),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _selectedReference != null && _selectedReference!.isNotEmpty
                                            ? _selectedReference!
                                            : 'Tap to select reference',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          fontFamily: 'Outfit',
                                          color: _selectedReference != null
                                              ? Theme.of(context).colorScheme.onSurface
                                              : Colors.grey.shade500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_isLoadingReferences)
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                else
                                  const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Checkpoint Title
                        TextField(
                          controller: _titleController,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Outfit',
                          ),
                          decoration: InputDecoration(
                            labelText: 'Checkpoint Name',
                            labelStyle: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                            floatingLabelStyle: const TextStyle(
                              color: Color(0xFF00897B),
                              fontWeight: FontWeight.w600,
                            ),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
                            ),
                            filled: true,
                            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Card 2: Status Selection (Matches AuditTaskScreen exactly)
                  _buildElectricCard(
                    sectionTitle: 'Status',
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildStatusButton(
                                  label: 'OK',
                                  isSelected: _status == 'OK',
                                  color: const Color(0xFF388E3C),
                                  icon: Icons.check_circle_outline,
                                  onTap: () {
                                    if (_isCorrected) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('This NC has a Closure During Audit and remains "Not OK".'),
                                          duration: Duration(seconds: 2),
                                          backgroundColor: Colors.orange,
                                        ),
                                      );
                                      return;
                                    }
                                    setState(() {
                                      _status = 'OK';
                                      _subStatus = null;
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: _buildStatusButton(
                                        label: 'NOT OK',
                                        isSelected: _status == 'Not OK',
                                        color: const Color(0xFFD32F2F),
                                        icon: Icons.cancel_outlined,
                                        onTap: () {
                                          setState(() {
                                            _status = 'Not OK';
                                          });
                                        },
                                      ),
                                    ),
                                    if (_isCorrected)
                                      Positioned(
                                        top: -6,
                                        right: -6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.green[600],
                                            borderRadius: BorderRadius.circular(4),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: 0.1),
                                                blurRadius: 2,
                                                offset: const Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.check, color: Colors.white, size: 8),
                                                SizedBox(width: 2),
                                                Text(
                                                  'Closed',
                                                  style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                                                ),
                                              ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildStatusButton(
                                  label: 'NA',
                                  isSelected: _status == 'NA',
                                  color: Colors.grey.shade600,
                                  icon: Icons.do_not_disturb_alt,
                                  onTap: () {
                                    if (_isCorrected) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('This NC has a Closure During Audit and remains "Not OK".'),
                                          duration: Duration(seconds: 2),
                                          backgroundColor: Colors.orange,
                                        ),
                                      );
                                      return;
                                    }
                                    setState(() {
                                      _status = 'NA';
                                      _subStatus = null;
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),

                          // Severity Levels (Aobs, MCF, CF)
                          if (_status == 'Not OK') ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildStatusButton(
                                    label: 'Aobs',
                                    isSelected: _subStatus == 'Aobs',
                                    color: const Color(0xFF111827),
                                    icon: Icons.warning_amber_rounded,
                                    compact: true,
                                    onTap: () => setState(() => _subStatus = 'Aobs'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _buildStatusButton(
                                    label: 'MCF',
                                    isSelected: _subStatus == 'MCF',
                                    color: const Color(0xFF1565C0),
                                    icon: Icons.info_outline,
                                    compact: true,
                                    onTap: () => setState(() => _subStatus = 'MCF'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _buildStatusButton(
                                    label: 'CF',
                                    isSelected: _subStatus == 'CF',
                                    color: const Color(0xFFD32F2F),
                                    icon: Icons.error_outline,
                                    compact: true,
                                    onTap: () => setState(() => _subStatus = 'CF'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Card 3: Photos (Compact inline row without duplicate inner label)
                  _buildElectricCard(
                    sectionTitle: _status == 'Not OK' ? 'Photos *' : 'Photos',
                    trailingHeader: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '${_photos.length} Attached',
                        style: TextStyle(fontSize: 9.5, color: Colors.grey[700], fontWeight: FontWeight.bold),
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ..._photos.asMap().entries.map((entry) {
                            final index = entry.key;
                            final path = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(right: 10.0, top: 4.0, bottom: 2.0),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  GestureDetector(
                                    onTap: () => PhotoViewerDialog.show(
                                      context,
                                      photos: _photos,
                                      initialIndex: index,
                                    ),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.grey.shade300),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: (kIsWeb || path.startsWith('http'))
                                            ? Image.network(
                                                path,
                                                width: 54,
                                                height: 54,
                                                fit: BoxFit.cover,
                                                cacheWidth: 200,
                                                filterQuality: FilterQuality.low,
                                                errorBuilder: (context, error, stackTrace) => Container(
                                                  width: 54,
                                                  height: 54,
                                                  color: Colors.grey.shade200,
                                                  child: const Icon(Icons.broken_image, color: Colors.grey, size: 20),
                                                ),
                                              )
                                            : Image.file(
                                                File(path),
                                                width: 54,
                                                height: 54,
                                                fit: BoxFit.cover,
                                                cacheWidth: 200,
                                                filterQuality: FilterQuality.low,
                                                errorBuilder: (context, error, stackTrace) => Container(
                                                  width: 54,
                                                  height: 54,
                                                  color: Colors.grey.shade200,
                                                  child: const Icon(Icons.broken_image, color: Colors.grey, size: 20),
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: -5,
                                    right: -5,
                                    child: GestureDetector(
                                      onTap: () => _confirmAndRemovePhoto(path),
                                      child: Container(
                                        padding: const EdgeInsets.all(2.5),
                                        decoration: BoxDecoration(
                                          color: Colors.red.shade600,
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.25),
                                              blurRadius: 3,
                                              offset: const Offset(0, 1),
                                            ),
                                          ],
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
                          if (_photos.length < 3)
                            Padding(
                              padding: const EdgeInsets.only(top: 4.0, bottom: 2.0),
                              child: GestureDetector(
                                onTap: _capturePhoto,
                                child: Container(
                                  width: 54,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0FDFA),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFF00897B).withValues(alpha: 0.45),
                                      width: 1.3,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.add_a_photo_outlined, color: Color(0xFF00897B), size: 18),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Add Photo',
                                        style: TextStyle(fontSize: 7.5, color: Colors.grey[700], fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Card 4: Observation Notes (Matches AuditTaskScreen advanced notes card)
                  _buildElectricCard(
                    sectionTitle: 'Notes',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _observationController,
                          focusNode: _observationFocusNode,
                          onChanged: (_) => _autoSyncExistingNc(),
                          onTapOutside: (_) => FocusScope.of(context).unfocus(),
                          minLines: 3,
                          maxLines: 6,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          enableInteractiveSelection: true,
                          style: const TextStyle(fontSize: 13.5, fontFamily: 'Outfit', height: 1.4),
                          decoration: InputDecoration(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('Observation'),
                                if (_status == 'Not OK')
                                  const Text(' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                              ],
                            ),
                            hintText: 'Write detailed observation...',
                            hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
                            labelStyle: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                            floatingLabelStyle: const TextStyle(
                              color: Color(0xFF00897B),
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                                width: 1.2,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
                            ),
                            filled: true,
                            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _observationController,
                          builder: (context, value, _) {
                            return Row(
                              children: [
                                Text(
                                  '${value.text.length} chars',
                                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500, fontWeight: FontWeight.w500),
                                ),
                                const Spacer(),
                                if (value.text.isNotEmpty)
                                  InkWell(
                                    onTap: () {
                                      _observationController.clear();
                                      _autoSyncExistingNc();
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text(
                                        'Clear',
                                        style: TextStyle(fontSize: 11, color: Colors.red.shade600, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Card 5: NC Category Dropdown (If available and Not OK)
                  if (_status == 'Not OK' && _ncCategories.isNotEmpty) ...[
                    _buildElectricCard(
                      sectionTitle: 'NC Category',
                      child: Builder(
                        builder: (context) {
                          final ncLabels = _ncCategories
                              .map((c) => c['label'] ?? '')
                              .where((l) => l.isNotEmpty)
                              .toList();
                          if (_selectedNcCategory != null &&
                              _selectedNcCategory!.isNotEmpty &&
                              !ncLabels.contains(_selectedNcCategory)) {
                            ncLabels.add(_selectedNcCategory!);
                          }
                          return DropdownButtonFormField<String?>(
                            initialValue: _selectedNcCategory,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Select NC Category (Optional)',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                              ),
                              filled: true,
                              fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('None / Select later'),
                              ),
                              ...ncLabels.map((cat) => DropdownMenuItem<String?>(
                                    value: cat,
                                    child: Text(cat, style: const TextStyle(fontSize: 13, fontFamily: 'Outfit')),
                                  )),
                            ],
                            onChanged: (val) {
                              String? matchedId;
                              if (val != null) {
                                final found = _ncCategories.cast<Map<String, String>?>().firstWhere(
                                  (c) => c != null && c['label'] == val,
                                  orElse: () => null,
                                );
                                matchedId = (found?['id']?.isNotEmpty == true) ? found!['id'] : null;
                              }
                              setState(() {
                                _selectedNcCategory = val;
                                _selectedNcCategoryId = matchedId;
                              });
                              _autoSyncExistingNc();
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Card 6: Root Cause Dropdown (If available)
                  if (_rootCauses.isNotEmpty) ...[
                    _buildElectricCard(
                      sectionTitle: 'Root Cause',
                      child: Builder(
                        builder: (context) {
                          final rcLabels = _rootCauses
                              .map((c) => c['label']?.toString() ?? '')
                              .where((l) => l.isNotEmpty)
                              .toList();
                          if (_selectedRootCause != null &&
                              _selectedRootCause!.isNotEmpty &&
                              !rcLabels.contains(_selectedRootCause)) {
                            rcLabels.add(_selectedRootCause!);
                          }
                          return DropdownButtonFormField<String?>(
                            initialValue: _selectedRootCause,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Select Root Cause',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                              ),
                              filled: true,
                              fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('None / Select later'),
                              ),
                              ...rcLabels.map((rc) => DropdownMenuItem<String?>(
                                    value: rc,
                                    child: Text(rc, style: const TextStyle(fontSize: 13, fontFamily: 'Outfit')),
                                  )),
                            ],
                            onChanged: (val) {
                              String? matchedId;
                              if (val != null) {
                                final found = _rootCauses.cast<Map<String, dynamic>?>().firstWhere(
                                  (c) => c != null && c['label']?.toString() == val,
                                  orElse: () => null,
                                );
                                final idStr = found?['id']?.toString() ?? '';
                                matchedId = idStr.isNotEmpty ? idStr : null;
                              }
                              setState(() {
                                _selectedRootCause = val;
                                _selectedRootCauseId = matchedId;
                              });
                              _autoSyncExistingNc();
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Card 6: Inline Closure During Audit (Matches AuditTaskScreen)
                  if (_status == 'Not OK' || _isCorrected) ...[
                    _buildElectricCard(
                      sectionTitle: 'Closure During Audit',
                      tagColor: _isCorrected ? Colors.green[700] : Colors.orange[800],
                      trailingHeader: _isCorrected
                          ? Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.green.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle, size: 11, color: Colors.green[700]),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Closed',
                                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.green[800]),
                                  ),
                                ],
                              ),
                            )
                          : null,
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_isClosureFormOpen) ...[
                              ElevatedButton(
                                onPressed: () {
                                  setState(() {
                                    _isClosureFormOpen = true;
                                  });
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF00897B),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: const Text(
                                  'Add Closure',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ] else ...[
                              TextField(
                                controller: _closureRemarkController,
                                onChanged: (_) => _syncClosureState(rebuild: false),
                                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                                style: const TextStyle(fontSize: 13.5, fontFamily: 'Outfit'),
                                decoration: InputDecoration(
                                  labelText: 'How was it fixed?',
                                  hintText: 'e.g., Tightened loose connection',
                                  floatingLabelBehavior: FloatingLabelBehavior.auto,
                                  floatingLabelStyle: const TextStyle(
                                    color: Color(0xFF00897B),
                                    fontWeight: FontWeight.w600,
                                  ),
                                  prefixIcon: const Icon(Icons.build_outlined, size: 18, color: Color(0xFF00897B)),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                ),
                                maxLines: 2,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Proof of Correction',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                              ),
                              const SizedBox(height: 6),
                              InkWell(
                                onTap: (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty)
                                    ? () => PhotoViewerDialog.showSingle(context, _closurePhotoPath!)
                                    : _pickClosurePhoto,
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  children: [
                                    Container(
                                      height: 88,
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0FDFA),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: const Color(0xFF00897B).withValues(alpha: 0.35),
                                          width: 1.3,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      alignment: Alignment.center,
                                      child: (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty)
                                          ? (kIsWeb || _closurePhotoPath!.startsWith('http')
                                              ? Image.network(
                                                  _closurePhotoPath!,
                                                  fit: BoxFit.cover,
                                                  width: double.infinity,
                                                  height: 88,
                                                  cacheWidth: 320,
                                                  filterQuality: FilterQuality.low,
                                                )
                                              : Image.file(
                                                  File(_closurePhotoPath!),
                                                  fit: BoxFit.cover,
                                                  width: double.infinity,
                                                  height: 88,
                                                  cacheWidth: 320,
                                                  filterQuality: FilterQuality.low,
                                                ))
                                          : Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF00897B).withValues(alpha: 0.12),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const Icon(Icons.add_a_photo_outlined, color: Color(0xFF00897B), size: 20),
                                                ),
                                                const SizedBox(height: 5),
                                                const Text(
                                                  'Tap to Add Proof',
                                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                                                ),
                                              ],
                                            ),
                                    ),
                                    if (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty) ...[
                                      Positioned(
                                        top: 6,
                                        right: 6,
                                        child: GestureDetector(
                                          onTap: _removeClosurePhoto,
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: Colors.red.shade600,
                                              shape: BoxShape.circle,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withValues(alpha: 0.25),
                                                  blurRadius: 3,
                                                ),
                                              ],
                                            ),
                                            child: const Icon(Icons.close, color: Colors.white, size: 14),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 6,
                                        right: 6,
                                        child: GestureDetector(
                                          onTap: _pickClosurePhoto,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.65),
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.camera_alt, color: Colors.white, size: 12),
                                                SizedBox(width: 4),
                                                Text(
                                                  'Retake',
                                                  style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: _closureRemarkController,
                                builder: (context, textVal, _) {
                                  final liveRemark = textVal.text.trim();
                                  final hasPhoto = _closurePhotoPath != null && _closurePhotoPath!.isNotEmpty;
                                  final liveComplete = liveRemark.isNotEmpty && hasPhoto;
                                  final statusText = liveComplete
                                      ? 'Closure marked Closed'
                                      : liveRemark.isEmpty && !hasPhoto
                                          ? 'Enter remark & proof photo to mark Closed'
                                          : liveRemark.isEmpty
                                              ? 'Enter remark to mark Closed'
                                              : 'Add proof photo to mark Closed';
                                  return Row(
                                    children: [
                                      Icon(
                                        liveComplete ? Icons.check_circle : Icons.sync,
                                        size: 13,
                                        color: liveComplete ? Colors.green[700] : Colors.grey[600],
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          statusText,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: liveComplete ? Colors.green[700] : Colors.grey[600],
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),

      // Bottom Bar (Matches AuditTaskScreen clean styling)
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          boxShadow: [
            BoxShadow(
              color: isDark ? Colors.black.withValues(alpha: 0.3) : Colors.black.withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _saveCheckpoint,
                icon: const Icon(Icons.check_circle_outline, size: 20),
                label: const Text(
                  'Save Checkpoint / NC',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Outfit'),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00897B),
                  foregroundColor: Colors.white,
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

  Widget _buildElectricCard({
    required Widget child,
    String? sectionTitle,
    Widget? trailingHeader,
    Color? tagColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveTagColor = tagColor ?? const Color(0xFF1A237E);
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black.withValues(alpha: 0.2) : Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: const Color(0xFF1A237E).withValues(alpha: isDark ? 0.05 : 0.02),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.14), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sectionTitle != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: effectiveTagColor.withValues(alpha: 0.12),
                    borderRadius: const BorderRadius.only(
                      bottomRight: Radius.circular(10),
                    ),
                  ),
                  child: Text(
                    sectionTitle,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.bold,
                      color: effectiveTagColor,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                if (trailingHeader != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 10),
                    child: trailingHeader,
                  ),
              ],
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              12.0,
              sectionTitle != null ? 6.0 : 12.0,
              12.0,
              12.0,
            ),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusButton({
    required String label,
    required bool isSelected,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: compact ? 5 : 7),
        decoration: BoxDecoration(
          color: isSelected ? color : Colors.white,
          border: Border.all(
            color: isSelected ? color : const Color(0xFFCBD5E1),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: CustomPaint(
            painter: _NcDiagonalLineTexturePainter(
              isSelected ? Colors.white.withValues(alpha: 0.18) : const Color(0xFF94A3B8).withValues(alpha: 0.25),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  color: isSelected ? Colors.white : Colors.grey[600],
                  size: compact ? 14 : 16,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFF334155),
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    fontSize: compact ? 11 : 12,
                    fontFamily: 'Outfit',
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NcDiagonalLineTexturePainter extends CustomPainter {
  final Color color;
  _NcDiagonalLineTexturePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    const spacing = 7.0;
    for (var x = -size.height; x < size.width + size.height; x += spacing) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NcDiagonalLineTexturePainter old) => old.color != color;
}

/// Modern Searchable Reference Picker Bottom Sheet
class _ReferencePickerSheet extends StatefulWidget {
  final List<String> references;
  final String? selectedReference;
  final ValueChanged<String> onSelected;

  const _ReferencePickerSheet({
    required this.references,
    required this.selectedReference,
    required this.onSelected,
  });

  @override
  State<_ReferencePickerSheet> createState() => _ReferencePickerSheetState();
}

class _ReferencePickerSheetState extends State<_ReferencePickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  List<String> _filtered = [];

  @override
  void initState() {
    super.initState();
    _filtered = List.from(widget.references);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onFilter(String query) {
    final q = query.trim().toLowerCase();
    setState(() {
      if (q.isEmpty) {
        _filtered = List.from(widget.references);
      } else {
        _filtered = widget.references.where((r) => r.toLowerCase().contains(q)).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: MediaQuery.of(context).size.height * 0.70,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  const Text(
                    'Select Reference',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Outfit',
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Search Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: TextField(
                controller: _searchController,
                onChanged: _onFilter,
                style: const TextStyle(fontSize: 14, fontFamily: 'Outfit'),
                decoration: InputDecoration(
                  hintText: 'Search reference (e.g. Safety, ISO, WTG)...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onFilter('');
                          },
                        )
                      : null,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.2)),
                  ),
                  filled: true,
                  fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const Divider(height: 16),

            // Reference List
            Expanded(
              child: _filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.search_off_rounded, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 8),
                          Text(
                            'No matching references',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                          ),
                          if (_searchController.text.trim().isNotEmpty) ...[
                            const SizedBox(height: 12),
                            TextButton.icon(
                              onPressed: () {
                                final customRef = _searchController.text.trim();
                                widget.onSelected(customRef);
                                Navigator.pop(context);
                              },
                              icon: const Icon(Icons.add, size: 18),
                              label: Text('Use "${_searchController.text.trim()}" as Reference'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: _filtered.length,
                      itemBuilder: (context, index) {
                        final ref = _filtered[index];
                        final isSelected = widget.selectedReference == ref;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                          leading: Icon(
                            isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                            color: isSelected ? const Color(0xFF00897B) : Colors.grey,
                            size: 20,
                          ),
                          title: Text(
                            ref,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              color: isSelected ? const Color(0xFF00897B) : Theme.of(context).colorScheme.onSurface,
                              fontFamily: 'Outfit',
                            ),
                          ),
                          onTap: () {
                            widget.onSelected(ref);
                            Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
