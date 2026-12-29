import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../services/distribution_service.dart';
import '../../services/inventory_service.dart';
import '../../services/ready_device_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../clients/client_details_screen.dart';
import '../devices/device_details_screen.dart';
import '../distribution/distribution_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/ready_devices_screen.dart';
import '../inventory/purchase_details_screen.dart';

class SearchScreen extends StatefulWidget {
  final int networkId;
  const SearchScreen({super.key, required this.networkId});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();
  String _q = '';
  bool _loading = false;
  List<DeviceRow> _devices = const [];
  List<ClientSummary> _clients = const [];
  List<PointRow> _points = const [];
  List<AreaRow> _areas = const [];
  List<StockItem> _purchases = const [];
  List<ReadyDeviceRow> _readyDevices = const [];
  List<PortRow> _ports = const [];
  List<AssetRow> _assets = const [];

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() => _q = _query.text));
    AppEvents.changed.addListener(_onDataChanged);
  }

  void _onDataChanged() {
    // Records changed behind this screen (edited/deleted from a detail page):
    // re-run the visible search instead of showing stale results.
    if (_q.trim().isNotEmpty) _search();
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_onDataChanged);
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.trim();
    if (q.isEmpty) return;
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        DeviceService.instance.list(widget.networkId, DeviceFilter(search: q)),
        ClientService.instance.list(widget.networkId, search: q),
        DistributionService.instance.points(widget.networkId, search: q),
        InventoryService.instance.purchases(widget.networkId, search: q),
        ReadyDeviceService.instance.list(widget.networkId, search: q),
        DistributionService.instance.searchPorts(widget.networkId, q),
        DistributionService.instance.searchAssets(widget.networkId, q),
      ]);
      final areas = (await DistributionService.instance.areas(
        widget.networkId,
      )).where((a) => a.area.name.contains(q)).toList();
      if (!mounted) return;
      setState(() {
        _devices = results[0] as List<DeviceRow>;
        _clients = results[1] as List<ClientSummary>;
        _points = results[2] as List<PointRow>;
        _purchases = results[3] as List<StockItem>;
        _readyDevices = results[4] as List<ReadyDeviceRow>;
        _ports = results[5] as List<PortRow>;
        _assets = results[6] as List<AssetRow>;
        _areas = areas;
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total =
        _devices.length +
        _clients.length +
        _points.length +
        _areas.length +
        _purchases.length +
        _readyDevices.length +
        _ports.length +
        _assets.length;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: const InputDecoration(
            hintText: 'ابحث: اسم، هاتف، IP، MAC، رقم نقطة، صنف، مورد…',
            border: InputBorder.none,
          ),
        ),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير نتائج البحث PDF',
            loader: () async => _searchTables(),
          ),
          IconButton(
            tooltip: 'بحث',
            icon: const Icon(Icons.search),
            onPressed: _search,
          ),
        ],
      ),
      body: _loading
          ? const Loading()
          : _q.trim().isEmpty
          ? const EmptyState(
              icon: Icons.search,
              title: 'البحث الشامل',
              subtitle: 'اكتب كلمة ثم اضغط بحث.',
            )
          : total == 0
          ? const EmptyState(icon: Icons.search_off, title: 'لا توجد نتائج')
          : Centered(
              maxWidth: 1000,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                children: [
                  _group('الأجهزة (${_devices.length})', [
                    for (final d in _devices)
                      ListTile(
                        leading: Icon(deviceKindIcon(d.device.kind)),
                        title: Text(DeviceService.displayName(d.device)),
                        subtitle: Text(
                          [
                            d.device.kind.label,
                            if (d.clientName.isNotEmpty) d.clientName,
                            if (d.broadcastDeviceName.isNotEmpty)
                              'جهاز البث: ${d.broadcastDeviceName}',
                            if (d.areaName.isNotEmpty) d.areaName,
                            if (d.pointName.isNotEmpty) d.pointName,
                            if (d.device.ipAddress.isNotEmpty)
                              d.device.ipAddress,
                          ].join(' • '),
                        ),
                        trailing: StatusBadge(
                          text: d.device.status.label,
                          color: statusColor(d.device.status),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                DeviceDetailsScreen(deviceId: d.device.id!),
                          ),
                        ),
                      ),
                  ]),
                  _group('الأجهزة الجاهزة (${_readyDevices.length})', [
                    for (final r in _readyDevices)
                      ListTile(
                        leading: Icon(
                          Icons.tune,
                          color: r.ready.isReady
                              ? AppColors.green
                              : AppColors.blue,
                        ),
                        title: Text(r.itemName),
                        subtitle: Text(
                          [
                            r.category,
                            r.ready.status.label,
                            if (r.ready.ipAddress.isNotEmpty) r.ready.ipAddress,
                            if (r.ready.macAddress.isNotEmpty)
                              r.ready.macAddress,
                            if (r.ready.location.isNotEmpty) r.ready.location,
                          ].join(' • '),
                        ),
                        trailing: StatusBadge(
                          text: r.ready.status.label,
                          color: r.ready.isReady
                              ? AppColors.green
                              : AppColors.blue,
                        ),
                        onTap: () => _openReadyDevice(r),
                      ),
                  ]),
                  _group('العملاء (${_clients.length})', [
                    for (final c in _clients)
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text(c.client.fullName),
                        subtitle: Text(
                          [
                            c.client.phone,
                            c.areaName,
                          ].where((e) => e.isNotEmpty).join(' • '),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                ClientDetailsScreen(clientId: c.client.id!),
                          ),
                        ),
                      ),
                  ]),
                  _group('النقاط (${_points.length})', [
                    for (final p in _points)
                      ListTile(
                        leading: Icon(placeIcon(p.point.placeType)),
                        title: Text(
                          p.point.pointNumber.trim().isEmpty
                              ? p.point.name
                              : '${p.point.pointNumber} — ${p.point.name}',
                        ),
                        subtitle: Text(
                          [
                            p.areaPath,
                            p.point.status.label,
                            if (p.point.ownerName.isNotEmpty) p.point.ownerName,
                            if (p.point.location.isNotEmpty) p.point.location,
                          ].join(' • '),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                PointDetailScreen(pointId: p.point.id!),
                          ),
                        ),
                      ),
                  ]),
                  _group('المناطق (${_areas.length})', [
                    for (final a in _areas)
                      ListTile(
                        leading: const Icon(Icons.map_outlined),
                        title: Text(a.area.name),
                        subtitle: Text(a.area.areaType.label),
                        trailing: const Icon(
                          Icons.arrow_back_ios_new,
                          size: 16,
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DistributionScreen(
                              networkId: widget.networkId,
                              initialAreaId: a.area.id,
                            ),
                          ),
                        ),
                      ),
                  ]),
                  _group('منافذ السويتشات (${_ports.length})', [
                    for (final p in _ports)
                      ListTile(
                        leading: const Icon(Icons.cable),
                        title: Text(
                          'منفذ ${p.port.portNumber} — ${p.switchName}',
                        ),
                        subtitle: Text(
                          [
                            p.pointName,
                            if (p.deviceName.isNotEmpty) p.deviceName,
                            if (p.clientName.isNotEmpty) p.clientName,
                            if (p.port.modemReference.isNotEmpty)
                              p.port.modemReference,
                          ].join(' • '),
                        ),
                        trailing: p.port.isUplink
                            ? const StatusBadge(
                                text: 'تغذية',
                                color: AppColors.purple,
                              )
                            : null,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                PointDetailScreen(pointId: p.port.pointId),
                          ),
                        ),
                      ),
                  ]),
                  _group('أصول النقاط (${_assets.length})', [
                    for (final a in _assets)
                      ListTile(
                        leading: Icon(assetIcon(a.asset.assetType)),
                        title: Text(
                          '${a.asset.name}${a.asset.model.isEmpty ? '' : ' — ${a.asset.model}'}',
                        ),
                        subtitle: Text(
                          [
                            a.pointName,
                            a.asset.assetType.label,
                            'الكمية ${formatQuantity(a.asset.quantity)}',
                          ].join(' • '),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                PointDetailScreen(pointId: a.asset.pointId),
                          ),
                        ),
                      ),
                  ]),
                  _group('المشتريات (${_purchases.length})', [
                    for (final s in _purchases)
                      ListTile(
                        leading: Icon(categoryIcon(s.purchase.category)),
                        title: Text(s.purchase.itemName),
                        subtitle: Text(
                          [
                            s.purchase.category,
                            if (s.purchase.supplier.isNotEmpty)
                              s.purchase.supplier,
                            'الرصيد ${formatQuantity(s.balance)}',
                          ].join(' • '),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PurchaseDetailsScreen(
                              purchaseId: s.purchase.id!,
                            ),
                          ),
                        ),
                      ),
                  ]),
                ],
              ),
            ),
    );
  }

  /// Current results as report tables for the PDF export button.
  List<ReportTable> _searchTables() {
    final q = _q.trim();
    return [
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'الأجهزة',
        columns: const [
          'الجهاز',
          'النوع',
          'العميل',
          'جهاز البث',
          'النقطة',
          'المنطقة',
          'IP',
          'الحالة',
        ],
        rows: _devices
            .map(
              (d) => [
                DeviceService.displayName(d.device),
                d.device.kind.label,
                d.clientName,
                d.broadcastDeviceName,
                d.pointName,
                d.areaName,
                d.device.ipAddress,
                d.device.status.label,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'العملاء',
        columns: const ['العميل', 'الهاتف', 'المنطقة', 'عدد الأجهزة'],
        rows: _clients
            .map(
              (c) => [
                c.client.fullName,
                c.client.phone,
                c.areaName,
                '${c.deviceCount}',
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'النقاط والمناطق',
        columns: const ['النقطة', 'المنطقة', 'الحالة', 'المالك'],
        rows: _points
            .map(
              (p) => [
                p.point.name,
                p.areaPath,
                p.point.status.label,
                p.point.ownerName,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'منافذ السويتشات',
        columns: const ['النقطة', 'السويتش', 'المنفذ', 'الجهاز', 'العميل'],
        rows: _ports
            .map(
              (p) => [
                p.pointName,
                p.switchName,
                '${p.port.portNumber}',
                p.deviceName,
                p.clientName,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'أصول النقاط',
        columns: const ['النقطة', 'الأصل', 'النوع', 'الموديل'],
        rows: _assets
            .map(
              (a) => [
                a.pointName,
                a.asset.name,
                a.asset.assetType.label,
                a.asset.model,
              ],
            )
            .toList(),
      ),
      ReportTable(
        title: 'نتائج البحث: $q',
        subtitle: 'المشتريات',
        columns: const ['الصنف', 'الفئة', 'المورد', 'الرصيد'],
        rows: _purchases
            .map(
              (s) => [
                s.purchase.itemName,
                s.purchase.category,
                s.purchase.supplier,
                formatQuantity(s.balance),
              ],
            )
            .toList(),
      ),
    ];
  }

  /// Opens the ready unit itself: its deployed device when installed, or the
  /// ready-stock list filtered to that unit when it is still in stock.
  Future<void> _openReadyDevice(ReadyDeviceRow r) async {
    final ready = r.ready;
    if (!ready.isReady && ready.deviceId != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DeviceDetailsScreen(deviceId: ready.deviceId!),
        ),
      );
      return;
    }
    final term = [
      ready.ipAddress,
      ready.macAddress,
      r.itemName,
    ].firstWhere((e) => e.trim().isNotEmpty, orElse: () => '');
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReadyDevicesScreen(
          networkId: widget.networkId,
          initialSearch: term,
        ),
      ),
    );
  }

  Widget _group(String title, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: EdgeInsets.zero,
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          children: children,
        ),
      ),
    );
  }
}
