import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/app_settings_provider.dart';
import '../services/audit_manager.dart';
import '../services/photo_capture_service.dart';
import '../utils/canonical_schema.dart';
import '../utils/task_model_filter.dart';
import '../widgets/photo_viewer_dialog.dart';

/// Snappy page scroll physics that settles quickly with ZERO pendulum bounce.
/// - Normal swipe: precisely 1 page switch.
/// - Fast flick (>2800 px/s): 2 pages switch.
/// - Ultra-fast fling (>5000 px/s): 3 pages switch.
class FastPageScrollPhysics extends PageScrollPhysics {
  const FastPageScrollPhysics({super.parent});

  @override
  FastPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return FastPageScrollPhysics(parent: buildParent(ancestor));
  }

  // Critically overdamped spring: damping ratio = 23 / (2 * sqrt(0.5 * 220)) = 1.096 (>= 1.0)
  // This physically guarantees ZERO overshoot, ZERO oscillation, and ZERO pendulum bounce.
  @override
  SpringDescription get spring => const SpringDescription(
    mass: 0.5,
    stiffness: 220.0,
    damping: 23.0,
  );

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    // If out of range (overscroll at edge), let parent handle bounce
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }

    final double pageWidth = position.viewportDimension;
    if (pageWidth <= 0) return super.createBallisticSimulation(position, velocity);

    final Tolerance tolerance = toleranceFor(position);
    final double currentPage = position.pixels / pageWidth;
    final double absVelocity = velocity.abs();

    double targetPage;

    if (absVelocity < tolerance.velocity || absVelocity < 200.0) {
      // Very slow / drag release: snap to nearest page (>50% goes to next, <50% snaps back)
      targetPage = currentPage.roundToDouble();
    } else {
      // Swipe with velocity:
      // Normal swipe -> exactly 1 page
      // Fast swipe (> 2800 px/s) -> 2 pages
      // Ultra-fast swipe (> 5000 px/s) -> 3 pages
      int pageDelta = 1;
      if (absVelocity > 5000.0) {
        pageDelta = 3;
      } else if (absVelocity > 2800.0) {
        pageDelta = 2;
      } else {
        pageDelta = 1;
      }

      if (velocity > 0) {
        // Forward swipe
        targetPage = (currentPage.floor() + pageDelta).toDouble();
      } else {
        // Backward swipe
        targetPage = (currentPage.ceil() - pageDelta).toDouble();
      }
    }

    // Clamp within valid min and max page indices
    final double minPage = (position.minScrollExtent / pageWidth).roundToDouble();
    final double maxPage = (position.maxScrollExtent / pageWidth).roundToDouble();
    targetPage = targetPage.clamp(minPage, maxPage);

    final double targetPixels = targetPage * pageWidth;

    if ((targetPixels - position.pixels).abs() < 0.5) {
      return null;
    }

    return ScrollSpringSimulation(
      spring,
      position.pixels,
      targetPixels,
      velocity,
      tolerance: tolerance,
    );
  }
}

class _DiagonalLineTexturePainter extends CustomPainter {
  final Color color;
  _DiagonalLineTexturePainter(this.color);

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
  bool shouldRepaint(covariant _DiagonalLineTexturePainter old) => old.color != color;
}

class AuditTaskScreen extends StatefulWidget {
  final String subCategoryName;
  final DocumentReference subCategoryRef;
  final String mainCategoryName;
  final DocumentReference mainCategoryRef;
  final String? initialTaskId;
  final String? turbineId;
  final String? draftId;
  final DocumentReference? turbineModelRef;

  const AuditTaskScreen({
    required this.subCategoryName, required this.subCategoryRef, required this.mainCategoryName, required this.mainCategoryRef, super.key,
    this.initialTaskId,
    this.turbineId,
    this.draftId,
    this.turbineModelRef,
  });

  @override
  State<AuditTaskScreen> createState() => _AuditTaskScreenState();
}

class _AuditTaskScreenState extends State<AuditTaskScreen> {
  final PageController _pageController = PageController();
  final ValueNotifier<bool> _isPageScrolling = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isTextEditing = ValueNotifier<bool>(false);
  int _currentPage = 0;
  int _totalDocs = 0;
  bool _hasJumpedToInitialTask = false;

  // Store answers by task ID
  // Structure: { 'taskId': { 'status': 'OK'/'Not OK', 'observation': '...', 'remarks': '...', 'photos': ['path1', 'path2'] } }
  final Map<String, Map<String, dynamic>> auditData = {};

  // Cache for reference names: { 'referenceId': 'Reference Name' }
  final Map<String, String> _referenceNames = {};
  
  // Master data for Task 7 / NC categorization
  List<Map<String, dynamic>> _rootCauses = [];
  List<Map<String, String>> _ncCategories = [];

  @override
  void initState() {
    super.initState();
    _loadSavedData();
    _loadCachedReferences();
    _fetchReferences();
    _fetchRootCauses();
    _fetchNcCategories();
  }

