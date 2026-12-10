import 'package:shared_preferences/shared_preferences.dart';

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

  bool get isComplete => host.trim().isNotEmpty && username.trim().isNotEmpty;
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
          username: 'admin',
          password: '',
        ),
        idleDays: 7,
        minActivityKb: 0,
      );
}

class SettingsService {
  static const _kHost = 'router_host';
  static const _kPort = 'router_port';
  static const _kUser = 'router_user';
  static const _kPass = 'router_pass';
  static const _kIdle = 'idle_days';
  static const _kMinKb = 'min_activity_kb';

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final d = AppSettings.defaults();
    return AppSettings(
      router: RouterConfig(
        host: prefs.getString(_kHost) ?? d.router.host,
        port: prefs.getInt(_kPort) ?? d.router.port,
        username: prefs.getString(_kUser) ?? d.router.username,
        password: prefs.getString(_kPass) ?? d.router.password,
      ),
      idleDays: prefs.getInt(_kIdle) ?? d.idleDays,
      minActivityKb: prefs.getInt(_kMinKb) ?? d.minActivityKb,
    );
  }

  static Future<void> save(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHost, s.router.host.trim());
    await prefs.setInt(_kPort, s.router.port);
    await prefs.setString(_kUser, s.router.username.trim());
    await prefs.setString(_kPass, s.router.password);
    await prefs.setInt(_kIdle, s.idleDays);
    await prefs.setInt(_kMinKb, s.minActivityKb);
  }
}
