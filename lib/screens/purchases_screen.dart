import 'package:flutter/material.dart';

import '../models/purchase_model.dart';
import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../services/purchase_excel_service.dart';
import '../services/points_report_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'purchase_details_screen.dart';
import 'purchase_form_screen.dart';
import '../utils/active_network.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  List<Purchase> _purchases = [];
  List<Network> _networks = [];
  int _networkId = ActiveNetwork.id ?? 1;
  String _query = '';
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty &&
        !networks.any((network) => network.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final purchases =
        await DbHelper.instance.getAllPurchases(networkId: _networkId);
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _purchases = purchases;
      _loading = false;
    });
  }

  List<Purchase> get _filtered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _purchases;
    return _purchases.where((purchase) {
      return purchase.category.label.toLowerCase().contains(query) ||
          purchase.invoiceNumber.toLowerCase().contains(query) ||
          purchase.type.toLowerCase().contains(query) ||
          purchase.model.toLowerCase().contains(query) ||
          purchase.purchaseDate.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _openForm([Purchase? purchase]) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PurchaseFormScreen(
          purchase: purchase, networkId: purchase?.networkId ?? _networkId),
    ));
    await _load();
  }

  Future<void> _export() async {
    if (_purchases.isEmpty) {
      showSnack(context, 'لا توجد سجلات مشتريات للتصدير', error: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      await PurchaseExcelService.export(_purchases);
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذر تصدير المشتريات: $error', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openDetails(Purchase purchase) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PurchaseDetailsScreen(purchase: purchase),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _filtered;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المشتريات'),
        actions: [
          IconButton(
            tooltip: 'تصدير المشتريات إلى Excel',
            onPressed: _exporting ? null : _export,
            icon: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_download_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('إضافة شراء'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Centered(
              maxWidth: 1200,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: DropdownButtonFormField<int>(
                      initialValue:
                          _networks.any((network) => network.id == _networkId)
                              ? _networkId
                              : null,
                      decoration: fieldDecoration('مشتريات الشبكة',
                          icon: Icons.wifi_tethering),
                      dropdownColor: AppColors.card,
                      items: _networks
                          .map((network) => DropdownMenuItem(
                                value: network.id!,
                                child: Text(network.name),
                              ))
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
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: AppCard(
                      child: Row(
                        children: [
                          const Icon(Icons.payments_outlined,
                              color: AppColors.cyan),
                          const SizedBox(width: 12),
                          const Expanded(
                              child: Text('إجمالي المشتريات المسجلة')),
                          Text(
                            PointsReportService.formatTotals(
                                PointsReportService.totalsByCurrency(
                                    _purchases)),
                            textDirection: TextDirection.rtl,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      onChanged: (value) => setState(() => _query = value),
                      decoration: fieldDecoration(
                        'بحث بالصنف أو رقم الفاتورة أو النوع أو الموديل',
                        icon: Icons.search,
                      ),
                    ),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? const Center(
                            child: Text('لا توجد سجلات مشتريات'),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 2, 16, 96),
                              itemCount: shown.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final purchase = shown[index];
                                return AppCard(
                                  padding: EdgeInsets.zero,
                                  child: ListTile(
                                    onTap: () => _openDetails(purchase),
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          AppColors.cyan.withValues(alpha: .15),
                                      child: const Icon(
                                          Icons.shopping_bag_outlined,
                                          color: AppColors.cyan),
                                    ),
                                    title: Text(purchase.category.label),
                                    subtitle: Text(
                                      '${purchase.purchaseDate}${purchase.category == PurchaseCategory.broadcastDevice ? ' · الكمية ${purchase.quantity.isEmpty ? '1' : purchase.quantity}' : ''}${purchase.invoiceNumber.isEmpty ? '' : ' · فاتورة ${purchase.invoiceNumber}'}${purchase.isDemo ? ' · بيانات تجريبية' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${purchase.total.toStringAsFixed(2)} ${purchase.currency}',
                                          textDirection: TextDirection.ltr,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold),
                                        ),
                                        const Text('الإجمالي',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: AppColors.muted)),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}
