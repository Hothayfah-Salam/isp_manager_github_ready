import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alert_service.dart';

/// Shows a local notification for newly raised alerts. Works offline; the
/// plugin is a no-op on platforms where it is unavailable (or in tests).
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _supported = true;

  /// Notified alert keys, so the same alert is not repeated every open.
  static const _notifiedKey = 'notified_alert_keys';

  Future<void> init() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isWindows || Platform.isLinux)) {
      _supported = false;
      return;
    }
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          linux: LinuxInitializationSettings(defaultActionName: 'فتح'),
        ),
        onDidReceiveNotificationResponse: (_) {},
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
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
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
    final current = prefs.getStringList('$_notifiedKey:$networkId') ?? const <String>[];
    final keys = alerts.map((a) => a.key).toSet();
    final fresh = alerts.where((a) => !current.contains(a.key) && !a.isSnoozed).toList();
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
            await _plugin.show(
              id: (networkId * 1000 + i + (DateTime.now().millisecondsSinceEpoch ~/ 60000) % 1000),
              title: fresh[i].title,
              body: fresh[i].detail,
              notificationDetails: details,
              payload: fresh[i].key,
            );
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
}
