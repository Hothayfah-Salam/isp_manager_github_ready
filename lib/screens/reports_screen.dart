import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/material_usage_model.dart';
import '../models/network_model.dart';
import '../models/purchase_model.dart';
import '../services/db_helper.dart';
import '../services/points_report_service.dart';
import '../services/report_export_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import '../utils/active_network.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Network> _networks = [];
  List<Device> _devices = [];
  List<Purchase> _allPurchases = [];
  List<Purchase> _purchases = [];
  List<MaterialUsage> _usages = [];
  Map<int, double> _remaining = {};
  int _networkId = ActiveNetwork.id ?? 1;
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _within(String value) =>
      ReportExportService.isInRange(value, _from, _to);

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty && !networks.any((n) => n.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final devices = await DbHelper.instance.getAll(networkId: _networkId);
    final allPurchases =
        await DbHelper.instance.getAllPurchases(networkId: _networkId);
    final allUsages =
        await DbHelper.instance.getMaterialUsages(networkId: _networkId);
    final purchases =
        allPurchases.where((p) => _within(p.purchaseDate)).toList();
    final usages = allUsages.where((u) => _within(u.usedAt)).toList();
    final remaining = <int, double>{};
    for (final purchase in allPurchases) {
      if (purchase.id != null)
        remaining[purchase.id!] =
            await DbHelper.instance.getAvailableQuantity(purchase.id!);
    }
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _devices = devices;
      _allPurchases = allPurchases;
      _purchases = purchases;
      _usages = usages;
      _remaining = remaining;
      _loading = false;
    });
  }

  Future<void> _chooseDate({required bool from}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _from : _to,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: from ? 'اختر بداية الفترة' : 'اختر نهاية الفترة',
    );
    if (picked == null) return;
    setState(() {
      if (from) {
        _from = picked;
        if (_from.isAfter(_to)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
      _loading = true;
    });
    await _load();
  }

  Future<void> _export({required bool pdf}) async {
    final network = _networks.where((n) => n.id == _networkId).firstOrNull;
    if (network == null) return;
    setState(() => _exporting = true);
    try {
      if (pdf) {
        await ReportExportService.exportPdf(
          networkName: network.name,
          from: _from,
          to: _to,
          devices: _devices,
          purchases: _purchases,
          usages: _usages,
          remaining: _remaining,
          allInventoryPurchases: _allPurchases,
        );
      } else {
        await ReportExportService.exportExcel(
          networkName: network.name,
          from: _from,
          to: _to,
          devices: _devices,
          purchases: _purchases,
          usages: _usages,
          remaining: _remaining,
          allInventoryPurchases: _allPurchases,
        );
      }
      if (mounted) showSnack(context, 'تم تجهيز التقرير للمشاركة أو الحفظ.');
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذر إنشاء التقرير: $error', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPointsReport() async {
    final network = _networks.where((n) => n.id == _networkId).firstOrNull;
    if (network == null) return;
    setState(() => _exporting = true);
    try {
      await PointsReportService.exportPdf(
        networkId: _networkId,
        networkName: network.name,
        from: _from,
        to: _to,
        devices: _devices,
        purchasesInPeriod: _purchases,
      );
    } catch (error) {
      if (mounted) {
        showSnack(context, 'تعذر إنشاء التقرير: ${friendlyError(error)}',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final network = _networks.where((n) => n.id == _networkId).firstOrNull;
    final actionable = _devices
        .where((d) =>
            d.status == DeviceStatus.stopped ||
            d.status == DeviceStatus.followUp ||
            d.status == DeviceStatus.monitoring)
        .toList();
    final purchaseTotals = PointsReportService.totalsByCurrency(_purchases);
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<int>(
                  initialValue: network?.id,
                  decoration:
                      fieldDecoration('الشبكة', icon: Icons.wifi_tethering),
                  dropdownColor: AppColors.card,
                  items: _networks
                      .map((n) =>
                          DropdownMenuItem(value: n.id!, child: Text(n.name)))
                      .toList(),
                  onChanged: (value) async {
                    if (value == null) return;
                    setState(() {
                      _networkId = value;
                      _loading = true;
                    });
                    await _load();
                  },
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () => _chooseDate(from: true),
                          icon: const Icon(Icons.calendar_month),
                          label: Text('من ${formatDate(_from)}'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () => _chooseDate(from: false),
                          icon: const Icon(Icons.event),
                          label: Text('إلى ${formatDate(_to)}'))),
                ]),
                const SizedBox(height: 12),
                AppCard(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      Text('ملخص ${network?.name ?? ''}',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text('الأجهزة المسجلة: ${_devices.length}'),
                      Text('متوقفة أو تحتاج متابعة: ${actionable.length}'),
                      Text(
                          'المشتريات في الفترة: ${_purchases.length} بقيمة ${PointsReportService.formatTotals(purchaseTotals)}'),
                      Text('مواد مصروفة في الفترة: ${_usages.length} سجلًا'),
                      const SizedBox(height: 6),
                      const Text(
                          'الأرصدة أدناه تمثل المخزون المتاح حاليًا، وليس رصيدًا تاريخيًا للفترة.',
                          style:
                              TextStyle(color: AppColors.muted, fontSize: 12)),
                    ])),
                const SizedBox(height: 12),
                const Text('الأجهزة المتوقفة أو التي تحتاج متابعة',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (actionable.isEmpty)
                  const AppCard(child: Text('لا توجد أجهزة ضمن هذه الحالات.')),
                for (final device in actionable.take(50))
                  AppCard(
                      child: Text(
                          '${device.customerName} — ${device.ipAddress} — ${statusText(device.status)}${device.location.isEmpty ? '' : ' — ${device.location}'}')),
                const SizedBox(height: 14),
                const Text('المخزون المتاح حاليًا',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                for (final purchase in _allPurchases.where((p) => p.id != null))
                  AppCard(
                      child: Text(
                          '${purchase.category.label} ${purchase.type} ${purchase.model} — ${(_remaining[purchase.id] ?? 0)} ${purchase.category == PurchaseCategory.cable ? 'متر' : purchase.category == PurchaseCategory.box ? 'صندوق' : 'وحدة'}')),
                const SizedBox(height: 14),
                FilledButton.icon(
                    onPressed: _exporting ? null : () => _export(pdf: false),
                    icon: const Icon(Icons.table_view),
                    label: const Text('تصدير Excel')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    onPressed: _exporting ? null : () => _export(pdf: true),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('تصدير PDF')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    onPressed: _exporting ? null : _exportPointsReport,
                    icon: const Icon(Icons.hub_outlined),
                    label: const Text('تقرير نقاط البث (PDF)')),
                if (_exporting)
                  const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(child: CircularProgressIndicator())),
              ],
            ),
    );
  }
}
