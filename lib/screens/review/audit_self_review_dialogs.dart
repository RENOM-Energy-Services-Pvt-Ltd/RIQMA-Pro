import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/design/app_design_tokens.dart';
import '../../management/services/manager_mis_sync_service.dart';
import '../../services/audit_self_review_service.dart';
import '../../utils/canonical_schema.dart';

/// Result returned from the Maintenance Details dialog.
class MaintenanceSelectionResult {
  final String stageId;
  final String stageLabel;
  final String typeId;
  final String typeLabel;

  const MaintenanceSelectionResult({
    required this.stageId,
    required this.stageLabel,
    required this.typeId,
    required this.typeLabel,
  });
}

/// Result returned from the PM Team dialog.
class PmTeamResult {
  final String leader;
  final List<String> members;

  const PmTeamResult({
    required this.leader,
    required this.members,
  });
}

/// Result returned from the Action Plan bottom sheet.
class ActionPlanResult {
  final String actionPlan;
  final String? rootCause;
  final String rootCauseId;
  final Timestamp? targetDate;
  final String? materialStatus;
  final String materialStatusId;
  final String piNumber;
  final Timestamp? piDate;

  const ActionPlanResult({
    required this.actionPlan,
    required this.rootCause,
    required this.rootCauseId,
    required this.targetDate,
    required this.materialStatus,
    required this.materialStatusId,
    required this.piNumber,
    required this.piDate,
  });
}

/// Opens a searchable bottom sheet to pick a Customer.
Future<String?> showCustomerPickerSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> customers,
  String? currentValue,
}) {
  return _showSearchPickerSheet(
    context,
    title: 'Select Customer',
    items: customers
        .map((c) => (id: (c['id'] ?? '').toString(), label: (c['name'] ?? '').toString(), subtitle: ''))
        .where((e) => e.label.trim().isNotEmpty)
        .toList(),
    currentLabel: currentValue,
  );
}

