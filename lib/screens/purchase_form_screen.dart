import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/purchase_model.dart';
import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../utils/active_network.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class PurchaseFormScreen extends StatefulWidget {
  final Purchase? purchase;
  final int? networkId;
  const PurchaseFormScreen({super.key, this.purchase, this.networkId});

  @override
  State<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends State<PurchaseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _invoice;
  late final TextEditingController _notes;
  late final TextEditingController _type;
  late final TextEditingController _model;
  late final TextEditingController _price;
  late final TextEditingController _length;
  late final TextEditingController _meterPrice;
  late final TextEditingController _quantity;
  late final TextEditingController _boxSize;
  late final TextEditingController _minimumQuantity;
  late PurchaseCategory _category;
  late DateTime _date;
  String _currency = supportedCurrencies.keys.first;
  String _cableType = 'كهرباء';
  String _switchSpeed = 'على 100';
  List<Network> _networks = [];
  int _networkId = 1;
  bool _saving = false;

  bool get _isEdit => widget.purchase != null;

  @override
  void initState() {
    super.initState();
    final item = widget.purchase;
    _category = item?.category ?? PurchaseCategory.broadcastDevice;
    if (item != null && item.currency.isNotEmpty) _currency = item.currency;
    if (item == null) _loadLastCurrency();
    _invoice = TextEditingController(text: item?.invoiceNumber ?? '');
    _notes = TextEditingController(text: item?.notes ?? '');
    _type = TextEditingController(text: item?.type ?? '');
    _model = TextEditingController(text: item?.model ?? '');
    _price = TextEditingController(text: item?.unitPrice ?? '');
    _length = TextEditingController(text: item?.lengthMeters ?? '');
    _meterPrice = TextEditingController(text: item?.meterPrice ?? '');
    _quantity = TextEditingController(
        text: item == null
            ? ''
            : item.quantity.isEmpty &&
                    item.category == PurchaseCategory.broadcastDevice
                ? '1'
                : item.quantity);
    _boxSize = TextEditingController(text: item?.boxSize ?? '');
    _minimumQuantity =
        TextEditingController(text: item?.minimumQuantity ?? '0');
    _date = DateTime.tryParse(item?.purchaseDate ?? '') ?? DateTime.now();
    _cableType =
        item?.cableType.isNotEmpty == true ? item!.cableType : 'كهرباء';
    _switchSpeed =
        item?.switchSpeed.isNotEmpty == true ? item!.switchSpeed : 'على 100';
    _networkId = item?.networkId ?? widget.networkId ?? ActiveNetwork.id ?? 1;
    _loadNetworks();
  }

  Future<void> _loadNetworks() async {
    final networks = await DbHelper.instance.getNetworks();
    if (!mounted) return;
    setState(() {
      _networks = networks;
      if (!networks.any((network) => network.id == _networkId)) {
        _networkId = networks.isEmpty ? 1 : networks.first.id!;
      }
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _invoice,
      _notes,
      _type,
      _model,
      _price,
      _length,
      _meterPrice,
      _quantity,
      _boxSize,
      _minimumQuantity,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _required(String? value, String field) =>
      value == null || value.trim().isEmpty ? 'أدخل $field' : null;

  String? _positiveNumber(String? value, String field) {
    final required = _required(value, field);
    if (required != null) return required;
    final number = double.tryParse(value!.trim().replaceAll(',', '.'));
    if (number == null || number <= 0) return 'أدخل $field أكبر من صفر';
    return null;
  }

  String? _positiveInteger(String? value, String field) {
    final required = _required(value, field);
    if (required != null) return required;
    final number = int.tryParse(value!.trim());
    if (number == null || number <= 0)
      return 'أدخل $field كعدد صحيح أكبر من صفر';
    return null;
  }

  Future<void> _pickDate() async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );
    if (chosen != null) setState(() => _date = chosen);
  }

  Future<void> _loadLastCurrency() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('makari_last_currency');
    if (saved != null && supportedCurrencies.containsKey(saved) && mounted) {
      setState(() => _currency = saved);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final old = widget.purchase;
    final item = Purchase(
      id: old?.id,
      networkId: _networkId,
      category: _category,
      invoiceNumber: _invoice.text.trim(),
      purchaseDate: formatDate(_date),
      notes: _notes.text.trim(),
      type: _category == PurchaseCategory.broadcastDevice ||
              _category == PurchaseCategory.networkSwitch ||
              _category == PurchaseCategory.other
          ? _type.text.trim()
          : '',
      model: _category == PurchaseCategory.broadcastDevice ||
              _category == PurchaseCategory.networkSwitch
          ? _model.text.trim()
          : '',
      unitPrice: _category == PurchaseCategory.cable ? '' : _price.text.trim(),
      cableType: _category == PurchaseCategory.cable ? _cableType : '',
      lengthMeters:
          _category == PurchaseCategory.cable ? _length.text.trim() : '',
      meterPrice:
          _category == PurchaseCategory.cable ? _meterPrice.text.trim() : '',
      switchSpeed:
          _category == PurchaseCategory.networkSwitch ? _switchSpeed : '',
      quantity: _category == PurchaseCategory.networkSwitch ||
              _category == PurchaseCategory.box ||
              _category == PurchaseCategory.other ||
              _category == PurchaseCategory.broadcastDevice
          ? _quantity.text.trim()
          : '',
      boxSize: _category == PurchaseCategory.box ? _boxSize.text.trim() : '',
      minimumQuantity: _minimumQuantity.text.trim().isEmpty
          ? '0'
          : _minimumQuantity.text.trim(),
      isDemo: old?.isDemo ?? false,
      currency: _currency,
    );
    try {
      if (old == null) {
        await DbHelper.instance.insertPurchase(item);
      } else {
        await DbHelper.instance.updatePurchase(item);
      }
      (await SharedPreferences.getInstance())
          .setString('makari_last_currency', _currency);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'تعذر حفظ سجل الشراء: ${friendlyError(error)}',
          error: true);
    }
  }

  InputDecoration _decoration(String label, IconData icon) =>
      fieldDecoration(label, icon: icon);

  Widget _textField(
    TextEditingController controller,
    String label, {
    required IconData icon,
    String? Function(String?)? validator,
    bool numeric = false,
  }) =>
      TextFormField(
        controller: controller,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        textDirection: numeric ? TextDirection.ltr : null,
        decoration: _decoration(label, icon),
        validator: validator,
      );

  List<Widget> _categoryFields() {
    switch (_category) {
      case PurchaseCategory.broadcastDevice:
        return [
          _textField(_type, 'نوع الجهاز',
              icon: Icons.router, validator: (v) => _required(v, 'نوع الجهاز')),
          _textField(_model, 'الموديل',
              icon: Icons.category, validator: (v) => _required(v, 'الموديل')),
          _textField(_quantity, 'الكمية',
              icon: Icons.numbers,
              numeric: true,
              validator: (v) => _positiveInteger(v, 'الكمية')),
          _textField(_price, 'السعر',
              icon: Icons.payments_outlined,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'السعر')),
        ];
      case PurchaseCategory.cable:
        return [
          DropdownButtonFormField<String>(
            initialValue: _cableType,
            decoration: _decoration('نوع السلك', Icons.cable),
            dropdownColor: AppColors.card,
            items: const ['كهرباء', 'بيانات FTP', 'بيانات SFTP']
                .map((value) =>
                    DropdownMenuItem(value: value, child: Text(value)))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _cableType = value);
            },
          ),
          _textField(_length, 'كمية المتر',
              icon: Icons.straighten,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'كمية المتر')),
          _textField(_meterPrice, 'سعر المتر',
              icon: Icons.payments_outlined,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'سعر المتر')),
        ];
      case PurchaseCategory.networkSwitch:
        return [
          DropdownButtonFormField<String>(
            initialValue: _switchSpeed,
            decoration: _decoration('فئة السويتش', Icons.speed),
            dropdownColor: AppColors.card,
            items: const ['على 100', 'على 1000']
                .map((value) =>
                    DropdownMenuItem(value: value, child: Text(value)))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _switchSpeed = value);
            },
          ),
          _textField(_quantity, 'الكمية',
              icon: Icons.numbers,
              numeric: true,
              validator: (v) => _positiveInteger(v, 'الكمية')),
          _textField(_type, 'النوع',
              icon: Icons.category, validator: (v) => _required(v, 'النوع')),
          _textField(_model, 'الموديل',
              icon: Icons.devices, validator: (v) => _required(v, 'الموديل')),
          _textField(_price, 'السعر للوحدة',
              icon: Icons.payments_outlined,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'السعر')),
        ];
      case PurchaseCategory.box:
        return [
          _textField(_boxSize, 'المقاس',
              icon: Icons.straighten, validator: (v) => _required(v, 'المقاس')),
          _textField(_quantity, 'الكمية',
              icon: Icons.numbers,
              numeric: true,
              validator: (v) => _positiveInteger(v, 'الكمية')),
          _textField(_price, 'السعر للوحدة',
              icon: Icons.payments_outlined,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'السعر')),
        ];
      case PurchaseCategory.other:
        return [
          _textField(_type, 'النوع',
              icon: Icons.category, validator: (v) => _required(v, 'النوع')),
          _textField(_quantity, 'الكمية',
              icon: Icons.numbers,
              numeric: true,
              validator: (v) => _positiveInteger(v, 'الكمية')),
          _textField(_price, 'السعر للوحدة',
              icon: Icons.payments_outlined,
              numeric: true,
              validator: (v) => _positiveNumber(v, 'السعر')),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = _categoryFields();
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'تعديل شراء' : 'إضافة شراء')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Centered(
          maxWidth: 850,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int>(
                  initialValue:
                      _networks.any((network) => network.id == _networkId)
                          ? _networkId
                          : null,
                  decoration: _decoration('الشبكة', Icons.wifi_tethering),
                  dropdownColor: AppColors.card,
                  items: _networks
                      .map((network) => DropdownMenuItem(
                            value: network.id!,
                            child: Text(network.name),
                          ))
                      .toList(),
                  onChanged: _isEdit
                      ? null
                      : (value) {
                          if (value != null) setState(() => _networkId = value);
                        },
                  validator: (value) => value == null ? 'أضف شبكة أولًا' : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _currency,
                  decoration: _decoration('العملة', Icons.payments_outlined),
                  dropdownColor: AppColors.card,
                  items: supportedCurrencies.entries
                      .map((e) => DropdownMenuItem(
                          value: e.key, child: Text('${e.value} (${e.key})')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _currency = v);
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<PurchaseCategory>(
                  initialValue: _category,
                  decoration: _decoration('الصنف', Icons.shopping_bag_outlined),
                  dropdownColor: AppColors.card,
                  items: PurchaseCategory.values
                      .map((category) => DropdownMenuItem(
                            value: category,
                            child: Text(category.label),
                          ))
                      .toList(),
                  onChanged: _isEdit
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _category = value);
                          }
                        },
                ),
                const SizedBox(height: 14),
                _textField(_invoice, 'رقم الفاتورة (اختياري)',
                    icon: Icons.receipt_long),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickDate,
                  child: InputDecorator(
                    decoration: _decoration('تاريخ الشراء', Icons.event),
                    child: Text(formatDate(_date)),
                  ),
                ),
                const SizedBox(height: 14),
                for (final field in fields) ...[
                  field,
                  const SizedBox(height: 14),
                ],
                _textField(
                  _minimumQuantity,
                  'حد التنبيه عند انخفاض المخزون (0 لتعطيل التنبيه)',
                  icon: Icons.notifications_active_outlined,
                  numeric: true,
                  validator: (value) {
                    final number = double.tryParse(
                        (value ?? '').trim().replaceAll(',', '.'));
                    if (number == null || number < 0) {
                      return 'أدخل حدًا يساوي صفرًا أو أكبر';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                _textField(_notes, 'ملاحظات أخرى (اختياري)', icon: Icons.notes),
                const SizedBox(height: 24),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save),
                    label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ سجل الشراء'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
