import 'package:flutter/material.dart';

import '../models/purchase_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'purchase_form_screen.dart';

class PurchaseDetailsScreen extends StatefulWidget {
  final Purchase purchase;
  const PurchaseDetailsScreen({super.key, required this.purchase});

  @override
  State<PurchaseDetailsScreen> createState() => _PurchaseDetailsScreenState();
}

class _PurchaseDetailsScreenState extends State<PurchaseDetailsScreen> {
  late Purchase _purchase = widget.purchase;

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PurchaseFormScreen(purchase: _purchase),
    ));
    if (changed != true || _purchase.id == null) return;
    final purchases = await DbHelper.instance.getAllPurchases();
    final updated = purchases.where((item) => item.id == _purchase.id);
    if (!mounted) return;
    if (updated.isEmpty) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _purchase = updated.first);
    }
  }

  Future<void> _delete() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف سجل الشراء'),
        content: const Text('هل تريد حذف هذا السجل نهائيًا؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (accepted != true || _purchase.id == null) return;
    try {
      await DbHelper.instance.deletePurchase(_purchase.id!);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showSnack(context, 'تعذر حذف الشراء: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _purchase;
    final rows = <(String, String)>[
      ('الصنف', item.category.label),
      ('رقم الفاتورة', item.invoiceNumber),
      ('تاريخ الشراء', item.purchaseDate),
      if (item.category == PurchaseCategory.broadcastDevice) ...[
        ('نوع الجهاز', item.type),
        ('الموديل', item.model),
        ('الكمية', item.quantity.isEmpty ? '1' : item.quantity),
        ('السعر', item.unitPrice),
      ],
      if (item.category == PurchaseCategory.cable) ...[
        ('نوع السلك', item.cableType),
        ('الطول بالمتر', item.lengthMeters),
        ('سعر المتر', item.meterPrice),
      ],
      if (item.category == PurchaseCategory.networkSwitch) ...[
        ('الفئة', item.switchSpeed),
        ('الكمية', item.quantity),
        ('النوع', item.type),
        ('الموديل', item.model),
        ('السعر للوحدة', item.unitPrice),
      ],
      if (item.category == PurchaseCategory.box) ...[
        ('المقاس', item.boxSize),
        ('الكمية', item.quantity),
        ('السعر للوحدة', item.unitPrice),
      ],
      if (item.category == PurchaseCategory.other) ...[
        ('النوع', item.type),
        ('الكمية', item.quantity),
        ('السعر للوحدة', item.unitPrice),
      ],
      ('الإجمالي', '${item.total.toStringAsFixed(2)} ${currencyLabel(item.currency)}'),
      if (item.notes.isNotEmpty) ('ملاحظات أخرى', item.notes),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(item.category.label)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (item.isDemo) ...[
                const AppCard(
                  borderColor: AppColors.orange,
                  child: Text(
                      'بيانات تجريبية — يمكن حذفها من قسم المخزون دون التأثير على مشترياتك الحقيقية.'),
                ),
                const SizedBox(height: 12),
              ],
              AppCard(
                child: Column(
                  children: [
                    for (final row in rows) ...[
                      if (row != rows.first) const Divider(height: 20),
                      _DetailRow(label: row.$1, value: row.$2),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit),
                      label: const Text('تعديل'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _delete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red,
                        side: const BorderSide(color: AppColors.red),
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('حذف'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              textAlign: TextAlign.end,
              textDirection: RegExp(r'^[0-9.,\-]+$').hasMatch(value)
                  ? TextDirection.ltr
                  : null,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
}
