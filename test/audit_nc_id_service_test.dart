import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/services/audit_nc_id_service.dart';
import 'package:riqma_pro/utils/canonical_schema.dart';

void main() {
  test('RIQMA-Pro generates conflict-free Reference-ordered NC IDs for Not OK only', () {
    final catalog = MasterOrderingCatalog.buildFromRawLists(
      references: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'ref_2', 'order': 2, 'name': 'Second Ref'},
        <String, dynamic>{'id': 'ref_1', 'order': 1, 'name': 'First Ref'},
      ],
      mainCategories: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'cat_a', 'sort_order': 1, 'name': 'Nacelle'},
        <String, dynamic>{'id': 'cat_b', 'sort_order': 2, 'name': 'Tower'},
      ],
      subCategories: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'sub_a',
          'sort_order': 1,
          'name': 'Gearbox',
          'main_category_id': 'cat_a',
        },
        <String, dynamic>{
          'id': 'sub_b',
          'sort_order': 1,
          'name': 'Ladder',
          'main_category_id': 'cat_b',
        },
      ],
      tasks: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 't1',
          'sort_order': 1,
          'task': 'Oil leak',
          'sub_category_id': 'sub_a',
        },
        <String, dynamic>{
          'id': 't2',
          'sort_order': 1,
          'task': 'Safety rail',
          'sub_category_id': 'sub_b',
        },
      ],
    );

    final assigned = AuditNcIdService.assignAndSyncNcUniqueIds(
      auditDataMap: <String, dynamic>{
        't1': <String, dynamic>{
          'status': 'Not OK',
          'reference_id': 'ref_2',
          'main_category_id': 'cat_a',
        },
        't2': <String, dynamic>{
          'status': 'OK',
          'reference_id': 'ref_1',
          'main_category_id': 'cat_b',
        },
      },
      turbineName: 'BWFBT33',
      auditDate: DateTime(2026, 3, 21),
      auditSeq: 1,
      catalog: catalog,
    );

    expect(assigned['t1'][CanonicalSchema.ncUniqueId], 'NC-BWFBT33-0326-01-R02-M01-T001');
    expect(assigned['t2'][CanonicalSchema.ncUniqueId], isNull);
  });
}
