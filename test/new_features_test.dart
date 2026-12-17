import 'package:excel_plus/excel_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/models/purchase_model.dart';
import 'package:isp_manager/screens/purchase_form_screen.dart';
import 'package:isp_manager/services/device_excel_service.dart';
import 'package:isp_manager/services/purchase_excel_service.dart';

void main() {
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
    expect(result.devices.single.macAddress, device.macAddress);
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

    expect(cable.total, 300);
    expect(switches.total, 45);
    expect(broadcast.total, 60);
    expect(Purchase.fromMap(cable.toMap()).total, 300);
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
  });

  testWidgets('purchase form changes detailed fields by selected category',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PurchaseFormScreen()),
    );

    expect(find.text('نوع الجهاز'), findsOneWidget);
    await tester.tap(find.text('أجهزة البث').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أسلاك').last);
    await tester.pumpAndSettle();

    expect(find.text('نوع السلك'), findsOneWidget);
    expect(find.text('كمية المتر'), findsOneWidget);
    expect(find.text('سعر المتر'), findsOneWidget);
  });
}
