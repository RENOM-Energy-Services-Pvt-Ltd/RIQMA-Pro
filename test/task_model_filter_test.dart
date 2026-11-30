import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/utils/task_model_filter.dart';

void main() {
  group('isTaskApplicableToModel', () {
    test('allows task when is_all_models is true even with empty target_models', () {
      expect(
        isTaskApplicableToModel(
          {'is_all_models': true, 'target_models': <String>[]},
          'g97_id',
        ),
        isTrue,
      );
    });

    test('excludes unlinked task with explicit empty target_models', () {
      expect(
        isTaskApplicableToModel(
          {'target_models': <String>[], 'is_all_models': false},
          'g97_id',
        ),
        isFalse,
      );
    });

    test('includes matching model ID and excludes non-matching models', () {
      final data = {
        'target_models': ['g97_id', 'e53_id'],
        'is_all_models': false,
      };
      expect(isTaskApplicableToModel(data, 'g97_id'), isTrue);
      expect(isTaskApplicableToModel(data, 'ltw80_id'), isFalse);
    });

    test('matches legacy model name stored inside target_models', () {
      final data = {
        'target_models': ['G97'],
      };
      expect(
        isTaskApplicableToModel(data, 'doc_g97', turbineModelName: 'G97'),
        isTrue,
      );
      expect(
        isTaskApplicableToModel(data, 'doc_ltw80', turbineModelName: 'LTW80'),
        isFalse,
      );
    });

    test('checks legacy model_id string when present', () {
      expect(
        isTaskApplicableToModel({'model_id': 'g97_id'}, 'g97_id'),
        isTrue,
      );
      expect(
        isTaskApplicableToModel({'model_id': 'ltw80_id'}, 'g97_id'),
        isFalse,
      );
    });

    test('allows pure legacy task with no task-level model metadata', () {
      expect(
        isTaskApplicableToModel({'title': 'Check bolt torque'}, 'g97_id'),
        isTrue,
      );
    });
  });
}
