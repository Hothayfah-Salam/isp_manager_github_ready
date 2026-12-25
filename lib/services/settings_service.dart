import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService._();
  static final instance = SettingsService._();

  static const _followUpDays = 'followup_days';
  static const _notifications = 'notifications_enabled';
  static const _activeNetwork = 'active_network_id';
  static const _defaultCurrency = 'default_currency';

  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<int> followUpDays() async =>
      (await _prefs).getInt(_followUpDays) ?? 7;

  Future<void> setFollowUpDays(int days) async {
    await (await _prefs).setInt(_followUpDays, days.clamp(1, 365));
    changes.value++;
  }

  Future<bool> notificationsEnabled() async =>
      (await _prefs).getBool(_notifications) ?? true;

  Future<void> setNotificationsEnabled(bool enabled) async {
    await (await _prefs).setBool(_notifications, enabled);
    changes.value++;
  }

  Future<int?> activeNetwork() async => (await _prefs).getInt(_activeNetwork);

  Future<void> setActiveNetwork(int? id) async {
    if (id == null) {
      await (await _prefs).remove(_activeNetwork);
    } else {
      await (await _prefs).setInt(_activeNetwork, id);
    }
  }

  Future<String> defaultCurrency() async =>
      (await _prefs).getString(_defaultCurrency) ?? 'YER';

  Future<void> setDefaultCurrency(String code) async {
    await (await _prefs).setString(_defaultCurrency, code);
    changes.value++;
  }
}
