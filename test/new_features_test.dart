import 'package:excel_plus/excel_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/models/inventory_stock.dart';
import 'package:isp_manager/models/material_usage_model.dart';
import 'package:isp_manager/models/purchase_model.dart';
import 'package:isp_manager/screens/purchase_form_screen.dart';
import 'package:isp_manager/services/device_excel_service.dart';
import 'package:isp_manager/services/purchase_excel_service.dart';
import 'package:isp_manager/services/report_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('imports device worksheets using common Arabic column aliases', () {
    final workbook = Excel.createExcel();
    final sheetName = workbook.getDefaultSheet() ?? 'Sheet1';
    workbook.rename(sheetName, 'ورقة1');
    final sheet = workbook['ورقة1'];
    sheet.appendRow([
      'رقم VLAN',
      'اسم الجهاز ',
      'نوع الجهاز',
      'عنوان الـ IP',
      'ماك الجهاز MAC',
      'مكان التركيب',
      'اسم العميل',
      'رقم جوال العميل',
      'حالة الجهاز',
      'تاريخ التركيب',
      'ملاحظة',
    ].map(TextCellValue.new).toList());
    sheet.appendRow([
      '23',
      'Device-A',
      'NETIS',
      '10.0.0.23',
      '',
      'القطاع الأول',
      'عميل اختبار',
      '',
      'موقف ',
      '',
      'ملاحظة اختبار',
    ].map(TextCellValue.new).toList());

    final result = DeviceExcelService.readBytes(workbook.encode()!);

    expect(result.devices, hasLength(1));
    final device = result.devices.single;
    expect(device.ipAddress, '10.0.0.23');
    expect(device.vlanId, '23');
    expect(device.model, 'NETIS');
    expect(device.location, 'القطاع الأول');
    expect(device.status, DeviceStatus.stopped);
    expect(device.notes, 'ملاحظة اختبار\nاسم الجهاز: Device-A');
    expect(device.macAddress, isEmpty);
    expect(result.skippedRows, 0);
  });

  test('device Excel keeps blank VLAN in its fixed column and round-trips MAC',
      () {
    const device = Device(
      ipAddress: '192.168.1.22',
      macAddress: 'AA:BB:CC:DD:EE:FF',
      broadcastType: BroadcastType.streets,
      vlanId: '',
      customerName: 'عميل اختبار',
      phone: '',
      location: 'القطاع أ',
      model: 'موديل',
      password: 'secret-xlsx-password',
      installDate: '2026-12-18',
    );

    final bytes = DeviceExcelService.createBytes([device]);
    final result = DeviceExcelService.readBytes(bytes);

    expect(result.devices, hasLength(1));
    expect(result.devices.single.macAddress, device.macAddress.toLowerCase());
    expect(result.devices.single.broadcastType, BroadcastType.streets);
    expect(result.devices.single.vlanId, isEmpty);
    expect(result.devices.single.customerName, device.customerName);
    expect(result.skippedRows, 0);
    final sheet = Excel.decodeBytes(bytes).tables.values.first;
    expect(sheet.rows[1][3]?.value?.toString() ?? '', isEmpty);
    expect(sheet.rows[1][4]?.value?.toString(), 'عميل اختبار');
    final exportedText = sheet.rows
        .expand((row) => row)
        .map((cell) => cell?.value.toString() ?? '')
        .join('|');
    expect(exportedText, isNot(contains('secret-xlsx-password')));
  });

  test('purchase totals follow the selected purchase category', () {
    const cable = Purchase(
      category: PurchaseCategory.cable,
      purchaseDate: '2026-12-18',
      lengthMeters: '120',
      meterPrice: '2.5',
    );
    const switches = Purchase(
      category: PurchaseCategory.networkSwitch,
      purchaseDate: '2026-12-18',
      quantity: '3',
      unitPrice: '15',
    );
    const broadcast = Purchase(
      category: PurchaseCategory.broadcastDevice,
      purchaseDate: '2026-12-18',
      unitPrice: '60',
    );
    const broadcastBatch = Purchase(
      category: PurchaseCategory.broadcastDevice,
      purchaseDate: '2026-12-18',
      quantity: '4',
      unitPrice: '60',
    );

    expect(cable.total, 300);
    expect(switches.total, 45);
    expect(broadcast.total, 60);
    expect(broadcastBatch.total, 240);
    expect(Purchase.fromMap(broadcastBatch.toMap()).total, 240);
    expect(Purchase.fromMap(cable.toMap()).total, 300);
  });

  test('inventory stock only permits positive use within the available balance',
      () {
    expect(InventoryStock.remaining(purchased: 300, used: 25.5), 274.5);
    expect(
        InventoryStock.canConsume(purchased: 300, used: 25.5, requested: 274.5),
        isTrue);
    expect(
        InventoryStock.canConsume(
            purchased: 300, used: 25.5, requested: 274.51),
        isFalse);
    expect(InventoryStock.canConsume(purchased: 4, used: 4, requested: 1),
        isFalse);
    expect(InventoryStock.canConsume(purchased: 4, used: 0, requested: 0),
        isFalse);
    expect(InventoryStock.remaining(purchased: 4, used: 7), 0);
  });

  test('inventory minimum alert boundary is inclusive and disabled at zero',
      () {
    expect(InventoryStock.isLow(available: 2, minimum: 2), isTrue);
    expect(InventoryStock.isLow(available: 1, minimum: 2), isTrue);
    expect(InventoryStock.isLow(available: 2.01, minimum: 2), isFalse);
    expect(InventoryStock.isLow(available: 0, minimum: 0), isFalse);
  });

  test('usage records preserve network, date-time, and field location', () {
    const usage = MaterialUsage(
      id: 9,
      networkId: 3,
      purchaseId: 44,
      quantityUsed: '12.5',
      usedAt: '2026-12-19T01:20:00.000',
      location: 'المنطقة الشرقية / نقطة 4',
      notes: 'تمديد إلى السطح',
    );
    final map = usage.toMap();
    expect(map['networkId'], 3);
    expect(map['usedAt'], usage.usedAt);
    expect(map['location'], usage.location);
  });

  test('report date filter includes both boundary dates and rejects invalids',
      () {
    final from = DateTime(2026, 12, 1, 23);
    final to = DateTime(2026, 12, 19, 1);
    expect(ReportExportService.isInRange('2026-12-01', from, to), isTrue);
    expect(
        ReportExportService.isInRange('2026-12-19T00:05:00', from, to), isTrue);
    expect(ReportExportService.isInRange('2026-11-30', from, to), isFalse);
    expect(ReportExportService.isInRange('not-a-date', from, to), isFalse);
  });

  test('report PDF generation accepts older inventory and linked usage',
      () async {
    const oldPurchase = Purchase(
      id: 44,
      networkId: 2,
      category: PurchaseCategory.cable,
      purchaseDate: '2025-01-01',
      cableType: 'FTP',
      lengthMeters: '100',
      meterPrice: '2',
      minimumQuantity: '20',
    );
    final bytes = await ReportExportService.createPdfBytes(
      networkName: 'شبكة الاختبار',
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 19),
      devices: const [],
      purchases: const [],
      allInventoryPurchases: const [oldPurchase],
      usages: const [
        MaterialUsage(
          networkId: 2,
          purchaseId: 44,
          quantityUsed: '12',
          usedAt: '2026-12-10T10:00:00',
          location: 'نقطة الاختبار',
        ),
      ],
      remaining: const {44: 88},
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('purchase Excel exports stable columns and preserves blank details', () {
    const purchase = Purchase(
      category: PurchaseCategory.box,
      purchaseDate: '2026-12-18',
      boxSize: '20x30',
      quantity: '4',
      unitPrice: '5',
    );
    final bytes = PurchaseExcelService.createBytes([purchase]);

    expect(bytes, isNotEmpty);
    expect(PurchaseExcelService.headers, contains('نوع السلك'));
    expect(PurchaseExcelService.headers, contains('الإجمالي'));
    expect(PurchaseExcelService.headers, contains('حالة السجل'));

    const demo = Purchase(
      category: PurchaseCategory.other,
      purchaseDate: '2026-12-18',
      quantity: '1',
      unitPrice: '10',
      isDemo: true,
    );
    expect(Purchase.fromMap(demo.toMap()).isDemo, isTrue);
    final demoSheet = Excel.decodeBytes(
      PurchaseExcelService.createBytes([demo]),
    ).tables.values.first;
    expect(demoSheet.rows[1][14]?.value?.toString(), 'تجريبي');
  });

  testWidgets('purchase form changes detailed fields by selected category',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PurchaseFormScreen()),
    );

    expect(find.text('نوع الجهاز'), findsOneWidget);
    expect(find.text('الكمية'), findsOneWidget);
    await tester.tap(find.text('أجهزة البث').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أسلاك').last);
    await tester.pumpAndSettle();

    expect(find.text('نوع السلك'), findsOneWidget);
    expect(find.text('كمية المتر'), findsOneWidget);
    expect(find.text('سعر المتر'), findsOneWidget);
  });
}
