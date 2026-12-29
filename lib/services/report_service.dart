import '../core/audit.dart';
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
    String search = '',
    String category = '',
  }) async {
    final items = await InventoryService.instance.purchases(
      networkId,
      search: search,
      category: category,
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

  // ------------------------------------------------------------------
  // ملفات الكيانات الشاملة وسلسلة الجهاز (ترابط الأيقونات والمعلومات)
  // ------------------------------------------------------------------

  String _d(String iso) => iso.length >= 10 ? iso.substring(0, 10) : iso;

  String _join(List<String> parts) =>
      parts.where((e) => e.trim().isNotEmpty).join(' • ');

  /// آخر عمليات الشبكة من سجل التدقيق (قسم «آخر العمليات» في الرئيسية).
  Future<ReportTable> recentAudit(int networkId, {int limit = 40}) async {
    final rows = await Audit.recent(networkId, limit: limit);
    return ReportTable(
      title: 'آخر العمليات',
      subtitle: '${rows.length} عملية — الضغط يفتح سجل الكيان المعني',
      columns: const ['التاريخ', 'العملية', 'الكيان'],
      rows: rows
          .map(
            (e) => [
              _d(e.at),
              e.summary.isEmpty ? '${e.action} ${e.entity}' : e.summary,
              e.entity,
            ],
          )
          .toList(),
    );
  }

  /// سلسلة أي جهاز في صفحة واحدة: الشراء ← التجهيز ← التركيب ← العميل/
  /// النقطة/المنفذ/المنفذ المغذّي، مع الأجهزة المنزلية التابعة لجهاز البث.
  Future<ReportTable> deviceChainTable(int deviceId) async {
    final device = await DeviceService.instance.get(deviceId);
    if (device == null) {
      return const ReportTable(
        title: 'سلسلة الجهاز',
        subtitle: 'الجهاز غير موجود',
        columns: ['البند', 'القيمة'],
        rows: [],
      );
    }
    final name = DeviceService.displayName(device);
    final rows = <List<String>>[
      ['الجهاز', '$name — ${device.kind.label}'],
      [
        'الشركة / النوع / الموديل',
        _join([device.manufacturer, device.deviceType, device.model]),
      ],
      [
        'IP / MAC / VLAN',
        _join([device.ipAddress, device.macAddress, device.vlanId]),
      ],
      ['الحالة', device.status.label],
      ['تاريخ التركيب', _d(device.installDate)],
      ['آخر فحص', _d(device.lastCheckDate)],
    ];
    // Source: ready unit -> purchase.
    final ready = await ReadyDeviceService.instance.forDevice(deviceId);
    if (ready != null) {
      final r = ready.ready;
      rows.add([
        'المصدر — الجهاز الجاهز',
        _join([
          ready.itemName,
          'تاريخ التجهيز ${_d(r.createdAt)}',
          if (r.purchaseId == null) 'مستقل بلا بند شراء',
        ]),
      ]);
      if (r.purchaseId != null) {
        final purchase = await InventoryService.instance.getPurchase(
          r.purchaseId!,
        );
        if (purchase != null) {
          rows.add([
            'المصدر — الشراء',
            _join([
              purchase.itemName,
              purchase.category,
              purchase.supplier,
              purchase.invoiceNumber,
              '${formatNum(purchase.quantity, 2)} ${purchase.unit}',
              _money(purchase.currency, purchase.unitPrice),
              _d(purchase.purchaseDate),
            ]),
          ]);
        }
      }
    } else {
      rows.add(['المصدر', 'إدخال يدوي مباشر (بلا جهاز جاهز)']);
    }
    // Linked client (live from the clients table).
    if (device.clientId != null) {
      final client = await ClientService.instance.get(device.clientId!);
      if (client != null) {
        rows.add([
          'العميل المرتبط',
          _join([client.fullName, client.phone]),
        ]);
      }
    } else if (device.kind == DeviceKind.home) {
      rows.add([
        'العميل المرتبط',
        _join([device.clientName, device.clientPhone]).isEmpty
            ? 'غير مرتبط'
            : _join([device.clientName, device.clientPhone]),
      ]);
    }
    // Feeding broadcast device.
    if (device.broadcastDeviceId != null) {
      final b = await DeviceService.instance.get(device.broadcastDeviceId!);
      if (b != null) {
        rows.add([
          'جهاز البث المرتبط',
          _join([
            DeviceService.displayName(b),
            b.ipAddress,
            b.manufacturer,
            b.model,
          ]),
        ]);
      }
    }
    // Installation point + area.
    if (device.pointId != null) {
      final prow = await DistributionService.instance.pointRow(device.pointId!);
      if (prow != null) {
        rows.add([
          'نقطة التركيب',
          _join([prow.point.pointNumber, prow.point.name, prow.areaPath]),
        ]);
      }
    }
    // Switch port feeding the device.
    final db = await MakariDb.instance.database;
    final portRows = await db.rawQuery(
      "SELECT sp.portNumber, a.name AS switchName, p.name AS pointName "
      "FROM switch_ports sp "
      "JOIN point_assets a ON a.id = sp.switchAssetId "
      "JOIN points p ON p.id = sp.pointId "
      "WHERE sp.deviceId = ? LIMIT 1",
      [deviceId],
    );
    if (portRows.isNotEmpty) {
      final pr = portRows.first;
      rows.add([
        'المنفذ المغذّي',
        _join([
          'منفذ ${pr['portNumber']}',
          '${pr['switchName'] ?? ''}',
          '${pr['pointName'] ?? ''}',
        ]),
      ]);
    }
    if (device.kind == DeviceKind.broadcast) {
      final dependents = await DeviceService.instance.list(
        device.networkId,
        DeviceFilter(broadcastDeviceId: deviceId),
      );
      rows.add([
        'أجهزة منزلية تابعة (${dependents.length})',
        dependents.map((d) => DeviceService.displayName(d.device)).join('؛ '),
      ]);
    }
    // Stock movements tied to this device.
    final moves = await InventoryService.instance.history(
      device.networkId,
      deviceId: deviceId,
    );
    for (final m in moves.take(10)) {
      rows.add([
        'حركة مخزون — ${m.movement.type.label}',
        _join([_d(m.movement.createdAt), m.itemName, m.movement.note]),
      ]);
    }
    return ReportTable(
      title: 'سلسلة الجهاز: $name',
      subtitle: '${device.kind.label} — من الشراء حتى التركيب والعميل',
      columns: const ['البند', 'القيمة'],
      rows: rows,
    );
  }

  /// ملف جهاز كامل للتصدير: السلسلة + البيانات التقنية.
  Future<List<ReportTable>> deviceFileTables(int deviceId) async {
    final chain = await deviceChainTable(deviceId);
    final device = await DeviceService.instance.get(deviceId);
    if (device == null) return [chain];
    final tech = ReportTable(
      title: 'البيانات التقنية — ${DeviceService.displayName(device)}',
      subtitle: device.kind.label,
      columns: const ['الحقل', 'القيمة'],
      rows: [
        ['الاسم', DeviceService.displayName(device)],
        ['النوع', device.kind.label],
        ['الشركة', device.manufacturer],
        ['نوع الجهاز', device.deviceType],
        ['الموديل', device.model],
        ['IP', device.ipAddress],
        ['MAC', device.macAddress],
        ['VLAN', device.vlanId],
        ['طبيعة البث', device.broadcastType.label],
        ['اسم المستخدم', device.username],
        ['الموقع', device.location],
        ['تاريخ التركيب', _d(device.installDate)],
        ['آخر فحص', _d(device.lastCheckDate)],
        ['الحالة', device.status.label],
        ['ملاحظات', device.notes],
      ].where((r) => r[1].trim().isNotEmpty).toList(),
    );
    return [chain, tech];
  }

  /// ملف عميل كامل: بياناته + أجهزته + منافذه + مخزونه المصروف.
  Future<List<ReportTable>> clientFileTables(int clientId) async {
    final client = await ClientService.instance.get(clientId);
    if (client == null) {
      return const [
        ReportTable(
          title: 'ملف العميل',
          subtitle: 'العميل غير موجود',
          columns: ['البند', 'القيمة'],
          rows: [],
        ),
      ];
    }
    final areas = await DistributionService.instance.areaNames(
      client.networkId,
    );
    final area = client.areaId == null ? '' : (areas[client.areaId] ?? '');
    final devices = await DeviceService.instance.list(
      client.networkId,
      DeviceFilter(kind: DeviceKind.home, clientId: clientId),
    );
    final ports = await DistributionService.instance.portsForClient(clientId);
    final stock = await InventoryService.instance.clientStock(clientId);
    return [
      ReportTable(
        title: 'ملف العميل: ${client.fullName}',
        subtitle: _join([client.phone, area]),
        columns: const ['البند', 'القيمة'],
        rows: [
          ['الاسم', client.fullName],
          ['الهاتف', client.phone],
          ['الهاتف البديل', client.altPhone],
          ['المنطقة', area],
          ['العنوان', client.address],
          ['نوع الربط', client.connectionType.label],
          ['ملاحظات', client.notes],
        ].where((r) => r[1].trim().isNotEmpty).toList(),
      ),
      ReportTable(
        title: 'أجهزة العميل (${devices.length})',
        subtitle: client.fullName,
        columns: const [
          'الجهاز',
          'جهاز البث المرتبط',
          'النقطة',
          'IP',
          'MAC',
          'VLAN',
          'الحالة',
          'آخر فحص',
        ],
        rows: devices
            .map(
              (r) => [
                DeviceService.displayName(r.device),
                r.broadcastDeviceName,
                r.pointName,
                r.device.ipAddress,
                r.device.macAddress,
                r.device.vlanId,
                r.device.status.label,
                _d(r.device.lastCheckDate),
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'منافذ العميل على السويتشات (${ports.length})',
        subtitle: client.fullName,
        columns: const ['النقطة', 'السويتش', 'رقم المنفذ', 'الجهاز المرتبط'],
        rows: ports
            .map(
              (p) => [
                p.pointName,
                p.switchName,
                '${p.port.portNumber}',
                p.deviceName,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'مخزون مصروف للعميل (${stock.length})',
        subtitle: client.fullName,
        columns: const ['الصنف', 'الفئة', 'الكمية', 'الوحدة'],
        rows: stock
            .map(
              (s) => [
                s.purchase.itemName,
                s.purchase.category,
                formatNum(s.quantity, 2),
                s.purchase.unit,
              ],
            )
            .toList(),
      ),
    ];
  }

  /// تقرير نقطة شامل: بياناتها ومصدراها وأصولها ومنافذها وأجهزتها
  /// وجهازها الجاهز ومخزونها وحركاتها.
  Future<List<ReportTable>> pointFileTables(int pointId) async {
    final prow = await DistributionService.instance.pointRow(pointId);
    if (prow == null) {
      return const [
        ReportTable(
          title: 'ملف النقطة',
          subtitle: 'النقطة غير موجودة',
          columns: ['البند', 'القيمة'],
          rows: [],
        ),
      ];
    }
    final point = prow.point;
    final networkId = point.networkId;
    final areas = await DistributionService.instance.areaNames(networkId);
    String areaOf(int? id) => id == null ? '' : (areas[id] ?? '');
    Future<String> sourceText(
      String type,
      String note,
      int? pid,
      int? aid,
    ) async {
      if (pid != null) {
        final src = await DistributionService.instance.getPoint(pid);
        if (src != null) {
          return _join(['من نقطة: ${src.name}', note]);
        }
      }
      if (aid != null) {
        return _join(['من منطقة: ${areaOf(aid)}', note]);
      }
      return _join([type, note]);
    }

    final power = await sourceText(
      point.powerSourceType,
      point.powerSourceNote,
      point.powerSourcePointId,
      point.powerSourceAreaId,
    );
    final net = await sourceText(
      point.netSourceType,
      point.netSourceNote,
      point.netSourcePointId,
      point.netSourceAreaId,
    );
    final assets = await DistributionService.instance.assets(pointId);
    final ports = await DistributionService.instance.ports(pointId);
    final devices = await DeviceService.instance.list(
      networkId,
      DeviceFilter(pointId: pointId),
    );
    final ready = await ReadyDeviceService.instance.list(
      networkId,
      pointId: pointId,
    );
    final stock = await InventoryService.instance.pointStock(pointId);
    final history = await InventoryService.instance.history(
      networkId,
      pointId: pointId,
      limit: 200,
    );
    final switchName = <int, String>{
      for (final a in assets)
        if (a.id != null) a.id!: a.name,
    };
    return [
      ReportTable(
        title: 'ملف النقطة: ${point.name}',
        subtitle: _join([point.pointNumber, prow.areaPath]),
        columns: const ['البند', 'القيمة'],
        rows: [
          ['رقم النقطة', point.pointNumber],
          ['الاسم', point.name],
          ['نوع الموقع', point.placeTypeText],
          ['المنطقة', prow.areaPath],
          ['الموقع', point.location],
          ['الحالة', point.status.label],
          ['المالك', point.ownerName],
          ['هاتف المالك', point.ownerPhone],
          ['مصدر الكهرباء', power],
          ['مصدر الإنترنت', net],
          [
            'الإحداثيات',
            point.hasGps ? '${point.latitude}, ${point.longitude}' : '',
          ],
          ['ملاحظات', point.notes],
        ].where((r) => r[1].trim().isNotEmpty).toList(),
      ),
      ReportTable(
        title: 'أصول النقطة (${assets.length})',
        subtitle: point.name,
        columns: const [
          'الأصل',
          'النوع',
          'الموديل',
          'الكمية',
          'الحالة',
          'المصدر',
        ],
        rows: assets
            .map(
              (a) => [
                a.name,
                a.assetType.label,
                a.model,
                formatNum(a.quantity, 2),
                a.conditionStatus.label,
                a.isManual ? 'يدوي' : 'مرتبط بمشتريات',
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'منافذ السويتشات (${ports.length})',
        subtitle: point.name,
        columns: const [
          'السويتش',
          'المنفذ',
          'النوع',
          'الجهاز/العميل',
          'مرجع المودم',
        ],
        rows: ports
            .map(
              (p) => [
                switchName[p.switchAssetId] ?? '',
                '${p.portNumber}',
                p.isUplink ? 'تغذية' : 'عادي',
                _join([p.customerName, p.modemReference]),
                p.notes,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'الأجهزة المثبتة (${devices.length})',
        subtitle: point.name,
        columns: const [
          'الجهاز',
          'النوع',
          'العميل',
          'جهاز البث',
          'IP',
          'الحالة',
        ],
        rows: devices
            .map(
              (r) => [
                DeviceService.displayName(r.device),
                r.device.kind.label,
                r.clientName,
                r.broadcastDeviceName,
                r.device.ipAddress,
                r.device.status.label,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'أجهزة جاهزة مخصصة للنقطة (${ready.length})',
        subtitle: point.name,
        columns: const ['الصنف', 'IP', 'MAC', 'VLAN', 'الحالة'],
        rows: ready
            .map(
              (r) => [
                r.itemName,
                r.ready.ipAddress,
                r.ready.macAddress,
                r.ready.vlanId,
                r.ready.status.label,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'مخزون النقطة (${stock.length})',
        subtitle: point.name,
        columns: const ['الصنف', 'الفئة', 'الكمية', 'الوحدة'],
        rows: stock
            .map(
              (s) => [
                s.purchase.itemName,
                s.purchase.category,
                formatNum(s.quantity, 2),
                s.purchase.unit,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'حركات النقطة (${history.length})',
        subtitle: point.name,
        columns: const [
          'التاريخ',
          'النوع',
          'الصنف',
          'الكمية',
          'الوحدة',
          'ملاحظة',
        ],
        rows: history
            .map(
              (r) => [
                _d(r.movement.createdAt),
                r.movement.type.label,
                r.itemName,
                (r.movement.quantity > 0 ? '+' : '') +
                    formatNum(r.movement.quantity, 2),
                r.unit,
                r.movement.note,
              ],
            )
            .toList(),
      ),
    ];
  }

  /// ملف شراء كامل: بياناته + حركاته + أجهزته الجاهزة + أصول النقاط منه
  /// + أين ذهبت وحداته.
  Future<List<ReportTable>> purchaseFileTables(int purchaseId) async {
    final item = await InventoryService.instance.stockItem(purchaseId);
    if (item == null) {
      return const [
        ReportTable(
          title: 'ملف الشراء',
          subtitle: 'البند غير موجود',
          columns: ['البند', 'القيمة'],
          rows: [],
        ),
      ];
    }
    final p = item.purchase;
    final history = await InventoryService.instance.history(
      p.networkId,
      purchaseId: purchaseId,
      limit: 500,
    );
    final ready = await ReadyDeviceService.instance.forPurchase(purchaseId);
    final assets = await DistributionService.instance.assetsByPurchase(
      purchaseId,
    );
    final holders = await InventoryService.instance.purchaseHolders(purchaseId);
    return [
      ReportTable(
        title: 'ملف الشراء: ${p.itemName}',
        subtitle: _join([p.category, p.supplier, _d(p.purchaseDate)]),
        columns: const ['البند', 'القيمة'],
        rows: [
          ['الفئة', p.category],
          ['النوع', p.type],
          ['الصنف', p.itemName],
          ['الموديل', p.model],
          ['الكمية', '${formatNum(p.quantity, 2)} ${p.unit}'],
          ['سعر الوحدة', _money(p.currency, p.unitPrice)],
          ['إجمالي الشراء', _money(p.currency, p.quantity * p.unitPrice)],
          ['الرصيد الحالي', '${formatNum(item.balance, 2)} ${p.unit}'],
          ['المصروف للنقاط', formatNum(item.issuedToPoints, 2)],
          ['المصروف للعملاء', formatNum(item.issuedToClients, 2)],
          ['المورد', p.supplier],
          ['رقم الفاتورة', p.invoiceNumber],
          ['تاريخ الشراء', _d(p.purchaseDate)],
          ['حد التنبيه', formatNum(p.minQuantity, 2)],
          ['ملاحظات', p.notes],
        ].where((r) => r[1].trim().isNotEmpty).toList(),
      ),
      ReportTable(
        title: 'دفتر حركات البند (${history.length})',
        subtitle: p.itemName,
        columns: const [
          'التاريخ',
          'النوع',
          'الكمية',
          'النقطة',
          'العميل',
          'الجهاز',
          'ملاحظة',
        ],
        rows: history
            .map(
              (r) => [
                _d(r.movement.createdAt),
                r.movement.type.label,
                (r.movement.quantity > 0 ? '+' : '') +
                    formatNum(r.movement.quantity, 2),
                r.pointName,
                r.clientName,
                r.deviceName,
                r.movement.note,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'أجهزة جاهزة من هذا الشراء (${ready.length})',
        subtitle: p.itemName,
        columns: const ['الصنف', 'IP', 'MAC', 'VLAN', 'نوع البث', 'الحالة'],
        rows: ready
            .map(
              (r) => [
                r.itemName,
                r.ready.ipAddress,
                r.ready.macAddress,
                r.ready.vlanId,
                r.ready.broadcastTypeText,
                r.ready.status.label,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'أصول النقاط من هذا البند (${assets.length})',
        subtitle: p.itemName,
        columns: const ['النقطة', 'الأصل', 'النوع', 'الموديل', 'الكمية'],
        rows: assets
            .map(
              (a) => [
                a.pointName,
                a.asset.name,
                a.asset.assetType.label,
                a.asset.model,
                formatNum(a.asset.quantity, 2),
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'أين ذهبت الوحدات (${holders.length})',
        subtitle: p.itemName,
        columns: const ['الجهة', 'النوع', 'الكمية الحالية', 'الوحدة'],
        rows: holders
            .map(
              (h) => [
                h.purchase.itemName,
                h.purchase.category,
                formatNum(h.quantity, 2),
                p.unit,
              ],
            )
            .toList(),
      ),
    ];
  }

  /// تقرير المناطق وحده (تبويب «المناطق» في شاشة النقاط والمناطق).
  Future<ReportTable> areasTable(int networkId) async {
    final rows = await DistributionService.instance.areas(networkId);
    return ReportTable(
      title: 'المناطق',
      subtitle: '${rows.length} منطقة',
      columns: const [
        'المنطقة',
        'الرمز',
        'النوع',
        'المنطقة الرئيسية',
        'النقاط',
        'العملاء',
      ],
      rows: rows
          .map(
            (r) => [
              r.area.name,
              r.area.code,
              r.area.areaType.label,
              r.parentName,
              '${r.pointCount}',
              '${r.clientCount}',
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
