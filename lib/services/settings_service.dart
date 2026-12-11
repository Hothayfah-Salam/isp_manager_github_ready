import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool isPrivateIpv4(String value) {
  final parts = value.split('.');
  if (parts.length != 4) return false;
  final octets = parts.map(int.tryParse).toList();
  if (octets.any((n) => n == null || n < 0 || n > 255)) return false;
  final a = octets[0]!;
  final b = octets[1]!;
  return a == 10 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 100 && b >= 64 && b <= 127) ||
      (a == 169 && b == 254);
}

class RouterConfig {
  final String host;
  final int port;
  final String username;
  final String password;

  const RouterConfig({
    required this.host,
    required this.port,
    required this.username,
    required this.password,
  });

  bool get isComplete =>
      isPrivateIpv4(host.trim()) &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;
}

class AppSettings {
  final RouterConfig router;

  /// A device with no real traffic increase for more than this many days is "idle".
  final int idleDays;

  /// Minimum traffic increase (KB) between two syncs to count as real usage.
  /// 0 = any increase counts (exactly as specified).
  final int minActivityKb;

  const AppSettings({
    required this.router,
    required this.idleDays,
    required this.minActivityKb,
  });

  factory AppSettings.defaults() => const AppSettings(
        router: RouterConfig(
          host: '192.168.88.1',
          port: 8728,
          username: '',
          password: '',
        ),
        idleDays: 7,
        minActivityKb: 0,
      );
}

class SettingsService {
  static const _routerKey = 'router_config_secure_v1';
  static const _legacyHostKey = 'router_host';
  static const _legacyPortKey = 'router_port';
  static const _legacyUserKey = 'router_user';
  static const _legacyPassKey = 'router_pass';
  static const _kIdle = 'idle_days';
  static const _kMinKb = 'min_activity_kb';
  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static Future<RouterConfig> _loadRouter(SharedPreferences prefs) async {
    final secureJson = await _secureStorage.read(key: _routerKey);
    if (secureJson != null) {
      await prefs.remove(_legacyHostKey);
      await prefs.remove(_legacyPortKey);
      await prefs.remove(_legacyUserKey);
      await prefs.remove(_legacyPassKey);
      final data = jsonDecode(secureJson) as Map<String, dynamic>;
      return RouterConfig(
        host: data['host'] as String? ?? '',
        port: data['port'] as int? ?? 8728,
        username: data['username'] as String? ?? '',
        password: data['password'] as String? ?? '',
      );
    }

    // One-time migration from the former plaintext preferences.
    final legacyPassword = prefs.getString(_legacyPassKey) ?? '';
    final router = RouterConfig(
      host:
          prefs.getString(_legacyHostKey) ?? AppSettings.defaults().router.host,
      port: prefs.getInt(_legacyPortKey) ?? 8728,
      username: prefs.getString(_legacyUserKey) ?? '',
      password: legacyPassword,
    );
    if (prefs.containsKey(_legacyHostKey) ||
        prefs.containsKey(_legacyUserKey) ||
        prefs.containsKey(_legacyPassKey)) {
      await _writeRouter(router);
      await prefs.remove(_legacyHostKey);
      await prefs.remove(_legacyPortKey);
      await prefs.remove(_legacyUserKey);
      await prefs.remove(_legacyPassKey);
    }
    return router;
  }

  static Future<void> _writeRouter(RouterConfig router) async {
    await _secureStorage.write(
      key: _routerKey,
      value: jsonEncode({
        'host': router.host.trim(),
        'port': router.port,
        'username': router.username.trim(),
        'password': router.password,
      }),
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      router: await _loadRouter(prefs),
      idleDays: prefs.getInt(_kIdle) ?? AppSettings.defaults().idleDays,
      minActivityKb:
          prefs.getInt(_kMinKb) ?? AppSettings.defaults().minActivityKb,
    );
  }

  static Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeRouter(settings.router);
    await prefs.remove(_legacyPassKey);
    await prefs.remove(_legacyHostKey);
    await prefs.remove(_legacyPortKey);
    await prefs.remove(_legacyUserKey);
    await prefs.setInt(_kIdle, settings.idleDays);
    await prefs.setInt(_kMinKb, settings.minActivityKb);
  }
}
