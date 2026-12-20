import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Removes credentials saved by earlier releases, which no longer connect to a router.
class LegacyRouterCleanup {
  static const _secureKey = 'router_config_secure_v1';
  static const _legacyKeys = [
    'router_host',
    'router_port',
    'router_user',
    'router_pass',
  ];

  static Future<void> clear() async {
    try {
      await const FlutterSecureStorage().delete(key: _secureKey);
    } catch (_) {
      // The application remains usable if a platform key store is unavailable.
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      for (final key in _legacyKeys) {
        await preferences.remove(key);
      }
      await preferences.remove('idle_days');
      await preferences.remove('min_activity_kb');
    } catch (_) {
      // Legacy settings are already unused by the new version.
    }
  }
}
