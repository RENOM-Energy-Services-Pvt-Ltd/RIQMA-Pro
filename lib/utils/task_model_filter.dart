import 'package:cloud_firestore/cloud_firestore.dart';

/// Returns `true` when [taskData] is applicable to [turbineModelId] (or
/// optionally legacy [turbineModelName]).
///
/// Priority matches `riqma-webapp`:
/// 1. Empty [turbineModelId] -> allowed.
/// 2. `is_all_models == true` -> allowed for all models.
/// 3. Explicit `target_models` list -> allowed ONLY if it contains
///    [turbineModelId] (or non-empty [turbineModelName]); an empty list `[]`
///    (unlinked task) or list for other models returns `false`.
/// 4. Legacy `turbinemodel_ref` -> must match [turbineModelId].
/// 5. Legacy `model_id` -> must match [turbineModelId] or [turbineModelName].
/// 6. Pure legacy task with no task-level model metadata -> allowed (inherits
///    parent sub-category applicability already checked by the caller).
bool isTaskApplicableToModel(
  Map<String, dynamic> taskData,
  String turbineModelId, {
  String? turbineModelName,
}) {
  final targetId = turbineModelId.trim();
  if (targetId.isEmpty) return true;

  if (taskData['is_all_models'] == true) {
    return true;
  }

  if (taskData.containsKey('target_models') &&
      taskData['target_models'] is List) {
    final targets = (taskData['target_models'] as List)
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (targets.contains(targetId)) return true;
    final name = turbineModelName?.trim() ?? '';
    if (name.isNotEmpty && targets.contains(name)) return true;
    return false;
  }

  final rawRef = taskData['turbinemodel_ref'];
  if (rawRef is DocumentReference) {
    return rawRef.id == targetId;
  }

  final legacyModelId = taskData['model_id']?.toString().trim() ?? '';
  if (legacyModelId.isNotEmpty) {
    if (legacyModelId == targetId) return true;
    final name = turbineModelName?.trim() ?? '';
    return name.isNotEmpty && legacyModelId == name;
  }

  return true;
}
