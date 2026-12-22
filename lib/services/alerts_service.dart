import '../models/device_model.dart';
import '../models/distribution_models.dart';
import '../models/inventory_stock.dart';
import '../models/purchase_model.dart';
import 'db_helper.dart';
import 'distribution_service.dart';

enum AlertSeverity { critical, warning, info }

class AppAlert {
  final AlertSeverity severity;
  final String title;
  final String detail;
  const AppAlert(this.severity, this.title, this.detail);
}

class AlertsReport {
  final List<AppAlert> alerts;
  final List<SwitchOccupancy> occupancy;
  const AlertsReport(this.alerts, this.occupancy);
}

/// Computes the operational alerts shown on the alerts screen and home card.
class AlertsService {
  AlertsService._();

  static const monitoringDays = 14;
  static const followUpDays = 7;
  static const stoppedDays = 7;
  static const switchWarningRatio = 0.8;

  /// Pure so it can be unit-tested without a database.
  static List<AppAlert> deviceAlerts(List<Device> devices, DateTime now) {
    final alerts = <AppAlert>[];
    for (final d in devices) {
      final since = d.stateSince;
      if (since == null) continue;
      final days = now.difference(since).inDays;
      final label = d.customerName.isEmpty ? d.ipAddress : d.customerName;
      switch (d.status) {
        case DeviceStatus.monitoring when days >= monitoringDays:
          alerts.add(AppAlert(AlertSeverity.warning, 'تحت المراقبة منذ $days يومًا',
              '$label — ${d.location}'));
        case DeviceStatus.followUp when days >= followUpDays:
          alerts.add(AppAlert(AlertSeverity.warning,
              'يحتاج متابعة منذ $days يومًا', '$label — ${d.location}'));
        case DeviceStatus.stopped when days >= stoppedDays:
          alerts.add(AppAlert(AlertSeverity.critical, 'متوقف منذ $days يومًا',
              '$label — ${d.location}'));
        default:
          break;
      }
    }
    return alerts;
  }

  static List<AppAlert> switchAlerts(List<SwitchOccupancy> occupancy) {
    final alerts = <AppAlert>[];
    for (final o in occupancy) {
      if (o.assignable <= 0) continue;
      if (o.free <= 0) {
        alerts.add(AppAlert(AlertSeverity.critical, 'سويتش ممتلئ: ${o.switchName}',
            '${o.pointName} — لا توجد منافذ شاغرة (${o.used}/${o.assignable})'));
      } else if (o.ratio >= switchWarningRatio) {
        alerts.add(AppAlert(
            AlertSeverity.warning,
            'سويتش قارب الامتلاء: ${o.switchName}',
            '${o.pointName} — المتبقي ${o.free} من ${o.assignable} منفذًا'));
      }
    }
    return alerts;
  }

  static Future<AlertsReport> load(int networkId) async {
    final db = DbHelper.instance;
    final alerts = <AppAlert>[];
    final purchases = await db.getAllPurchases(networkId: networkId);
    for (final p in purchases) {
      final id = p.id;
      if (id == null) continue;
      final minimum =
          double.tryParse(p.minimumQuantity.trim().replaceAll(',', '.')) ?? 0;
      final available = await db.getAvailableQuantity(id);
      if (InventoryStock.isLow(available: available, minimum: minimum)) {
        alerts.add(AppAlert(
            available <= 0 ? AlertSeverity.critical : AlertSeverity.warning,
            available <= 0 ? 'نفد المخزون' : 'مخزون منخفض',
            '${describePurchase(p)} — المتاح ${available.toStringAsFixed(available == available.roundToDouble() ? 0 : 2)} (الحد $minimum)'));
      }
    }
    final occupancy = await DistributionService.instance.getSwitchOccupancy(networkId);
    alerts.addAll(switchAlerts(occupancy));
    alerts.addAll(deviceAlerts(await db.getAll(networkId: networkId), DateTime.now()));
    alerts.sort((a, b) => a.severity.index.compareTo(b.severity.index));
    return AlertsReport(alerts, occupancy);
  }
}
