import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';

enum AlertType {
  lowStock('مخزون منخفض', 'low'),
  followUp('جهاز يحتاج متابعة', 'follow'),
  unassigned('جهاز منزلي بلا نقطة', 'nopoint');

  final String label;
  final String prefix;
  const AlertType(this.label, this.prefix);
}

class AppAlert {
  final String key;
  final AlertType type;
  final int networkId;
  final int entityId;
  final String title;
  final String detail;
  /// Changes whenever the underlying condition changes (e.g. a new balance).
  /// A snoozed alert reappears when its fingerprint changes.
  final String fingerprint;
  final String? snoozedUntil;
  final String snoozeNote;

  const AppAlert({
    required this.key,
    required this.type,
    required this.networkId,
    required this.entityId,
    required this.title,
    required this.detail,
    required this.fingerprint,
    this.snoozedUntil,
    this.snoozeNote = '',
  });

  bool get isSnoozed {
    final until = snoozedUntil;
    if (until == null || until.isEmpty) return false;
    final date = DateTime.tryParse(until);
    return date != null && date.isAfter(DateTime.now());
  }
}

class AlertService {
  AlertService._();
  static final instance = AlertService._();

  /// Days before a stopped/damaged device is raised as needing follow-up.
  static const int defaultFollowUpDays = 7;

  Future<List<AppAlert>> active(int networkId,
      {int followUpDays = defaultFollowUpDays, bool includeSnoozed = true}) async {
    final db = await MakariDb.instance.database;
    final alerts = <AppAlert>[];

    final low = await db.rawQuery('''
      SELECT p.id, p.itemName, p.unit, p.minQuantity, p.currency,
        COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.purchaseId = p.id), 0) AS balance
      FROM purchases p
      WHERE p.networkId = ? AND p.deletedAt IS NULL AND p.minQuantity > 0
    ''', [networkId]);
    for (final row in low) {
      final balance = asDouble(row['balance']);
      final min = asDouble(row['minQuantity']);
      if (balance > min) continue;
      alerts.add(AppAlert(
        key: 'low:${row['id']}',
        type: AlertType.lowStock,
        networkId: networkId,
        entityId: asIntOr(row['id'], 0),
        title: 'مخزون منخفض: ${row['itemName']}',
        detail: 'المتبقي ${formatQtyLocal(balance)} ${row['unit']} — الحد الأدنى ${formatQtyLocal(min)}',
        fingerprint: 'low|${row['id']}|${balance.toStringAsFixed(3)}',
      ));
    }

    final devices = await db.query('devices',
        where: "networkId = ? AND deletedAt IS NULL AND (status IN ('followUp','stopped','damaged')"
            " OR (kind = 'home' AND pointId IS NULL))",
        whereArgs: [networkId]);
    final threshold = DateTime.now().subtract(Duration(days: followUpDays));
    for (final row in devices) {
      final device = Device.fromMap(row);
      final status = device.status;
      final needsFollow = status == DeviceStatus.followUp ||
          ((status == DeviceStatus.stopped || status == DeviceStatus.damaged) &&
              _isOlderThan(device.lastCheckDate, threshold));
      if (needsFollow) {
        alerts.add(AppAlert(
          key: 'follow:${device.id}',
          type: AlertType.followUp,
          networkId: networkId,
          entityId: device.id!,
          title: '${device.kind.label} ${device.name.isEmpty ? device.ipAddress : device.name}',
          detail: '${status.label} — منذ ${device.lastCheckDate.isEmpty ? 'غير محدد' : device.lastCheckDate.substring(0, 10)}',
          fingerprint: 'follow|${device.id}|${status.name}',
        ));
      } else if (device.kind == DeviceKind.home && device.pointId == null) {
        alerts.add(AppAlert(
          key: 'nopoint:${device.id}',
          type: AlertType.unassigned,
          networkId: networkId,
          entityId: device.id!,
          title: 'جهاز منزلي بلا نقطة: ${device.name.isEmpty ? device.ipAddress : device.name}',
          detail: 'اربط الجهاز بنقطة التوزيع ليظهر في تقارير النقطة والمخزون',
          fingerprint: 'nopoint|${device.id}',
        ));
      }
    }

    final states = {
      for (final row in await db.query('alerts_state', where: 'networkId = ?', whereArgs: [networkId]))
        row['alertKey'].toString(): row,
    };
    final result = <AppAlert>[];
    for (final alert in alerts) {
      final state = states[alert.key];
      if (state == null) {
        result.add(alert);
        continue;
      }
      final savedFingerprint = state['fingerprint']?.toString();
      if (savedFingerprint != null && savedFingerprint != alert.fingerprint) {
        result.add(alert);
        continue;
      }
      final merged = AppAlert(
        key: alert.key,
        type: alert.type,
        networkId: alert.networkId,
        entityId: alert.entityId,
        title: alert.title,
        detail: alert.detail,
        fingerprint: alert.fingerprint,
        snoozedUntil: state['snoozedUntil']?.toString(),
        snoozeNote: (state['note'] ?? '').toString(),
      );
      if (includeSnoozed || !merged.isSnoozed) result.add(merged);
    }
    // Repeatable order: follow-ups first, then low stock, then linkage.
    result.sort((a, b) {
      final byType = a.type.index.compareTo(b.type.index);
      if (byType != 0) return byType;
      return a.title.compareTo(b.title);
    });
    return result;
  }

  Future<int> count(int networkId, {int followUpDays = defaultFollowUpDays}) async =>
      (await active(networkId, followUpDays: followUpDays, includeSnoozed: false)).length;

  bool _isOlderThan(String iso, DateTime threshold) {
    final date = DateTime.tryParse(iso);
    if (date == null) return true;
    return date.isBefore(threshold);
  }

  Future<void> snooze(AppAlert alert, Duration duration, {String note = ''}) async {
    final db = await MakariDb.instance.database;
    final until = DateTime.now().toUtc().add(duration).toIso8601String();
    await db.insert(
      'alerts_state',
      {
        'networkId': alert.networkId,
        'alertKey': alert.key,
        'status': 'snoozed',
        'snoozedUntil': until,
        'note': note.trim(),
        'fingerprint': alert.fingerprint,
        'updatedAt': nowIso(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await Audit.log(db,
        networkId: alert.networkId,
        action: 'snooze',
        entity: 'alert',
        entityId: alert.entityId,
        summary: 'تأجيل التنبيه «${alert.title}» ${note.trim().isEmpty ? '' : '— $note'}');
    AppEvents.notify();
  }

  Future<void> unsnooze(AppAlert alert) async {
    final db = await MakariDb.instance.database;
    await db.delete('alerts_state', where: 'networkId = ? AND alertKey = ?',
        whereArgs: [alert.networkId, alert.key]);
    await Audit.log(db,
        networkId: alert.networkId, action: 'alert_reopen', entity: 'alert', entityId: alert.entityId,
        summary: 'إعادة التنبيه «${alert.title}»');
    AppEvents.notify();
  }
}

String formatQtyLocal(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
