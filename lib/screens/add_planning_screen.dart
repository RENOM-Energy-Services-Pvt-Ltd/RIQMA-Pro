import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/activity_log_service.dart';
import '../services/renom_auth_service.dart';
import '../utils/canonical_schema.dart';
import '../widgets/renom_loading_indicator.dart';
import '../widgets/searchable_dropdown.dart';

class AddPlanningScreen extends StatefulWidget {
  final String? assignedState;
  final bool autoApprove;

  const AddPlanningScreen({
    super.key,
    this.assignedState,
    this.autoApprove = false,
  });

  @override
  State<AddPlanningScreen> createState() => _AddPlanningScreenState();
}

class _AddPlanningScreenState extends State<AddPlanningScreen> {
  final _formKey = GlobalKey<FormState>();
  
  String? _selectedStateId;
  String? _selectedStateName;
  String? _selectedSiteId;
  String? _selectedSiteName;
  String? _selectedModelId;
  String? _selectedModelName;
  String? _profileName;
  
  bool _isStateLocked = false;

  DateTime? _plannedDate;
  final TextEditingController _dateController = TextEditingController();
  
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _fetchUserProfile();
  }

  Future<void> _fetchUserProfile() async {
    final renomUser = RenomAuthService.instance.currentUser;
    String? assignedStateName = (widget.assignedState != null &&
            widget.assignedState!.trim().isNotEmpty &&
            widget.assignedState!.trim().toLowerCase() != 'all')
        ? widget.assignedState!.trim()
        : (renomUser != null &&
                renomUser.assignedState.isNotEmpty &&
                renomUser.assignedState.toLowerCase() != 'all')
            ? renomUser.assignedState.trim()
            : null;

    String? assignedStateId;

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
        if (userDoc.exists) {
          final data = userDoc.data() as Map<String, dynamic>;
          final fName = data['name']?.toString().trim();
          if (fName != null && fName.isNotEmpty) {
            _profileName = fName;
          }
          final fState = CanonicalSchema.firstNonEmpty([
            data['assigned_state'],
            data['assigned_state_name'],
          ], ignorePlaceholder: false);
          if (fState.isNotEmpty && fState.toLowerCase() != 'all') {
            assignedStateName ??= fState;
          }
          final fId = CanonicalSchema.readStateId({
            ...data,
            'state_id': data['assigned_state_id'],
          });
          if (fId.isNotEmpty) {
            assignedStateId = fId;
          }
        }
      } catch (e) {
        debugPrint('Error fetching user profile in AddPlanningScreen: $e');
      }
    }

    if (assignedStateName != null && assignedStateName.isNotEmpty) {
      if (assignedStateId == null || assignedStateId.isEmpty) {
        try {
          final stateQuery = await FirebaseFirestore.instance
              .collection('states')
              .where('state', isEqualTo: assignedStateName)
              .limit(1)
              .get();
          if (stateQuery.docs.isNotEmpty) {
            assignedStateId = stateQuery.docs.first.id;
          }
        } catch (e) {
          debugPrint('Error recovering state ID: $e');
        }
      }

      if (mounted && assignedStateId != null) {
        setState(() {
          _selectedStateId = assignedStateId;
          _selectedStateName = assignedStateName;
          _isStateLocked = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _dateController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime(2101),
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
    if (picked != null && picked != _plannedDate) {
      setState(() {
        _plannedDate = picked;
        _dateController.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  Future<void> _savePlan() async {
    if (!_formKey.currentState!.validate()) return;
    if (_plannedDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a planned date')),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _isLoading = true);

    try {
      // Name Logic
      final renomUser = RenomAuthService.instance.currentUser;
      var actualName = 'Auditor';
      String auditorId = user.uid;

      if (renomUser != null && renomUser.name.isNotEmpty) {
        actualName = renomUser.name;
        if (renomUser.docId.isNotEmpty) {
          auditorId = renomUser.docId;
        }
      } else if (_profileName != null && _profileName!.isNotEmpty) {
        actualName = _profileName!;
      } else if (user.displayName != null && user.displayName!.isNotEmpty) {
        actualName = user.displayName!;
      } else {
        actualName = user.email?.split('@')[0] ?? 'Auditor';
      }

      // Strict Schema Submission
      await FirebaseFirestore.instance.collection('planning_data').add({
        // 1. Auditor Details
        'auditor_id': auditorId,
        'auditor_uids': [auditorId],
        'auditor_name': actualName,
        'auditors': [actualName],

        // 2. Dates
        'created_at': FieldValue.serverTimestamp(),
        'planned_date': Timestamp.fromDate(_plannedDate!),

        // 3. Location & References
        'site_id': _selectedSiteId,
        'site_name': _selectedSiteName,
        'site_ref': FirebaseFirestore.instance.doc('/sites/$_selectedSiteId'),
        
        'state_id': _selectedStateId,
        'state': _selectedStateName,
        'state_ref': FirebaseFirestore.instance.doc('/states/$_selectedStateId'),

        // 4. Turbine Details
        'turbine_model_id': _selectedModelId,
        'turbine_model': _selectedModelName,
        'turbinemodel_ref': FirebaseFirestore.instance.doc('/turbinemodel/$_selectedModelId'),
        'number_of_turbines': 1,

        // 5. Status
        'status': widget.autoApprove ? 'approved' : 'pending_approval',
        if (widget.autoApprove) ...{
          'admin_status': 'approved',
          'manager_status': 'approved',
          'approved_by': auditorId,
          'approved_by_name': actualName,
          'approved_at': FieldValue.serverTimestamp(),
        },
      });

      // Log plan creation event
      await ActivityLogService.instance.logActivity(
        actionType: 'AUDIT_PLAN_ADD',
        description: 'Created audit plan for $_selectedSiteName',
        metadata: {
          'siteId': _selectedSiteId,
          'siteName': _selectedSiteName,
          'stateId': _selectedStateId,
          'stateName': _selectedStateName,
          'modelId': _selectedModelId,
          'modelName': _selectedModelName,
          'plannedDate': _plannedDate?.toIso8601String(),
        },
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.autoApprove
                  ? 'Approved plan added'
                  : 'Plan submitted for approval',
            ),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving plan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Add New Plan',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16.0,
          16.0,
          16.0,
          24.0 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildStateDropdown(),
              const SizedBox(height: 16),
              _buildSiteDropdown(),
              const SizedBox(height: 16),
              _buildModelDropdown(),
              const SizedBox(height: 16),
              TextFormField(
                controller: _dateController,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'Planned Date',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  filled: true,
                  fillColor: Colors.grey[100],
                  suffixIcon: const Icon(Icons.calendar_today),
                ),
                onTap: () => _selectDate(context),
                validator: (value) => value == null || value.isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _savePlan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00897B),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _isLoading
                      ? const RenomLoadingIndicator(
                          size: 22,
                          primaryColor: Colors.white,
                          accentColor: Colors.white70,
                        )
                      : const Text(
                          'Save Plan',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStateDropdown() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('states').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: RenomLoadingIndicator(size: 32));
        }
        
        final states = snapshot.data!.docs;
        final items = states.map((state) {
          final data = state.data() as Map<String, dynamic>;
          final label = CanonicalSchema.firstNonEmpty([
            data['state_name'],
            data['state'],
            data['name'],
          ], ignorePlaceholder: false);
          return SearchableDropdownItem<String>(
            value: state.id,
            label: label.isNotEmpty ? label : 'Unknown State',
            icon: Icons.location_on_outlined,
          );
        }).toList();
        
        return SearchableDropdown<String>(
          items: items,
          selectedValue: _selectedStateId,
          labelText: 'State',
          hintText: 'Search states...',
          prefixIcon: Icons.location_on_outlined,
          enabled: !_isStateLocked,
          disabledHint: _selectedStateName ?? 'Assigned state',
          onChanged: _isStateLocked 
              ? null 
              : (value) {
                  final selectedDoc = states.firstWhere((doc) => doc.id == value);
                  final selectedData = selectedDoc.data() as Map<String, dynamic>;
                  final stateLabel = CanonicalSchema.firstNonEmpty([
                    selectedData['state_name'],
                    selectedData['state'],
                    selectedData['name'],
                  ], ignorePlaceholder: false);
                  setState(() {
                    _selectedStateId = value;
                    _selectedStateName = stateLabel.isNotEmpty ? stateLabel : null;
                    _selectedSiteId = null;
                    _selectedSiteName = null;
                    _selectedModelId = null;
                    _selectedModelName = null;
                  });
                },
        );
      },
    );
  }

  Widget _buildSiteDropdown() {
    if (_selectedStateId == null) {
      return const SearchableDropdown<String>(
        items: [],
        selectedValue: null,
        labelText: 'Site',
        hintText: 'Select state first',
        prefixIcon: Icons.business_outlined,
        enabled: false,
        disabledHint: 'Select state first',
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('sites')
          .where('state_ref', isEqualTo: FirebaseFirestore.instance.collection('states').doc(_selectedStateId))
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: RenomLoadingIndicator(size: 32));
        }
        
        final sites = snapshot.data!.docs;
        final items = sites.map((site) {
          final data = site.data() as Map<String, dynamic>;
          final label = CanonicalSchema.firstNonEmpty([
            data['site_name'],
            data['site'],
            data['name'],
          ], ignorePlaceholder: false);
          return SearchableDropdownItem<String>(
            value: site.id,
            label: label.isNotEmpty ? label : 'Unknown Site',
            icon: Icons.business_outlined,
          );
        }).toList();
        
        return SearchableDropdown<String>(
          items: items,
          selectedValue: _selectedSiteId,
          labelText: 'Site',
          hintText: 'Search sites...',
          prefixIcon: Icons.business_outlined,
          onChanged: (value) {
            final selectedDoc = sites.firstWhere((doc) => doc.id == value);
            final selectedData = selectedDoc.data() as Map<String, dynamic>;
            final siteLabel = CanonicalSchema.firstNonEmpty([
              selectedData['site_name'],
              selectedData['site'],
              selectedData['name'],
            ], ignorePlaceholder: false);
            setState(() {
              _selectedSiteId = value;
              _selectedSiteName = siteLabel.isNotEmpty ? siteLabel : null;
              _selectedModelId = null;
              _selectedModelName = null;
            });
          },
        );
      },
    );
  }

  Widget _buildModelDropdown() {
    if (_selectedSiteId == null) {
      return const SearchableDropdown<String>(
        items: [],
        selectedValue: null,
        labelText: 'Turbine Model',
        hintText: 'Select site first',
        prefixIcon: Icons.wind_power_outlined,
        enabled: false,
        disabledHint: 'Select site first',
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('turbinemodel').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: RenomLoadingIndicator(size: 32));
        }
        
        final allModels = snapshot.data!.docs;
        
        // Filter models based on selected site (supporting both new and legacy schema)
        final filteredModels = allModels.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final siteRef = FirebaseFirestore.instance.collection('sites').doc(_selectedSiteId);

          // Check new schema: site_ids array (can contain String IDs or DocumentReferences)
          if (data.containsKey('site_ids') && data['site_ids'] is List) {
            final siteIds = data['site_ids'] as List<dynamic>;
            if (siteIds.contains(_selectedSiteId) || siteIds.contains(siteRef)) {
              return true;
            }
          }
          
          // Check legacy schema: site_ref
          if (data.containsKey('site_ref') && data['site_ref'] is DocumentReference) {
            final ref = data['site_ref'] as DocumentReference<Object?>;
            if (ref.id == _selectedSiteId || ref == siteRef) {
              return true;
            }
          }
          
          return false;
        }).toList();
        
        // Auto-select if only one model is available
        if (filteredModels.length == 1 && _selectedModelId == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              final modelData = filteredModels.first.data() as Map<String, dynamic>;
              final modelLabel = CanonicalSchema.firstNonEmpty([
                modelData['turbine_model'],
                modelData['model_name'],
                modelData['name'],
              ], ignorePlaceholder: false);
              setState(() {
                _selectedModelId = filteredModels.first.id;
                _selectedModelName = modelLabel.isNotEmpty ? modelLabel : null;
              });
            }
          });
        }
        
        final items = filteredModels.map((model) {
          final modelData = model.data() as Map<String, dynamic>;
          final label = CanonicalSchema.firstNonEmpty([
            modelData['turbine_model'],
            modelData['model_name'],
            modelData['name'],
          ], ignorePlaceholder: false);
          return SearchableDropdownItem<String>(
            value: model.id,
            label: label.isNotEmpty ? label : 'Unknown Model',
            icon: Icons.wind_power_outlined,
          );
        }).toList();
        
        return SearchableDropdown<String>(
          items: items,
          selectedValue: _selectedModelId,
          labelText: 'Turbine Model',
          hintText: filteredModels.length == 1 ? 'Auto-selected (single model)' : 'Search turbine models...',
          prefixIcon: Icons.wind_power_outlined,
          onChanged: (value) {
            final selectedDoc = filteredModels.firstWhere((doc) => doc.id == value);
            final modelData = selectedDoc.data() as Map<String, dynamic>;
            final modelLabel = CanonicalSchema.firstNonEmpty([
              modelData['turbine_model'],
              modelData['model_name'],
              modelData['name'],
            ], ignorePlaceholder: false);
            setState(() {
              _selectedModelId = value;
              _selectedModelName = modelLabel.isNotEmpty ? modelLabel : null;
            });
          },
        );
      },
    );
  }
}
