import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';

enum AlertType {
  lowStock('مخزون منخفض', 'low'),
  followUp('جهاز يحتاج متابعة', 'follow'),
  unassigned('جهاز منزلي بلا نقطة', 'nopoint'),
  noClient('جهاز منزلي بلا عميل', 'noclient'),
  noBroadcast('جهاز منزلي بلا جهاز بث مرتبط', 'nobroadcast'),
  noPointDevice('جهاز بلا نقطة تركيب', 'nopointdev'),
  portFree('منفذ سويتش غير مرتبط', 'portfree'),
  noNetSource('نقطة بلا مصدر إنترنت', 'nonet');

  final String label;
  final String prefix;
  const AlertType(this.label, this.prefix);
}

/// Operator handling state persisted in `alerts_state`.
enum AlertState {
  snoozed('snoozed'),
  resolved('resolved');

  final String db;
  const AlertState(this.db);
}

class AppAlert {
  final String key;
  final AlertType type;
  final int networkId;
  final int entityId;

  /// Point the alert belongs to when it is not about the entity itself
  /// (e.g. an unlinked switch port): tapping it opens the point file.
  final int? pointId;
  final String title;
  final String detail;

  /// Changes whenever the underlying condition changes (e.g. a new balance).
  /// A snoozed or resolved alert reappears when its fingerprint changes.
  final String fingerprint;
  final String? snoozedUntil;
  final String snoozeNote;
  final AlertState? state;

  const AppAlert({
    required this.key,
    required this.type,
    required this.networkId,
    required this.entityId,
    required this.title,
    required this.detail,
    required this.fingerprint,
    this.pointId,
    this.snoozedUntil,
    this.snoozeNote = '',
    this.state,
  });

  bool get isSnoozed {
    if (state == AlertState.resolved) return false;
    final until = snoozedUntil;
    if (until == null || until.isEmpty) return false;
    final date = DateTime.tryParse(until);
    return date != null && date.isAfter(DateTime.now());
  }

  bool get isResolved => state == AlertState.resolved;
}

class AlertService {
  AlertService._();
  static final instance = AlertService._();

  /// Days before a stopped/damaged device is raised as needing follow-up.
  static const int defaultFollowUpDays = 7;

