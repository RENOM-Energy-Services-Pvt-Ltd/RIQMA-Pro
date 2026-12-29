import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/audit_manager.dart';
import '../../services/renom_master_data_service.dart';
import '../../utils/canonical_schema.dart';
import '../../widgets/renom_loading_indicator.dart';
import '../../widgets/searchable_dropdown.dart';
import '../audit_main_categories_screen.dart';

class UnplannedAuditScreen extends StatefulWidget {
  final String? assignedState;

  const UnplannedAuditScreen({super.key, this.assignedState});

  @override
  State<UnplannedAuditScreen> createState() => _UnplannedAuditScreenState();
}

class _UnplannedAuditScreenState extends State<UnplannedAuditScreen> {
  // Master Data
  List<Map<String, dynamic>> _allStates = [];
  List<Map<String, dynamic>> _allSites = [];
  List<Map<String, dynamic>> _allModels = [];
  List<Map<String, dynamic>> _allTurbines = [];

  // Filtered Data
  List<Map<String, dynamic>> _visibleSites = [];
  List<Map<String, dynamic>> _visibleModels = [];
  List<Map<String, dynamic>> _visibleTurbines = [];

  // Selections
  String? _selectedStateId;
  String? _selectedSiteId;
  String? _selectedModelId;
  String? _selectedTurbineId;

  bool _isLoading = true;
  bool _hasDraft = false;
  Map<String, dynamic>? _draftData;

  @override
  void initState() {
    super.initState();
    _fetchMasterData();
    _checkDraft();
  }

  Future<void> _checkDraft() async {
    final hasDraft = await AuditManager.instance.hasDraft();
    if (hasDraft) {
      final data = await AuditManager.instance.getDraftMetadata();
      if (mounted) {
        setState(() {
          _hasDraft = true;
          _draftData = data;
        });
      }
    }
  }

