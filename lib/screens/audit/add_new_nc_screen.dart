import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../providers/app_settings_provider.dart';
import '../../services/audit_manager.dart';
import '../../utils/canonical_schema.dart';

Future<ImageSource?> _selectPhotoSource(BuildContext ctx) async {
  final appSettings = Provider.of<AppSettingsProvider>(ctx, listen: false);
  if (!appSettings.allowGalleryImport) {
    return ImageSource.camera;
  }

  return showModalBottomSheet<ImageSource>(
    context: ctx,
    backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0),
        child: Wrap(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
              child: Text(
                'Select Photo Source',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(sheetCtx).colorScheme.onSurface,
                ),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Color(0xFF1A237E)),
              title: const Text('Take Photo (Camera)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF00897B)),
              title: const Text('Import from Gallery', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
}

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
  final List<String> _references = [];
  bool _isLoadingReferences = true;

  // Status is null by default: Neither OK nor Not OK is pre-selected
  String? _status;
  String? _subStatus;
  String? _selectedRootCause;
  final List<String> _photos = [];
  bool _isCorrected = false;
  String? _closurePhotoPath;

  List<String> _rootCauses = [];
  bool _isClosureFormOpen = false;
  XFile? _pickedClosureImage;
  bool _isSavingClosure = false;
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

    _selectedReference = (data['reference_name'] as String?) ??
        (data['referenceoftask'] as String?) ??
        widget.initialReference;

    if (data.containsKey('status') && data['status'] != null && data['status'].toString().isNotEmpty) {
      _status = data['status'].toString();
    } else {
      _status = null; // Unselected by default
    }

    if (data.containsKey('sub_status') && data['sub_status'] != null) {
      _subStatus = data['sub_status']?.toString();
    } else {
      _subStatus = null;
    }
    if (data.containsKey('root_cause')) {
      _selectedRootCause = data['root_cause']?.toString();
    }
    if (data.containsKey('photos') && data['photos'] is List) {
      _photos.addAll(List<String>.from(data['photos'] as List));
    }
    if (data['is_corrected'] == true) {
      _isCorrected = true;
    }
    final existingClosurePhotos = CanonicalSchema.readClosurePhotos(data);
    _closurePhotoPath = (data['closure_photo_local_path'] as String?) ??
        (existingClosurePhotos.isNotEmpty ? existingClosurePhotos.first : null);

    _fetchReferences();
    _fetchRootCauses();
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
        for (var doc in snap.docs) {
          final name = (doc.data()['name'] as String?)?.trim();
          if (name != null && name.isNotEmpty && !list.contains(name)) {
            list.add(name);
          }
        }
        list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        setState(() {
          _references.addAll(list);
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
      final doc = await FirebaseFirestore.instance.collection('audit_configs').doc('root_causes').get();
      if (doc.exists && mounted) {
        final data = doc.data();
        if (data != null && data['values'] is List) {
          setState(() {
            _rootCauses = List<String>.from(data['values'] as List);
          });
        }
      }
    } catch (e) {
      debugPrint('Error fetching root causes: $e');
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
          });
        },
      ),
    );
  }

  Future<void> _capturePhoto() async {
    try {
      final source = await _selectPhotoSource(context);
      if (source == null) return;

      final picker = ImagePicker();
      final image = await picker.pickImage(source: source);
      if (image == null) return;

      String finalPath;
      if (kIsWeb) {
        finalPath = image.path;
      } else {
        final appDir = await getApplicationDocumentsDirectory();
        final fileName = '${_taskId}_obs_${_photos.length}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final targetPath = p.join(appDir.path, fileName);

        String? savedPath;
        try {
          final compressedFile = await FlutterImageCompress.compressAndGetFile(
            image.path,
            targetPath,
            quality: 85,
          );
          if (compressedFile != null && await File(compressedFile.path).exists()) {
            savedPath = compressedFile.path;
          }
        } catch (e) {
          debugPrint('⚠️ Image compression error: $e');
        }

        if (savedPath == null) {
          try {
            final original = File(image.path);
            if (await original.exists()) {
              final copied = await original.copy(targetPath);
              savedPath = copied.path;
            } else {
              savedPath = image.path;
            }
          } catch (_) {
            savedPath = image.path;
          }
        }
        finalPath = savedPath;
      }

      setState(() {
        _photos.add(finalPath);
      });
    } catch (e) {
      debugPrint('❌ Error capturing photo: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to attach photo: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<String?> _compressClosurePhotoLocally(XFile imageFile) async {
    if (kIsWeb) return imageFile.path;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final fileName = '${_taskId}_closure_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final targetPath = p.join(appDir.path, fileName);

      try {
        final compressedFile = await FlutterImageCompress.compressAndGetFile(
          imageFile.path,
          targetPath,
          quality: 85,
        );
        if (compressedFile != null && await File(compressedFile.path).exists()) {
          return compressedFile.path;
        }
      } catch (compressErr) {
        debugPrint('⚠️ Closure image compression failed: $compressErr, falling back to copy');
      }

      try {
        final originalFile = File(imageFile.path);
        if (await originalFile.exists()) {
          final copied = await originalFile.copy(targetPath);
          return copied.path;
        }
      } catch (copyErr) {
        debugPrint('⚠️ Error copying original closure image: $copyErr');
      }

      return imageFile.path;
    } catch (e) {
      debugPrint('Error compressing closure photo: $e');
      return imageFile.path;
    }
  }

  Future<void> _saveInlineClosure() async {
    final messenger = ScaffoldMessenger.of(context);
    final remark = _closureRemarkController.text.trim();
    if (remark.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Please enter a remark')));
      return;
    }
    if (_pickedClosureImage == null && _closurePhotoPath == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Please take a proof photo')));
      return;
    }

    var localPath = _closurePhotoPath;
    if (_pickedClosureImage != null) {
      setState(() => _isSavingClosure = true);
      localPath = await _compressClosurePhotoLocally(_pickedClosureImage!);
      if (mounted) setState(() => _isSavingClosure = false);
    }

    if (localPath == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Failed to save photo')));
      return;
    }

    if (mounted) {
      setState(() {
        _closureRemarkController.text = remark;
        _closurePhotoPath = localPath;
        _pickedClosureImage = null;
        _isCorrected = true;
        _status = 'Not OK';
        _isClosureFormOpen = false;
      });
    }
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
    }
  }

  void _showFullImage(String path) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              panEnabled: true,
              minScale: 0.5,
              maxScale: 4,
              child: (kIsWeb || path.startsWith('http'))
                  ? Image.network(
                      path,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => const Center(
                        child: Icon(Icons.broken_image, color: Colors.white, size: 48),
                      ),
                    )
                  : Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => const Center(
                        child: Icon(Icons.broken_image, color: Colors.white, size: 48),
                      ),
                    ),
            ),
            Positioned(
              top: 40,
              right: 20,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 24),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
          const SnackBar(content: Text('Please attach proof photo for On-Spot Correction'), backgroundColor: Colors.red),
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

    final dataToSave = <String, dynamic>{
      'id': _taskId,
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
      'reference_name': _selectedReference ?? 'General',
      'referenceoftask': _selectedReference ?? 'General',
      'status': _status,
      'sub_status': _status == 'Not OK' ? _subStatus : null,
      'observation': _observationController.text.trim(),
      'remarks': '',
      'root_cause': _selectedRootCause,
      'photos': _photos,
      'is_corrected': _isCorrected,
      if (widget.turbineId != null) 'turbine_id': widget.turbineId,
      'timestamp': DateTime.now().toIso8601String(),
    };

    if (_isCorrected) {
      dataToSave['closure_remark'] = _closureRemarkController.text.trim();
      if (_closurePhotoPath != null) {
        if (_closurePhotoPath!.startsWith('http')) {
          dataToSave['closure_photos'] = <String>[_closurePhotoPath!];
        } else {
          dataToSave['closure_photo_local_path'] = _closurePhotoPath;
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
                                                'Corrected',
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

                  // Card 3: Photos (Compact inline row matching AuditTaskScreen)
                  _buildElectricCard(
                    sectionTitle: 'Photos',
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
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Photos',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey[700],
                              ),
                            ),
                            if (_status == 'Not OK')
                              const Text(' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                ..._photos.map((path) => Padding(
                                      padding: const EdgeInsets.only(right: 10.0, top: 4.0, bottom: 2.0),
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          GestureDetector(
                                            onTap: () => _showFullImage(path),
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
                                    )),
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
                      ],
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
                                    onTap: () => _observationController.clear(),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text(
                                        'Clear',
                                        style: TextStyle(fontSize: 11, color: Colors.red.shade600, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ),
                                if (_observationFocusNode.hasFocus) ...[
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => _observationFocusNode.unfocus(),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00897B).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'Done',
                                        style: TextStyle(fontSize: 11, color: Color(0xFF00897B), fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Card 5: Root Cause Dropdown (If available)
                  if (_rootCauses.isNotEmpty) ...[
                    _buildElectricCard(
                      sectionTitle: 'Root Cause',
                      child: DropdownButtonFormField<String>(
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
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('None / Select later'),
                          ),
                          ..._rootCauses.map((rc) => DropdownMenuItem<String>(
                                value: rc,
                                child: Text(rc, style: const TextStyle(fontSize: 13, fontFamily: 'Outfit')),
                              )),
                        ],
                        onChanged: (val) => setState(() => _selectedRootCause = val),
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
                              if (_isCorrected) ...[
                                Text(
                                  'Remark: ${_closureRemarkController.text.isNotEmpty ? _closureRemarkController.text : "-"}',
                                  style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                                ),
                                if (_closurePhotoPath != null) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: () => _showFullImage(_closurePhotoPath!),
                                    icon: const Icon(Icons.image, size: 18),
                                    label: const Text('View Proof'),
                                  ),
                                ],
                                const SizedBox(height: 10),
                              ],
                              ElevatedButton(
                                onPressed: () {
                                  setState(() {
                                    _pickedClosureImage = null;
                                    _isClosureFormOpen = true;
                                  });
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _isCorrected ? Colors.grey[200] : const Color(0xFF00897B),
                                  foregroundColor: _isCorrected ? Colors.black : Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: Text(
                                  _isCorrected ? 'Edit Closure' : 'Add Closure',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ] else ...[
                              TextField(
                                controller: _closureRemarkController,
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
                                onTap: _isSavingClosure
                                    ? null
                                    : () async {
                                        final source = await _selectPhotoSource(context);
                                        if (source == null) return;
                                        final picker = ImagePicker();
                                        final image = await picker.pickImage(source: source);
                                        if (image != null && mounted) {
                                          setState(() {
                                            _pickedClosureImage = image;
                                            _closurePhotoPath = null;
                                          });
                                        }
                                      },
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
                                      child: _pickedClosureImage != null
                                          ? (kIsWeb || _pickedClosureImage!.path.startsWith('http')
                                              ? Image.network(_pickedClosureImage!.path, fit: BoxFit.cover, width: double.infinity, height: 88)
                                              : Image.file(File(_pickedClosureImage!.path), fit: BoxFit.cover, width: double.infinity, height: 88))
                                          : _closurePhotoPath != null
                                              ? (kIsWeb || _closurePhotoPath!.startsWith('http')
                                                  ? Image.network(_closurePhotoPath!, fit: BoxFit.cover, width: double.infinity, height: 88)
                                                  : Image.file(File(_closurePhotoPath!), fit: BoxFit.cover, width: double.infinity, height: 88))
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
                                                    Text(
                                                      'Camera or Gallery',
                                                      style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                                                    ),
                                                  ],
                                                ),
                                    ),
                                    if (_pickedClosureImage != null || _closurePhotoPath != null)
                                      Positioned(
                                        top: 6,
                                        right: 6,
                                        child: GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              _pickedClosureImage = null;
                                              _closurePhotoPath = null;
                                            });
                                          },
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
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(
                                    onPressed: _isSavingClosure
                                        ? null
                                        : () => setState(() {
                                              _isClosureFormOpen = false;
                                            }),
                                    child: const Text('Cancel'),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: _isSavingClosure ? null : _saveInlineClosure,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF00897B),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    child: _isSavingClosure
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                          )
                                        : const Text('Save Closure', style: TextStyle(fontWeight: FontWeight.w600)),
                                  ),
                                ],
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
        padding: const EdgeInsets.all(16.0),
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
