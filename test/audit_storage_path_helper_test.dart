import 'package:flutter_test/flutter_test.dart';
import 'package:riqma_pro/utils/audit_storage_path_helper.dart';

void main() {
  group('AuditStoragePathHelper', () {
    test('builds exact State / Site / Turbine_Month_Year / Leaf hierarchy', () {
      final base = AuditStoragePathHelper.buildAuditBasePath(
        stateName: 'Madhya Pradesh',
        siteName: 'Betul',
        turbineName: 'BWFBT33',
        auditDate: DateTime(2026, 3, 18),
      );
      expect(base, 'Audit Images/Madhya Pradesh/Betul/BWFBT33_March_2026');

      final obsPath = AuditStoragePathHelper.buildObservationPhotoPath(
        basePath: base,
        ncUniqueId: 'NC-BWFBT33-0326-01-R01-M02-T004',
        auditUniqueId: 'AUD-BWFBT33-0326-01',
        taskKey: 't_1',
        index: 0,
        timestampMs: 1700000000123,
      );
      expect(
        obsPath,
        'Audit Images/Madhya Pradesh/Betul/BWFBT33_March_2026/NC Observation Images/NC-BWFBT33-0326-01-R01-M02-T004_obs_0_1700000000123.jpg',
      );

      final omsClosurePath = AuditStoragePathHelper.buildClosurePhotoPath(
        basePath: base,
        ncUniqueId: 'NC-BWFBT33-0326-01-R01-M02-T004',
        auditUniqueId: 'AUD-BWFBT33-0326-01',
        taskKey: 't_1',
        index: 0,
        timestampMs: 1700000000789,
        suffix: 'oms_closure',
      );
      expect(
        omsClosurePath,
        'Audit Images/Madhya Pradesh/Betul/BWFBT33_March_2026/NC Closure Images/NC-BWFBT33-0326-01-R01-M02-T004_oms_closure_0_1700000000789.jpg',
      );
    });
  });
}
