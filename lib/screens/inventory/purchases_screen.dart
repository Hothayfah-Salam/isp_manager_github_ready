import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/export_service.dart';
import '../../services/inventory_service.dart';
import '../../services/report_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../../widgets/pdf_export.dart';
import 'purchase_details_screen.dart';
import 'purchase_form_screen.dart';

class PurchasesScreen extends StatefulWidget {
  final int networkId;
  const PurchasesScreen({super.key, required this.networkId});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _search = TextEditingController();
  String _category = '';
  String? _from;
  String? _to;

  @override
  void initState() {
    super.initState();
    AppEvents.changed.addListener(_refresh);
    _search.addListener(_refresh);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _exportPurchases() async {
    try {
      final table = await ReportService.instance.purchases(
        widget.networkId,
        from: _from,
        to: _to,
      );
      final bytes = ExportService.instance.toXlsx([table]);
      final path = await FilePicker.saveFile(
        dialogTitle: 'تصدير المشتريات إلى Excel',
        fileName: 'purchases_${widget.networkId}.xlsx',
        bytes: bytes,
      );
      if (path != null && mounted) {
        showSnack(context, 'تم تصدير المشتريات: $path');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المشتريات'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير المشتريات PDF',
            loader: () async => [
              await ReportService.instance.purchases(
                widget.networkId,
                from: _from,
                to: _to,
                search: _search.text,
                category: _category,
              ),
            ],
          ),
          IconButton(
            tooltip: 'تصدير Excel',
            icon: const Icon(Icons.table_chart_outlined),
            onPressed: _exportPurchases,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.filter_alt_outlined),
            tooltip: 'الفئة والتاريخ',
            onSelected: (value) async {
              if (value == 'category') {
                setState(() => _category = '');
              } else if (value == 'clear') {
                setState(() {
                  _from = null;
                  _to = null;
                  _category = '';
                });
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'clear', child: Text('مسح الفلاتر')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(110),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  decoration: fieldDecoration(
                    'ابحث بالصنف أو المورد أو الفاتورة',
                    icon: Icons.search,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      FilterChip(
                        label: Text(_from == null ? 'من تاريخ' : 'من $_from'),
                        avatar: const Icon(Icons.event, size: 16),
                        selected: _from != null,
                        onSelected: (_) async {
                          final d = await pickDate(context, label: 'من تاريخ');
                          if (d != null) setState(() => _from = d);
                        },
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: Text(_to == null ? 'إلى تاريخ' : 'إلى $_to'),
                        avatar: const Icon(Icons.event, size: 16),
                        selected: _to != null,
                        onSelected: (_) async {
                          final d = await pickDate(context, label: 'إلى تاريخ');
                          if (d != null) setState(() => _to = d);
                        },
                      ),
                      const SizedBox(width: 8),
                      for (final c in ['', ...purchaseCategories])
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text(c.isEmpty ? 'كل الفئات' : c),
                            selected: _category == c,
                            onSelected: (_) => setState(() => _category = c),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PurchaseFormScreen(networkId: widget.networkId),
          ),
        ),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('إضافة مشتريات'),
      ),
      body: FutureBuilder<List<StockItem>>(
        future: InventoryService.instance.purchases(
          widget.networkId,
          search: _search.text,
          category: _category,
          from: _from,
          to: _to,
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Loading();
          }
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل المشتريات',
              subtitle: friendlyError(snapshot.error!),
            );
          }
          final items = snapshot.data ?? const <StockItem>[];
          return Centered(
            maxWidth: 1100,
            child: FutureBuilder<Map<Currency, double>>(
              future: InventoryService.instance.purchaseTotals(items),
              builder: (context, totalsSnapshot) {
                final totals =
                    totalsSnapshot.data ?? const <Currency, double>{};
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
                  children: [
                    if (totals.isNotEmpty)
                      AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Wrap(
                          spacing: 18,
                          runSpacing: 6,
                          children: [
                            const Text(
                              'إجمالي المشتريات:',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            for (final c in Currency.values.where(
                              (c) => (totals[c] ?? 0) > 0,
                            ))
                              Text(
                                '${formatMoney(totals[c]!, c, withSymbol: false)} ${c.label}',
                                style: const TextStyle(color: AppColors.cyan),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (items.isEmpty)
                      const EmptyState(
                        icon: Icons.shopping_cart_outlined,
                        title: 'لا توجد مشتريات',
                        subtitle:
                            'سجّل كل ما تشتريه؛ يدخل المخزون تلقائيًا مع تاريخه.',
                      ),
                    for (final item in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: PurchaseTile(item: item),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class PurchaseTile extends StatelessWidget {
  final StockItem item;
  const PurchaseTile({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final p = item.purchase;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      borderColor: item.isLow ? AppColors.red.withValues(alpha: 0.5) : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PurchaseDetailsScreen(purchaseId: p.id!),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.green.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(categoryIcon(p.category), color: AppColors.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.itemName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (item.isLow)
                      const StatusBadge(text: 'منخفض', color: AppColors.red),
                  ],
                ),
                Text(
                  [
                    p.category,
                    if (p.supplier.isNotEmpty) p.supplier,
                    p.purchaseDate,
                  ].join(' • '),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${formatQuantity(p.quantity)} ${p.unit} × ${formatMoney(p.unitPrice, p.currency)} = '
                  '${formatMoney(p.quantity * p.unitPrice, p.currency)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                'الرصيد',
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              Text(
                formatQuantity(item.balance),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: item.isLow ? AppColors.red : AppColors.cyan,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