  Future<void> _loadCachedReferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString('cached_reference_names_map');
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map && mounted) {
          setState(() {
            decoded.forEach((key, value) {
              _referenceNames[key.toString()] = value.toString();
            });
          });
          _propagateResolvedReferences();
        }
      }
    } catch (e) {
      debugPrint('Error loading cached references: $e');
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
                  parsed.add({
                    'id': '',
                    'label': label,
                    'is_material': false,
                  });
                }
              }
            }
          } else if (data['values'] is List) {
            for (final raw in (data['values'] as List)) {
              final label = (raw ?? '').toString().trim();
              if (label.isNotEmpty) {
                parsed.add({
                  'id': '',
                  'label': label,
                  'is_material': false,
                });
              }
            }
          }
          if (parsed.isNotEmpty) {
            setState(() {
              _rootCauses = parsed;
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
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching NC categories: $e');
    }
  }

  Future<void> _fetchReferences() async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection('references').get();
      if (mounted) {
        setState(() {
          for (var doc in snapshot.docs) {
            final data = doc.data();
            _referenceNames[doc.id] = data['name']?.toString() ?? 'Unknown Reference';
          }
        });

        // Persist to local cache for offline/weak network resilience
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('cached_reference_names_map', jsonEncode(_referenceNames));
        } catch (_) {}

        // Retroactively heal/update any answers in current audit that were missing reference_name
        _propagateResolvedReferences();
      }
    } catch (e) {
      debugPrint('Error fetching references: $e');
    }
  }

  void _propagateResolvedReferences() {
    if (_referenceNames.isEmpty || _tasks.isEmpty) return;
    for (final taskDoc in _tasks) {
      final taskId = taskDoc.id;
      // CRITICAL GUARD: Only propagate references for tasks the user has actually answered!
      // Never create empty dummy answers for unanswered tasks.
      if (!auditData.containsKey(taskId)) continue;
      final currentAnswer = auditData[taskId];
      if (currentAnswer == null || currentAnswer['status'] == null) continue;

      final taskData = taskDoc.data() as Map<String, dynamic>;
      final refId = CanonicalSchema.readReferenceId(taskData);
      if (refId.isNotEmpty) {
        final rawRef = taskData['reference_ref'];
        final refPath = rawRef is DocumentReference
            ? rawRef.path
            : (rawRef?.toString().trim().isNotEmpty == true ? rawRef.toString().trim() : 'references/$refId');
        final resolvedName = _referenceNames[refId];
        if (resolvedName != null &&
            resolvedName.isNotEmpty &&
            resolvedName != 'Loading...' &&
            resolvedName != 'N/A') {
          final existing = currentAnswer['reference_name']?.toString() ?? '';
          if (existing.isEmpty || existing == 'Loading...' || existing == 'N/A') {
            _updateAnswer(taskId, 'reference_name', resolvedName, shouldSetState: false);
            _updateAnswer(taskId, 'reference_id', refId, shouldSetState: false);
            _updateAnswer(taskId, 'reference_ref', refPath, shouldSetState: false);
          } else if ((currentAnswer['reference_id'] ?? '').toString().trim().isEmpty) {
            _updateAnswer(taskId, 'reference_id', refId, shouldSetState: false);
          }
        }
      }
    }
  }

  Future<void> _loadSavedData() async {
    // initialize with correct draftId to ensure we load the right file
    await AuditManager.instance.init(draftId: widget.draftId);
    if (!mounted) return;
    setState(() {
      AuditManager.instance.getAllAnswers().forEach((key, value) {
        if (value is Map) {
          final map = Map<String, dynamic>.from(value);
          if (CanonicalSchema.isClosedDuringAudit(map) && map['status'] != 'Not OK') {
            map['status'] = 'Not OK';
            AuditManager.instance.saveAnswer(key, map);
          }
          auditData[key] = map;
        }
      });
    });
  }

  @override
  void dispose() {
    AuditManager.instance.flush();
    _pageController.dispose();
    _isPageScrolling.dispose();
    _isTextEditing.dispose();
    super.dispose();
  }

  void _updateAnswer(String taskId, String key, dynamic value, {bool shouldSetState = true}) {
    const removableWhenNull = <String>{
      'closure_photo_local_path',
      'closure_status',
      'closure_workflow_stage',
      'severity',
      'sub_status',
      'root_cause',
      'root_cause_id',
      'nc_category',
      'nc_category_id',
    };
    void applyMutation() {
      if (!auditData.containsKey(taskId)) {
        auditData[taskId] = {};
      }
      if (value == null && removableWhenNull.contains(key)) {
        auditData[taskId]!.remove(key);
      } else if (key == 'closure_photo_local_path' && value.toString().isEmpty) {
        auditData[taskId]!.remove(key);
      } else {
        auditData[taskId]![key] = value;
      }
    }

    if (shouldSetState) {
      setState(applyMutation);
    } else {
      applyMutation();
    }

    // Save to local storage immediately
    AuditManager.instance.saveAnswer(taskId, auditData[taskId]!);
  }

  // Helper to ensure category details are present
  void _ensureCategoryDetails(String taskId) {
    if (auditData[taskId] == null) return;
    
    var changed = false;
    if (auditData[taskId]!['task_id'] != taskId) {
      auditData[taskId]!['task_id'] = taskId;
      changed = true;
    }
    if (auditData[taskId]!['main_category_id'] != widget.mainCategoryRef.id) {
      auditData[taskId]!['main_category_id'] = widget.mainCategoryRef.id;
      changed = true;
    }
    if (auditData[taskId]!['main_category_name'] != widget.mainCategoryName) {
      auditData[taskId]!['main_category_name'] = widget.mainCategoryName;
      changed = true;
    }
    if (auditData[taskId]!['sub_category_id'] != widget.subCategoryRef.id) {
      auditData[taskId]!['sub_category_id'] = widget.subCategoryRef.id;
      changed = true;
    }
    if (auditData[taskId]!['sub_category_name'] != widget.subCategoryName) {
      auditData[taskId]!['sub_category_name'] = widget.subCategoryName;
      changed = true;
    }
    if (widget.turbineId != null && auditData[taskId]!['turbine_id'] != widget.turbineId) {
      auditData[taskId]!['turbine_id'] = widget.turbineId!;
      changed = true;
    }
    
    if (changed) {
      // Background save already handled by _updateAnswer if it was called,
      // but if we changed things directly in auditData, we should trigger a save.
      AuditManager.instance.saveAnswer(taskId, auditData[taskId]!);
    }
  }

  Future<void> _capturePhoto(String taskId) async {
    try {
      final finalPath = await PhotoCaptureService.captureOrPickPhoto(
        context,
        filePrefix: taskId,
      );

      if (finalPath != null && mounted) {
        if (!auditData.containsKey(taskId)) {
          auditData[taskId] = {};
        }
        final currentPhotos = List<String>.from((auditData[taskId]!['photos'] as List<dynamic>?) ?? [])
          ..add(finalPath);
        _updateAnswer(taskId, 'photos', currentPhotos);
      }
    } catch (e) {
      debugPrint('❌ Error in _capturePhoto: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to attach photo: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _removePhoto(String taskId, String photoPath) async {
    if (!auditData.containsKey(taskId)) return;
    final currentPhotos = List<String>.from((auditData[taskId]!['photos'] as List<dynamic>?) ?? [])..remove(photoPath);
    _updateAnswer(taskId, 'photos', currentPhotos);

    if (!kIsWeb) {
      try {
        final file = File(photoPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('Error deleting photo file: $e');
      }
    }
  }

  List<QueryDocumentSnapshot> _tasks = [];

  bool _validateTask() {
    if (_tasks.isEmpty) return true;
    
    final appSettings = Provider.of<AppSettingsProvider>(context, listen: false);
    final currentTaskId = _tasks[_currentPage].id;
    final currentData = auditData[currentTaskId];
    
    final status = currentData?['status'];
    final observation = currentData?['observation'] as String?;
    
    // Check Mandatory Observation (regardless of status)
    if (appSettings.mandatoryObservationText && (observation == null || observation.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Observation is mandatory'), backgroundColor: Colors.red),
      );
      return false;
    }

    if (status == 'Not OK') {
      final photos = currentData?['photos'] as List<dynamic>?;
      if (photos == null || photos.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please attach a photo for "Not OK" status'),
            backgroundColor: Colors.red,
          ),
        );
        return false;
      }

      if (CanonicalSchema.readSeverity(currentData ?? const <String, dynamic>{}).isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please select a severity level (Aobs, MCF, CF)'),
            backgroundColor: Colors.red,
          ),
        );
        return false;
      }

      // Strict Navigation Check
      if (appSettings.restrictNavWithoutDetails) {
        if (observation == null || observation.trim().isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Observation is required for "Not OK" status'),
              backgroundColor: Colors.red,
            ),
          );
          return false;
        }
      }
    }
    return true;
  }

  void _nextPage() {
    if (_isPageScrolling.value) return;
    if (!_validateTask()) return;

    if (_currentPage < _totalDocs - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
      );
    } else {
      AuditManager.instance.flush();
      Navigator.of(context).pop();
    }
  }

  void _saveAndReturn() {
    if (!_validateTask()) return;

    AuditManager.instance.flush();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Progress Saved'),
        duration: Duration(seconds: 1),
        backgroundColor: Colors.green,
      ),
    );
    Navigator.of(context).pop();
  }

  void _previousPage() {
    if (_isPageScrolling.value) return;
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA), // Soft grey-blue background
        body: Column(
        children: [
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
                        widget.subCategoryName,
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
          
          // Content
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('tasks')
                  .where('sub_categories_ref', isEqualTo: widget.subCategoryRef)
                  .orderBy('sort_order', descending: false)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final modelId = widget.turbineModelRef?.id ?? '';
                final tasks = modelId.isEmpty
                    ? snapshot.data!.docs
                    : snapshot.data!.docs.where((doc) {
                        final data = doc.data() as Map<String, dynamic>;
                        return isTaskApplicableToModel(data, modelId);
                      }).toList();
                _totalDocs = tasks.length;
                
                // Update local tasks list for validation
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    if (_tasks.length != tasks.length) {
                      setState(() {
                        _tasks = tasks;
                      });
                    }
                    
                    // Handle deep linking to specific task (only once on initial load)
                    if (widget.initialTaskId != null && !_hasJumpedToInitialTask && _pageController.hasClients) {
                      final index = tasks.indexWhere((doc) => doc.id == widget.initialTaskId);
                      if (index != -1) {
                        _hasJumpedToInitialTask = true;
                        _currentPage = index;
                        _pageController.jumpToPage(index);
                      }
                    }
                  }
                });

                if (tasks.isEmpty) {
                  return const Center(child: Text('No tasks found for this category.'));
                }

                return NotificationListener<ScrollNotification>(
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
                          setState(() {
                            _currentPage = index;
                          });
                        },
                        itemCount: tasks.length,
                        itemBuilder: (context, index) {
                          final taskDoc = tasks[index];
                          final taskData = taskDoc.data() as Map<String, dynamic>;
                          final taskId = taskDoc.id;

                          // Resolve Reference Name safely without ever falling back to placeholder strings
                          final refId = CanonicalSchema.readReferenceId(taskData);

                          var referenceName = '';
                          if (refId.isNotEmpty && _referenceNames.containsKey(refId)) {
                            referenceName = _referenceNames[refId]!;
                          } else {
                            final nativeRef = taskData['referenceoftask']?.toString().trim() ?? '';
                            if (nativeRef.isNotEmpty && nativeRef != 'N/A' && nativeRef != 'Loading...') {
                              referenceName = nativeRef;
                            } else {
                              referenceName = '';
                            }
                          }

                          return TaskPageItem(
                            key: ValueKey(taskId),
                            taskId: taskId,
                            taskData: taskData,
                            referenceName: referenceName.isNotEmpty ? referenceName : 'N/A', // This is already prioritized in the parent via _referenceNames
                            rootCauses: _rootCauses,
                            ncCategories: _ncCategories,
                            initialAnswer: auditData[taskId] ?? {},
                            onAnswerChanged: (key, value, {bool shouldSetState = true}) {
                              _updateAnswer(taskId, key, value, shouldSetState: shouldSetState);
                              // Ensure category details and reference name are saved
                              _ensureCategoryDetails(taskId);
                              if (referenceName.isNotEmpty &&
                                  referenceName != 'Loading...' &&
                                  referenceName != 'N/A') {
                                if (auditData[taskId]?['reference_name'] != referenceName) {
                                  _updateAnswer(taskId, 'reference_name', referenceName, shouldSetState: false);
                                }
                              }
                              if (refId.isNotEmpty && auditData[taskId]?['reference_id'] != refId) {
                                _updateAnswer(taskId, 'reference_id', refId, shouldSetState: false);
                                final refDoc = taskData['reference_ref'];
                                final refPath = (refDoc is DocumentReference)
                                    ? refDoc.path
                                    : (refDoc?.toString().trim().isNotEmpty == true
                                        ? refDoc.toString().trim()
                                        : 'references/$refId');
                                _updateAnswer(taskId, 'reference_ref', refPath, shouldSetState: false);
                              }
                            },
                            onCapturePhoto: () => _capturePhoto(taskId),
                            onRemovePhoto: (path) => _removePhoto(taskId, path),
                            turbineModelRef: widget.mainCategoryRef, // Using mainCategoryRef as turbineModelRef based on context in AuditTaskScreen
                            draftId: widget.draftId,
                            isPageScrolling: _isPageScrolling,
                            isTextEditing: _isTextEditing,
                          );
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).brightness == Brightness.dark 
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
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
            child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (_currentPage > 0)
              TextButton.icon(
                onPressed: _previousPage,
                icon: const Icon(Icons.arrow_back, color: Colors.grey),
                label: const Text('Previous', style: TextStyle(color: Colors.grey)),
              )
            else
              const SizedBox(width: 80),

            // Checkpoint Counter (e.g. 01/10)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1A237E).withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF1A237E).withValues(alpha: 0.15),
                ),
              ),
              child: Text(
                '${_totalDocs > 0 ? (_currentPage + 1).toString().padLeft(2, '0') : '00'}/${_totalDocs.toString().padLeft(2, '0')}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1A237E),
                  fontFamily: 'Outfit',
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
                onPressed: _currentPage == _totalDocs - 1 ? _saveAndReturn : _nextPage,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                ),
                child: Text(
                  _currentPage == _totalDocs - 1 ? 'Save & Return' : 'Next',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ],
            ),
          ),
        ),
      ),
    ),
  );
}
}

