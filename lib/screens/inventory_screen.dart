import 'package:flutter/material.dart';

import '../models/material_usage_model.dart';
import '../models/network_model.dart';
import '../models/purchase_model.dart';
import '../models/inventory_stock.dart';
import '../models/ready_device_model.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة والمواد الجاهزة')),
      body: Centered(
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
  final _location = TextEditingController();
  final _notes = TextEditingController();
  List<Purchase> _purchases = [];
  List<Network> _networks = [];
  List<Map<String, Object?>> _points = [];
  List<ReadyDevice> _devices = [];
  Map<int, double> _available = {};
  int? _selectedId;
  int _networkId = 1;
  int? _pointId;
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
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty &&
        !networks.any((network) => network.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final purchases =
        await DbHelper.instance.getAllPurchases(networkId: _networkId);
    final devices =
        await DbHelper.instance.getReadyDevices(networkId: _networkId);
    final points = await DistributionService.instance.getPoints(_networkId);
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
      _points = points;
      _available = availability;
      if (_selectedId == null || !options.any((p) => p.id == _selectedId))
        _selectedId = options.isEmpty ? null : options.first.id;
      _networks = networks;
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
      await DbHelper.instance.insertReadyDevice(
          ReadyDevice(
            networkId: _networkId,
            pointId: _pointId,
            purchaseId: _selectedId!,
            ipAddress: _ip.text.trim(),
            macAddress: _mac.text.trim(),
            vlanId: _vlan.text.trim(),
            broadcastType: _broadcast.text.trim(),
            location: _location.text.trim(),
            createdAt: DateTime.now().toIso8601String(),
            notes: _notes.text.trim(),
          ),
          networkId: _networkId);
      _ip.clear();
      _mac.clear();
      _vlan.clear();
      _broadcast.clear();
      _location.clear();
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
    final lowStock = _purchases.where((purchase) {
      final minimum = double.tryParse(
            purchase.minimumQuantity.trim().replaceAll(',', '.'),
          ) ??
          0;
      return purchase.id != null &&
          InventoryStock.isLow(
            available: _available[purchase.id!] ?? 0,
            minimum: minimum,
          );
    }).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة المبرمجة الجاهزة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<int>(
                  initialValue:
                      _networks.any((network) => network.id == _networkId)
                          ? _networkId
                          : null,
                  decoration: fieldDecoration('شبكة المخزون',
                      icon: Icons.wifi_tethering),
                  dropdownColor: AppColors.card,
                  items: _networks
                      .map((network) => DropdownMenuItem(
                          value: network.id!, child: Text(network.name)))
                      .toList(),
                  onChanged: (value) async {
                    if (value == null) return;
                    setState(() {
                      _networkId = value;
                      _selectedId = null;
                      _pointId = null;
                      _loading = true;
                    });
                    await _load();
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: _points.any((point) => point['id'] == _pointId) ? _pointId : null,
                  decoration: fieldDecoration('نقطة البث (اختياري)', icon: Icons.hub_outlined),
                  dropdownColor: AppColors.card,
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('مخزون عام / غير مركب')),
                    ..._points.map((point) => DropdownMenuItem<int?>(value: point['id'] as int, child: Text('${point['pointNumber'] ?? ''} ${point['name']}')))
                  ],
                  onChanged: (value) => setState(() => _pointId = value),
                ),
                const SizedBox(height: 12),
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
                                  controller: _location,
                                  decoration: fieldDecoration(
                                      'موقع التركيب (اختياري)',
                                      icon: Icons.location_on_outlined)),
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
                if (lowStock.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    borderColor: AppColors.orange,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('تنبيه انخفاض المخزون',
                            style: TextStyle(
                                color: AppColors.orange,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        for (final purchase in lowStock)
                          Text(
                            '${_purchaseLabel(purchase)} — المتاح ${_quantityLabel(_available[purchase.id!] ?? 0)}، حد التنبيه ${purchase.minimumQuantity}',
                          ),
                      ],
                    ),
                  ),
                ],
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
                      if (device.location.isNotEmpty)
                        'الموقع: ${device.location}',
                      if (device.createdAt.isNotEmpty)
                        'أُضيف: ${device.createdAt}',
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
  final _location = TextEditingController();
  final _notes = TextEditingController();
  List<Network> _networks = [];
  List<Map<String, Object?>> _points = [];
  int _networkId = 1;
  int? _pointId;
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
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty &&
        !networks.any((network) => network.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final purchases =
        await DbHelper.instance.getAllPurchases(networkId: _networkId);
    final points = await DistributionService.instance.getPoints(_networkId);
    final usages =
        await DbHelper.instance.getMaterialUsages(networkId: _networkId);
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
      _networks = networks;
      _points = points;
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
      await DbHelper.instance.insertMaterialUsage(
          MaterialUsage(
              networkId: _networkId,
              pointId: _pointId,
              purchaseId: _selectedId!,
              quantityUsed: _quantity.text.trim(),
              usedAt: DateTime.now().toIso8601String(),
              location: _location.text.trim(),
              notes: _notes.text.trim()),
          networkId: _networkId);
      _quantity.clear();
      _location.clear();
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
                DropdownButtonFormField<int>(
                  initialValue:
                      _networks.any((network) => network.id == _networkId)
                          ? _networkId
                          : null,
                  decoration: fieldDecoration('شبكة المخزون',
                      icon: Icons.wifi_tethering),
                  dropdownColor: AppColors.card,
                  items: _networks
                      .map((network) => DropdownMenuItem(
                          value: network.id!, child: Text(network.name)))
                      .toList(),
                  onChanged: (value) async {
                    if (value == null) return;
                    setState(() {
                      _networkId = value;
                      _selectedId = null;
                      _pointId = null;
                      _loading = true;
                    });
                    await _load();
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: _points.any((point) => point['id'] == _pointId) ? _pointId : null,
                  decoration: fieldDecoration('نقطة البث (اختياري)', icon: Icons.hub_outlined),
                  dropdownColor: AppColors.card,
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('مخزون عام / غير مركب')),
                    ..._points.map((point) => DropdownMenuItem<int?>(value: point['id'] as int, child: Text('${point['pointNumber'] ?? ''} ${point['name']}')))
                  ],
                  onChanged: (value) => setState(() => _pointId = value),
                ),
                const SizedBox(height: 12),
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
                              Builder(builder: (context) {
                                final available = _selectedId == null
                                    ? 0.0
                                    : (_available[_selectedId!] ?? 0);
                                final requested = double.tryParse(_quantity.text
                                        .trim()
                                        .replaceAll(',', '.')) ??
                                    0;
                                final enough = requested <= available;
                                return AppCard(
                                  borderColor: requested > 0 && !enough
                                      ? AppColors.orange
                                      : AppColors.cyan.withValues(alpha: .4),
                                  child: Text(
                                    'المتاح الآن: ${_quantityLabel(available)}  •  بعد التسجيل: ${_quantityLabel((available - requested).clamp(0, double.infinity).toDouble())}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: requested > 0 && !enough
                                          ? AppColors.orange
                                          : null,
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _quantity,
                                onChanged: (_) => setState(() {}),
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
                                  controller: _location,
                                  decoration: fieldDecoration(
                                      'موقع الاستخدام (المنطقة أو النقطة)',
                                      icon: Icons.location_on_outlined)),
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
                      subtitle:
                          double.tryParse(purchase.minimumQuantity) != null &&
                                  (_available[purchase.id!] ?? 0) <=
                                      double.parse(purchase.minimumQuantity) &&
                                  double.parse(purchase.minimumQuantity) > 0
                              ? const Text(
                                  'تنبيه: وصل المخزون إلى الحد الأدنى أو دونه',
                                  style: TextStyle(color: AppColors.orange))
                              : Text('حد التنبيه: ${purchase.minimumQuantity}'),
                      trailing: Text(
                        '${_quantityLabel(_available[purchase.id!] ?? 0)} ${purchase.category == PurchaseCategory.cable ? 'متر' : 'صندوق'}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: double.tryParse(purchase.minimumQuantity) !=
                                      null &&
                                  double.parse(purchase.minimumQuantity) > 0 &&
                                  (_available[purchase.id!] ?? 0) <=
                                      double.parse(purchase.minimumQuantity)
                              ? AppColors.orange
                              : null,
                        ),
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
                              '${usage.quantityUsed} ${isCable ? 'متر مستخدم' : 'صندوق مستخدم'}${usage.location.isEmpty ? '' : ' · الموقع: ${usage.location}'}${usage.usedAt.isEmpty ? '' : ' · ${usage.usedAt}'}${usage.notes.isEmpty ? '' : ' · ${usage.notes}'}'),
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
