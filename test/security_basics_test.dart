import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/utils/helpers.dart';

void main() {
  test('new records default to a manually reviewable state, not active', () {
    const device = Device(
      modemId: 'MODEM-100',
      vlanId: '12',
      customerName: 'عميل تجريبي',
      phone: '',
      location: 'القطاع الأول',
      model: 'موديل حر',
      installDate: '2026-12-13',
    );

    expect(device.status, DeviceStatus.monitoring);
    expect(device.toMap()['password'], isEmpty);
    expect(device.toMap()['ipAddress'], isEmpty);
  });

  test('all manual statuses have distinct labels and survive database mapping',
      () {
    for (final status in DeviceStatus.values) {
      final original = Device(
        modemId: 'MODEM-${status.name}',
        vlanId: '20',
        customerName: 'عميل',
        phone: '',
        location: 'الموقع',
        model: 'جهاز',
        installDate: '2026-12-13',
        status: status,
        notes: 'ملاحظة ${status.name}',
      );

      final loaded = Device.fromMap(original.toMap());
      expect(loaded.status, status);
      expect(loaded.notes, original.notes);
      expect(statusText(status), isNotEmpty);
      expect(statusDescription(status), isNotEmpty);
    }
    expect(DeviceStatus.values.map(statusText).toSet(), hasLength(5));
  });

  test('old records without a status migrate to monitoring', () {
    final oldRow = Device.fromMap({
      'ssid': 'legacy-device',
      'vlanId': '8',
      'username': 'عميل قديم',
      'location': 'موقع قديم',
      'deviceType': 'راوتر',
      'installDate': '2024-01-01',
    });

    expect(oldRow.modemId, 'legacy-device');
    expect(oldRow.customerName, 'عميل قديم');
    expect(oldRow.status, DeviceStatus.monitoring);
  });
}