class TaskPageItem extends StatefulWidget {
  final String taskId;
  final Map<String, dynamic> taskData;
  final String referenceName;
  final List<Map<String, dynamic>> rootCauses;
  final List<Map<String, String>> ncCategories;
  final Map<String, dynamic> initialAnswer;
  final void Function(String key, dynamic value, {bool shouldSetState}) onAnswerChanged;
  final VoidCallback onCapturePhoto;
  final void Function(String photoPath) onRemovePhoto;
  final DocumentReference turbineModelRef;
  final String? draftId;
  final ValueListenable<bool>? isPageScrolling;
  final ValueNotifier<bool>? isTextEditing;

  const TaskPageItem({
    required this.taskId,
    required this.taskData,
    required this.referenceName,
    required this.rootCauses,
    required this.initialAnswer,
    required this.onAnswerChanged,
    required this.onCapturePhoto,
    required this.onRemovePhoto,
    required this.turbineModelRef,
    this.ncCategories = const <Map<String, String>>[],
    this.draftId,
    this.isPageScrolling,
    this.isTextEditing,
    super.key,
  });

  @override
  State<TaskPageItem> createState() => _TaskPageItemState();
}

class _TaskPageItemState extends State<TaskPageItem> with AutomaticKeepAliveClientMixin {
  late TextEditingController _observationController;
  late TextEditingController _remarksController;
  late FocusNode _observationFocusNode;

