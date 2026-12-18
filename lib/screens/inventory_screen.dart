import 'package:flutter/material.dart';

import '../models/material_usage_model.dart';
import '../models/purchase_model.dart';
import '../models/ready_device_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  bool _hasDemo = false;
  bool _loading = true;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final hasDemo = await DbHelper.instance.hasDemoInventoryData();
    if (mounted)
      setState(() {
        _hasDemo = hasDemo;
        _loading = false;
      });
  }

  Future<void> _addDemo() async {
    setState(() => _working = true);
    try {
      final count = await DbHelper.instance.addDemoInventoryData();
      await _load();
      if (mounted)
        showSnack(
            context,
            count == 0
                ? 'البيانات التجريبية موجودة بالفعل'
                : 'أضيفت بيانات تجريبية: $count مشتريات مع أجهزة ومواد مسجلة');
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذر إنشاء البيانات التجريبية: $error',
            error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _deleteDemo() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إزالة البيانات التجريبية'),
        content: const Text(
            'سيتم حذف سجلات الشراء التجريبية وما يرتبط بها فقط. لن تتأثر بياناتك الحقيقية.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('إزالة التجريبيات')),
        ],
      ),
    );
    if (accepted != true) return;
    setState(() => _working = true);
    try {
      final count = await DbHelper.instance.deleteDemoInventoryData();
      await _load();
      if (mounted)
        showSnack(context,
            'تم حذف $count من سجلات الشراء التجريبية وسجلاتها المرتبطة');
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذر حذف البيانات التجريبية: $error', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة والمواد الجاهزة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Centered(
              maxWidth: 850,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _InventoryAction(
                    icon: Icons.router_outlined,
                    title: 'الأجهزة المبرمجة الجاهزة',
                    subtitle:
                        'إضافة جهاز من المشتريات وخصم وحدته فورًا، مع بيانات فنية اختيارية',
                    color: AppColors.cyan,
                    onTap: () => _open(const ReadyDevicesScreen()),
                  ),
                  const SizedBox(height: 14),
                  _InventoryAction(
                    icon: Icons.cable,
                    title: 'الصناديق والأسلاك المركّبة',
                    subtitle:
                        'تسجيل أمتار الكابل والصناديق المستخدمة وخصمها من بند الشراء',
                    color: AppColors.green,
                    onTap: () => _open(const InstalledMaterialsScreen()),
                  ),
                  const SizedBox(height: 20),
                  AppCard(
                    borderColor: AppColors.orange.withValues(alpha: .6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('بيانات تجريبية',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 17)),
                        const SizedBox(height: 6),
                        const Text(
                            'تشمل مشتريات وأجهزة جاهزة واستخدام كابل وصناديق، وتظهر بوسم تجريبي في التطبيق.'),
                        const SizedBox(height: 14),
                        Wrap(spacing: 10, runSpacing: 8, children: [
                          FilledButton.icon(
                            onPressed: _working || _hasDemo ? null : _addDemo,
                            icon: _working
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.science_outlined),
                            label: const Text('إضافة بيانات تجريبية'),
                          ),
                          OutlinedButton.icon(
                            onPressed:
                                _working || !_hasDemo ? null : _deleteDemo,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('حذف التجريبيات فقط'),
                          ),
                        ]),
                        if (_hasDemo)
                          const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: Text(
                                'توجد بيانات تجريبية؛ زر الحذف لا يمس المشتريات الحقيقية.',
                                style: TextStyle(color: AppColors.orange)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _InventoryAction extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _InventoryAction(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: EdgeInsets.zero,
        borderColor: color.withValues(alpha: .55),
        child: ListTile(
          onTap: onTap,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: .15),
              child: Icon(icon, color: color)),
          title:
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Padding(
              padding: const EdgeInsets.only(top: 5), child: Text(subtitle)),
          trailing: const Icon(Icons.chevron_left),
        ),
      );
}

String _purchaseLabel(Purchase purchase) {
  final detail = [
    purchase.type,
    purchase.model,
    purchase.cableType,
    purchase.boxSize,
    purchase.switchSpeed
  ].where((value) => value.trim().isNotEmpty).join(' · ');
  return '${purchase.category.label}${detail.isEmpty ? '' : ' — $detail'}${purchase.isDemo ? ' · تجريبي' : ''}';
}

