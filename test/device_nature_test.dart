import 'package:flutter_test/flutter_test.dart';

import 'package:makari_networks/models/entities.dart';
import 'package:makari_networks/services/device_service.dart';

/// The add-device form is unified: the owner picks the broadcast nature
/// (منزلي / شوارع) and that decides the recorded device kind. These tests
/// pin the label/manufacturer contract behind that form and the devices
/// screen filters.
void main() {
  test('broadcast nature labels are منزلي and شوارع', () {
    expect(BroadcastType.home.label, 'منزلي');
    expect(BroadcastType.streets.label, 'شوارع');
  });

  test('manufacturer list offers UBNT (not the old VBNT spelling)', () {
    expect(broadcastManufacturers, contains('UBNT'));
    expect(broadcastManufacturers, isNot(contains('VBNT')));
  });

  test('follow-up status is labelled متابعة وسحب', () {
    expect(DeviceStatus.followUp.label, 'متابعة وسحب');
  });

  test('device filter carries the status name used by the dropdown', () {
    const filter = DeviceFilter(
      kind: DeviceKind.broadcast,
      status: DeviceStatus.followUp,
    );
    expect(filter.status, DeviceStatus.followUp);
    expect(filter.status!.name, 'followUp');
  });

  test(
    'home device display name is its device number, not its client name',
    () {
      const device = Device(
        uuid: 'home-device',
        networkId: 1,
        kind: DeviceKind.home,
        name: 'HOME-021',
        clientName: 'عميل تجريبي',
      );
      expect(DeviceService.displayName(device), 'HOME-021');
    },
  );

  test('legacy home device number is recovered from deviceType', () {
    const device = Device(
      uuid: 'legacy-home-device',
      networkId: 1,
      kind: DeviceKind.home,
      name: 'عميل قديم',
      clientName: 'عميل قديم',
      deviceType: 'HOME-OLD-7',
    );
    expect(DeviceService.displayName(device), 'HOME-OLD-7');
  });
}