  Future<List<AppAlert>> active(
    int networkId, {
    int followUpDays = defaultFollowUpDays,
    bool includeSnoozed = true,
    bool includeResolved = false,
  }) async {
    final db = await MakariDb.instance.database;
    final alerts = <AppAlert>[];

    final low = await db.rawQuery(
      '''
      SELECT p.id, p.itemName, p.unit, p.minQuantity, p.currency,
        COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.purchaseId = p.id), 0) AS balance
      FROM purchases p
      WHERE p.networkId = ? AND p.deletedAt IS NULL AND p.minQuantity > 0
    ''',
      [networkId],
    );
    for (final row in low) {
      final balance = asDouble(row['balance']);
      final min = asDouble(row['minQuantity']);
      if (balance > min) continue;
      alerts.add(
        AppAlert(
          key: 'low:${row['id']}',
          type: AlertType.lowStock,
          networkId: networkId,
          entityId: asIntOr(row['id'], 0),
          title: 'مخزون منخفض: ${row['itemName']}',
          detail:
              'المتبقي ${formatQtyLocal(balance)} ${row['unit']} — الحد الأدنى ${formatQtyLocal(min)}',
          fingerprint: 'low|${row['id']}|${balance.toStringAsFixed(3)}',
        ),
      );
    }

    final devices = await db.query(
      'devices',
      where:
          "networkId = ? AND deletedAt IS NULL AND (status IN ('followUp','stopped','damaged')"
          " OR (kind = 'home' AND pointId IS NULL))",
      whereArgs: [networkId],
    );
    final threshold = DateTime.now().subtract(Duration(days: followUpDays));
    for (final row in devices) {
      final device = Device.fromMap(row);
      final status = device.status;
      final needsFollow =
          status == DeviceStatus.followUp ||
          ((status == DeviceStatus.stopped || status == DeviceStatus.damaged) &&
              _isOlderThan(device.lastCheckDate, threshold));
      if (needsFollow) {
        alerts.add(
          AppAlert(
            key: 'follow:${device.id}',
            type: AlertType.followUp,
            networkId: networkId,
            entityId: device.id!,
            title:
                '${device.kind.label} ${device.name.isEmpty ? device.ipAddress : device.name}',
            detail:
                '${status.label} — منذ ${device.lastCheckDate.isEmpty ? 'غير محدد' : device.lastCheckDate.substring(0, 10)}',
            fingerprint: 'follow|${device.id}|${status.name}',
          ),
        );
      } else if (device.kind == DeviceKind.home && device.pointId == null) {
        alerts.add(
          AppAlert(
            key: 'nopoint:${device.id}',
            type: AlertType.unassigned,
            networkId: networkId,
            entityId: device.id!,
            title:
                'جهاز منزلي بلا نقطة: ${device.name.isEmpty ? device.ipAddress : device.name}',
            detail: 'اربط الجهاز بنقطة التوزيع ليظهر في تقارير النقطة والمخزون',
            fingerprint: 'nopoint|${device.id}',
          ),
        );
      }
    }

    // Incomplete-link alerts: every record that still needs a connection
    // so the operator can finish it from the linked file itself.
    final homeDevices = await db.query(
      'devices',
      where: "networkId = ? AND deletedAt IS NULL AND kind = 'home'",
      whereArgs: [networkId],
    );
    for (final row in homeDevices) {
      final device = Device.fromMap(row);
      final label = device.name.isEmpty ? device.ipAddress : device.name;
      if (device.clientId == null && device.clientName.trim().isEmpty) {
        alerts.add(
          AppAlert(
            key: 'noclient:${device.id}',
            type: AlertType.noClient,
            networkId: networkId,
            entityId: device.id!,
            title: 'جهاز منزلي بلا عميل: $label',
            detail: 'اربط الجهاز بعميل ليظهر في ملف العميل ومنافذ السويتش',
            fingerprint: 'noclient|${device.id}',
          ),
        );
      }
      if (device.broadcastDeviceId == null) {
        alerts.add(
          AppAlert(
            key: 'nobroadcast:${device.id}',
            type: AlertType.noBroadcast,
            networkId: networkId,
            entityId: device.id!,
            title: 'جهاز منزلي بلا جهاز بث: $label',
            detail: 'اربط الجهاز بجهاز البث الذي يغذيه',
            fingerprint: 'nobroadcast|${device.id}',
          ),
        );
      }
    }
    final broadcastDevices = await db.query(
      'devices',
      where: "networkId = ? AND deletedAt IS NULL AND kind = 'broadcast'",
      whereArgs: [networkId],
    );
    for (final row in broadcastDevices) {
      final device = Device.fromMap(row);
      if (device.pointId != null) continue;
      final label = device.name.isEmpty ? device.ipAddress : device.name;
      alerts.add(
        AppAlert(
          key: 'nopointdev:${device.id}',
          type: AlertType.noPointDevice,
          networkId: networkId,
          entityId: device.id!,
          title: 'جهاز بث بلا نقطة: $label',
          detail: 'حدّد نقطة التركيب ليظهر الجهاز في ملف النقطة ومنافذها',
          fingerprint: 'nopointdev|${device.id}',
        ),
      );
    }
    final freePorts = await db.rawQuery(
      '''
      SELECT sp.id, sp.portNumber, sp.pointId, a.name AS switchName, p.name AS pointName
      FROM switch_ports sp
      JOIN point_assets a ON a.id = sp.switchAssetId AND a.deletedAt IS NULL
      JOIN points p ON p.id = sp.pointId AND p.deletedAt IS NULL
      WHERE sp.networkId = ? AND sp.isUplink = 0 AND sp.deletedAt IS NULL
        AND sp.deviceId IS NULL AND sp.clientId IS NULL
        AND (sp.customerName = '' OR sp.customerName IS NULL)
    ''',
      [networkId],
    );
    for (final row in freePorts) {
      final portId = asIntOr(row['id'], 0);
      final pointId = asIntOr(row['pointId'], 0);
      alerts.add(
        AppAlert(
          key: 'portfree:$portId',
          type: AlertType.portFree,
          networkId: networkId,
          entityId: portId,
          pointId: pointId,
          title:
              'منفذ ${row['portNumber']} غير مرتبط — ${row['switchName'] ?? ''} (${row['pointName'] ?? ''})',
          detail: 'اربط المنفذ بجهاز أو عميل من ملف النقطة',
          fingerprint: 'portfree|$portId',
        ),
      );
    }
    final barePoints = await db.query(
      'points',
      where: 'networkId = ? AND deletedAt IS NULL',
      whereArgs: [networkId],
    );
    for (final row in barePoints) {
      final point = Point.fromMap(row);
      if (point.netSourceType.trim().isNotEmpty) continue;
      alerts.add(
        AppAlert(
          key: 'nonet:${point.id}',
          type: AlertType.noNetSource,
          networkId: networkId,
          entityId: point.id!,
          title: 'نقطة بلا مصدر إنترنت: ${point.name}',
          detail:
              'حدّد مصدر الإنترنت (نقطة سابقة أو نوع تغذية) من تعديل النقطة',
          fingerprint: 'nonet|${point.id}',
        ),
      );
    }

    final states = {
      for (final row in await db.query(
        'alerts_state',
        where: 'networkId = ?',
        whereArgs: [networkId],
      ))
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
      final savedState = switch (state['status']?.toString()) {
        'resolved' => AlertState.resolved,
        'snoozed' => AlertState.snoozed,
        _ => null,
      };
      if (savedState == AlertState.resolved && !includeResolved) continue;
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
        state: savedState,
        pointId: alert.pointId,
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

  Future<int> count(
    int networkId, {
    int followUpDays = defaultFollowUpDays,
  }) async => (await active(
    networkId,
    followUpDays: followUpDays,
    includeSnoozed: false,
  )).length;

  bool _isOlderThan(String iso, DateTime threshold) {
    final date = DateTime.tryParse(iso);
    if (date == null) return true;
    return date.isBefore(threshold);
  }

  Future<void> snooze(
    AppAlert alert,
    Duration duration, {
    String note = '',
  }) async {
    final db = await MakariDb.instance.database;
    final until = DateTime.now().toUtc().add(duration).toIso8601String();
    await db.insert('alerts_state', {
      'networkId': alert.networkId,
      'alertKey': alert.key,
      'status': 'snoozed',
      'snoozedUntil': until,
      'note': note.trim(),
      'fingerprint': alert.fingerprint,
      'updatedAt': nowIso(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await Audit.log(
      db,
      networkId: alert.networkId,
      action: 'snooze',
      entity: 'alert',
      entityId: alert.entityId,
      summary:
          'تأجيل التنبيه «${alert.title}» ${note.trim().isEmpty ? '' : '— $note'}',
    );
    AppEvents.notify();
  }

  Future<void> unsnooze(AppAlert alert) async {
    final db = await MakariDb.instance.database;
    await db.delete(
      'alerts_state',
      where: "networkId = ? AND alertKey = ? AND status = 'snoozed'",
      whereArgs: [alert.networkId, alert.key],
    );
    await Audit.log(
      db,
      networkId: alert.networkId,
      action: 'alert_reopen',
      entity: 'alert',
      entityId: alert.entityId,
      summary: 'إعادة التنبيه «${alert.title}»',
    );
    AppEvents.notify();
  }

  /// Marks an alert as handled. It disappears from the alerts list, the home
  /// counter and reports until its fingerprint changes (for example a new
  /// stock balance, a changed device status, or a new linkage problem).
  Future<void> resolve(AppAlert alert, {String note = ''}) async {
    final db = await MakariDb.instance.database;
    await db.insert('alerts_state', {
      'networkId': alert.networkId,
      'alertKey': alert.key,
      'status': AlertState.resolved.db,
      'snoozedUntil': null,
      'note': note.trim(),
      'fingerprint': alert.fingerprint,
      'updatedAt': nowIso(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await Audit.log(
      db,
      networkId: alert.networkId,
      action: 'alert_resolved',
      entity: 'alert',
      entityId: alert.entityId,
      summary:
          'تنفيذ التنبيه «${alert.title}»${note.trim().isEmpty ? '' : ' — $note'}',
    );
    AppEvents.notify();
  }

  /// Reopens a resolved alert for the same fingerprint.
  Future<void> reopen(AppAlert alert) async {
    final db = await MakariDb.instance.database;
    await db.delete(
      'alerts_state',
      where: "networkId = ? AND alertKey = ? AND status = 'resolved'",
      whereArgs: [alert.networkId, alert.key],
    );
    await Audit.log(
      db,
      networkId: alert.networkId,
      action: 'alert_reopen',
      entity: 'alert',
      entityId: alert.entityId,
      summary: 'إعادة فتح التنبيه المنفّذ «${alert.title}»',
    );
    AppEvents.notify();
  }
}

String formatQtyLocal(double q) =>
    q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