  // Inline Closure During Audit state
  bool _isClosureFormOpen = false;
  late TextEditingController _closureRemarkController;
  late FocusNode _closureRemarkFocusNode;
  String? _closurePhotoPath;
  String? _closureRootCause;
  String? _closureRootCauseId;
  String? _selectedNcCategory;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _observationController = TextEditingController(text: widget.initialAnswer['observation'] as String?);
    _remarksController = TextEditingController(text: widget.initialAnswer['remarks'] as String?);
    _observationFocusNode = FocusNode()
      ..addListener(() {
        widget.isTextEditing?.value = _observationFocusNode.hasFocus || _closureRemarkFocusNode.hasFocus;
        if (mounted) setState(() {});
      });

    _closureRemarkController = TextEditingController(
      text: CanonicalSchema.readClosureRemark(widget.initialAnswer),
    );
    _closureRemarkFocusNode = FocusNode()
      ..addListener(() {
        widget.isTextEditing?.value = _observationFocusNode.hasFocus || _closureRemarkFocusNode.hasFocus;
        if (mounted) setState(() {});
      });

    final existingClosurePhotos = CanonicalSchema.readClosurePhotos(widget.initialAnswer);
    final localClosurePhoto = widget.initialAnswer['closure_photo_local_path']?.toString();
    _closurePhotoPath = (localClosurePhoto != null && localClosurePhoto.isNotEmpty)
        ? localClosurePhoto
        : (existingClosurePhotos.isNotEmpty ? existingClosurePhotos.first : null);
    _resolveInitialDropdownValues();