String _quantityLabel(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2);

class ReadyDevicesScreen extends StatefulWidget {
  const ReadyDevicesScreen({super.key});
  @override
  State<ReadyDevicesScreen> createState() => _ReadyDevicesScreenState();
}

class _ReadyDevicesScreenState extends State<ReadyDevicesScreen> {
  final _formKey = GlobalKey<FormState>();
  final _ip = TextEditingController();
  final _mac = TextEditingController();
  final _vlan = TextEditingController();
  final _broadcast = TextEditingController();
  final _notes = TextEditingController();
  List<Purchase> _purchases = [];
  List<ReadyDevice> _devices = [];
  Map<int, double> _available = {};
  int? _selectedId;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ip.dispose();
    _mac.dispose();
    _vlan.dispose();
    _broadcast.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final purchases = await DbHelper.instance.getAllPurchases();
    final devices = await DbHelper.instance.getReadyDevices();
    final availability = <int, double>{};
    for (final purchase in purchases) {
      if (purchase.id != null)
        availability[purchase.id!] =
            await DbHelper.instance.getAvailableQuantity(purchase.id!);
    }
    final options = purchases
        .where((purchase) =>
            purchase.id != null &&
            purchase.category != PurchaseCategory.cable &&
            purchase.category != PurchaseCategory.box &&
            (availability[purchase.id!] ?? 0) >= 1)
        .toList();
    if (!mounted) return;
    setState(() {
      _purchases = purchases;
      _devices = devices;
      _available = availability;
      if (_selectedId == null || !options.any((p) => p.id == _selectedId))
        _selectedId = options.isEmpty ? null : options.first.id;
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_selectedId == null) {
      showSnack(context, 'لا يوجد بند شراء متاح؛ أضف مشتريات أولًا.',
          error: true);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await DbHelper.instance.insertReadyDevice(ReadyDevice(
        purchaseId: _selectedId!,
        ipAddress: _ip.text.trim(),
        macAddress: _mac.text.trim(),
        vlanId: _vlan.text.trim(),
        broadcastType: _broadcast.text.trim(),
        notes: _notes.text.trim(),
      ));
      _ip.clear();
      _mac.clear();
      _vlan.clear();
      _broadcast.clear();
      _notes.clear();
      await _load();
      if (mounted)
        showSnack(
            context, 'أضيف الجهاز إلى الجاهزة وخُصمت وحدة من مخزون الشراء.');
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذرت إضافة الجهاز: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(ReadyDevice device) async {
    if (device.id == null) return;
    await DbHelper.instance.deleteReadyDevice(device.id!);
    await _load();
    if (mounted)
      showSnack(context, 'حُذف الجهاز وعادت وحدته إلى المخزون المتاح.');
  }

  @override
  Widget build(BuildContext context) {
    final options = _purchases
        .where((p) =>
            p.id != null &&
            p.category != PurchaseCategory.cable &&
            p.category != PurchaseCategory.box &&
            (_available[p.id!] ?? 0) >= 1)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة المبرمجة الجاهزة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                    child: Form(
                        key: _formKey,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('إضافة جهاز جاهز',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int>(
                                initialValue: _selectedId,
                                isExpanded: true,
                                decoration: fieldDecoration(
                                    'بند الشراء (لتحديد المخزون المراد خصمه)',
                                    icon: Icons.inventory_2_outlined),
                                items: options
                                    .map((purchase) => DropdownMenuItem(
                                        value: purchase.id,
                                        child: Text(
                                            '${_purchaseLabel(purchase)} — متاح ${_quantityLabel(_available[purchase.id!] ?? 0)}',
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: (value) =>
                                    setState(() => _selectedId = value),
                                validator: (value) => value == null
                                    ? 'اختر بند شراء متاحًا'
                                    : null,
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _ip,
                                  decoration: fieldDecoration(
                                      'عنوان IP (اختياري)',
                                      icon: Icons.language),
                                  textDirection: TextDirection.ltr),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _mac,
                                  decoration: fieldDecoration(
                                      'عنوان MAC (اختياري)',
                                      icon: Icons.memory),
                                  textDirection: TextDirection.ltr),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _vlan,
                                  decoration: fieldDecoration('VLAN (اختياري)',
                                      icon: Icons.tag)),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _broadcast,
                                  decoration: fieldDecoration(
                                      'نوع البث (اختياري)',
                                      icon: Icons.wifi_tethering)),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _notes,
                                  decoration: fieldDecoration(
                                      'ملاحظات (اختياري)',
                                      icon: Icons.notes),
                                  maxLines: 2),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                  onPressed: _saving ? null : _save,
                                  icon: _saving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Icon(Icons.add),
                                  label: const Text('إضافة وخصم وحدة')),
                            ]))),
                const SizedBox(height: 14),
                Text('الأجهزة الموجودة (${_devices.length})',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_devices.isEmpty)
                  const AppCard(child: Text('لا توجد أجهزة جاهزة حاليًا.')),
                for (final device in _devices) ...[
                  Builder(builder: (context) {
                    final purchase = _purchases
                        .where((p) => p.id == device.purchaseId)
                        .firstOrNull;
                    final details = <String>[
                      if (device.ipAddress.isNotEmpty)
                        'IP: ${device.ipAddress}',
                      if (device.macAddress.isNotEmpty)
                        'MAC: ${device.macAddress}',
                      if (device.vlanId.isNotEmpty) 'VLAN: ${device.vlanId}',
                      if (device.broadcastType.isNotEmpty)
                        'البث: ${device.broadcastType}',
                      if (device.notes.isNotEmpty) device.notes,
                    ];
                    return AppCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(purchase == null
                              ? 'بند شراء غير متوفر'
                              : _purchaseLabel(purchase)),
                          subtitle: Text(details.isEmpty
                              ? 'لا توجد بيانات فنية إضافية'
                              : details.join(' · ')),
                          trailing: IconButton(
                              tooltip: 'إزالة الجهاز وإرجاعه للمخزون',
                              icon: const Icon(Icons.undo,
                                  color: AppColors.orange),
                              onPressed: () => _delete(device)),
                        ));
                  }),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}

