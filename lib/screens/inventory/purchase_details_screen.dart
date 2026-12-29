import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../services/inventory_service.dart';
import '../../services/ready_device_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'movement_sheet.dart';
import 'movement_tile.dart';
import '../distribution/point_detail_screen.dart';
import 'purchase_form_screen.dart';

class PurchaseDetailsScreen extends StatefulWidget {
  final int purchaseId;
  const PurchaseDetailsScreen({super.key, required this.purchaseId});

  @override
  State<PurchaseDetailsScreen> createState() => _PurchaseDetailsScreenState();
}

class _PurchaseDetailsScreenState extends State<PurchaseDetailsScreen> {
  StockItem? _item;

  @override
  void initState() {
    super.initState();
    _load();
    AppEvents.changed.addListener(_load);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final item = await InventoryService.instance.stockItem(widget.purchaseId);
    if (mounted) setState(() => _item = item);
  }

  Future<void> _delete() async {
    final item = _item;
    if (item == null) return;
    final ok = await confirmDialog(
      context,
      title: 'حذف المشتريات',
      message:
          'لا يمكن حذف مشتريات سبق صرفها أو ربطها بنقطة. سيتم حذف الصنف ورصيده الاستلامي.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await InventoryService.instance.deletePurchase(widget.purchaseId);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final p = item?.purchase;
    return Scaffold(
      appBar: AppBar(
        title: Text(p?.itemName ?? 'المشتريات'),
        actions: p == null
            ? null
            : [
                PdfExportButton(
                  tooltip: 'تصدير ملف الشراء PDF',
                  loader: () =>
                      ReportService.instance.purchaseFileTables(p.id!),
                ),
                IconButton(
                  tooltip: 'تعديل',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PurchaseFormScreen(
                        networkId: p.networkId,
                        purchase: p,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _delete,
                ),
              ],
      ),
      body: p == null
          ? const Loading()
          : Centered(
              maxWidth: 900,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  AppCard(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'الرصيد الحالي',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              '${formatQuantity(item!.balance)} ${p.unit}',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: item.isLow
                                    ? AppColors.red
                                    : AppColors.cyan,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            'المستلم ${formatQuantity(p.quantity)} • للنقاط ${formatQuantity(item.issuedToPoints)} • للعملاء ${formatQuantity(item.issuedToClients)}',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => showMovementSheet(
                                context,
                                networkId: p.networkId,
                                type: MovementType.issue,
                                purchase: p,
                              ),
                              icon: const Icon(Icons.outbox_outlined),
                              label: const Text('صرف'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => showMovementSheet(
                                context,
                                networkId: p.networkId,
                                type: MovementType.return_,
                                purchase: p,
                              ),
                              icon: const Icon(
                                Icons.assignment_return_outlined,
                              ),
                              label: const Text('إرجاع'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => showMovementSheet(
                                context,
                                networkId: p.networkId,
                                type: MovementType.adjustment,
                                purchase: p,
                              ),
                              icon: const Icon(Icons.tune),
                              label: const Text('تسوية جرد'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      children: [
                        _row('الفئة', p.category),
                        if (p.type.isNotEmpty) _row('النوع', p.type),
                        if (p.model.isNotEmpty) _row('الموديل', p.model),
                        _row(
                          'سعر الوحدة',
                          formatMoney(p.unitPrice, p.currency),
                        ),
                        _row(
                          'إجمالي الشراء',
                          formatMoney(p.quantity * p.unitPrice, p.currency),
                        ),
                        _row(
                          'الحد الأدنى للتنبيه',
                          formatQuantity(p.minQuantity),
                        ),
                        if (p.supplier.isNotEmpty) _row('المورد', p.supplier),
                        if (p.invoiceNumber.isNotEmpty)
                          _row('رقم الفاتورة', p.invoiceNumber),
                        if (p.purchaseDate.isNotEmpty)
                          _row('تاريخ الشراء', p.purchaseDate),
                        if (p.notes.isNotEmpty) _row('ملاحظات', p.notes),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _readySection(p),
                  const SizedBox(height: 12),
                  _assetsSection(p),
                  const SizedBox(height: 12),
                  _holdersSection(p),
                  const SizedBox(height: 12),
                  AttachmentsSection(
                    entityType: 'purchase',
                    entityId: p.id!,
                    networkId: p.networkId,
                    title: 'صور الفاتورة / البضاعة',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'سجل الحركات',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<List<MovementRow>>(
                    future: InventoryService.instance.history(
                      p.networkId,
                      purchaseId: p.id,
                    ),
                    builder: (context, snapshot) {
                      final rows = snapshot.data ?? const <MovementRow>[];
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Loading();
                      }
                      if (rows.isEmpty) {
                        return const AppCard(
                          child: Text(
                            'لا توجد حركات.',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        );
                      }
                      return Column(
                        children: [
                          for (final row in rows)
                            MovementTile(row: row, showItem: false),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }

  /// Ready units prepared from this purchase (already deducted).
  Widget _readySection(Purchase p) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'أجهزة جاهزة من هذا الشراء',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<ReadyDeviceRow>>(
          future: ReadyDeviceService.instance.forPurchase(p.id!),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <ReadyDeviceRow>[];
            if (rows.isEmpty) {
              return const Text(
                'لم يُجهَّز أي جهاز جاهز من هذا البند.',
                style: TextStyle(color: AppColors.muted),
              );
            }
            return Column(
              children: [
                for (final r in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.tune,
                      color: r.ready.isReady ? AppColors.green : AppColors.blue,
                    ),
                    title: Text(r.itemName),
                    subtitle: Text(
                      [
                        r.ready.status.label,
                        if (r.ready.ipAddress.isNotEmpty) r.ready.ipAddress,
                        if (r.ready.macAddress.isNotEmpty) r.ready.macAddress,
                        r.ready.broadcastTypeText,
                      ].join(' • '),
                    ),
                    trailing: StatusBadge(
                      text: r.ready.status.label,
                      color: r.ready.isReady ? AppColors.green : AppColors.blue,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  /// Point assets bought from this purchase; tapping opens the point file.
  Widget _assetsSection(Purchase p) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'أصول النقاط من هذا البند',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<AssetRow>>(
          future: DistributionService.instance.assetsByPurchase(p.id!),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <AssetRow>[];
            if (rows.isEmpty) {
              return const Text(
                'لا توجد أصول مثبتة من هذا البند بعد.',
                style: TextStyle(color: AppColors.muted),
              );
            }
            return Column(
              children: [
                for (final a in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(assetIcon(a.asset.assetType)),
                    title: Text(a.asset.name),
                    subtitle: Text(
                      [
                        a.pointName,
                        a.asset.assetType.label,
                        a.asset.model,
                        'الكمية ${formatQuantity(a.asset.quantity)}',
                      ].where((e) => e.isNotEmpty).join(' • '),
                    ),
                    trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            PointDetailScreen(pointId: a.asset.pointId),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  /// Where the units of this purchase currently sit (points/clients).
  Widget _holdersSection(Purchase p) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'أين ذهبت الوحدات',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<PointStock>>(
          future: InventoryService.instance.purchaseHolders(p.id!),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <PointStock>[];
            if (rows.isEmpty) {
              return const Text(
                'كل الوحدات ما زالت في المخزن الرئيسي.',
                style: TextStyle(color: AppColors.muted),
              );
            }
            return Column(
              children: [
                for (final h in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      h.purchase.category == 'نقطة'
                          ? Icons.location_on_outlined
                          : Icons.person_outline,
                    ),
                    title: Text(h.purchase.itemName),
                    subtitle: Text(h.purchase.category),
                    trailing: Text(
                      '${formatQuantity(h.quantity)} ${p.unit}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.cyan,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _row(String label, String value) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(
      label,
      style: const TextStyle(fontSize: 12, color: AppColors.muted),
    ),
    subtitle: Text(value, style: const TextStyle(fontSize: 15)),
  );
}