    _isClosureFormOpen = CanonicalSchema.isClosedDuringAudit(widget.initialAnswer) ||
        _closureRemarkController.text.trim().isNotEmpty ||
        (_closurePhotoPath != null && _closurePhotoPath!.isNotEmpty);

    // Ensure static data (question title) is saved
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialAnswer['question'] == null) {
        widget.onAnswerChanged('question', widget.taskData['title'] ?? 'Unknown Question');
      }
      // Ensure reference name is saved if missing
      if (widget.initialAnswer['reference_name'] == null) {
        widget.onAnswerChanged('reference_name', widget.referenceName);
      }
    });
  }

  void _resolveInitialDropdownValues() {
    final rcId = CanonicalSchema.readRootCauseId(widget.initialAnswer);
    final rcLabel = CanonicalSchema.readRootCause(widget.initialAnswer);
    _closureRootCauseId = rcId.isNotEmpty ? rcId : null;
    if (rcId.isNotEmpty && widget.rootCauses.isNotEmpty) {
      final match = widget.rootCauses.cast<Map<String, dynamic>?>().firstWhere(
        (opt) => opt != null && opt['id']?.toString() == rcId,
        orElse: () => null,
      );
      _closureRootCause = match?['label']?.toString() ?? (rcLabel.isNotEmpty ? rcLabel : null);
    } else {
      _closureRootCause = rcLabel.isNotEmpty ? rcLabel : null;
    }

    final ncId = CanonicalSchema.readNcCategoryId(widget.initialAnswer);
    final ncLabel = CanonicalSchema.readNcCategory(widget.initialAnswer);
    if (ncId.isNotEmpty && widget.ncCategories.isNotEmpty) {
      final match = widget.ncCategories.cast<Map<String, String>?>().firstWhere(
        (opt) => opt != null && opt['id'] == ncId,
        orElse: () => null,
      );
      _selectedNcCategory = match?['label'] ?? (ncLabel.isNotEmpty ? ncLabel : null);
    } else {
      _selectedNcCategory = ncLabel.isNotEmpty ? ncLabel : null;
    }
  }

  @override
  void didUpdateWidget(covariant TaskPageItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootCauses != widget.rootCauses ||
        oldWidget.ncCategories != widget.ncCategories) {
      _resolveInitialDropdownValues();
    }
  }

  @override
  void dispose() {
    if (_observationFocusNode.hasFocus || _closureRemarkFocusNode.hasFocus) {
      widget.isTextEditing?.value = false;
    }
    _observationFocusNode.dispose();
    _closureRemarkFocusNode.dispose();
    _observationController.dispose();
    _remarksController.dispose();
    _closureRemarkController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndRemovePhoto(BuildContext context, String path) async {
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
      widget.onRemovePhoto(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    
    final status = widget.initialAnswer['status'];
    final isClosedDuringAudit = CanonicalSchema.isClosedDuringAudit(widget.initialAnswer);
    final rawSeverity = CanonicalSchema.readSeverity(widget.initialAnswer);
    final currentSeverity = rawSeverity.isNotEmpty
        ? CanonicalSchema.normalizeSeverityCode(rawSeverity, fallback: rawSeverity)
        : '';
    final photos = List<String>.from((widget.initialAnswer['photos'] as List<dynamic>?) ?? []);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Card A: Question Details
          _buildElectricCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Html(
                  data: (widget.taskData['title_html']?.toString().isNotEmpty == true)
                      ? widget.taskData['title_html'] as String?
                      : (widget.taskData['title'] as String? ?? 'No Title'),
                  style: {
                    'body': Style(
                      fontSize: FontSize(14.0),
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                      fontFamily: 'Outfit',
                      margin: Margins.zero,
                      padding: HtmlPaddings.zero,
                    ),
                  },
                ),
                const SizedBox(height: 8),
                ..._buildQuestionDetailsBody(context),
              ],
            ),
          ),
          const SizedBox(height: 10),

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
                          isSelected: status == 'OK',
                          color: const Color(0xFF388E3C), // Sharp vibrant green
                          icon: Icons.check_circle_outline,
                          onTap: () {
                            if (isClosedDuringAudit) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('This task has a Closure During Audit and remains "Not OK".'),
                                  duration: Duration(seconds: 2),
                                  backgroundColor: Colors.orange,
                                ),
                              );
                              return;
                            }
                            widget.onAnswerChanged('status', 'OK', shouldSetState: false);
                            widget.onAnswerChanged('severity', null, shouldSetState: false);
                            widget.onAnswerChanged('sub_status', null);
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
                                isSelected: status == 'Not OK',
                                color: const Color(0xFFD32F2F), // Sharp vibrant red
                                icon: Icons.cancel_outlined,
                                onTap: () => widget.onAnswerChanged('status', 'Not OK'),
                              ),
                            ),
                            if (isClosedDuringAudit)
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
                          isSelected: status == 'NA',
                          color: Colors.grey.shade600, // Sleek grey
                          icon: Icons.do_not_disturb_alt,
                          onTap: () {
                            if (isClosedDuringAudit) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('This task has a Closure During Audit and remains "Not OK".'),
                                  duration: Duration(seconds: 2),
                                  backgroundColor: Colors.orange,
                                ),
                              );
                              return;
                            }
                            widget.onAnswerChanged('status', 'NA', shouldSetState: false);
                            widget.onAnswerChanged('severity', null, shouldSetState: false);
                            widget.onAnswerChanged('sub_status', null);
                          },
                        ),
                      ),
                    ],
                  ),
                  if (status == 'Not OK') ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatusButton(
                            label: 'Aobs',
                            isSelected: currentSeverity == 'Aobs',
                            color: const Color(0xFF111827),
                            icon: Icons.warning_amber_rounded,
                            onTap: () {
                              widget.onAnswerChanged('severity', 'Aobs', shouldSetState: false);
                              widget.onAnswerChanged('sub_status', 'Aobs');
                            },
                            compact: true,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatusButton(
                            label: 'MCF',
                            isSelected: currentSeverity == 'MCF',
                            color: const Color(0xFF1565C0),
                            icon: Icons.info_outline,
                            onTap: () {
                              widget.onAnswerChanged('severity', 'MCF', shouldSetState: false);
                              widget.onAnswerChanged('sub_status', 'MCF');
                            },
                            compact: true,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildStatusButton(
                            label: 'CF',
                            isSelected: currentSeverity == 'CF',
                            color: const Color(0xFFD32F2F),
                            icon: Icons.error_outline,
                            onTap: () {
                              widget.onAnswerChanged('severity', 'CF', shouldSetState: false);
                              widget.onAnswerChanged('sub_status', 'CF');
                            },
                            compact: true,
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

          // Card C: Photos (compact inline row without duplicate inner label)
          _buildElectricCard(
            sectionTitle: 'Photos',
            trailingHeader: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                '${photos.length} Attached',
                style: TextStyle(fontSize: 9.5, color: Colors.grey[700], fontWeight: FontWeight.bold),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...photos.asMap().entries.map((entry) {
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
                              photos: photos,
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
                              onTap: () => _confirmAndRemovePhoto(context, path),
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
                  if (photos.length < 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 4.0, bottom: 2.0),
                      child: GestureDetector(
                        onTap: widget.onCapturePhoto,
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

          // Card D: Notes
          _buildElectricCard(
            sectionTitle: 'Notes',
            child: _buildModernTextField(
              controller: _observationController,
              focusNode: _observationFocusNode,
              label: 'Observation',
              isMandatory: Provider.of<AppSettingsProvider>(context).mandatoryObservationText ||
                  (Provider.of<AppSettingsProvider>(context).restrictNavWithoutDetails &&
                      widget.initialAnswer['status'] == 'Not OK'),
              onChanged: (val) => widget.onAnswerChanged('observation', val, shouldSetState: false),
            ),
          ),
          const SizedBox(height: 10),

          // Optional NC Category Card (when Not OK & config loaded)
          if (status == 'Not OK' && widget.ncCategories.isNotEmpty) ...[
            _buildElectricCard(
              sectionTitle: 'NC Category',
              child: _buildNcCategoryDropdown(),
            ),
            const SizedBox(height: 10),
          ],

          // Closure During Audit Card (Inline form on same page)
          if (status == 'Not OK' || isClosedDuringAudit) ...[
            _buildElectricCard(
              sectionTitle: 'Closure During Audit',
              tagColor: isClosedDuringAudit ? Colors.green[700] : Colors.orange[800],
              trailingHeader: isClosedDuringAudit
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
              child: _buildInlineClosureCardBody(),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  List<Widget> _buildQuestionDetailsBody(BuildContext context) {
    final okayValues = widget.taskData['okay_values']?.toString().trim() ?? '';
    final notOkayValues = widget.taskData['not_okay_values']?.toString().trim() ?? '';
    final hasStructuredValues = okayValues.isNotEmpty || notOkayValues.isNotEmpty;

    final rawSeverity = widget.taskData['default_severity'];
    var aobs = '';
    var mcf = '';
    var cf = '';
    if (rawSeverity is Map) {
      aobs = rawSeverity['aobs']?.toString().trim() ?? '';
      mcf = rawSeverity['mcf']?.toString().trim() ?? '';
      cf = rawSeverity['cf']?.toString().trim() ?? '';
    }
    final hasDefaultSeverity = aobs.isNotEmpty || mcf.isNotEmpty || cf.isNotEmpty;

    final widgets = <Widget>[];

    if (hasStructuredValues) {
      if (okayValues.isNotEmpty) {
        widgets.add(_buildValueSection(
          context: context,
          label: 'Okay Values',
          value: okayValues,
          accentColor: const Color(0xFF2E7D32),
        ));
      }
      if (okayValues.isNotEmpty && notOkayValues.isNotEmpty) {
        widgets.add(const SizedBox(height: 8));
      }
      if (notOkayValues.isNotEmpty) {
        widgets.add(_buildValueSection(
          context: context,
          label: 'Not Okay Values',
          value: notOkayValues,
          accentColor: const Color(0xFFC62828),
        ));
      }
    } else {
      widgets.add(
        Html(
          data: (widget.taskData['description_html']?.toString().isNotEmpty == true)
              ? widget.taskData['description_html'] as String?
              : (widget.taskData['description'] as String? ?? ''),
          style: {
            'body': Style(
              fontSize: FontSize(13.0),
              color: Colors.grey.shade700,
              fontFamily: 'Outfit',
              margin: Margins.zero,
              padding: HtmlPaddings.zero,
              lineHeight: const LineHeight(1.5),
            ),
          },
        ),
      );
    }

    if (hasDefaultSeverity) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final mutedColor = isDark ? Colors.grey.shade400 : Colors.grey.shade600;
      final aobsColor = isDark ? Colors.white : const Color(0xFF000000);
      const mcfColor = Color(0xFF1565C0);
      const cfColor = Color(0xFFD32F2F);

      final severitySpans = <InlineSpan>[
        TextSpan(
          text: 'Default Severity: ',
          style: TextStyle(color: mutedColor, fontWeight: FontWeight.w500),
        ),
      ];
      final items = <(String, String, Color)>[
        if (aobs.isNotEmpty) ('Aobs: $aobs', aobs, aobsColor),
        if (mcf.isNotEmpty) ('MCF: $mcf', mcf, mcfColor),
        if (cf.isNotEmpty) ('CF: $cf', cf, cfColor),
      ];
      for (var i = 0; i < items.length; i++) {
        if (i > 0) {
          severitySpans.add(TextSpan(text: '  •  ', style: TextStyle(color: mutedColor)));
        }
        severitySpans.add(
          TextSpan(
            text: items[i].$1,
            style: TextStyle(color: items[i].$3, fontWeight: FontWeight.w700),
          ),
        );
      }

      widgets
        ..add(const SizedBox(height: 8))
        ..add(
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.2),
                ),
              ),
              child: Text.rich(
                TextSpan(
                  style: const TextStyle(fontSize: 10.0),
                  children: severitySpans,
                ),
                textAlign: TextAlign.right,
              ),
            ),
          ),
        );
    }

    return widgets;
  }

  Widget _buildValueSection({
    required BuildContext context,
    required String label,
    required String value,
    required Color accentColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: accentColor.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              color: accentColor,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 8.5,
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.85),
              height: 1.35,
            ),
          ),
        ],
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

  Widget _buildModernTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required void Function(String) onChanged,
    bool isMandatory = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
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
                Text(label),
                if (isMandatory)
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
            filled: true,
            fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.8),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final len = value.text.length;
            return Row(
              children: [
                Text(
                  '$len chars',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500, fontWeight: FontWeight.w500),
                ),
                const Spacer(),
                if (value.text.isNotEmpty)
                  InkWell(
                    onTap: () {
                      controller.clear();
                      onChanged('');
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
    final button = InkWell(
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
            painter: _DiagonalLineTexturePainter(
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

    if (widget.isPageScrolling != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: widget.isPageScrolling!,
        builder: (context, isScrolling, child) {
          return IgnorePointer(
            ignoring: isScrolling,
            child: child,
          );
        },
        child: button,
      );
    }

    return button;
  }

  Widget _buildNcCategoryDropdown() {
    final labels = widget.ncCategories
        .map((c) => c['label'] ?? '')
        .where((l) => l.isNotEmpty)
        .toList();
    if (_selectedNcCategory != null &&
        _selectedNcCategory!.isNotEmpty &&
        !labels.contains(_selectedNcCategory)) {
      labels.add(_selectedNcCategory!);
    }
    return DropdownButtonFormField<String?>(
      initialValue: _selectedNcCategory,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Select NC Category (Optional)',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('None / Select later'),
        ),
        ...labels.map((label) => DropdownMenuItem<String?>(
              value: label,
              child: Text(label),
            )),
      ],
      onChanged: (val) {
        String? matchedId;
        if (val != null) {
          final found = widget.ncCategories.cast<Map<String, String>?>().firstWhere(
            (c) => c != null && c['label'] == val,
            orElse: () => null,
          );
          matchedId = (found?['id']?.isNotEmpty == true) ? found!['id'] : null;
        }
        setState(() {
          _selectedNcCategory = val;
        });
        widget.onAnswerChanged('nc_category', val, shouldSetState: false);
        widget.onAnswerChanged('nc_category_id', matchedId);
      },
    );
  }

  void _syncClosureAutoSave({bool shouldSetState = true}) {
    final remark = _closureRemarkController.text.trim();
    final photoPath = _closurePhotoPath;
    final hasPhoto = photoPath != null && photoPath.isNotEmpty;
    final isComplete = remark.isNotEmpty && hasPhoto;
    final wasCorrected = CanonicalSchema.isClosedDuringAudit(widget.initialAnswer);

    if (hasPhoto && !photoPath.startsWith('http')) {
      widget.onAnswerChanged('closure_photo_local_path', photoPath, shouldSetState: false);
      widget.onAnswerChanged('closure_photos', <String>[photoPath], shouldSetState: false);
    } else if (hasPhoto) {
      widget.onAnswerChanged('closure_photo_local_path', null, shouldSetState: false);
      widget.onAnswerChanged('closure_photos', <String>[photoPath], shouldSetState: false);
    } else {
      widget.onAnswerChanged('closure_photo_local_path', null, shouldSetState: false);
      widget.onAnswerChanged('closure_photos', <String>[], shouldSetState: false);
    }

    widget.onAnswerChanged('closure_remark', remark, shouldSetState: false);
    if (_closureRootCause != null) {
      widget.onAnswerChanged('root_cause', _closureRootCause, shouldSetState: false);
      widget.onAnswerChanged(
        'root_cause_id',
        (_closureRootCauseId != null && _closureRootCauseId!.isNotEmpty)
            ? _closureRootCauseId
            : null,
        shouldSetState: false,
      );
    }
    if (isComplete) {
      widget.onAnswerChanged('status', 'Not OK', shouldSetState: false);
      widget.onAnswerChanged('closed_during_audit', true, shouldSetState: false);
      widget.onAnswerChanged('is_closed', true, shouldSetState: false);
      widget.onAnswerChanged('closure_status', 'Closed', shouldSetState: false);
      widget.onAnswerChanged('closure_workflow_stage', 'closed_approved', shouldSetState: false);
    } else {
      widget.onAnswerChanged('closed_during_audit', false, shouldSetState: false);
      widget.onAnswerChanged('is_closed', false, shouldSetState: false);
      widget.onAnswerChanged('closure_status', null, shouldSetState: false);
      widget.onAnswerChanged('closure_workflow_stage', null, shouldSetState: false);
    }
    widget.onAnswerChanged(
      'is_corrected',
      isComplete,
      shouldSetState: shouldSetState || isComplete != wasCorrected,
    );
  }

  Future<void> _pickClosurePhoto() async {
    final savedPath = await PhotoCaptureService.captureOrPickPhoto(
      context,
      filePrefix: '${widget.taskId}_closure',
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
    _syncClosureAutoSave();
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
    _syncClosureAutoSave();
  }

  Widget _buildInlineClosureCardBody() {
    final remark = _closureRemarkController.text.trim();
    final hasPhoto = _closurePhotoPath != null && _closurePhotoPath!.isNotEmpty;
    final isComplete = remark.isNotEmpty && hasPhoto;

    return AnimatedSize(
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
              focusNode: _closureRemarkFocusNode,
              onChanged: (_) => _syncClosureAutoSave(shouldSetState: false),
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
            if (widget.rootCauses.isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final rcLabels = widget.rootCauses
                      .map((c) => c['label']?.toString() ?? '')
                      .where((l) => l.isNotEmpty)
                      .toList();
                  if (_closureRootCause != null &&
                      _closureRootCause!.isNotEmpty &&
                      !rcLabels.contains(_closureRootCause)) {
                    rcLabels.add(_closureRootCause!);
                  }
                  return DropdownButtonFormField<String?>(
                    initialValue: _closureRootCause,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Root Cause',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('None / Select later'),
                      ),
                      ...rcLabels.map(
                        (cause) => DropdownMenuItem<String?>(
                          value: cause,
                          child: Text(cause),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      String? matchedId;
                      if (val != null) {
                        final found = widget.rootCauses.cast<Map<String, dynamic>?>().firstWhere(
                          (c) => c != null && c['label']?.toString() == val,
                          orElse: () => null,
                        );
                        final idStr = found?['id']?.toString() ?? '';
                        matchedId = idStr.isNotEmpty ? idStr : null;
                      }
                      setState(() {
                        _closureRootCause = val;
                        _closureRootCauseId = matchedId;
                      });
                      if (val == null) {
                        widget.onAnswerChanged('root_cause', null, shouldSetState: false);
                        widget.onAnswerChanged('root_cause_id', null, shouldSetState: false);
                      }
                      _syncClosureAutoSave();
                    },
                  );
                },
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Proof of Correction',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: hasPhoto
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
                    child: hasPhoto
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
                  if (hasPhoto) ...[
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
                final liveComplete = liveRemark.isNotEmpty && hasPhoto;
                final statusText = liveComplete
                    ? 'Auto-saved • Closure marked Closed'
                    : liveRemark.isEmpty && !hasPhoto
                        ? 'Auto-saves as you enter remark & proof photo'
                        : liveRemark.isEmpty
                            ? 'Auto-saved • Enter remark to mark Closed'
                            : 'Auto-saved • Add proof photo to mark Closed';
                return Row(
                  children: [
                    Icon(
                      liveComplete || isComplete ? Icons.check_circle : Icons.sync,
                      size: 13,
                      color: liveComplete || isComplete ? Colors.green[700] : Colors.grey[600],
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: liveComplete || isComplete ? Colors.green[700] : Colors.grey[600],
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
    );
  }
}
