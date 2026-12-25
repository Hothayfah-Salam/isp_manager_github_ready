import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/inventory_service.dart';
import '../../services/settings_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';

class PurchaseFormScreen extends StatefulWidget {
  final int networkId;
  final Purchase? purchase;
  const PurchaseFormScreen({super.key, required this.networkId, this.purchase});

  @override
  State<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends State<PurchaseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _item;
  late final TextEditingController _type;
  late final TextEditingController _model;
  late final TextEditingController _unit;
  late final TextEditingController _quantity;
  late final TextEditingController _unitPrice;
  late final TextEditingController _minQuantity;
  late final TextEditingController _invoice;
  late final TextEditingController _supplier;
  late final TextEditingController _date;
  late final TextEditingController _notes;
  late final TextEditingController _customCategory;
  String _category = purchaseCategories.first;
  Currency _currency = Currency.yer;
  bool _opening = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.purchase;
    _item = TextEditingController(text: p?.itemName ?? '');
    _type = TextEditingController(text: p?.type ?? '');
    _model = TextEditingController(text: p?.model ?? '');
    _unit = TextEditingController(text: p?.unit ?? 'قطعة');
    _quantity = TextEditingController(text: p == null ? '' : formatQuantity(p.quantity));
    _unitPrice = TextEditingController(text: p == null ? '' : formatNumber(p.unitPrice));
    _minQuantity = TextEditingController(text: p == null ? '0' : formatQuantity(p.minQuantity));
    _invoice = TextEditingController(text: p?.invoiceNumber ?? '');
    _supplier = TextEditingController(text: p?.supplier ?? '');
    _date = TextEditingController(text: p?.purchaseDate ?? formatDate(DateTime.now()));
    _notes = TextEditingController(text: p?.notes ?? '');
    _customCategory = TextEditingController();
    if (p != null) {
      if (purchaseCategories.contains(p.category)) {
        _category = p.category;
      } else {
        _category = 'أخرى';
        _customCategory.text = p.category;
      }
      _currency = p.currency;
    } else {
      SettingsService.instance.defaultCurrency().then((code) {
        if (mounted) setState(() => _currency = Currency.parse(code));
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_item, _type, _model, _unit, _quantity, _unitPrice,
      _minQuantity, _invoice, _supplier, _date, _notes, _customCategory]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final purchase = Purchase(
        id: widget.purchase?.id,
        uuid: widget.purchase?.uuid ?? newUuid(),
        networkId: widget.networkId,
        category: _category == 'أخرى' ? _customCategory.text.trim() : _category,
        itemName: _item.text,
        type: _type.text,
        model: _model.text,
        quantity: v.parseDecimal(_quantity.text) ?? 0,
        unit: _unit.text,
        unitPrice: v.parseDecimal(_unitPrice.text) ?? 0,
        currency: _currency,
        minQuantity: v.parseDecimal(_minQuantity.text) ?? 0,
        invoiceNumber: _invoice.text,
        supplier: _supplier.text,
        purchaseDate: _date.text,
        notes: _notes.text,
        isDemo: widget.purchase?.isDemo ?? false,
      );
      if (widget.purchase == null) {
        await InventoryService.instance.createPurchase(purchase, opening: _opening);
      } else {
        await InventoryService.instance.updatePurchase(purchase);
      }
      await SettingsService.instance.setDefaultCurrency(_currency.code);
      if (mounted) Navigator.of(context).pop(purchase);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.purchase != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'تعديل المشتريات' : 'إضافة مشتريات'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            if (!editing)
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: SwitchListTile(
                  value: _opening,
                  onChanged: (v) => setState(() => _opening = v),
                  title: const Text('رصيد افتتاحي (بضاعة قديمة لديك)'),
                  subtitle: const Text('يُسجَّل كرصيد افتتاحي وليس كشراء جديد'),
                ),
              ),
            if (!editing) const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: fieldDecoration('الفئة', icon: Icons.category_outlined),
              items: [
                for (final c in purchaseCategories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _category = v ?? purchaseCategories.first),
            ),
            if (_category == 'أخرى') ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _customCategory,
                decoration: fieldDecoration('اكتب اسم الفئة', icon: Icons.edit_outlined),
                validator: (val) => validateRequired(val, field: 'اسم الفئة'),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _item,
              autofocus: !editing,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration('اسم الصنف', icon: Icons.inventory_2_outlined,
                  hint: 'سويتش 8 منافذ، سلك كات 6، موصل فايبر…'),
              validator: (val) => validateRequired(val, field: 'اسم الصنف'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _type,
                decoration: fieldDecoration('النوع', icon: Icons.label_outline),
              )),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(
                controller: _model,
                decoration: fieldDecoration('الموديل', icon: Icons.memory_outlined),
              )),
            ]),
            const SizedBox(height: 16),
            const Text('الكمية والسعر', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.cyan)),
            const SizedBox(height: 8),
            SegmentedButton<Currency>(
              showSelectedIcon: false,
              segments: [
                for (final c in Currency.values)
                  ButtonSegment(value: c, label: Text(c.label)),
              ],
              selected: {_currency},
              onSelectionChanged: (s) => setState(() => _currency = s.first),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration('الكمية', icon: Icons.numbers),
                validator: (val) => v.validatePositiveNumber(val),
              )),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(
                controller: _unit,
                decoration: fieldDecoration('الوحدة', icon: Icons.straighten, hint: 'قطعة / متر / لفة'),
              )),
            ]),
            if (editing)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('تعديل الكمية يُسجَّل تلقائيًا كتسوية في سجل الحركات.',
                    style: TextStyle(color: AppColors.orange, fontSize: 12)),
              ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _unitPrice,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration('سعر الوحدة (${_currency.symbol})', icon: Icons.payments_outlined),
                validator: (val) => v.validateNonNegativeNumber(val, field: 'السعر'),
                onChanged: (_) => setState(() {}),
              )),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(
                controller: _minQuantity,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration('الحد الأدنى للتنبيه', icon: Icons.notification_add_outlined),
                validator: (val) => v.validateNonNegativeNumber(val, field: 'الحد الأدنى'),
              )),
            ]),
            const SizedBox(height: 8),
            Text(
              'الإجمالي: ${formatMoney((v.parseDecimal(_quantity.text) ?? 0) * (v.parseDecimal(_unitPrice.text) ?? 0), _currency)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 16),
            const Text('المصدر', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.cyan)),
            const SizedBox(height: 8),
            TextFormField(
              controller: _supplier,
              decoration: fieldDecoration('المورد / المحل', icon: Icons.storefront_outlined),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _invoice,
                decoration: fieldDecoration('رقم الفاتورة', icon: Icons.receipt_long_outlined),
              )),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(
                controller: _date,
                readOnly: true,
                onTap: () async {
                  final date = await pickDate(context,
                      initial: DateTime.tryParse(_date.text), label: 'تاريخ الشراء');
                  if (date != null) setState(() => _date.text = date);
                },
                decoration: fieldDecoration('تاريخ الشراء', icon: Icons.event_outlined),
              )),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}
