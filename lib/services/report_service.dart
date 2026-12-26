import '../core/db.dart';
import '../models/entities.dart';
import 'alert_service.dart';
import 'client_service.dart';
import 'device_service.dart';
import 'distribution_service.dart';
import 'inventory_service.dart';
import 'network_service.dart';
import 'ready_device_service.dart';

class PointBreakdown {
  final PointRow point;
  final int homeDevices;
  final int clients;
  final int stockLines;

  /// Per-item quantities held at the point, grouped by purchase and unit so
  /// metres, pieces and boxes are never summed into one meaningless number.
  final List<String> stockByItem;
  const PointBreakdown(
    this.point,
    this.homeDevices,
    this.clients,
    this.stockLines,
    this.stockByItem,
  );
}

class ReportTable {
  final String title;
  final String subtitle;
  final List<String> columns;
  final List<List<String>> rows;
  const ReportTable({
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.rows,
  });

  bool get isEmpty => rows.isEmpty;

  Map<String, Object?> toJson() => {
    'title': title,
    'subtitle': subtitle,
    'columns': columns,
    'rows': rows,
  };
}

class ReportService {
  ReportService._();
  static final instance = ReportService._();

  Future<Network?> network(int id) => NetworkService.instance.get(id);

  String _money(Currency c, double v) =>
      '${formatNum(v, c.decimals)} ${c.code}';

  String formatNum(double v, int decimals) =>
      v.toStringAsFixed(decimals).replaceAll(RegExp(r'\.0+$'), '');

  Future<ReportTable> devices(
    int networkId, {
    DeviceKind? kind,
    DeviceStatus? status,
  }) async {
    final rows = await DeviceService.instance.list(
      networkId,
      DeviceFilter(kind: kind, status: status),
    );
    return ReportTable(
      title: kind == null ? 'الأجهزة' : kind.plural,
      subtitle: status == null ? 'كل الحالات' : status.label,
      columns: const [
        'الاسم',
        'النوع',
        'الشركة/الموديل',
        'العميل',
        'الهاتف',
        'جهاز البث المرتبط',
        'المنطقة',
        'النقطة',
        'IP',
        'MAC',
        'VLAN',
        'الحالة',
        'آخر فحص',
      ],
      rows: rows
          .map(
            (r) => [
              DeviceService.displayName(r.device),
              r.device.kind.label,
              [
                r.device.manufacturer,
                r.device.model,
              ].where((e) => e.isNotEmpty).join(' / '),
              r.clientName,
              r.clientPhone,
              [
                if (r.broadcastDeviceName.isNotEmpty) r.broadcastDeviceName,
                if (r.broadcastDeviceIp.isNotEmpty) r.broadcastDeviceIp,
              ].join(' • '),
              r.areaName,
              r.pointName,
              r.device.ipAddress,
              r.device.macAddress,
              r.device.vlanId,
              r.device.status.label,
              r.device.lastCheckDate.isEmpty
                  ? ''
                  : r.device.lastCheckDate.substring(0, 10),
            ],
          )
          .toList(),
    );
  }

  Future<ReportTable> clients(int networkId) async {
    final list = await ClientService.instance.list(networkId);
    return ReportTable(
      title: 'العملاء',
      subtitle: '${list.length} عميل',
      columns: const [
        'الاسم',
        'الهاتف',
        'الهاتف البديل',
        'المنطقة',
        'العنوان',
        'نوع الربط',
        'عدد الأجهزة',
      ],
      rows: list
          .map(
            (c) => [
              c.client.fullName,
              c.client.phone,
              c.client.altPhone,
              c.areaName,
              c.client.address,
              c.client.connectionType.label,
              c.deviceCount.toString(),
            ],
          )
          .toList(),
    );
  }