class InstalledMaterialsScreen extends StatefulWidget {
  const InstalledMaterialsScreen({super.key});
  @override
  State<InstalledMaterialsScreen> createState() =>
      _InstalledMaterialsScreenState();
}

class _InstalledMaterialsScreenState extends State<InstalledMaterialsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _notes = TextEditingController();
  List<Purchase> _purchases = [];
  List<MaterialUsage> _usages = [];
  Map<int, double> _available = {};
  int? _selectedId;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final purchases = await DbHelper.instance.getAllPurchases();
    final usages = await DbHelper.instance.getMaterialUsages();
    final availability = <int, double>{};
    for (final purchase in purchases) {
      if (purchase.id != null)
        availability[purchase.id!] =
            await DbHelper.instance.getAvailableQuantity(purchase.id!);
    }
    final options = purchases
        .where((p) =>
            p.id != null &&
            (p.category == PurchaseCategory.cable ||
                p.category == PurchaseCategory.box) &&
            (availability[p.id!] ?? 0) > 0)
        .toList();
    if (!mounted) return;
    setState(() {
      _purchases = purchases;
      _usages = usages;
      _available = availability;
      if (_selectedId == null || !options.any((p) => p.id == _selectedId))
        _selectedId = options.isEmpty ? null : options.first.id;
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_selectedId == null) {
      showSnack(context, 'لا توجد أسلاك أو صناديق متاحة؛ أضف مشتريات أولًا.',
          error: true);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await DbHelper.instance.insertMaterialUsage(MaterialUsage(
          purchaseId: _selectedId!,
          quantityUsed: _quantity.text.trim(),
          notes: _notes.text.trim()));
      _quantity.clear();
      _notes.clear();
      await _load();
      if (mounted)
        showSnack(context, 'سُجل الاستخدام وخُصمت الكمية من المخزون.');
    } catch (error) {
      if (mounted)
        showSnack(context, 'تعذر تسجيل الاستخدام: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(MaterialUsage usage) async {
    if (usage.id == null) return;
    await DbHelper.instance.deleteMaterialUsage(usage.id!);
    await _load();
    if (mounted)
      showSnack(context, 'حُذف سجل الاستخدام وعادت الكمية إلى المخزون المتاح.');
  }

  @override
  Widget build(BuildContext context) {
    final options = _purchases
        .where((p) =>
            p.id != null &&
            (p.category == PurchaseCategory.cable ||
                p.category == PurchaseCategory.box) &&
            (_available[p.id!] ?? 0) > 0)
        .toList();
    final materialStock = _purchases
        .where((p) =>
            p.id != null &&
            (p.category == PurchaseCategory.cable ||
                p.category == PurchaseCategory.box))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('الصناديق والأسلاك المركّبة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                    child: Form(
                        key: _formKey,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('تسجيل مادة مركّبة',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int>(
                                initialValue: _selectedId,
                                isExpanded: true,
                                decoration: fieldDecoration(
                                    'السلك أو الصندوق من المشتريات',
                                    icon: Icons.inventory_2_outlined),
                                items: options.map((purchase) {
                                  final unit = purchase.category ==
                                          PurchaseCategory.cable
                                      ? 'متر'
                                      : 'صندوق';
                                  return DropdownMenuItem(
                                      value: purchase.id,
                                      child: Text(
                                          '${_purchaseLabel(purchase)} — متاح ${_quantityLabel(_available[purchase.id!] ?? 0)} $unit',
                                          overflow: TextOverflow.ellipsis));
                                }).toList(),
                                onChanged: (value) =>
                                    setState(() => _selectedId = value),
                                validator: (value) => value == null
                                    ? 'اختر بند شراء متاحًا'
                                    : null,
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _quantity,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                textDirection: TextDirection.ltr,
                                decoration: fieldDecoration(
                                    'الكمية المستخدمة (متر أو عدد صناديق)',
                                    icon: Icons.straighten),
                                validator: (value) {
                                  final number = double.tryParse((value ?? '')
                                      .trim()
                                      .replaceAll(',', '.'));
                                  if (number == null || number <= 0)
                                    return 'أدخل كمية أكبر من صفر';
                                  if (_selectedId != null) {
                                    final selected = _purchases
                                        .where((p) => p.id == _selectedId)
                                        .firstOrNull;
                                    if (selected?.category ==
                                            PurchaseCategory.box &&
                                        number != number.roundToDouble())
                                      return 'عدد الصناديق يجب أن يكون عددًا صحيحًا';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                  controller: _notes,
                                  decoration: fieldDecoration(
                                      'ملاحظات (اختياري)',
                                      icon: Icons.notes)),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                  onPressed: _saving ? null : _save,
                                  icon: _saving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Icon(Icons.construction),
                                  label: const Text(
                                      'تسجيل الاستخدام وخصم المخزون')),
                            ]))),
                const SizedBox(height: 14),
                const Text('المخزون المتبقي',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (materialStock.isEmpty)
                  const AppCard(
                      child:
                          Text('لا توجد أسلاك أو صناديق مسجلة في المشتريات.')),
                for (final purchase in materialStock) ...[
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      title: Text(_purchaseLabel(purchase)),
                      trailing: Text(
                        '${_quantityLabel(_available[purchase.id!] ?? 0)} ${purchase.category == PurchaseCategory.cable ? 'متر' : 'صندوق'}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 8),
                Text('سجلات الاستخدام (${_usages.length})',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_usages.isEmpty)
                  const AppCard(
                      child: Text('لا توجد مواد مركبة مسجلة حاليًا.')),
                for (final usage in _usages) ...[
                  Builder(builder: (context) {
                    final purchase = _purchases
                        .where((p) => p.id == usage.purchaseId)
                        .firstOrNull;
                    final isCable =
                        purchase?.category == PurchaseCategory.cable;
                    return AppCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(purchase == null
                              ? 'بند شراء غير متوفر'
                              : _purchaseLabel(purchase)),
                          subtitle: Text(
                              '${usage.quantityUsed} ${isCable ? 'متر مستخدم' : 'صندوق مستخدم'}${usage.notes.isEmpty ? '' : ' · ${usage.notes}'}'),
                          trailing: IconButton(
                              tooltip: 'إزالة سجل الاستخدام وإعادة الكمية',
                              icon: const Icon(Icons.undo,
                                  color: AppColors.orange),
                              onPressed: () => _delete(usage)),
                        ));
                  }),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}
