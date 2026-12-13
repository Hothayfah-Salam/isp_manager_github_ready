import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/services/settings_service.dart';

void main() {
  group('RouterConfig', () {
    test('does not allow the default blank credentials', () {
      expect(AppSettings.defaults().router.isComplete, isFalse);
    });

    test('requires a non-empty password', () {
      const config = RouterConfig(
        host: '10.10.0.1',
        port: 8728,
        username: 'monitor',
        password: '',
      );
      expect(config.isComplete, isFalse);
    });

    test('accepts complete credentials for the configured VPN route', () {
      const config = RouterConfig(
        host: '10.10.0.1',
        port: 8728,
        username: 'monitor',
        password: 'not-a-real-secret',
      );
      expect(config.isComplete, isTrue);
    });

    test('rejects a public IPv4 address before any socket connection', () {
      const config = RouterConfig(
        host: '203.0.113.20',
        port: 8728,
        username: 'monitor',
        password: 'not-a-real-secret',
      );
      expect(config.isComplete, isFalse);
    });
  });

  test('marks a device idle from its last recorded activity', () {
    final device = Device(
      ssid: 'test-device',
      vlanId: '10',
      ipAddress: '192.168.88.10',
      username: 'client',
      password: 'not-a-real-secret',
      location: 'test',
      clientPhone: '00000000',
      deviceType: 'راوتر',
      installDate: DateTime.now().toIso8601String(),
      lastActiveDate:
          DateTime.now().subtract(const Duration(days: 10)).toIso8601String(),
    );
    expect(device.isIdle(7), isTrue);
    expect(device.isIdle(14), isFalse);
  });
}
