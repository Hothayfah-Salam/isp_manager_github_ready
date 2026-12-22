import 'dart:convert';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/models/distribution_models.dart';
import 'package:isp_manager/models/purchase_model.dart';
import 'package:isp_manager/services/alerts_service.dart';
import 'package:isp_manager/services/backup_service.dart';
import 'package:isp_manager/services/device_excel_service.dart';
import 'package:isp_manager/utils/validators.dart';

Device _device(
  String name, {
  DeviceStatus status = DeviceStatus.monitoring,
  String since = '',
}) =>
    Device(
      ipAddress: '10.0.0.1',
      vlanId: '',
      phone: '',
      customerName: name,
      location: 'موقع',
      model: 'جهاز',
      installDate: '2026-01-01',
      status: status,
      statusChangedAt: since,
    );

void main() {
  group('validators', () {
    test('MAC addresses are normalised to lowercase colon form', () {
      expect(normalizeMac('AA-BB-CC-DD-EE-FF'), 'aa:bb:cc:dd:ee:ff');
      expect(normalizeMac('aabb.ccdd.eeff'), 'aa:bb:cc:dd:ee:ff');
      expect(normalizeMac('AABBCCDDEEFF'), 'aa:bb:cc:dd:ee:ff');
      expect(normalizeMac(''), '');
      expect(normalizeMac('not a mac'), isNull);
      expect(normalizeMac('AA:BB:CC:DD:EE'), isNull);
    });

    test('IP addresses validate and empty stays empty', () {
      expect(normalizeIp(' 192.168.1.5 '), '192.168.1.5');
      expect(normalizeIp(''), '');
      expect(normalizeIp('300.1.1.1'), isNull);
      expect(normalizeIp('abc'), isNull);
    });

    test('dates accept several spellings, including Arabic digits', () {
      expect(normalizeDate('2026-01-05'), '2026-01-05');
      expect(normalizeDate('05/01/2026'), '2026-01-05');
      expect(normalizeDate('٠٥/٠١/٢٠٢٦'), '2026-01-05');
      expect(normalizeDate('2026-01-05T10:00:00'), '2026-01-05');
      expect(normalizeDate('31/02/2026'), isNull);
      expect(normalizeDate('soon'), isNull);
    });

    test('IPv4 addresses sort numerically', () {
      final ips = ['192.168.1.10', '192.168.1.9', '', '10.0.0.200', '192.168.1.1']
        ..sort(compareIp);
      expect(ips, ['10.0.0.200', '192.168.1.1', '192.168.1.9', '192.168.1.10', '']);
    });

    test('CSV cells cannot start a spreadsheet formula', () {
      expect(sanitizeCsvCell('=HYPERLINK("http://x")'), startsWith("'="));
      expect(sanitizeCsvCell('+cmd|calc'), startsWith("'+"));
      expect(sanitizeCsvCell('@SUM(A1)'), startsWith("'@"));
      expect(sanitizeCsvCell('-2+3'), startsWith("'-2"));
      expect(sanitizeCsvCell('+967 777 123 456'), '+967 777 123 456');
      expect(sanitizeCsvCell('عميل عادي'), 'عميل عادي');
      expect(sanitizeCsvCell(''), '');
    });
  });

  group('backup container', () {
    final db = Uint8List.fromList(List.generate(5000, (i) => i % 251));

    test('round-trips the database bytes and metadata', () async {
      final bytes = await BackupService.encodeContainer(
          databaseBytes: db, keyEnvelope: 'v1:a:b:c:d', createdAt: '2026-12-19');
      expect(BackupService.isContainer(bytes), isTrue);
      final decoded = await BackupService.decodeContainer(bytes);
      expect(decoded.databaseBytes, db);
      expect(decoded.keyEnvelope, 'v1:a:b:c:d');
      expect(decoded.createdAt, '2026-12-19');
    });

    test('a changed byte or a truncated file is rejected', () async {
      final bytes = await BackupService.encodeContainer(
          databaseBytes: db, keyEnvelope: 'v1:a:b:c:d', createdAt: 'x');
      final tampered = Uint8List.fromList(bytes)..[bytes.length - 10] ^= 0xFF;
      await expectLater(BackupService.decodeContainer(tampered),
          throwsA(isA<FormatException>()));
      await expectLater(
          BackupService.decodeContainer(bytes.sublist(0, bytes.length - 1)),
          throwsA(isA<FormatException>()));
    });

    test('old JSON backups are not mistaken for the new container', () {
      final legacy = utf8.encode('{"format":"makari-network-backup-v1"}');
      expect(BackupService.isContainer(legacy), isFalse);
    });
  });

  group('import preview', () {
    test('every rejected row carries a readable reason and row number', () {
      final workbook = Excel.createExcel();
      final sheet = workbook[workbook.getDefaultSheet() ?? 'Sheet1'];
      sheet.appendRow(
          DeviceExcelService.headers.map((h) => TextCellValue(h)).toList());
      List<CellValue> row(List<String> v) =>
          v.map((e) => TextCellValue(e)).toList();
      sheet.appendRow(row([
        '10.0.0.5', 'AA-BB-CC-DD-EE-FF', 'منزل', '', 'عميل', '', 'القطاع', 'مودم',
        'نشط', '05/01/2026', ''
      ]));
      sheet.appendRow(row([
        '999.1.1.1', '', 'منزل', '', 'عميل ثاني', '', 'القطاع', 'مودم', '', '', ''
      ]));
      sheet.appendRow(row(['', '', '', '', '', '', '', '', '', '', '']));
      sheet.appendRow(row([
        '', 'zz', 'منزل', '', '', '', 'القطاع', 'مودم', '', 'بكرا', ''
      ]));
      final result = DeviceExcelService.readBytes(workbook.encode()!);

      expect(result.rows, hasLength(3));
      final ok = result.rows[0];
      expect(ok.isValid, isTrue);
      expect(ok.device!.macAddress, 'aa:bb:cc:dd:ee:ff');
      expect(ok.device!.installDate, '2026-01-05');
      expect(ok.statusGiven, isTrue);

      expect(result.rows[1].isValid, isFalse);
      expect(result.rows[1].rowNumber, 3);
      expect(result.rows[1].errors.single, contains('IP'));

      expect(result.rows[2].rowNumber, 5);
      expect(result.rows[2].errors, hasLength(2));
      expect(result.devices, hasLength(1));
      expect(result.skippedRows, 2);
    });
  });

  group('alerts', () {
    final now = DateTime(2026, 12, 19);

    test('old monitoring and stopped devices are flagged, fresh ones are not',
        () {
      final alerts = AlertsService.deviceAlerts([
        _device('قديم', since: '2026-11-01T00:00:00'),
        _device('جديد', since: '2026-12-18T00:00:00'),
        _device('متوقف',
            status: DeviceStatus.stopped, since: '2026-12-01T00:00:00'),
        _device('نشط', status: DeviceStatus.active, since: '2025-01-01'),
      ], now);
      expect(alerts.map((a) => a.detail).join('|'), contains('قديم'));
      expect(alerts.map((a) => a.detail).join('|'), contains('متوقف'));
      expect(alerts.map((a) => a.detail).join('|'), isNot(contains('جديد')));
      expect(alerts.map((a) => a.detail).join('|'), isNot(contains('نشط')));
    });

    test('full and nearly full switches raise different severities', () {
      final alerts = AlertsService.switchAlerts(const [
        SwitchOccupancy(
            pointId: 1, pointName: 'ن1', switchId: 1, switchName: 'A',
            assignable: 8, used: 8),
        SwitchOccupancy(
            pointId: 1, pointName: 'ن1', switchId: 2, switchName: 'B',
            assignable: 10, used: 9),
        SwitchOccupancy(
            pointId: 1, pointName: 'ن1', switchId: 3, switchName: 'C',
            assignable: 10, used: 2),
      ]);
      expect(alerts, hasLength(2));
      expect(alerts[0].severity, AlertSeverity.critical);
      expect(alerts[1].severity, AlertSeverity.warning);
    });
  });

  group('purchase helpers', () {
    test('unit cost follows the unit stock is measured in', () {
      const cable = Purchase(
          category: PurchaseCategory.cable,
          purchaseDate: '2026-12-01',
          lengthMeters: '100',
          meterPrice: '2',
          currency: 'YER');
      expect(purchasedQuantityOf(cable), 100);
      expect(unitCostOf(cable), 2);
      const boxes = Purchase(
          category: PurchaseCategory.box,
          purchaseDate: '2026-12-01',
          quantity: '10',
          unitPrice: '5');
      expect(unitCostOf(boxes), 5);
      expect(isConsumableCategory(PurchaseCategory.box), isTrue);
      expect(isConsumableCategory(PurchaseCategory.networkSwitch), isFalse);
    });
  });
}