/// Opens a searchable bottom sheet to pick an Engineering Reference.
Future<Map<String, dynamic>?> showReferencePickerSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> references,
  String? currentReferenceId,
}) async {
  var query = '';
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF1E2228) : Colors.white;
      return DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (sheetCtx, scrollController) {
          return StatefulBuilder(
            builder: (innerCtx, setSheetState) {
              final q = query.trim().toLowerCase();
              final filtered = references.where((r) {
                if (q.isEmpty) return true;
                final name = (r['name'] ?? '').toString().toLowerCase();
                final code = (r['code'] ?? '').toString().toLowerCase();
                return name.contains(q) || code.contains(q);
              }).toList();

              return Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Select Reference',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: TextField(
                          autofocus: false,
                          onChanged: (v) => setSheetState(() => query = v),
                          decoration: InputDecoration(
                            hintText: 'Search reference name or code...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            isDense: true,
                            filled: true,
                            fillColor: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : const Color(0xFFF3F6F9),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text(
                                  'No matching references found',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 4),
                                itemBuilder: (_, i) {
                                  final r = filtered[i];
                                  final id = (r['id'] ?? '').toString();
                                  final name = (r['name'] ?? '').toString();
                                  final code = (r['code'] ?? '').toString();
                                  final selected = id == currentReferenceId;
                                  return ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    tileColor: selected
                                        ? AppDesignTokens.primaryTeal.withValues(alpha: 0.12)
                                        : null,
                                    title: Text(
                                      name.isNotEmpty ? name : 'Unnamed Reference',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: code.isNotEmpty
                                        ? Text(
                                            code,
                                            style: const TextStyle(fontSize: 12),
                                          )
                                        : null,
                                    trailing: selected
                                        ? const Icon(
                                            Icons.check_circle_rounded,
                                            color: AppDesignTokens.primaryTeal,
                                          )
                                        : null,
                                    onTap: () => Navigator.pop(ctx, r),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    },
  );
}

Future<String?> _showSearchPickerSheet(
  BuildContext context, {
  required String title,
  required List<({String id, String label, String subtitle})> items,
  String? currentLabel,
}) {
  var query = '';
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF1E2228) : Colors.white;
      return DraggableScrollableSheet(
        initialChildSize: 0.68,
        minChildSize: 0.42,
        maxChildSize: 0.9,
        expand: false,
        builder: (sheetCtx, scrollController) {
          return StatefulBuilder(
            builder: (innerCtx, setSheetState) {
              final q = query.trim().toLowerCase();
              final filtered = items.where((item) {
                if (q.isEmpty) return true;
                return item.label.toLowerCase().contains(q) ||
                    item.subtitle.toLowerCase().contains(q);
              }).toList();

              return Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: TextField(
                          onChanged: (v) => setSheetState(() => query = v),
                          decoration: InputDecoration(
                            hintText: 'Search...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            isDense: true,
                            filled: true,
                            fillColor: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : const Color(0xFFF3F6F9),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text('No results found', style: TextStyle(color: Colors.grey)),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                                itemCount: filtered.length,
                                itemBuilder: (_, i) {
                                  final item = filtered[i];
                                  final selected = currentLabel != null &&
                                      currentLabel.trim().toLowerCase() ==
                                          item.label.trim().toLowerCase();
                                  return ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    tileColor: selected
                                        ? AppDesignTokens.primaryTeal.withValues(alpha: 0.12)
                                        : null,
                                    title: Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                    trailing: selected
                                        ? const Icon(
                                            Icons.check_circle_rounded,
                                            color: AppDesignTokens.primaryTeal,
                                          )
                                        : null,
                                    onTap: () => Navigator.pop(ctx, item.label),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    },
  );
}

/// Dialog for selecting `Maintenance Type` and `Assessment Stage`
/// (defaults stage to `After Maintenance`, matching `riqma-webapp`).
Future<MaintenanceSelectionResult?> showMaintenanceDetailsDialog(
  BuildContext context, {
  required List<Map<String, dynamic>> stages,
  required List<Map<String, dynamic>> types,
  String? initialStageId,
  String? initialStageLabel,
  String? initialTypeId,
  String? initialTypeLabel,
}) {
  final effectiveStages =
      stages.isNotEmpty ? stages : AuditSelfReviewConfigs.fallbackStages;
  final effectiveTypes =
      types.isNotEmpty ? types : AuditSelfReviewConfigs.fallbackTypes;

  var selectedStageId = initialStageId ?? '';
  var selectedStageLabel = initialStageLabel ?? '';
  var selectedTypeId = initialTypeId ?? '';
  var selectedTypeLabel = initialTypeLabel ?? '';

  // Match existing stage or default to "After Maintenance".
  final matchedStage = effectiveStages.cast<Map<String, dynamic>?>().firstWhere(
        (s) =>
            (selectedStageId.isNotEmpty &&
                (s!['id'] ?? '').toString() == selectedStageId) ||
            (selectedStageLabel.isNotEmpty &&
                (s!['label'] ?? '').toString().toLowerCase().trim() ==
                    selectedStageLabel.toLowerCase().trim()),
        orElse: () => null,
      );
  if (matchedStage != null) {
    selectedStageId = (matchedStage['id'] ?? '').toString();
    selectedStageLabel = (matchedStage['label'] ?? '').toString();
  } else {
    final defaultAfter = effectiveStages.firstWhere(
      (s) {
        final l = (s['label'] ?? '').toString().toLowerCase();
        final id = (s['id'] ?? '').toString().toUpperCase();
        return l.contains('after') || id.contains('AFTER');
      },
      orElse: () => effectiveStages.first,
    );
    selectedStageId = (defaultAfter['id'] ?? '').toString();
    selectedStageLabel = (defaultAfter['label'] ?? '').toString();
  }

  final matchedType = effectiveTypes.cast<Map<String, dynamic>?>().firstWhere(
        (t) =>
            (selectedTypeId.isNotEmpty &&
                (t!['id'] ?? '').toString() == selectedTypeId) ||
            (selectedTypeLabel.isNotEmpty &&
                (t!['label'] ?? '').toString().toLowerCase().trim() ==
                    selectedTypeLabel.toLowerCase().trim()),
        orElse: () => null,
      );
  if (matchedType != null) {
    selectedTypeId = (matchedType['id'] ?? '').toString();
    selectedTypeLabel = (matchedType['label'] ?? '').toString();
  }

  String? error;

  return showDialog<MaintenanceSelectionResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (innerCtx, setStateDialog) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.build_circle_outlined, color: AppDesignTokens.primaryTeal),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Maintenance Details',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Type of Maintenance *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: effectiveTypes.map((t) {
                        final id = (t['id'] ?? '').toString();
                        final label = (t['label'] ?? '').toString();
                        final selected = selectedTypeId == id;
                        return ChoiceChip(
                          label: Text(label, style: const TextStyle(fontSize: 12.5)),
                          selected: selected,
                          selectedColor: AppDesignTokens.primaryTeal.withValues(alpha: 0.2),
                          labelStyle: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? AppDesignTokens.primaryTeal : null,
                          ),
                          onSelected: (_) {
                            setStateDialog(() {
                              selectedTypeId = id;
                              selectedTypeLabel = label;
                              error = null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Assessment Stage *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: effectiveStages.map((s) {
                        final id = (s['id'] ?? '').toString();
                        final label = (s['label'] ?? '').toString();
                        final selected = selectedStageId == id;
                        return ChoiceChip(
                          label: Text(label, style: const TextStyle(fontSize: 12.5)),
                          selected: selected,
                          selectedColor: const Color(0xFF1565C0).withValues(alpha: 0.18),
                          labelStyle: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? const Color(0xFF1565C0) : null,
                          ),
                          onSelected: (_) {
                            setStateDialog(() {
                              selectedStageId = id;
                              selectedStageLabel = label;
                              error = null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: const TextStyle(color: Color(0xFFC62828), fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.primaryTeal,
                ),
                onPressed: () {
                  if (selectedTypeId.isEmpty || selectedTypeLabel.isEmpty) {
                    setStateDialog(() => error = 'Please select Type of Maintenance.');
                    return;
                  }
                  if (selectedStageId.isEmpty || selectedStageLabel.isEmpty) {
                    setStateDialog(() => error = 'Please select Assessment Stage.');
                    return;
                  }
                  Navigator.pop(
                    ctx,
                    MaintenanceSelectionResult(
                      stageId: selectedStageId,
                      stageLabel: selectedStageLabel,
                      typeId: selectedTypeId,
                      typeLabel: selectedTypeLabel,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );
}

({String prefix, String name}) _parsePersonName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (prefix: 'Mr.', name: '');
  final female = RegExp(r'^(ms|mrs|miss)\.?\s*(.*)$', caseSensitive: false)
      .firstMatch(trimmed);
  if (female != null) {
    return (prefix: 'Ms.', name: female.group(2)?.trim() ?? '');
  }
  final male =
      RegExp(r'^(mr)\.?\s*(.*)$', caseSensitive: false).firstMatch(trimmed);
  if (male != null) {
    return (prefix: 'Mr.', name: male.group(2)?.trim() ?? '');
  }
  return (prefix: 'Mr.', name: trimmed);
}

String _formatPersonName(String prefix, String rawName) {
  final clean = rawName
      .trim()
      .replaceFirst(RegExp(r'^(mr|ms|mrs|miss)\.?\s*', caseSensitive: false), '')
      .trim();
  if (clean.isEmpty) return '';
  return '$prefix $clean';
}

/// Dialog for PM Team Leader + up to 15 Members with `Mr.`/`Ms.` toggle.
Future<PmTeamResult?> showPmTeamDialog(
  BuildContext context, {
  required String initialLeader,
  required List<String> initialMembers,
}) async {
  final leaderParsed = _parsePersonName(initialLeader);
  var leaderPrefix = leaderParsed.prefix;
  final leaderCtrl = TextEditingController(text: leaderParsed.name);
  final memberCtrls = <TextEditingController>[];
  final memberPrefixes = <String>[];
  for (final m in initialMembers) {
    final p = _parsePersonName(m);
    memberPrefixes.add(p.prefix);
    memberCtrls.add(TextEditingController(text: p.name));
  }
  String? error;

  try {
    return await showDialog<PmTeamResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (innerCtx, setStateDialog) {
            Widget prefixToggle(String selected, ValueChanged<String> onChanged) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: ['Mr.', 'Ms.'].map((p) {
                  final active = selected == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      onTap: () => onChanged(p),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: active
                              ? AppDesignTokens.primaryTeal
                              : Colors.grey.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : null,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(Icons.groups_rounded, color: Color(0xFFEA580C)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'PM Team Details',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 440,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Team Leader *',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          prefixToggle(leaderPrefix, (p) => setStateDialog(() => leaderPrefix = p)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: leaderCtrl,
                              decoration: InputDecoration(
                                hintText: 'Leader name',
                                isDense: true,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onChanged: (_) {
                                if (error != null) setStateDialog(() => error = null);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Team Members (${memberCtrls.length}/15)',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          TextButton.icon(
                            onPressed: memberCtrls.length >= 15
                                ? null
                                : () {
                                    setStateDialog(() {
                                      memberPrefixes.add('Mr.');
                                      memberCtrls.add(TextEditingController());
                                    });
                                  },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add'),
                          ),
                        ],
                      ),
                      for (var i = 0; i < memberCtrls.length; i++) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            prefixToggle(
                              memberPrefixes[i],
                              (p) => setStateDialog(() => memberPrefixes[i] = p),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: memberCtrls[i],
                                decoration: InputDecoration(
                                  hintText: 'Member ${i + 1}',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                              onPressed: () {
                                final ctrl = memberCtrls.removeAt(i);
                                memberPrefixes.removeAt(i);
                                ctrl.dispose();
                                setStateDialog(() {});
                              },
                            ),
                          ],
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        Text(error!, style: const TextStyle(color: Color(0xFFC62828), fontSize: 12.5)),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppDesignTokens.primaryTeal),
                  onPressed: () {
                    final formattedLeader = _formatPersonName(leaderPrefix, leaderCtrl.text);
                    if (formattedLeader.isEmpty) {
                      setStateDialog(() => error = 'Team Leader name is required.');
                      return;
                    }
                    final formattedMembers = <String>[];
                    for (var i = 0; i < memberCtrls.length; i++) {
                      final fm = _formatPersonName(memberPrefixes[i], memberCtrls[i].text);
                      if (fm.isNotEmpty) formattedMembers.add(fm);
                    }
                    Navigator.pop(
                      ctx,
                      PmTeamResult(leader: formattedLeader, members: formattedMembers),
                    );
                  },
                  child: const Text('Save Team'),
                ),
              ],
            );
          },
        );
      },
    );
  } finally {
    leaderCtrl.dispose();
    for (final c in memberCtrls) {
      c.dispose();
    }
  }
}

/// Bottom sheet for editing an NC's Action Plan, Root Cause, Target Date,
/// Material Status, PI Number, and PI Date (100% parity with `riqma-webapp`).
Future<ActionPlanResult?> showActionPlanSheet(
  BuildContext context, {
  required Map<String, dynamic> taskMap,
  required AuditSelfReviewConfigs configs,
  required DateTime auditDate,
}) async {
  final planCtrl = TextEditingController(
    text: CanonicalSchema.readActionPlan(taskMap),
  );
  final resolvedRc = CanonicalSchema.readRootCause(taskMap);
  var rootCause = resolvedRc.isNotEmpty ? resolvedRc : null;
  var targetDate = CanonicalSchema.parseDate(taskMap['target_date']);

  final rawMatId = CanonicalSchema.readMaterialStatusId(taskMap);
  final matchedMatById = rawMatId.isNotEmpty
      ? configs.materialStatuses.cast<Map<String, dynamic>?>().firstWhere(
            (m) => (m!['id'] ?? '').toString().trim() == rawMatId,
            orElse: () => null,
          )
      : null;
  final resolvedMatLabel =
      (matchedMatById?['label'] ?? matchedMatById?['name'] ?? '').toString().trim();
  var materialStatus = resolvedMatLabel.isNotEmpty
      ? resolvedMatLabel
      : (taskMap['material_status']?.toString().trim().isNotEmpty == true
          ? taskMap['material_status'].toString().trim()
          : null);

  final piCtrl = TextEditingController(
    text: (taskMap['pi_number'] ?? '').toString().trim(),
  );
  var piDate = CanonicalSchema.parseDate(taskMap['pi_date']);
  final mandatoryPi = configs.rulesConfig.isEnabled('mandatory_pi_status');
  String? error;

  try {
    return await showModalBottomSheet<ActionPlanResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1E2228) : Colors.white;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: StatefulBuilder(
            builder: (innerCtx, setSheetState) {
              final selectedRcIsMaterial = rootCause != null &&
                  (rootCause!.toLowerCase().contains('material') ||
                      configs.rootCauses.any(
                        (r) =>
                            (r['label'] ?? r['name'] ?? '').toString() == rootCause &&
                            r['is_material'] == true,
                      ));
              final showMaterialSection = mandatoryPi || selectedRcIsMaterial;
              final requiresPiNumber = materialStatus != null &&
                  configs.materialStatuses.any(
                    (m) =>
                        (m['label'] ?? m['name'] ?? '').toString().trim() ==
                            materialStatus &&
                        m['requires_pi_number'] == true,
                  );

              return Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                        child: Row(
                          children: [
                            const Icon(Icons.edit_note_rounded, color: AppDesignTokens.primaryTeal),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Define Action Plan',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: planCtrl,
                                minLines: 2,
                                maxLines: 4,
                                maxLength: 100,
                                decoration: InputDecoration(
                                  labelText: 'Action Plan Remark *',
                                  hintText: 'Enter corrective action plan (max 100 chars)',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  const Text(
                                    'Root Cause *',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                  ),
                                  const Spacer(),
                                  if (rootCause != null)
                                    TextButton(
                                      onPressed: () => setSheetState(() {
                                        rootCause = null;
                                        materialStatus = null;
                                        piCtrl.clear();
                                        piDate = null;
                                      }),
                                      child: const Text('Clear', style: TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              if (configs.rootCauses.isEmpty)
                                Text(
                                  'No Root Causes configured in Firebase.',
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: configs.rootCauses.map((rc) {
                                    final label = (rc['label'] ?? rc['name'] ?? '').toString();
                                    final selected = rootCause == label;
                                    return ChoiceChip(
                                      label: Text(label, style: const TextStyle(fontSize: 12)),
                                      selected: selected,
                                      selectedColor: Colors.amber.shade700.withValues(alpha: 0.22),
                                      onSelected: (_) {
                                        setSheetState(() {
                                          if (selected) {
                                            rootCause = null;
                                            materialStatus = null;
                                            piCtrl.clear();
                                            piDate = null;
                                          } else {
                                            rootCause = label;
                                          }
                                          error = null;
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                              const SizedBox(height: 16),
                              InkWell(
                                onTap: () async {
                                  final first = AuditSelfReviewService.dateOnly(auditDate)
                                      .add(const Duration(days: 1));
                                  final initial = targetDate != null && !targetDate!.isBefore(first)
                                      ? targetDate!
                                      : first;
                                  final picked = await showDatePicker(
                                    context: ctx,
                                    initialDate: initial,
                                    firstDate: first,
                                    lastDate: DateTime(2100),
                                    helpText: 'Select Target Date',
                                  );
                                  if (picked != null) {
                                    setSheetState(() {
                                      targetDate = picked;
                                      error = null;
                                    });
                                  }
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: InputDecoration(
                                    labelText: 'Target / Plan Date *',
                                    suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: Text(
                                    targetDate != null
                                        ? DateFormat('dd MMM yyyy').format(targetDate!)
                                        : 'Tap to select target date',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: targetDate != null ? null : Colors.grey.shade500,
                                    ),
                                  ),
                                ),
                              ),
                              if (showMaterialSection) ...[
                                const SizedBox(height: 16),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1565C0).withValues(alpha: isDark ? 0.14 : 0.06),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFF1565C0).withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        mandatoryPi ? 'Material Status *' : 'Material Status',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1565C0),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: configs.materialStatuses.map((ms) {
                                          final label = (ms['label'] ?? ms['name'] ?? '').toString();
                                          final selected = materialStatus == label;
                                          return ChoiceChip(
                                            label: Text(label, style: const TextStyle(fontSize: 12)),
                                            selected: selected,
                                            selectedColor: const Color(0xFF1565C0).withValues(alpha: 0.2),
                                            onSelected: (_) {
                                              setSheetState(() {
                                                materialStatus = selected ? null : label;
                                                error = null;
                                              });
                                            },
                                          );
                                        }).toList(),
                                      ),
                                      if (requiresPiNumber || piCtrl.text.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        TextField(
                                          controller: piCtrl,
                                          decoration: InputDecoration(
                                            labelText: requiresPiNumber ? 'PI Number *' : 'PI Number',
                                            isDense: true,
                                            filled: true,
                                            fillColor: bg,
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        InkWell(
                                          onTap: () async {
                                            final picked = await showDatePicker(
                                              context: ctx,
                                              initialDate: piDate ?? DateTime.now(),
                                              firstDate: DateTime(2020),
                                              lastDate: DateTime(2100),
                                              helpText: 'Select PI Date',
                                            );
                                            if (picked != null) {
                                              setSheetState(() => piDate = picked);
                                            }
                                          },
                                          child: InputDecorator(
                                            decoration: InputDecoration(
                                              labelText: 'PI Date (Optional)',
                                              isDense: true,
                                              filled: true,
                                              fillColor: bg,
                                              suffixIcon: const Icon(Icons.event_rounded, size: 18),
                                              border: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                            ),
                                            child: Text(
                                              piDate != null
                                                  ? DateFormat('dd MMM yyyy').format(piDate!)
                                                  : 'Select PI Date',
                                              style: const TextStyle(fontSize: 13),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              if (error != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  error!,
                                  style: const TextStyle(
                                    color: Color(0xFFC62828),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Cancel'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppDesignTokens.primaryTeal,
                                ),
                                onPressed: () {
                                  final planText = planCtrl.text.trim();
                                  if (planText.isEmpty) {
                                    setSheetState(() => error = 'Action Plan is required.');
                                    return;
                                  }
                                  if (rootCause == null || rootCause!.trim().isEmpty) {
                                    setSheetState(() => error = 'Root Cause selection is required.');
                                    return;
                                  }
                                  if (targetDate == null) {
                                    setSheetState(() => error = 'Target Date is required.');
                                    return;
                                  }
                                  if (mandatoryPi &&
                                      (materialStatus == null || materialStatus!.trim().isEmpty)) {
                                    setSheetState(() => error = 'Material Status is required.');
                                    return;
                                  }
                                  if (requiresPiNumber && piCtrl.text.trim().isEmpty) {
                                    setSheetState(() => error = 'PI Number is required for "$materialStatus".');
                                    return;
                                  }

                                  final matchedRc = configs.rootCauses.firstWhere(
                                    (r) => (r['label'] ?? r['name'] ?? '').toString() == rootCause,
                                    orElse: () => const <String, dynamic>{},
                                  );
                                  final matchedMs = configs.materialStatuses.firstWhere(
                                    (m) => (m['label'] ?? m['name'] ?? '').toString() == materialStatus,
                                    orElse: () => const <String, dynamic>{},
                                  );

                                  Navigator.pop(
                                    ctx,
                                    ActionPlanResult(
                                      actionPlan: planText,
                                      rootCause: rootCause,
                                      rootCauseId: (matchedRc['id'] ?? '').toString().trim(),
                                      targetDate: Timestamp.fromDate(targetDate!),
                                      materialStatus: materialStatus,
                                      materialStatusId: (matchedMs['id'] ?? '').toString().trim(),
                                      piNumber: piCtrl.text.trim(),
                                      piDate: piDate != null ? Timestamp.fromDate(piDate!) : null,
                                    ),
                                  );
                                },
                                child: const Text('Save Action Plan'),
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
        );
      },
    );
  } finally {
    planCtrl.dispose();
    piCtrl.dispose();
  }
}

/// Shows missing submission details grouped cleanly with one-tap Jump/Fix actions.
Future<void> showMissingDetailsSheet(
  BuildContext context, {
  required AuditSelfReviewValidationReport report,
  required ValueChanged<AuditMissingDetail> onResolve,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF1E2228) : Colors.white;
      return DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, scrollController) {
          return Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.checklist_rounded, color: Colors.orange.shade800, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Complete Required Details',
                                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${report.missingDetails.length} item(s) remaining • ${report.readyNcTasks}/${report.totalNcTasks} NCs ready',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      itemCount: report.missingDetails.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final item = report.missingDetails[i];
                        return Material(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.pop(ctx);
                              onResolve(item);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.badgeText,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.orange.shade900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.description,
                                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right_rounded, color: Colors.grey),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Preview dialog showing 15-point score summary, NC breakdown, metadata & PM team
/// before sending to Manager (parity with `riqma-webapp` Audit Summary Report).
Future<bool?> showAuditSummaryPreviewDialog(
  BuildContext context, {
  required Map<String, dynamic> auditDoc,
  required AuditSelfReviewConfigs configs,
  required bool showSendButton,
}) {
  final rawAuditData = AuditSelfReviewService.deepCopyAuditData(auditDoc['audit_data']);
  final score = ManagerMisSyncService.computeScoreSummary(
    auditData: rawAuditData,
    workmanPenaltyByNcCategory: configs.workmanPenaltyByNcCategory,
    scoringConfig: ManagerMisSyncService.instance.cachedScoringConfig,
  );
  final site = CanonicalSchema.readSiteName(auditDoc);
  final turbine = CanonicalSchema.readTurbineId(auditDoc);

  Widget statPill(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '—',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Audit Summary Report', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(
            '$site • $turbine',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: Colors.grey.shade600),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  statPill('Overall / 15', score.overallScore.toStringAsFixed(2), AppDesignTokens.primaryTeal),
                  const SizedBox(width: 8),
                  statPill('Workman / 15', score.workmanScore.toStringAsFixed(2), const Color(0xFF1565C0)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  statPill('Overall %', '${score.overallCompliance.toStringAsFixed(1)}%', const Color(0xFF2E7D32)),
                  const SizedBox(width: 8),
                  statPill('Workman %', '${score.workmanCompliance.toStringAsFixed(1)}%', const Color(0xFF00695C)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  statPill('CF', '${score.cfCount}', const Color(0xFFC62828)),
                  const SizedBox(width: 6),
                  statPill('MCF', '${score.mcfCount}', const Color(0xFF1565C0)),
                  const SizedBox(width: 6),
                  statPill('Aobs', '${score.aobsCount}', Colors.amber.shade800),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  statPill('OK', '${score.okCount}', const Color(0xFF2E7D32)),
                  const SizedBox(width: 6),
                  statPill('Open NC', '${score.openNcCount}', const Color(0xFFC62828)),
                  const SizedBox(width: 6),
                  statPill('CDA', '${score.onSpotClosedCount}', Colors.teal),
                ],
              ),
              const Divider(height: 22),
              infoRow('Customer', (auditDoc['customer_name'] ?? '').toString()),
              infoRow('Make / Rating', '${auditDoc['turbine_make'] ?? ''} • ${auditDoc['wtg_rating'] ?? ''}'),
              infoRow('Maintenance', (auditDoc['maintenance_type'] ?? '').toString()),
              infoRow('Stage', (auditDoc['assessment_stage'] ?? '').toString()),
              infoRow('PM Leader', (auditDoc['pm_team_leader'] ?? '').toString()),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(showSendButton ? 'Back' : 'Close'),
        ),
        if (showSendButton)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppDesignTokens.primaryTeal),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.send_rounded, size: 17),
            label: const Text('Send for Review'),
          ),
      ],
    ),
  );
}

/// Dialog prompting for the mandatory auditor remark when sending to Manager.
Future<String?> showSubmissionRemarkDialog(BuildContext context) async {
  final ctrl = TextEditingController();
  String? error;
  try {
    return await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (innerCtx, setStateDialog) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.send_rounded, color: AppDesignTokens.primaryTeal),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Send to Manager',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add a short submission remark for the Manager before sending this audit for approval.',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  minLines: 2,
                  maxLines: 4,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Submission Remark *',
                    hintText: 'e.g., All NC details & action plans verified',
                    errorText: error,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppDesignTokens.primaryTeal),
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isEmpty) {
                  setStateDialog(() => error = 'Please enter a remark to continue.');
                  return;
                }
                Navigator.pop(ctx, text);
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  } finally {
    ctrl.dispose();
  }
}

/// Shows chronological Manager/Auditor remarks history for an audit submission.
Future<void> showMasterRemarksHistorySheet(
  BuildContext context, {
  required List<Map<String, dynamic>> remarks,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF1E2228) : Colors.white;
      return DraggableScrollableSheet(
        initialChildSize: 0.58,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        expand: false,
        builder: (_, scrollController) => Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.forum_outlined, color: AppDesignTokens.primaryTeal),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Review Remarks History',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: remarks.isEmpty
                      ? const Center(
                          child: Text('No remarks yet', style: TextStyle(color: Colors.grey)),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.all(16),
                          itemCount: remarks.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final entry = remarks[remarks.length - 1 - i];
                            final role = (entry['authorRole'] ?? 'auditor').toString().toLowerCase();
                            final isManager = role == 'manager';
                            final name = (entry['authorName'] ?? (isManager ? 'Manager' : 'Auditor')).toString();
                            final text = (entry['remark'] ?? '').toString();
                            final ts = CanonicalSchema.parseDate(entry['timestamp']);
                            final accent = isManager ? const Color(0xFFB91C1C) : AppDesignTokens.primaryTeal;

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: isDark ? 0.14 : 0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: accent.withValues(alpha: 0.25)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          isManager ? 'MANAGER' : 'AUDITOR',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          name,
                                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (ts != null)
                                        Text(
                                          DateFormat('dd MMM, hh:mm a').format(ts),
                                          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35)),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
