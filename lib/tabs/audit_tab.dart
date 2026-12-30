import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../screens/audit_main_categories_screen.dart';

import '../services/audit_manager.dart';
import '../services/sync_service.dart';
import '../utils/canonical_schema.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/renom_loading_indicator.dart';
import '../widgets/searchable_dropdown.dart';

class AuditTab extends StatefulWidget {
  final String? assignedState;

  const AuditTab({super.key, this.assignedState});

  @override
  State<AuditTab> createState() => _AuditTabState();
}

class _AuditTabState extends State<AuditTab> {
  User? _currentUser;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _approvedPlansStream;

  @override
  void initState() {
    super.initState();
    _currentUser = FirebaseAuth.instance.currentUser;
    if (_currentUser != null) {
      _approvedPlansStream = FirebaseFirestore.instance
          .collection('planning_data')
          .where('auditor_id', isEqualTo: _currentUser!.uid)
          .where('status', isEqualTo: 'approved')
          .snapshots();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_currentUser == null) {
      return const Center(child: Text('Please log in to view audit plans'));
    }



    return Column(
        children: [
          // ─── OFFLINE SYNC STATUS BAR ───
          ListenableBuilder(
            listenable: SyncService.instance,
            builder: (context, _) {
              if (!SyncService.instance.isSyncing && !SyncService.instance.isReady) {
                return const SizedBox.shrink();
              }
              
              final isReady = SyncService.instance.isReady;
              final isSyncing = SyncService.instance.isSyncing;
              
              final isDark = Theme.of(context).brightness == Brightness.dark;
              
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isReady 
                      ? (isDark ? Colors.green.withValues(alpha: 0.2) : const Color(0xFFE8F5E9))
                      : (isDark ? Colors.blue.withValues(alpha: 0.2) : const Color(0xFFE3F2FD)),
                  border: Border(
                    bottom: BorderSide(
                      color: isReady 
                          ? Colors.green.withValues(alpha: 0.2) 
                          : Colors.blue.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isReady ? Icons.cloud_done_rounded : Icons.sync_rounded,
                      size: 18,
                      color: isReady ? Colors.green[700] : Colors.blue[700],
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            SyncService.instance.statusMessage ?? 'Syncing...',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isReady 
                                  ? (isDark ? Colors.green[300] : Colors.green[900]) 
                                  : (isDark ? Colors.blue[300] : Colors.blue[900]),
                            ),
                          ),
                          if (isSyncing) ...[
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: SyncService.instance.progress,
                                minHeight: 4,
                                backgroundColor: Colors.blue.withValues(alpha: 0.1),
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.blue[700]!),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isReady)
                      Icon(Icons.check_circle, size: 16, color: Colors.green[700]),
                  ],
                ),
              );
            },
          ),

          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _approvedPlansStream,
              builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return AppSkeleton.list(context);
          }

          final docs = snapshot.data?.docs ?? [];

          if (docs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.assignment_turned_in_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 16),
                  Text('No pending audits found', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.paddingOf(context).bottom + 88,
            ),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data();
              final docId = docs[index].id;
              
              // Extract data safely

              // Helper Logic inside the list builder
              final plannedDate = CanonicalSchema.parseDate(data['planned_date']);
              var statusText = 'No Date';
              Color statusColor = Colors.grey;
              
              if (plannedDate != null) {
                final now = DateTime.now();
                // Reset times to compare dates only
                final today = DateTime(now.year, now.month, now.day);
                final target = DateTime(plannedDate.year, plannedDate.month, plannedDate.day);
                
                final diff = target.difference(today).inDays;
                
                if (diff > 0) {
                  statusText = '$diff Days Left';
                  statusColor = Colors.green[700]!;
                } else if (diff < 0) {
                   statusText = 'Delayed by ${diff.abs()} Days';
                   statusColor = Colors.red[700]!;
                } else {
                  statusText = 'Scheduled Today';
                  statusColor = Colors.blue[700]!;
                }
              }

              return Card(
                elevation: 2,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    child: Icon(Icons.wind_power, color: Theme.of(context).colorScheme.onPrimaryContainer),
                  ),
                  title: Text(
                    '${data['site_name']} - ${data['turbine_model'] ?? 'Unknown Model'}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4.0),
                    child: Row(
                      children: [
                        const Icon(Icons.access_time, size: 14, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text(
                          statusText,
                          style: TextStyle(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  trailing: plannedDate != null
                      ? Text(
                          DateFormat('dd MMM yy').format(plannedDate),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        )
                      : null,
                  onTap: () => _activeAuditPlan(context, data, docId),
                ),
              );
            },
          );
        },
      ),
    ),
  ],
);
  }

  void _activeAuditPlan(BuildContext context, Map<String, dynamic> planData, String planId) {
    if (planData['site_ref'] is! DocumentReference || planData['turbinemodel_ref'] is! DocumentReference) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Error: Invalid Data Format. Please delete this plan and create a new one.'),
        backgroundColor: Colors.red,
      ));
      return; 
    }
    
    _showAuditWizard(context, planData, planId);
  }

  /// Full 4-step wizard bottom-sheet: State → Site → Model → Turbine.
  /// Pre-populated from planData but allows overrides.
  Future<void> _showAuditWizard(BuildContext context, Map<String, dynamic> planData, String planId) async {
    // Master data lists
    var allStates = <Map<String, dynamic>>[];
    var allSites = <Map<String, dynamic>>[];
    var allModels = <Map<String, dynamic>>[];
    var allTurbines = <Map<String, dynamic>>[];

    // Filtered lists
    var visibleTurbines = <Map<String, dynamic>>[];

    // Selections
    String? selectedStateId;
    String? selectedSiteId;
    String? selectedModelId;
    String? selectedTurbineId;
    final turbineDrafts = <String, bool>{};

    var isLoading = true;

    // --- Cascade helpers ---
    void applyStateFilter(String stateId, void Function(void Function()) setSheetState) {
      selectedStateId = stateId;
      selectedSiteId = null;
      selectedModelId = null;
      selectedTurbineId = null;

      visibleTurbines = [];
      setSheetState(() {});
    }

    void applySiteFilter(String siteId, void Function(void Function()) setSheetState) {
      selectedSiteId = siteId;
      selectedModelId = null;
      selectedTurbineId = null;

      // Filtering models not needed for final display, but keeping logic consistent
      visibleTurbines = [];
      setSheetState(() {});
    }

    void applyModelFilter(String modelId, void Function(void Function()) setSheetState) {
      selectedModelId = modelId;
      selectedTurbineId = null;

      final modelRef = FirebaseFirestore.instance.collection('turbinemodel').doc(modelId);
      visibleTurbines = allTurbines.where((doc) {
        final rawSiteRef = doc['site_ref'];
        final rawModelRef = doc['turbinemodel_ref'];
        final siteRef = rawSiteRef is DocumentReference ? rawSiteRef : null;
        final ref = rawModelRef is DocumentReference ? rawModelRef : null;
        return siteRef?.id == selectedSiteId && ref == modelRef;
      }).toList();
      
      // Update drafts map for visible turbines
      Future.microtask(() async {
        for (var turbine in visibleTurbines) {
          final dId = '${planId}_${turbine['id']}';
          final exists = await AuditManager.draftExists(dId);
          turbineDrafts[turbine['id'] as String] = exists;
        }
        setSheetState(() {});
      });

      setSheetState(() {});
    }

    if (visibleTurbines.isNotEmpty) {
      for (var turbine in visibleTurbines) {
        final dId = '${planId}_${turbine['id']}';
        // unawaited
        unawaited(AuditManager.draftExists(dId).then((exists) {
          turbineDrafts[turbine['id'] as String] = exists;
        }));
      }
    }

    if (!context.mounted) return;
    unawaited(showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 400),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.8, end: 1.0).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            ),
            child: child,
          ),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Material(
              color: Colors.transparent,
              child: StatefulBuilder(
                builder: (context, setSheetState) {
                  // Fetch master data once
                  if (isLoading) {
                    Future.wait([
                      FirebaseFirestore.instance.collection('states').get(),
                      FirebaseFirestore.instance.collection('sites').get(),
                      FirebaseFirestore.instance.collection('turbinemodel').get(),
                      FirebaseFirestore.instance.collection('turbinename').get(),
                    ]).then((results) {
                      allStates = results[0].docs.map((doc) => <String, dynamic>{
                        'id': doc.id, 'reference': doc.reference, ...doc.data(),
                      }).toList();
                      allSites = results[1].docs.map((doc) => <String, dynamic>{
                        'id': doc.id, 'reference': doc.reference, ...doc.data(),
                      }).toList();
                      allModels = results[2].docs.map((doc) => <String, dynamic>{
                        'id': doc.id, 'reference': doc.reference, ...doc.data(),
                      }).toList();
                      allTurbines = results[3].docs.map((doc) => <String, dynamic>{
                        'id': doc.id, 'reference': doc.reference, ...doc.data(),
                      }).toList();

                      isLoading = false;

                      // --- Pre-populate from planData ---
                      final planStateRef = planData['state_ref'];
                      if (planStateRef is DocumentReference) {
                        applyStateFilter(planStateRef.id, setSheetState);
                      } else if (planData['state'] != null) {
                        final match = allStates.firstWhere((s) => s['state'] == planData['state'], orElse: () => <String, dynamic>{});
                        final matchId = match['id']?.toString();
                        if (match.isNotEmpty && matchId != null && matchId.isNotEmpty) {
                          applyStateFilter(matchId, setSheetState);
                        }
                      }
                      final planSiteRef = planData['site_ref'];
                      if (planSiteRef is DocumentReference) {
                        applySiteFilter(planSiteRef.id, setSheetState);
                      }
                      final planModelRef = planData['turbinemodel_ref'];
                      if (planModelRef is DocumentReference) {
                        applyModelFilter(planModelRef.id, setSheetState);
                      }
                      
                      // Final draft check refresh
                      Future.microtask(() async {
                        for (var turbine in visibleTurbines) {
                          final dId = '${planId}_${turbine['id']}';
                          final exists = await AuditManager.draftExists(dId);
                          turbineDrafts[turbine['id'] as String] = exists;
                        }
                        setSheetState(() {});
                      });

                      setSheetState(() {});
                    });
                  }



                  return Container(
                    constraints: const BoxConstraints(maxWidth: 500),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 20,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: IntrinsicHeight(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // ── Header ──
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xFF00897B), Color(0xFF00695C)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(Icons.wind_power, color: Colors.white, size: 28),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('Start Planned Audit',
                                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
                                          const SizedBox(height: 4),
                                          Text(planData['site_name']?.toString() ?? 'Select turbine to begin',
                                            style: const TextStyle(fontSize: 13, color: Colors.white70)),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () => Navigator.of(context).pop(),
                                      icon: const Icon(Icons.close, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // ── Body ──
                          if (isLoading)
                            const Padding(
                              padding: EdgeInsets.all(48),
                              child: RenomLoadingIndicator(size: 40),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                children: [
                                  _buildWizardCard(
                                    stepNumber: 1,
                                    isCompleted: selectedTurbineId != null,
                                    child: SearchableDropdown<String>(
                                      labelText: 'Turbine ID',
                                      hintText: 'Search turbines...',
                                      disabledHint: 'Select Model first',
                                      prefixIcon: Icons.wind_power_outlined,
                                      selectedValue: selectedTurbineId,
                                      enabled: selectedModelId != null,
                                      onChanged: selectedModelId == null ? null : (value) {
                                        setSheetState(() => selectedTurbineId = value);
                                      },

                                      items: () {
                                        final list = List<Map<String, dynamic>>.from(visibleTurbines);
                                        // ignore: cascade_invocations
                                        list.sort((a, b) {
                                          final aHas = turbineDrafts[a['id']] ?? false;
                                          final bHas = turbineDrafts[b['id']] ?? false;
                                          if (aHas && !bHas) return -1;
                                          if (!aHas && bHas) return 1;
                                          return 0;
                                        });
                                        return list
                                            .map((doc) => SearchableDropdownItem<String>(
                                              value: doc['id'] as String,
                                              label: doc['turbine_name']?.toString() ??
                                                  doc['turbine_id']?.toString() ?? 'N/A',
                                              icon: Icons.wind_power,
                                              showRecentIndicator: turbineDrafts[doc['id']] ?? false,
                                            ))
                                            .toList();
                                      }(),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  SizedBox(
                                    width: double.infinity,
                                    height: 56,
                                    child: ElevatedButton(
                                      onPressed: selectedTurbineId == null ? null : () {
                                        Navigator.of(context).pop();
                                        final siteDoc = allSites.firstWhere((d) => d['id'] == selectedSiteId);
                                        final modelDoc = allModels.firstWhere((d) => d['id'] == selectedModelId);
                                        final turbineDoc = allTurbines.firstWhere((d) => d['id'] == selectedTurbineId);
                                        final stateDoc = allStates.firstWhere((d) => d['id'] == selectedStateId);

                                        Navigator.push(
                                          this.context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => AuditMainCategoriesScreen(
                                              siteName: siteDoc['site_name']?.toString() ?? 'Unknown',
                                              turbineName: turbineDoc['turbine_name']?.toString() ?? turbineDoc['turbine_id']?.toString() ?? 'Unknown',
                                              turbineModelRef: modelDoc['reference'] as DocumentReference,
                                              siteRef: siteDoc['reference'] as DocumentReference,
                                              siteId: siteDoc['id'] as String,
                                              turbineId: turbineDoc['id'] as String,
                                              stateName: stateDoc['state']?.toString() ?? 'Unknown',
                                              planId: planId,
                                              planData: planData,
                                            ),
                                          ),
                                        );
                                      },
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF00897B),
                                        foregroundColor: Colors.white,
                                        disabledBackgroundColor: Colors.grey.shade300,
                                        elevation: selectedTurbineId != null ? 8 : 0,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(selectedTurbineId != null ? Icons.play_arrow_rounded : Icons.lock_outline),
                                          const SizedBox(width: 8),
                                          Text(
                                            selectedTurbineId != null ? 'Start Audit' : 'Complete Selection',
                                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    ));
  }

  Widget _buildWizardCard({
    required int stepNumber,
    required bool isCompleted,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isCompleted ? const Color(0xFF00897B).withValues(alpha: 0.3) : Colors.grey.shade200,
              ),
              boxShadow: [
                if (isCompleted)
                  BoxShadow(
                    color: const Color(0xFF00897B).withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
