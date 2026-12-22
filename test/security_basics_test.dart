import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/utils/helpers.dart';

void main() {
  test('new records default to a manually reviewable state, not active', () {
    const device = Device(
      ipAddress: '192.168.1.100',
      vlanId: '12',
      customerName: 'عميل تجريبي',
      phone: '',
      location: 'القطاع الأول',
      model: 'موديل حر',
      installDate: '2026-12-13',
    );

    expect(device.status, DeviceStatus.monitoring);
    expect(device.toMap()['password'], isEmpty);
    expect(device.toMap()['ipAddress'], '192.168.1.100');
  });

  test('MAC, broadcast type, and empty VLAN survive device mapping', () {
    const device = Device(
      ipAddress: '',
      macAddress: 'AA:BB:CC:DD:EE:FF',
      broadcastType: BroadcastType.streets,
      vlanId: '',
      customerName: 'عميل',
      phone: '',
      location: 'الموقع',
      model: 'جهاز',
      installDate: '2026-12-18',
    );

    final loaded = Device.fromMap(device.toMap());
    expect(loaded.macAddress, device.macAddress);
    expect(loaded.broadcastType, BroadcastType.streets);
    expect(loaded.vlanId, isEmpty);
  });

  test('all manual statuses have distinct labels and survive database mapping',
      () {
    for (final status in DeviceStatus.values) {
      final original = Device(
        ipAddress: '192.168.1.10',
        vlanId: '20',
        customerName: 'عميل',
        phone: '',
        location: 'الموقع',
        model: 'جهاز',
        installDate: '2026-12-13',
        status: status,
        notes: 'ملاحظة ${status.name}',
        password: 'secret-${status.name}',
      );

      final loaded = Device.fromMap(original.toMap());
      expect(loaded.status, status);
      expect(loaded.notes, original.notes);
      expect(loaded.ipAddress, original.ipAddress);
      expect(loaded.password, original.password);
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

    expect(oldRow.ipAddress, 'legacy-device');
    expect(oldRow.customerName, 'عميل قديم');
    expect(oldRow.status, DeviceStatus.monitoring);
  });
}