  Future<void> _fetchMasterData() async {
    try {
      // 1. Fetch from Renom Server API (with automatic local cache & Firestore fallback)
      final renomStates = await RenomMasterDataService.instance.getStates();
      final renomSites = await RenomMasterDataService.instance.getSites();
      final renomTurbineData = await RenomMasterDataService.instance.getTurbinesAndModels();

      final List<Map<String, dynamic>> states = renomStates;
      final List<Map<String, dynamic>> sites = renomSites;
      final List<Map<String, dynamic>> models = renomTurbineData['models'] ?? [];
      final List<Map<String, dynamic>> turbines = renomTurbineData['turbines'] ?? [];

      if (states.isNotEmpty && sites.isNotEmpty) {
        setState(() {
          _allStates = states.map((s) => <String, dynamic>{
            'reference': FirebaseFirestore.instance.collection('states').doc(s['id'].toString()),
            ...s,
          }).toList();

          _allSites = sites.map((s) => <String, dynamic>{
            'reference': FirebaseFirestore.instance.collection('sites').doc(s['id'].toString()),
            ...s,
          }).toList();

          _allModels = models.map((m) => <String, dynamic>{
            'reference': FirebaseFirestore.instance.collection('turbinemodel').doc(m['id'].toString()),
            ...m,
          }).toList();

          _allTurbines = turbines.map((t) => <String, dynamic>{
            'reference': FirebaseFirestore.instance.collection('turbinename').doc(t['id'].toString()),
            ...t,
          }).toList();

          _isLoading = false;
        });
      } else {
        // Fallback: Direct Firestore fetch
        final results = await Future.wait([
          FirebaseFirestore.instance.collection('states').get(),
          FirebaseFirestore.instance.collection('sites').get(),
          FirebaseFirestore.instance.collection('turbinemodel').get(),
          FirebaseFirestore.instance.collection('turbinename').get(),
        ]);

        setState(() {
          _allStates = results[0].docs.map((doc) => {'id': doc.id, 'reference': doc.reference, ...doc.data()}).toList();
          _allSites = results[1].docs.map((doc) => {'id': doc.id, 'reference': doc.reference, ...doc.data()}).toList();
          _allModels = results[2].docs.map((doc) => {'id': doc.id, 'reference': doc.reference, ...doc.data()}).toList();
          _allTurbines = results[3].docs.map((doc) => {'id': doc.id, 'reference': doc.reference, ...doc.data()}).toList();
          _isLoading = false;
        });
      }

      // Apply User Restriction if assignedState is present
      if (widget.assignedState != null && widget.assignedState!.isNotEmpty && widget.assignedState != 'All') {
        final assigned = widget.assignedState!.trim().toLowerCase();
        final matchingState = _allStates.firstWhere(
          (doc) => (doc['state']?.toString().trim().toLowerCase() == assigned) ||
                   (doc['name']?.toString().trim().toLowerCase() == assigned),
          orElse: () => _allStates.isNotEmpty ? _allStates.first : {},
        );
        
        if (matchingState.isNotEmpty) {
          _onStateSelected(matchingState['id'] as String?);
        }
      }
    } catch (e) {
      debugPrint('Error fetching master data: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading data: $e')),
        );
      }
    }
  }

  void _onStateSelected(String? stateId) {
    if (stateId == null) return;

    setState(() {
      _selectedStateId = stateId;
      _selectedSiteId = null;
      _selectedModelId = null;
      _selectedTurbineId = null;

      final stateDoc = _allStates.firstWhere((s) => s['id'] == stateId, orElse: () => {});
      final stateName = stateDoc['name']?.toString() ?? stateDoc['state']?.toString() ?? '';
      final stateRef = FirebaseFirestore.instance.collection('states').doc(stateId);

      _visibleSites = _allSites.where((doc) {
        // Match by state_id (Renom API)
        if (doc['state_id'] != null && doc['state_id'].toString() == stateId) return true;
        // Match by state name
        if (stateName.isNotEmpty && (doc['state_name'] == stateName || doc['state'] == stateName)) return true;
        // Match by Firestore DocumentReference
        final ref = doc['state_ref'] as DocumentReference?;
        return ref == stateRef || ref?.id == stateId;
      }).toList();

      _visibleModels = [];
      _visibleTurbines = [];
    });
  }

  void _onSiteSelected(String? siteId) {
    if (siteId == null) return;

    setState(() {
      _selectedSiteId = siteId;
      _selectedModelId = null;
      _selectedTurbineId = null;

      final siteDoc = _allSites.firstWhere((s) => s['id'] == siteId, orElse: () => {});
      final siteName = CanonicalSchema.firstNonEmpty([
        siteDoc['site_name'],
        siteDoc['name'],
      ], ignorePlaceholder: false);
      final siteRef = FirebaseFirestore.instance.collection('sites').doc(siteId);

      _visibleModels = _allModels.where((doc) {
        final docModelId = doc['id']?.toString() ?? '';
        final docModelName = CanonicalSchema.firstNonEmpty([
          doc['turbine_model'],
          doc['model_name'],
          doc['name'],
        ], ignorePlaceholder: false);
        // 1. Renom API: Match models that have turbines on this site
        if (_allTurbines.any((t) {
          final tSiteId = CanonicalSchema.readSiteId(t);
          final tSiteName = CanonicalSchema.firstNonEmpty([
            t['site_name'],
            t['site'],
          ], ignorePlaceholder: false);
          final siteMatches = (tSiteId.isNotEmpty && tSiteId == siteId) ||
              (siteName.isNotEmpty && tSiteName == siteName);
          if (!siteMatches) return false;
          final tModelId = CanonicalSchema.readTurbineModelId(t);
          final tModelName = CanonicalSchema.firstNonEmpty([
            t['turbine_model'],
            t['model'],
            t['model_name'],
          ], ignorePlaceholder: false);
          return (tModelId.isNotEmpty && tModelId == docModelId) ||
              (docModelName.isNotEmpty && tModelName == docModelName) ||
              (docModelId.isNotEmpty && tModelName == docModelId);
        })) {
          return true;
        }

        // 2. Firestore schema: site_ids array
        if (doc.containsKey('site_ids') && doc['site_ids'] is List) {
          final siteIds = doc['site_ids'] as List<dynamic>;
          if (siteIds.contains(siteRef) || siteIds.contains(siteId)) return true;
        }
        
        // 3. Legacy schema: site_ref
        if (doc.containsKey('site_ref') && doc['site_ref'] is DocumentReference) {
          final ref = doc['site_ref'] as DocumentReference<Object?>;
          if (ref.id == siteId) return true;
        }
        
        return false;
      }).toList();

      _visibleTurbines = [];
    });
  }

  void _onModelSelected(String? modelId) {
    if (modelId == null) return;

    setState(() {
      _selectedModelId = modelId;
      _selectedTurbineId = null;

      final siteDoc = _allSites.firstWhere((s) => s['id'] == _selectedSiteId, orElse: () => {});
      final siteName = CanonicalSchema.firstNonEmpty([
        siteDoc['site_name'],
        siteDoc['name'],
      ], ignorePlaceholder: false);
      final modelDoc = _allModels.firstWhere((m) => m['id'] == modelId, orElse: () => {});
      final modelName = CanonicalSchema.firstNonEmpty([
        modelDoc['turbine_model'],
        modelDoc['model_name'],
        modelDoc['name'],
        modelId,
      ], ignorePlaceholder: false);
      final modelRef = FirebaseFirestore.instance.collection('turbinemodel').doc(modelId);

      _visibleTurbines = _allTurbines.where((doc) {
        final dSiteId = CanonicalSchema.readSiteId(doc);
        final dSiteName = CanonicalSchema.firstNonEmpty([
          doc['site_name'],
          doc['site'],
        ], ignorePlaceholder: false);
        final matchesSite = (dSiteId.isNotEmpty && dSiteId == _selectedSiteId) ||
            (siteName.isNotEmpty && dSiteName == siteName);

        final dModelId = CanonicalSchema.readTurbineModelId(doc);
        final dModelName = CanonicalSchema.firstNonEmpty([
          doc['turbine_model'],
          doc['model'],
          doc['model_name'],
        ], ignorePlaceholder: false);
        final matchesModel = (dModelId.isNotEmpty && dModelId == modelId) ||
            (modelName.isNotEmpty && dModelName == modelName) ||
            dModelName == modelId;
        if (matchesSite && matchesModel) return true;

        final sRef = doc['site_ref'] as DocumentReference?;
        final ref = doc['turbinemodel_ref'] as DocumentReference?;
        return sRef?.id == _selectedSiteId && (ref == modelRef || ref?.id == modelId);
      }).toList();
    });
  }

  Future<void> _discardDraft() async {
    await AuditManager.instance.clearAudit();
    if (mounted) {
      setState(() {
        _hasDraft = false;
        _draftData = null;
        // Reset selections
        _selectedSiteId = null;
        _selectedModelId = null;
        _selectedTurbineId = null;
        // Keep state if assigned
        if (widget.assignedState == null) {
          _selectedStateId = null;
        }
      });
    }
  }

  Future<void> _startAudit() async {
    if (_selectedStateId == null ||
        _selectedSiteId == null ||
        _selectedModelId == null ||
        _selectedTurbineId == null) {
      return;
    }

    final siteDoc = _allSites.firstWhere((doc) => doc['id'] == _selectedSiteId);
    final modelDoc = _allModels.firstWhere((doc) => doc['id'] == _selectedModelId);
    final turbineDoc = _allTurbines.firstWhere((doc) => doc['id'] == _selectedTurbineId);
    final stateDoc = _allStates.firstWhere((doc) => doc['id'] == _selectedStateId);

    final siteId = CanonicalSchema.firstNonEmpty([
      siteDoc['id'],
      _selectedSiteId,
    ], ignorePlaceholder: false);
    final modelId = CanonicalSchema.firstNonEmpty([
      modelDoc['id'],
      _selectedModelId,
    ], ignorePlaceholder: false);
    final turbineId = CanonicalSchema.firstNonEmpty([
      turbineDoc['id'],
      _selectedTurbineId,
    ], ignorePlaceholder: false);
    final stateId = CanonicalSchema.firstNonEmpty([
      stateDoc['id'],
      _selectedStateId,
    ], ignorePlaceholder: false);

    final siteName = CanonicalSchema.firstNonEmpty([
      siteDoc['site_name'],
      siteDoc['name'],
      'Unknown Site',
    ], ignorePlaceholder: false);
    final turbineName = CanonicalSchema.firstNonEmpty([
      turbineDoc['turbine_name'],
      turbineDoc['name'],
      turbineDoc['turbine_id'],
      'Unknown Turbine',
    ], ignorePlaceholder: false);
    final stateName = CanonicalSchema.firstNonEmpty([
      stateDoc['state_name'],
      stateDoc['state'],
      stateDoc['name'],
      'Unknown State',
    ], ignorePlaceholder: false);
    final modelName = CanonicalSchema.firstNonEmpty([
      modelDoc['turbine_model'],
      modelDoc['model_name'],
      modelDoc['name'],
      'Unknown Model',
    ], ignorePlaceholder: false);

    // Save Draft Metadata
    final unplannedDraftId = 'unplanned_$turbineId';
    await AuditManager.instance.saveDraftMetadata(
      draftId: unplannedDraftId,
      siteId: siteId,
      siteName: siteName,
      turbineId: turbineId,
      turbineName: turbineName,
      stateName: stateName,
      modelId: modelId,
      modelName: modelName,
      planId: 'unplanned',
      auditorId: FirebaseAuth.instance.currentUser?.uid,
    );

    if (!mounted) return;

    final stateRef = (stateDoc['reference'] is DocumentReference)
        ? stateDoc['reference'] as DocumentReference<Object?>
        : FirebaseFirestore.instance.collection('states').doc(stateId);

    final modelRef = (modelDoc['reference'] is DocumentReference)
        ? modelDoc['reference'] as DocumentReference<Object?>
        : FirebaseFirestore.instance.collection('turbinemodel').doc(modelId);

    final siteRef = (siteDoc['reference'] is DocumentReference)
        ? siteDoc['reference'] as DocumentReference<Object?>
        : FirebaseFirestore.instance.collection('sites').doc(siteId);

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => AuditMainCategoriesScreen(
          siteName: siteName,
          turbineName: turbineName,
          turbineModelRef: modelRef,
          siteRef: siteRef,
          siteId: siteId,
          turbineId: turbineId,
          stateName: stateName,
          planData: <String, dynamic>{
            'state_id': stateId,
            'state_name': stateName,
            'state_ref': stateRef,
            'site_id': siteId,
            'site_name': siteName,
            'site_ref': siteRef,
            'turbine_model_id': modelId,
            'turbine_model': modelName,
            'turbinemodel_ref': modelRef,
            'turbine_id': turbineId,
            'turbine_name': turbineName,
          },
        ),
      ),
    );
    await _checkDraft(); // Re-check draft when returning
  }

  /// Helper to get current step (0-indexed)
  int _getCurrentStep() {
    if (_selectedTurbineId != null) return 4;
    if (_selectedModelId != null) return 3;
    if (_selectedSiteId != null) return 2;
    if (_selectedStateId != null) return 1;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: const Color(0xFF00897B),
        foregroundColor: Colors.white,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        title: const Text(
          'Unplanned Audit',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: const RenomLoadingIndicator(size: 38),
            ),
            const SizedBox(height: 16),
            Text(
              'Loading data...',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (_hasDraft && _draftData != null) {
      return _buildDraftCard();
    }

    return _buildSelectionForm();
  }

  Widget _buildDraftCard() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.orange.withValues(alpha: 0.15),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header with gradient
            Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFFA726), Color(0xFFFF9800)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(24),
                  topRight: Radius.circular(24),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.pending_actions,
                      size: 32,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pending Audit',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'You have an incomplete audit',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Content
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.location_on, color: Colors.grey.shade600),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _draftData!['siteName']?.toString() ?? 'Unknown Site',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Turbine: ${_draftData!['turbineName'] ?? 'Unknown'}',
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _discardDraft,
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Discard'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            if (_allSites.isEmpty || _allModels.isEmpty) {
                              return;
                            }

                            final siteDoc = _allSites.firstWhere(
                              (doc) => doc['id'] == _draftData!['siteId'],
                              orElse: () => {},
                            );
                            final modelDoc = _allModels.firstWhere(
                              (doc) => doc['id'] == _draftData!['modelId'],
                              orElse: () => {},
                            );

                            if (siteDoc.isEmpty || modelDoc.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Error: Referenced data not found. Discarding draft.'),
                                ),
                              );
                              await _discardDraft();
                              return;
                            }

                            final draftSiteId = CanonicalSchema.firstNonEmpty([
                              siteDoc['id'],
                              _draftData!['siteId'],
                            ], ignorePlaceholder: false);
                            final draftModelId = CanonicalSchema.firstNonEmpty([
                              modelDoc['id'],
                              _draftData!['modelId'],
                            ], ignorePlaceholder: false);
                            final draftTurbineId = (_draftData!['turbineId'] ?? '').toString().trim();
                            final draftStateName = (_draftData!['stateName'] ?? '').toString().trim();
                            var draftStateId = CanonicalSchema.readStateId(siteDoc);
                            if (draftStateId.isEmpty && draftStateName.isNotEmpty) {
                              final matchedState = _allStates.firstWhere(
                                (s) =>
                                    (s['state']?.toString().trim().toLowerCase() ==
                                        draftStateName.toLowerCase()) ||
                                    (s['state_name']?.toString().trim().toLowerCase() ==
                                        draftStateName.toLowerCase()) ||
                                    (s['name']?.toString().trim().toLowerCase() ==
                                        draftStateName.toLowerCase()),
                                orElse: () => {},
                              );
                              draftStateId = (matchedState['id'] ?? '').toString().trim();
                            }

                            final siteRef = (siteDoc['reference'] is DocumentReference)
                                ? siteDoc['reference'] as DocumentReference<Object?>
                                : FirebaseFirestore.instance.collection('sites').doc(draftSiteId);
                            final modelRef = (modelDoc['reference'] is DocumentReference)
                                ? modelDoc['reference'] as DocumentReference<Object?>
                                : FirebaseFirestore.instance.collection('turbinemodel').doc(draftModelId);

                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (context) => AuditMainCategoriesScreen(
                                  siteName: _draftData!['siteName'] as String,
                                  turbineName: _draftData!['turbineName'] as String,
                                  turbineModelRef: modelRef,
                                  siteRef: siteRef,
                                  siteId: draftSiteId,
                                  turbineId: draftTurbineId,
                                  stateName: draftStateName,
                                  planData: <String, dynamic>{
                                    if (draftStateId.isNotEmpty) ...{
                                      'state_id': draftStateId,
                                      'state_ref': FirebaseFirestore.instance
                                          .collection('states')
                                          .doc(draftStateId),
                                    },
                                    'state_name': draftStateName,
                                    'site_id': draftSiteId,
                                    'site_name': _draftData!['siteName'],
                                    'site_ref': siteRef,
                                    'turbine_model_id': draftModelId,
                                    'turbine_model': CanonicalSchema.firstNonEmpty([
                                      modelDoc['turbine_model'],
                                      modelDoc['name'],
                                    ], ignorePlaceholder: false),
                                    'turbinemodel_ref': modelRef,
                                    'turbine_id': draftTurbineId,
                                    'turbine_name': _draftData!['turbineName'],
                                  },
                                ),
                              ),
                            );
                            await _checkDraft();
                          },
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Resume'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00897B),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionForm() {
    final currentStep = _getCurrentStep();

    return SingleChildScrollView(
      child: Column(
        children: [
          // Header Card with gradient
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF00897B), Color(0xFF00695C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00897B).withValues(alpha: 0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.wind_power,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Start New Audit',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Select turbine to begin inspection',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                // Progress Indicator
                _buildProgressIndicator(currentStep),
              ],
            ),
          ),

          // Selection Cards
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                // State Dropdown
                _buildSelectionCard(
                  stepNumber: 1,
                  isActive: true,
                  isCompleted: _selectedStateId != null,
                  child: SearchableDropdown<String>(
                    labelText: 'State',
                    hintText: 'Search states...',
                    disabledHint: 'State is locked',
                    prefixIcon: Icons.map_outlined,
                    selectedValue: _selectedStateId,
                    enabled: widget.assignedState == null,
                    onChanged: widget.assignedState != null
                        ? null
                        : (value) => _onStateSelected(value),
                    items: _allStates.map((doc) {
                      final label = CanonicalSchema.firstNonEmpty([
                        doc['state_name'],
                        doc['state'],
                        doc['name'],
                      ], ignorePlaceholder: false);
                      return SearchableDropdownItem<String>(
                        value: doc['id'].toString(),
                        label: label.isNotEmpty ? label : 'N/A',
                        icon: Icons.location_city,
                      );
                    }).toList(),
                  ),
                ),

                // Site Dropdown
                _buildSelectionCard(
                  stepNumber: 2,
                  isActive: _selectedStateId != null,
                  isCompleted: _selectedSiteId != null,
                  child: SearchableDropdown<String>(
                    labelText: 'Site',
                    hintText: 'Search sites...',
                    disabledHint: 'Select State first',
                    prefixIcon: Icons.location_on_outlined,
                    selectedValue: _selectedSiteId,
                    enabled: _selectedStateId != null,
                    onChanged: _selectedStateId == null
                        ? null
                        : (value) => _onSiteSelected(value),
                    items: _visibleSites.map((doc) {
                      final label = CanonicalSchema.firstNonEmpty([
                        doc['site_name'],
                        doc['site'],
                        doc['name'],
                      ], ignorePlaceholder: false);
                      return SearchableDropdownItem<String>(
                        value: doc['id'].toString(),
                        label: label.isNotEmpty ? label : 'N/A',
                        icon: Icons.business,
                      );
                    }).toList(),
                  ),
                ),

                // Model Dropdown
                _buildSelectionCard(
                  stepNumber: 3,
                  isActive: _selectedSiteId != null,
                  isCompleted: _selectedModelId != null,
                  child: SearchableDropdown<String>(
                    labelText: 'Turbine Model',
                    hintText: 'Search models...',
                    disabledHint: 'Select Site first',
                    prefixIcon: Icons.precision_manufacturing_outlined,
                    selectedValue: _selectedModelId,
                    enabled: _selectedSiteId != null,
                    onChanged: _selectedSiteId == null
                        ? null
                        : (value) => _onModelSelected(value),
                    items: _visibleModels.map((doc) {
                      final label = CanonicalSchema.firstNonEmpty([
                        doc['turbine_model'],
                        doc['model_name'],
                        doc['name'],
                      ], ignorePlaceholder: false);
                      return SearchableDropdownItem<String>(
                        value: doc['id'].toString(),
                        label: label.isNotEmpty ? label : 'N/A',
                        subtitle: doc['turbine_rating']?.toString(),
                        icon: Icons.settings,
                      );
                    }).toList(),
                  ),
                ),

                // Turbine Dropdown
                _buildSelectionCard(
                  stepNumber: 4,
                  isActive: _selectedModelId != null,
                  isCompleted: _selectedTurbineId != null,
                  child: SearchableDropdown<String>(
                    labelText: 'Turbine ID',
                    hintText: 'Search turbines...',
                    disabledHint: 'Select Model first',
                    prefixIcon: Icons.wind_power_outlined,
                    selectedValue: _selectedTurbineId,
                    enabled: _selectedModelId != null,
                    onChanged: _selectedModelId == null
                        ? null
                        : (value) => setState(() => _selectedTurbineId = value),
                    items: _visibleTurbines.map((doc) {
                      final label = CanonicalSchema.firstNonEmpty([
                        doc['turbine_name'],
                        doc['turbine_id'],
                        doc['name'],
                      ], ignorePlaceholder: false);
                      return SearchableDropdownItem<String>(
                        value: doc['id'].toString(),
                        label: label.isNotEmpty ? label : 'N/A',
                        icon: Icons.wind_power,
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 24),

                // Start Audit Button
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _selectedTurbineId != null ? _startAudit : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00897B),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
                      elevation: _selectedTurbineId != null ? 8 : 0,
                      shadowColor: const Color(0xFF00897B).withValues(alpha: 0.4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _selectedTurbineId != null
                              ? Icons.play_arrow_rounded
                              : Icons.lock_outline,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _selectedTurbineId != null
                              ? 'Start Audit'
                              : 'Complete Selection',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressIndicator(int currentStep) {
    return Row(
      children: List.generate(4, (index) {
        final isCompleted = index < currentStep;
        final isActive = index == currentStep;

        return Expanded(
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: isCompleted || isActive
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              if (index < 3) const SizedBox(width: 8),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildSelectionCard({
    required int stepNumber,
    required bool isActive,
    required bool isCompleted,
    required Widget child,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 12),
      child: Stack(
        children: [
          // Step number badge
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isCompleted
                      ? const Color(0xFF00897B)
                      : isActive
                          ? Colors.white
                          : Colors.grey.shade300,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isActive && !isCompleted
                        ? const Color(0xFF00897B)
                        : Colors.transparent,
                    width: 2,
                  ),
                  boxShadow: isCompleted
                      ? [
                          BoxShadow(
                            color: const Color(0xFF00897B).withValues(alpha: 0.3),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: isCompleted
                      ? const Icon(Icons.check, color: Colors.white, size: 16)
                      : Text(
                          '$stepNumber',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: isActive
                                ? const Color(0xFF00897B)
                                : Colors.grey.shade600,
                          ),
                        ),
                ),
              ),
            ),
          ),
          // Dropdown
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: child,
          ),
        ],
      ),
    );
  }
}
