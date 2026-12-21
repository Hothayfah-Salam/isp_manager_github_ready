import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/services/export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const device = Device(
    ipAddress: '192.168.1.42',
    vlanId: '18',
    customerName: 'عميل تجريبي',
    phone: '0770000000',
    location: 'القطاع الشرقي',
    model: 'موديل غير مقيد',
    installDate: '2026-12-13',
    status: DeviceStatus.followUp,
    notes: 'موعد متابعة، اتصال بالعميل',
    password: 'secret-test-password',
  );

  test('CSV is UTF-8 with BOM and quotes commas and Arabic text', () {
    final bytes = ExportService.createCsvBytes([device]);
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    final csv = utf8.decode(bytes.sublist(3));
    expect(csv, contains('عنوان IP الجهاز'));
    expect(csv, contains('192.168.1.42'));
    expect(csv, isNot(contains('secret-test-password')));
    expect(csv, contains('عميل تجريبي'));
    expect(csv, contains('محتاج متابعة وسحب'));
    expect(csv, contains('"موعد متابعة، اتصال بالعميل"'));
  });

  test('PDF bytes are generated for Arabic records', () async {
    final bytes = await ExportService.createPdfBytes([device]);
    expect(bytes.length, greaterThan(1000));
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(ascii.decode(bytes, allowInvalid: true),
        isNot(contains('secret-test-password')));
  });
}
