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
        _readyDevices.length;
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
