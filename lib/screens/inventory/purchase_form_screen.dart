import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/inventory_service.dart';
import '../../services/settings_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';

/// Add/edit purchase with only the owner-requested fields: currency
/// (remembered), category (disabled while editing), purchase date, optional
/// invoice, low-stock alert limit, notes, plus the per-category fields.
class PurchaseFormScreen extends StatefulWidget {
  final int networkId;
  final Purchase? purchase;
  const PurchaseFormScreen({super.key, required this.networkId, this.purchase});

  @override
  State<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends State<PurchaseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _type;
  late final TextEditingController _model;
  late final TextEditingController _size;
  late final TextEditingController _quantity;
  late final TextEditingController _unitPrice;
  late final TextEditingController _minQuantity;
  late final TextEditingController _invoice;
  late final TextEditingController _date;
  late final TextEditingController _notes;
  String _category = purchaseCategories.first;
  Currency _currency = Currency.yer;
  String _wireType = wireTypes.first;
  String _switchSpeed = switchSpeeds.first;
  bool _saving = false;

  bool get _editing => widget.purchase != null;
  bool get _isWires => _category == 'أسلاك';
  bool get _isIntegerQty => _category != 'أسلاك';

  @override
  void initState() {
    super.initState();
    final p = widget.purchase;
    _type = TextEditingController(text: p?.type ?? '');
    _model = TextEditingController(text: p?.model ?? '');
    _size = TextEditingController();
    _quantity = TextEditingController(
      text: p == null ? '1' : formatQuantity(p.quantity),
    );
    _unitPrice = TextEditingController(
      text: p == null ? '' : formatNumber(p.unitPrice),
    );
    _minQuantity = TextEditingController(
      text: p == null ? '0' : formatQuantity(p.minQuantity),
    );
    _invoice = TextEditingController(text: p?.invoiceNumber ?? '');
    _date = TextEditingController(
      text: p?.purchaseDate ?? formatDate(DateTime.now()),
    );
    _notes = TextEditingController(text: p?.notes ?? '');
    if (p != null) {
      _category = purchaseCategories.contains(p.category) ? p.category : 'أخرى';
      _currency = p.currency;
      if (wireTypes.contains(p.type)) _wireType = p.type;
      if (switchSpeeds.contains(p.type)) _switchSpeed = p.type;
      // Boxes store the size in the model field.
      if (_category == 'الصناديق') _size.text = p.model;
    } else {
      SettingsService.instance.defaultCurrency().then((code) {
        if (mounted) setState(() => _currency = Currency.parse(code));
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _type,
      _model,
      _size,
      _quantity,
      _unitPrice,
      _minQuantity,
      _invoice,
      _date,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validateQuantity(String? value) {
    if (value == null || value.trim().isEmpty) return 'الكمية مطلوبة.';
    final n = v.parseDecimal(value);
    if (n == null || n <= 0) return 'الكمية يجب أن تكون أكبر من صفر.';
    if (_isIntegerQty && n != n.roundToDouble()) {
      return 'الكمية يجب أن تكون عددًا صحيحًا أكبر من صفر.';
    }
    return null;
  }

  String? _validatePrice(String? value) {
    if (value == null || value.trim().isEmpty) return 'السعر مطلوب.';
    final n = v.parseDecimal(value);
    if (n == null || n < 0) return 'أدخل سعرًا صحيحًا.';
    return null;
  }

  String? _validateAlertLimit(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return null;
    final n = v.parseDecimal(raw);
    if (n == null || n < 0) return 'حد التنبيه يجب أن يكون 0 أو أكثر.';
    return null;
  }

  /// Builds the stored item name from the category-specific fields.
  String _buildItemName() {
    switch (_category) {
      case 'أجهزة البث':
        final parts = <String>[
          if (_type.text.trim().isNotEmpty) _type.text.trim(),
          if (_model.text.trim().isNotEmpty) _model.text.trim(),
        ];
        return parts.isEmpty ? 'أجهزة بث' : parts.join(' ');
      case 'أسلاك':
        return 'سلك $_wireType';
      case 'سويتشات':
        final parts = <String>[
          'سويتش $_switchSpeed',
          if (_type.text.trim().isNotEmpty) _type.text.trim(),
          if (_model.text.trim().isNotEmpty) _model.text.trim(),
        ];
        return parts.join(' ');
      case 'الصناديق':
        final size = _size.text.trim();
        return size.isEmpty ? 'صندوق' : 'صندوق $size';
      case 'راوترات':
      case 'نقاط وصول':
      case 'مودمات / ONU':
      case 'كاميرات':
        // Prefix with the point-box asset kind so the stored item name also
        // reads correctly in stock, search and ready-device deployment.
        final kindLabel = switch (_category) {
          'راوترات' => 'راوتر',
          'نقاط وصول' => 'نقطة وصول',
          'مودمات / ONU' => 'مودم ONU',
          _ => 'كاميرا',
        };
        final parts = <String>[
          kindLabel,
          if (_type.text.trim().isNotEmpty) _type.text.trim(),
          if (_model.text.trim().isNotEmpty) _model.text.trim(),
        ];
        return parts.join(' ');
      default:
        final t = _type.text.trim();
        return t.isEmpty ? 'أخرى' : t;
    }
  }

  String _buildType() {
    switch (_category) {
      case 'أسلاك':
        return _wireType;
      case 'سويتشات':
        return _switchSpeed;
      case 'الصناديق':
        return _size.text.trim();
      default:
        return _type.text;
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final purchase = Purchase(
        id: widget.purchase?.id,
        uuid: widget.purchase?.uuid ?? newUuid(),
        networkId: widget.networkId,
        category: _editing ? widget.purchase!.category : _category,
        itemName: _buildItemName(),
        type: _buildType(),
        model: _category == 'الصناديق' ? _size.text : _model.text,
        quantity: v.parseDecimal(_quantity.text) ?? 0,
        unit: _isWires ? 'متر' : 'قطعة',
        unitPrice: v.parseDecimal(_unitPrice.text) ?? 0,
        currency: _currency,
        minQuantity: v.parseDecimal(_minQuantity.text) ?? 0,
        invoiceNumber: _invoice.text,
        supplier: widget.purchase?.supplier ?? '',
        purchaseDate: _date.text,
        notes: _notes.text,
        isDemo: widget.purchase?.isDemo ?? false,
      );
      if (widget.purchase == null) {
        await InventoryService.instance.createPurchase(purchase);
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
    final editing = _editing;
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
            const Text(
              'العملة',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.cyan,
              ),
            ),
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
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: fieldDecoration(
                'الصنف',
                icon: Icons.category_outlined,
              ),
              items: [
                for (final c in purchaseCategories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: editing
                  ? null
                  : (v) => setState(
                      () => _category = v ?? purchaseCategories.first,
                    ),
            ),
            if (editing)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'الصنف لا يتغير عند التعديل.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 16),
            ..._categoryFields(),
            const SizedBox(height: 16),
            const Text(
              'الكمية والسعر',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _quantity,
                    keyboardType: _isIntegerQty
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(
                      _isWires ? 'كمية المتر' : 'الكمية',
                      icon: Icons.numbers,
                    ),
                    validator: _validateQuantity,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: fieldDecoration(
                      _isWires
                          ? 'سعر المتر (${_currency.symbol})'
                          : 'سعر الوحدة (${_currency.symbol})',
                      icon: Icons.payments_outlined,
                    ),
                    validator: _validatePrice,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            if (editing)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'تعديل الكمية يُسجَّل تلقائيًا كتسوية في سجل الحركات.',
                  style: TextStyle(color: AppColors.orange, fontSize: 12),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'الإجمالي: ${formatMoney((v.parseDecimal(_quantity.text) ?? 0) * (v.parseDecimal(_unitPrice.text) ?? 0), _currency)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 16),
            const Text(
              'المصدر',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _invoice,
                    decoration: fieldDecoration(
                      'رقم الفاتورة (اختياري)',
                      icon: Icons.receipt_long_outlined,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _date,
                    readOnly: true,
                    onTap: () async {
                      final date = await pickDate(
                        context,
                        initial: DateTime.tryParse(_date.text),
                        label: 'تاريخ الشراء',
                      );
                      if (date != null) setState(() => _date.text = date);
                    },
                    decoration: fieldDecoration(
                      'تاريخ الشراء',
                      icon: Icons.event_outlined,
                      suffix: const Icon(Icons.calendar_month),
                    ),
                    validator: (val) =>
                        validateRequired(val, field: 'تاريخ الشراء'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _minQuantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: fieldDecoration(
                'حد التنبيه عند انخفاض المخزون (0 = إيقاف)',
                icon: Icons.notification_add_outlined,
              ),
              validator: _validateAlertLimit,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: fieldDecoration('ملاحظات أخرى', icon: Icons.notes),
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

  Widget _textField(
    TextEditingController controller,
    String label, {
    IconData icon = Icons.label_outline,
    String? hint,
    bool required = false,
  }) => TextFormField(
    controller: controller,
    decoration: fieldDecoration(label, icon: icon, hint: hint),
    validator: required ? (val) => validateRequired(val, field: label) : null,
  );

  List<Widget> _categoryFields() {
    switch (_category) {
      case 'أجهزة البث':
        return [
          _textField(_type, 'نوع الجهاز', icon: Icons.memory, required: true),
          const SizedBox(height: 12),
          _textField(_model, 'الموديل', icon: Icons.memory_outlined),
        ];
      case 'أسلاك':
        return [
          DropdownButtonFormField<String>(
            initialValue: _wireType,
            decoration: fieldDecoration('نوع السلك', icon: Icons.cable),
            items: [
              for (final t in wireTypes)
                DropdownMenuItem(value: t, child: Text(t)),
            ],
            onChanged: (v) => setState(() => _wireType = v ?? wireTypes.first),
          ),
        ];
      case 'سويتشات':
        return [
          DropdownButtonFormField<String>(
            initialValue: _switchSpeed,
            decoration: fieldDecoration('فئة السويتش', icon: Icons.speed),
            items: [
              for (final t in switchSpeeds)
                DropdownMenuItem(value: t, child: Text(t)),
            ],
            onChanged: (v) =>
                setState(() => _switchSpeed = v ?? switchSpeeds.first),
          ),
          const SizedBox(height: 12),
          _textField(_type, 'النوع', icon: Icons.label_outline),
          const SizedBox(height: 12),
          _textField(_model, 'الموديل', icon: Icons.memory_outlined),
        ];
      case 'الصناديق':
        return [
          _textField(_size, 'المقاس', icon: Icons.straighten, required: true),
        ];
      case 'راوترات':
      case 'نقاط وصول':
      case 'مودمات / ONU':
      case 'كاميرات':
        return [
          _textField(_type, 'النوع', icon: Icons.label_outline),
          const SizedBox(height: 12),
          _textField(_model, 'الموديل', icon: Icons.memory_outlined),
        ];
      default:
        return [_textField(_type, 'النوع', icon: Icons.label_outline)];
    }
  }
}