  Future<List<PointBreakdown>> points(int networkId) async {
    final db = await MakariDb.instance.database;
    final points = await DistributionService.instance.points(networkId);
    final result = <PointBreakdown>[];
    for (final point in points) {
      final id = point.point.id!;
      final home = SqfliteCount.from(
        await db.rawQuery(
          "SELECT COUNT(*) AS c, COUNT(DISTINCT d.clientId) AS clients FROM devices d WHERE d.pointId = ? AND d.kind='home' AND d.deletedAt IS NULL",
          [id],
        ),
      );
      final stock = await db.rawQuery(
        '''
        SELECT m.purchaseId AS pid, p.itemName AS itemName, p.unit AS unit,
          COALESCE(-SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END),0) AS qty
        FROM stock_movements m JOIN purchases p ON p.id = m.purchaseId
        WHERE m.pointId = ? AND p.deletedAt IS NULL
        GROUP BY m.purchaseId, p.itemName, p.unit
        ORDER BY p.itemName COLLATE NOCASE
      ''',
        [id],
      );
      final byItem = <String>[];
      for (final row in stock) {
        final qty = asDouble(row['qty']);
        if (qty.abs() <= 0.0001) continue;
        byItem.add(
          '${formatNum(qty, 2)} ${row['unit'] ?? ''} — ${row['itemName'] ?? ''}',
        );
      }
      result.add(
        PointBreakdown(
          point,
          asIntOr(home['c'], 0),
          asIntOr(home['clients'], 0),
          byItem.length,
          byItem,
        ),
      );
    }
    return result;
  }

  Future<ReportTable> pointsReport(int networkId) async {
    final list = await points(networkId);
    return ReportTable(
      title: 'النقاط والمناطق',
      subtitle: '${list.length} نقطة',
      columns: const [
        'رقم النقطة',
        'النقطة',
        'النوع',
        'المنطقة',
        'الموقع',
        'الحالة',
        'المالك',
        'هاتف المالك',
        'مصدر الكهرباء',
        'مصدر الإنترنت',
        'الإحداثيات',
        'الأجهزة المثبتة',
        'أجهزة منزلية',
        'عملاء',
        'أصناف بالمخزون',
        'الكميات بالمخزون (حسب الصنف والوحدة)',
      ],
      rows: list
          .map(
            (p) => [
              p.point.point.pointNumber,
              p.point.point.name,
              p.point.point.placeType.label,
              p.point.areaPath,
              p.point.point.location,
              p.point.point.status.label,
              p.point.point.ownerName,
              p.point.point.ownerPhone,
              [
                p.point.point.powerSourceType,
                if (p.point.point.powerSourceNote.isNotEmpty)
                  p.point.point.powerSourceNote,
              ].join(' — '),
              [
                p.point.point.netSourceType,
                if (p.point.point.netSourceNote.isNotEmpty)
                  p.point.point.netSourceNote,
              ].join(' — '),
              p.point.point.hasGps
                  ? '${p.point.point.latitude}, ${p.point.point.longitude}'
                  : '',
              p.point.assetCount.toString(),
              p.homeDevices.toString(),
              p.clients.toString(),
              p.stockLines.toString(),
              p.stockByItem.join('؛ '),
            ],
          )
          .toList(),
    );
  }

  /// Configured ready units: what is reserved in stock and what was deployed.
  Future<ReportTable> readyDevices(int networkId) async {
    final rows = await ReadyDeviceService.instance.list(networkId);
    return ReportTable(
      title: 'الأجهزة الجاهزة',
      subtitle: '${rows.length} جهاز مُجهّز',
      columns: const [
        'الصنف',
        'الفئة',
        'IP',
        'MAC',
        'VLAN',
        'نوع البث',
        'الموقع',
        'الحالة',
        'تاريخ التجهيز',
      ],
      rows: rows
          .map(
            (r) => [
              r.itemName,
              r.category,
              r.ready.ipAddress,
              r.ready.macAddress,
              r.ready.vlanId,
              r.ready.broadcastType.label,
              r.ready.location,
              r.ready.status.label,
              r.ready.createdAt.length >= 10
                  ? r.ready.createdAt.substring(0, 10)
                  : r.ready.createdAt,
            ],
          )
          .toList(),
    );
  }

  Future<ReportTable> inventory(int networkId) async {
    final items = await InventoryService.instance.stock(networkId);
    return ReportTable(
      title: 'رصيد المخزون',
      subtitle: '${items.length} صنف — الرصيد محسوب من الحركات',
      columns: const [
        'الفئة',
        'الصنف',
        'الموديل',
        'الوحدة',
        'المستلم',
        'المصروف للنقاط',
        'المصروف للعملاء',
        'الرصيد',
        'الحد الأدنى',
        'سعر الوحدة',
        'قيمة الرصيد',
      ],
      rows: items.map((i) {
        final p = i.purchase;
        return [
          p.category,
          p.itemName,
          p.model,
          p.unit,
          formatNum(p.quantity, 2),
          formatNum(i.issuedToPoints, 2),
          formatNum(i.issuedToClients, 2),
          formatNum(i.balance, 2),
          formatNum(p.minQuantity, 2),
          _money(p.currency, p.unitPrice),
          _money(p.currency, i.stockValue),
        ];
      }).toList(),
    );
  }

