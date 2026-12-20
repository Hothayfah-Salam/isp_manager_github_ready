import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/network_model.dart';
import '../models/purchase_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'reports_screen.dart';
import '../services/points_report_service.dart';
import '../services/client_service.dart';
import '../services/distribution_service.dart';
import 'clients_screen.dart';
import 'devices_screen.dart';
import 'alerts_screen.dart';
import 'audit_log_screen.dart';
import 'distribution/distribution_points_screen.dart';

class NetworkDashboardScreen extends StatefulWidget {
  final int? networkId;
  const NetworkDashboardScreen({super.key, this.networkId});

  @override
  State<NetworkDashboardScreen> createState() => _NetworkDashboardScreenState();
}

class _NetworkDashboardScreenState extends State<NetworkDashboardScreen> {
  List<Network> _networks = [];
  List<Device> _devices = [];
  List<Purchase> _purchases = [];
  List<Map<String, Object?>> _sites = [];
  List<Map<String, Object?>> _clients = [];
  Map<int, double> _remaining = {};
  int _networkId = 1;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _networkId = widget.networkId ?? 1;
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty && !networks.any((n) => n.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final devices = await DbHelper.instance.getAll(networkId: _networkId);
    final purchases =
        await DbHelper.instance.getAllPurchases(networkId: _networkId);
    final sites = await DistributionService.instance.getPoints(_networkId);
    final clients = await ClientService.instance.getClients(_networkId);
    final remaining = <int, double>{};
    for (final purchase in purchases) {
      if (purchase.id != null) {
        remaining[purchase.id!] =
            await DbHelper.instance.getAvailableQuantity(purchase.id!);
      }
    }
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _devices = devices;
      _purchases = purchases;
      _sites = sites;
      _clients = clients;
      _remaining = remaining;
      _loading = false;
    });
  }

  String _amount(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final selected = _networks.where((n) => n.id == _networkId).firstOrNull;
    final statusCounts = <DeviceStatus, int>{
      for (final status in DeviceStatus.values)
        status: _devices.where((d) => d.status == status).length,
    };
    final equipment = _purchases
        .where((p) =>
            p.category == PurchaseCategory.broadcastDevice ||
            p.category == PurchaseCategory.networkSwitch)
        .fold<double>(0, (sum, p) => sum + (_remaining[p.id] ?? 0));
    final cable = _purchases
        .where((p) => p.category == PurchaseCategory.cable)
        .fold<double>(0, (sum, p) => sum + (_remaining[p.id] ?? 0));
    final boxes = _purchases
        .where((p) => p.category == PurchaseCategory.box)
        .fold<double>(0, (sum, p) => sum + (_remaining[p.id] ?? 0));
    final purchaseTotal = PointsReportService.formatTotals(
        PointsReportService.totalsByCurrency(_purchases));
    final lowStock = _purchases.where((p) {
      final limit =
          double.tryParse(p.minimumQuantity.replaceAll(',', '.')) ?? 0;
      return limit > 0 && (_remaining[p.id] ?? 0) <= limit;
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text(selected?.name ?? 'ملخص الشبكة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: selected?.id,
                    decoration: fieldDecoration('اختر الشبكة',
                        icon: Icons.wifi_tethering),
                    dropdownColor: AppColors.card,
                    items: _networks
                        .map((n) =>
                            DropdownMenuItem(value: n.id!, child: Text(n.name)))
                        .toList(),
                    onChanged: (id) async {
                      if (id == null) return;
                      setState(() {
                        _networkId = id;
                        _loading = true;
                      });
                      await _load();
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(selected?.name ?? 'الشبكة',
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _metric('إجمالي الأجهزة', '${_devices.length}',
                          Icons.devices, AppColors.cyan),
                      _metric('نقاط البث', '${_sites.length}',
                          Icons.hub_outlined, AppColors.blue),
                      _metric('العملاء', '${_clients.length}',
                          Icons.people_outline, AppColors.green),
                      _metric('المشتريات', '${_purchases.length}',
                          Icons.shopping_bag_outlined, AppColors.green),
                      _metric(
                          'قيمة المشتريات',
                          purchaseTotal,
                          Icons.payments_outlined,
                          AppColors.blue),
                      _metric('أجهزة وسويتشات متاحة', _amount(equipment),
                          Icons.router_outlined, AppColors.orange),
                      _metric('أسلاك متاحة (متر)', _amount(cable), Icons.cable,
                          AppColors.cyan),
                      _metric('صناديق متاحة', _amount(boxes),
                          Icons.inventory_2_outlined, AppColors.green),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: selected == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DistributionPointsScreen(networkId: _networkId))).then((_) => _load()),
                      icon: const Icon(Icons.hub_outlined),
                      label: const Text('إدارة نقاط الشبكة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: selected == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ClientsScreen(networkId: _networkId))).then((_) => _load()),
                      icon: const Icon(Icons.people_outline),
                      label: const Text('إدارة عملاء الشبكة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: selected == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DevicesScreen(networkId: _networkId))).then((_) => _load()),
                      icon: const Icon(Icons.devices_outlined),
                      label: const Text('إدارة أجهزة الشبكة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: selected == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertsScreen(networkId: _networkId))).then((_) => _load()),
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: const Text('تنبيهات الشبكة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: selected == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AuditLogScreen(networkId: _networkId))).then((_) => _load()),
                      icon: const Icon(Icons.history),
                      label: const Text('سجل الشبكة'),
                    ),
                  ]),
                  const SizedBox(height: 20),
                  const Text('الأجهزة حسب الحالة',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  for (final status in DeviceStatus.values)
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.circle,
                              size: 12, color: statusColor(status)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(statusText(status))),
                          Text('${statusCounts[status]}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                          child: Text('تنبيهات المخزون',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold))),
                      Text('${lowStock.length}',
                          style: const TextStyle(
                              color: AppColors.orange,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (lowStock.isEmpty)
                    const AppCard(
                        child: Text('لا توجد أصناف بلغت حد التنبيه المحدد.')),
                  for (final item in lowStock)
                    AppCard(
                      borderColor: AppColors.orange,
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              color: AppColors.orange),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(
                                  '${item.category.label} — ${item.type.isEmpty ? item.model : item.type}')),
                          Text(
                              '${_amount(_remaining[item.id] ?? 0)} / حد ${item.minimumQuantity}',
                              style: const TextStyle(
                                  color: AppColors.orange,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const ReportsScreen())),
                    icon: const Icon(Icons.assessment_outlined),
                    label: const Text('التقارير حسب الفترة'),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _metric(String label, String value, IconData icon, Color color) =>
      SizedBox(
        width: 175,
        child: AppCard(
          borderColor: color.withValues(alpha: .5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 8),
              Text(value,
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold, color: color)),
              Text(label,
                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ),
      );
}
