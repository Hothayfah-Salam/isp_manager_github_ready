import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alert_service.dart';

/// Receives a notification tap payload from the platform plugin. The app root
/// installs the navigator callback once its context exists.
typedef NotificationTapHandler = void Function(String? payload);

/// Shows a local notification for newly raised alerts. Works offline; the
/// plugin is a no-op on platforms where it is unavailable (or in tests).
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _supported = true;
  NotificationTapHandler? _onTap;
  final Map<String, int> _notificationIds = {};

  /// Notified alert keys, so the same alert is not repeated every open.
  static const _notifiedKey = 'notified_alert_keys';

  void setTapHandler(NotificationTapHandler? handler) => _onTap = handler;

  Future<void> init() async {
    if (kIsWeb ||
        !(Platform.isAndroid || Platform.isWindows || Platform.isLinux)) {
      _supported = false;
      return;
    }
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          linux: LinuxInitializationSettings(defaultActionName: 'فتح'),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _onTap?.call(response.payload),
      );
      _ready = true;
      await requestPermission();
    } catch (error) {
      debugPrint('Notifications unavailable: $error');
      _supported = false;
    }
  }

  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Raises notifications for alerts that were not notified before. Resolved
  /// alerts are forgotten so they can notify again if the condition returns.
  Future<void> notifyNew(int networkId, List<AppAlert> alerts) async {
    if (!_ready || !_supported) return;
    final prefs = await SharedPreferences.getInstance();
    final current =
        prefs.getStringList('$_notifiedKey:$networkId') ?? const <String>[];
    final keys = alerts.map((a) => a.key).toSet();
    // A handled or no-longer-true alert must not stay in the Android shade.
    final vanished = current.where((key) => !keys.contains(key)).toList();
    for (final key in vanished) {
      await _cancelNotification(networkId, key);
    }
    final fresh = alerts
        .where((a) => !current.contains(a.key) && !a.isSnoozed)
        .toList();
    if (fresh.isNotEmpty) {
      try {
        final details = NotificationDetails(
          android: const AndroidNotificationDetails(
            'makari_alerts',
            'تنبيهات الشبكة',
            channelDescription: 'تنبيهات المخزون والأجهزة التي تحتاج متابعة',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          linux: const LinuxNotificationDetails(),
        );
        if (fresh.length <= 3) {
          for (var i = 0; i < fresh.length; i++) {
            final id = _stableId(networkId, fresh[i].key);
            await _plugin.show(
              id: id,
              title: fresh[i].title,
              body: fresh[i].detail,
              notificationDetails: details,
              payload: fresh[i].key,
            );
            _notificationIds['$networkId:${fresh[i].key}'] = id;
          }
        } else {
          await _plugin.show(
            id: networkId,
            title: '${fresh.length} تنبيهات جديدة',
            body: fresh.take(3).map((a) => a.title).join(' • '),
            notificationDetails: details,
            payload: 'alerts',
          );
        }
      } catch (error) {
        debugPrint('Notification failed: $error');
      }
    }
    await prefs.setStringList('$_notifiedKey:$networkId', keys.toList());
  }

  /// Cancels the system notification for one alert key when it is resolved.
  Future<void> cancelAlert(int networkId, String key) async {
    await _cancelNotification(networkId, key);
    if (!_ready || !_supported) return;
    final prefs = await SharedPreferences.getInstance();
    final storageKey = '$_notifiedKey:$networkId';
    final keys = prefs.getStringList(storageKey) ?? const <String>[];
    await prefs.setStringList(storageKey, keys.where((k) => k != key).toList());
  }

  int _stableId(int networkId, String key) {
    var hash = 5381;
    for (final unit in key.codeUnits) {
      hash = ((hash << 5) + hash + unit) & 0x7fffffff;
    }
    return (networkId * 100000) + (hash % 90000) + 1000;
  }

  Future<void> _cancelNotification(int networkId, String key) async {
    final mapKey = '$networkId:$key';
    final id = _notificationIds.remove(mapKey) ?? _stableId(networkId, key);
    try {
      await _plugin.cancel(id: id);
    } catch (error) {
      debugPrint('Notification cancel failed: $error');
    }
  }
}