  Future<ReportTable> movements(
    int networkId, {
    String? from,
    String? to,
  }) async {
    final rows = await InventoryService.instance.history(
      networkId,
      from: from,
      to: to,
      limit: 5000,
    );
    return ReportTable(
      title: 'حركات المخزون',
      subtitle: '${from ?? 'البداية'} — ${to ?? 'اليوم'} (${rows.length} حركة)',
      columns: const [
        'التاريخ',
        'النوع',
        'الصنف',
        'الكمية',
        'الوحدة',
        'تكلفة الوحدة',
        'القيمة',
        'مرجع التحويل',
        'النقطة',
        'العميل',
        'الجهاز',
        'ملاحظة',
      ],
      rows: rows
          .map(
            (r) => [
              r.movement.createdAt.length >= 16
                  ? '${r.movement.createdAt.substring(0, 10)} ${r.movement.createdAt.substring(11, 16)}'
                  : r.movement.createdAt,
              r.movement.type.label,
              r.itemName,
              (r.movement.quantity > 0 ? '+' : '') +
                  formatNum(r.movement.quantity, 2),
              r.unit,
              _money(r.movement.currency, r.movement.unitCost),
              _money(
                r.movement.currency,
                r.movement.quantity * r.movement.unitCost,
              ),
              r.movement.transferRef,
              r.pointName,
              r.clientName,
              r.deviceName,
              r.movement.note,
            ],
          )
          .toList(),
    );
  }

  Future<ReportTable> purchases(
    int networkId, {
    String? from,
    String? to,
  }) async {
    final items = await InventoryService.instance.purchases(
      networkId,
      from: from,
      to: to,
    );
    final totals = await InventoryService.instance.purchaseTotals(items);
    return ReportTable(
      title: 'المشتريات',
      subtitle:
          '${from ?? 'البداية'} — ${to ?? 'اليوم'} • '
          '${Currency.values.where((c) => totals[c]! > 0).map((c) => _money(c, totals[c]!)).join('  ')}',
      columns: const [
        'التاريخ',
        'الفئة',
        'الصنف',
        'المورد',
        'الفاتورة',
        'الكمية',
        'الوحدة',
        'سعر الوحدة',
        'الإجمالي',
        'الرصيد الحالي',
      ],
      rows: items.map((i) {
        final p = i.purchase;
        return [
          p.purchaseDate,
          p.category,
          p.itemName,
          p.supplier,
          p.invoiceNumber,
          formatNum(p.quantity, 2),
          p.unit,
          _money(p.currency, p.unitPrice),
          _money(p.currency, p.quantity * p.unitPrice),
          formatNum(i.balance, 2),
        ];
      }).toList(),
    );
  }

  Future<ReportTable> alerts(int networkId, {int followUpDays = 7}) async {
    final alerts = await AlertService.instance.active(
      networkId,
      followUpDays: followUpDays,
      // The report lists every derived alert; the subtitle and the status
      // column below separate actionable alerts from snoozed/handled ones
      // instead of calling all of them "active".
      includeResolved: true,
    );
    final actionable = alerts
        .where((a) => !a.isSnoozed && !a.isResolved)
        .length;
    final snoozed = alerts.where((a) => a.isSnoozed).length;
    final handled = alerts.where((a) => a.isResolved).length;
    return ReportTable(
      title: 'التنبيهات',
      subtitle: '$actionable قابل للتنفيذ • $snoozed مؤجل • $handled منفّذ',
      columns: const ['النوع', 'العنوان', 'التفاصيل', 'الحالة', 'مؤجل حتى'],
      rows: alerts
          .map(
            (a) => [
              a.type.label,
              a.title,
              a.detail,
              a.isResolved
                  ? 'منفّذ'
                  : a.isSnoozed
                  ? 'مؤجل'
                  : 'قابل للتنفيذ',
              a.isSnoozed ? a.snoozedUntil!.substring(0, 10) : '',
            ],
          )
          .toList(),
    );
  }

  Future<Map<Currency, double>> stockValue(int networkId) =>
      InventoryService.instance.stockValue(networkId);

  Future<NetworkStats> stats(int networkId) =>
      NetworkService.instance.stats(networkId);
}

class SqfliteCount {
  static Map<String, int> from(List<Map<String, Object?>> rows) {
    final row = rows.isEmpty ? const <String, Object?>{} : rows.first;
    return {
      for (final entry in row.entries) entry.key: asIntOr(entry.value, 0),
    };
  }
}
