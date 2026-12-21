import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/distribution_models.dart';
import '../../models/client_model.dart';
import '../../models/device_model.dart';
import '../../models/purchase_model.dart';
import '../../services/clients_service.dart';
import '../../services/db_helper.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/helpers.dart';
import 'distribution_common.dart';
import 'point_form_screen.dart';
import 'point_topology_screen.dart';
import 'switch_links_screen.dart';
import 'switch_ports_screen.dart';

class PointDetailScreen extends StatefulWidget {
  final Map<String, Object?> point;
  final int networkId;
  const PointDetailScreen(
      {super.key, required this.point, required this.networkId});
  @override
  State<PointDetailScreen> createState() => _PointDetailScreenState();
}

class _PointDetailScreenState extends State<PointDetailScreen> {
  late Map<String, Object?> _point = widget.point;
  String _areaPath = '';
  List<Device> _devices = [];
  List<Client> _clients = [];
  ({int devices, int clients, int usedPorts, int totalPorts}) _counters =
      (devices: 0, clients: 0, usedPorts: 0, totalPorts: 0);
  List<Map<String, Object?>> _assets = [];
  List<Map<String, Object?>> _switches = [];
  List<PointMaterialLine> _materials = [];
  bool _loading = true;
  int get _pointId => _point['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = DistributionService.instance;
    final fresh = await service.getPoint(_pointId, widget.networkId);
    final assets = await service.getAssets(_pointId);
    final switches = await service.getSwitches(_pointId);
    final materials = await service
        .getPointMaterials(networkId: widget.networkId, pointId: _pointId);
    final counters = await service.getPointCounters(_pointId, widget.networkId);
    final areas = await service.getAreas(widget.networkId);
    final devices = (await DbHelper.instance.getAll(networkId: widget.networkId))
        .where((d) => d.pointId == _pointId)
        .toList();
    final clients = await ClientsService.instance
        .getClients(widget.networkId, pointId: _pointId);
    if (!mounted) return;
    final area = areas.where((a) => a['id'] == (fresh ?? _point)['areaId']).firstOrNull;
    final parent = areas.where((a) => a['id'] == area?['parentId']).firstOrNull;
    setState(() {
      if (fresh != null) _point = fresh;
      _areaPath = area == null
          ? ''
          : parent == null
              ? '${area['name']}'
              : '${parent['name']} / ${area['name']}';
      _assets = assets;
      _switches = switches;
      _materials = materials;
      _counters = counters;
      _devices = devices;
      _clients = clients;
      _loading = false;
    });
  }

  Future<void> _open(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
        showSnack(context, 'تعذر فتح الرابط على هذا الجهاز.', error: true);
      }
    } catch (_) {
      if (mounted) showSnack(context, 'تعذر فتح الرابط على هذا الجهاز.', error: true);
    }
  }

  Uri? get _mapsUri {
    final lat = '${_point['latitude'] ?? ''}'.trim();
    final lng = '${_point['longitude'] ?? ''}'.trim();
    if (lat.isEmpty || lng.isEmpty) return null;
    return Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
  }

  Widget _infoRow(IconData icon, String label, String value) => value.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: AppColors.cyan),
            const SizedBox(width: 8),
            Expanded(child: Text('$label: $value')),
          ]));

  Widget _counter(String label, String value, Color color) => Expanded(
          child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.4))),
        child: Column(children: [
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      ));

  Widget _header() {
    final status = '${_point['status'] ?? 'active'}';
    final statusColor = switch (status) {
      'maintenance' => AppColors.orange,
      'down' => AppColors.red,
      _ => AppColors.green,
    };
    final ownerPhone = '${_point['ownerPhone'] ?? ''}'.trim();
    final digits = ownerPhone.replaceAll(RegExp(r'[^0-9]'), '').replaceFirst(RegExp(r'^00'), '');
    final maps = _mapsUri;
    final netSource = '${_point['netSourceType'] ?? ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if ('${_point['pointNumber'] ?? ''}'.isNotEmpty)
            Text('${_point['pointNumber']}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8)),
              child: Text(
                  DistributionService.pointStatusLabels[status] ?? status,
                  style: TextStyle(fontSize: 12, color: statusColor))),
          if (placeTypes[_point['placeType']] != null)
            Text(placeTypes[_point['placeType']]!,
                style: const TextStyle(color: AppColors.muted)),
        ]),
        _infoRow(Icons.map_outlined, 'المنطقة', _areaPath),
        _infoRow(Icons.location_on_outlined, 'الموقع', '${_point['location'] ?? ''}'),
        if (maps != null) ...[
          _infoRow(Icons.my_location, 'الإحداثيات',
              '${_point['latitude']}, ${_point['longitude']}'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: () => _open(maps),
              icon: const Icon(Icons.map),
              label: const Text('فتح في خرائط جوجل')),
        ],
      ])),
      const SizedBox(height: 10),
      Row(children: [
        _counter('الأجهزة', '${_counters.devices}', AppColors.cyan),
        _counter('العملاء', '${_counters.clients}', AppColors.green),
        _counter('المنافذ المستخدمة',
            '${_counters.usedPorts}/${_counters.totalPorts}', AppColors.orange),
      ]),
      if ('${_point['ownerName'] ?? ''}'.isNotEmpty || ownerPhone.isNotEmpty) ...[
        const SizedBox(height: 10),
        AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('المالك', style: TextStyle(fontWeight: FontWeight.bold)),
          _infoRow(Icons.person_outline, 'الاسم', '${_point['ownerName'] ?? ''}'),
          _infoRow(Icons.phone_outlined, 'الجوال', ownerPhone),
          if (ownerPhone.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  OutlinedButton.icon(
                      onPressed: () => _open(Uri.parse('tel:$ownerPhone')),
                      icon: const Icon(Icons.call),
                      label: const Text('اتصال')),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                      onPressed: digits.isEmpty
                          ? null
                          : () => _open(Uri.parse('https://wa.me/$digits')),
                      icon: const Icon(Icons.chat),
                      label: const Text('واتساب')),
                ])),
        ])),
      ],
      const SizedBox(height: 10),
      AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('مصادر التغذية', style: TextStyle(fontWeight: FontWeight.bold)),
        _infoRow(Icons.bolt, 'الكهرباء',
            [
              '${_point['powerSourceType'] ?? ''}',
              '${_point['powerSourceNote'] ?? ''}'
            ].where((e) => e.isNotEmpty).join(' — ')),
        _infoRow(Icons.network_check, 'الإنترنت',
            [
              netSource,
              '${_point['netSourceNote'] ?? ''}'
            ].where((e) => e.isNotEmpty).join(' — ')),
        if (_point['netSourcePointId'] != null)
          _infoRow(Icons.link, 'يُغذّى من نقطة', '#${_point['netSourcePointId']}'),
        if ('${_point['powerSourceType'] ?? ''}${_point['powerSourceNote'] ?? ''}$netSource${_point['netSourceNote'] ?? ''}'
            .isEmpty)
          const Text('لم تُسجَّل بعد.', style: TextStyle(color: AppColors.muted)),
      ])),
    ]);
  }

  Widget _peopleCards() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_devices.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('الأجهزة المركبة في النقطة (${_devices.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          for (final d in _devices)
            AppCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.router_outlined, color: AppColors.cyan),
                  title: Text(d.customerName.isEmpty ? d.model : '${d.model} — ${d.customerName}'),
                  subtitle: Text(
                      'VLAN ${d.vlanId.isEmpty ? '-' : d.vlanId} · ${d.ipAddress.isEmpty ? 'بدون IP' : d.ipAddress}',
                      textDirection: TextDirection.ltr),
                )),
        ],
        if (_clients.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('المشتركون (${_clients.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          for (final c in _clients)
            AppCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.person_outline, color: AppColors.green),
                  title: Text(c.fullName),
                  subtitle: Text([
                    c.connectionLabel,
                    if (c.switchPort.isNotEmpty) 'منفذ ${c.switchPort}',
                    if (c.phone.isNotEmpty) c.phone,
                  ].join(' · ')),
                )),
        ],
      ]);


  String _qty(num value) {
    final v = value.toDouble();
    return v == v.roundToDouble() ? v.round().toString() : v.toString();
  }

  /// Purchases that can feed [assetType], each with the quantity that is free
  /// for this dialog (an asset being edited gets its own quantity back).
  Future<List<PurchaseStock>> _stockFor(String assetType,
      {int? ownPurchaseId, double ownQuantity = 0}) async {
    final categories = assetCategoryMap[assetType] ?? const <String>[];
    final all = await DbHelper.instance.getStockOptions(widget.networkId);
    final options = <PurchaseStock>[];
    for (final entry in all) {
      if (!categories.contains(entry.purchase.category.name)) continue;
      final own = entry.purchase.id == ownPurchaseId ? ownQuantity : 0.0;
      options.add(PurchaseStock(entry.purchase, entry.available + own));
    }
    if (ownPurchaseId != null &&
        !options.any((o) => o.purchase.id == ownPurchaseId)) {
      final purchases =
          await DbHelper.instance.getAllPurchases(networkId: widget.networkId);
      final own = purchases.where((p) => p.id == ownPurchaseId).firstOrNull;
      if (own != null) options.add(PurchaseStock(own, ownQuantity));
    }
    return options;
  }

  String _stockLabel(PurchaseStock s) =>
      '${describePurchase(s.purchase)} — المتاح ${_qty(s.available)}';

  Future<void> _assetDialog({Map<String, Object?>? asset}) async {
    final name = TextEditingController(text: '${asset?['name'] ?? ''}');
    final type = TextEditingController(text: '${asset?['type'] ?? ''}');
    final model = TextEditingController(text: '${asset?['model'] ?? ''}');
    final quantity =
        TextEditingController(text: _qty((asset?['quantity'] as num?) ?? 1));
    final notes = TextEditingController(text: '${asset?['notes'] ?? ''}');
    String assetType = '${asset?['assetType'] ?? 'modem'}';
    int? purchaseId = asset?['purchaseId'] as int?;
    String condition = '${asset?['conditionStatus'] ?? 'good'}';
    final ownQuantity = ((asset?['quantity'] as num?) ?? 0).toDouble();
    final ownPurchaseId = purchaseId;
    var options = await _stockFor(assetType,
        ownPurchaseId: ownPurchaseId, ownQuantity: ownQuantity);
    if (!mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text(
                        asset == null ? 'إضافة محتوى للنقطة' : 'تعديل المحتوى'),
                    content: SizedBox(
                        width: 460,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              DropdownButtonFormField<String>(
                                  initialValue: assetTypes.containsKey(assetType)
                                      ? assetType
                                      : 'other',
                                  decoration: fieldDecoration('نوع المحتوى'),
                                  items: assetTypes.entries
                                      .map((e) => DropdownMenuItem(
                                          value: e.key, child: Text(e.value)))
                                      .toList(),
                                  onChanged: (v) async {
                                    final next = v ?? 'other';
                                    final loaded = await _stockFor(next,
                                        ownPurchaseId: ownPurchaseId,
                                        ownQuantity: ownQuantity);
                                    refresh(() {
                                      assetType = next;
                                      options = loaded;
                                      if (!options.any(
                                          (o) => o.purchase.id == purchaseId)) {
                                        purchaseId = null;
                                      }
                                    });
                                  }),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<int?>(
                                  initialValue: purchaseId,
                                  isExpanded: true,
                                  decoration: fieldDecoration(
                                      'المصدر من المشتريات',
                                      hint: 'اختر بند شراء لخصمه من المخزون'),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                        value: null,
                                        child: Text(
                                            'إدخال يدوي (لا يخصم من المخزون)')),
                                    for (final o in options)
                                      DropdownMenuItem<int?>(
                                          value: o.purchase.id,
                                          child: Text(_stockLabel(o),
                                              overflow: TextOverflow.ellipsis))
                                  ],
                                  onChanged: (v) => refresh(() {
                                        purchaseId = v;
                                        final picked = options
                                            .where((o) => o.purchase.id == v)
                                            .firstOrNull
                                            ?.purchase;
                                        if (picked == null) return;
                                        if (picked.category ==
                                            PurchaseCategory.cable) {
                                          if (type.text.isEmpty) {
                                            type.text = picked.cableType;
                                          }
                                        } else if (picked.category ==
                                            PurchaseCategory.box) {
                                          if (model.text.isEmpty) {
                                            model.text = picked.boxSize;
                                          }
                                        } else {
                                          if (type.text.isEmpty) {
                                            type.text = picked.type;
                                          }
                                          if (model.text.isEmpty) {
                                            model.text = picked.model;
                                          }
                                        }
                                        if (name.text.isEmpty) {
                                          name.text = assetTypes[assetType] ??
                                              picked.category.label;
                                        }
                                      })),
                              if (purchaseId != null)
                                const Padding(
                                    padding: EdgeInsets.only(top: 6),
                                    child: Text(
                                        'ستُخصم الكمية من المخزون عند الحفظ، وتعود إليه عند حذف المحتوى.',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.muted))),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: name,
                                  decoration:
                                      fieldDecoration('الاسم / الصنف')),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: type,
                                  decoration: fieldDecoration('النوع')),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: model,
                                  decoration:
                                      fieldDecoration('الموديل / المقاس')),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: quantity,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: fieldDecoration(
                                      assetType == 'cable'
                                          ? 'الكمية (متر)'
                                          : 'الكمية')),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<String>(
                                  initialValue: DistributionService
                                          .conditionLabels
                                          .containsKey(condition)
                                      ? condition
                                      : 'good',
                                  decoration: fieldDecoration('حالة القطعة'),
                                  items: DistributionService
                                      .conditionLabels.entries
                                      .map((e) => DropdownMenuItem(
                                          value: e.key, child: Text(e.value)))
                                      .toList(),
                                  onChanged: (v) =>
                                      refresh(() => condition = v ?? 'good')),
                              const SizedBox(height: 10),
                              TextField(
                                  controller: notes,
                                  decoration: fieldDecoration('ملاحظات'))
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('حفظ'))
                    ])));
    if (saved == true) {
      try {
        await DistributionService.instance.saveAsset(
            id: asset?['id'] as int?,
            networkId: widget.networkId,
            pointId: _pointId,
            assetType: assetType,
            name: name.text,
            type: type.text,
            model: model.text,
            quantity: double.tryParse(
                    quantity.text.trim().replaceAll(',', '.')) ??
                0,
            notes: notes.text,
            purchaseId: purchaseId,
            conditionStatus: condition);
        await _load();
      } catch (e) {
        if (mounted) {
          showSnack(context, 'تعذر حفظ المحتوى: ${friendlyError(e)}',
              error: true);
        }
      }
    }
    name.dispose();
    type.dispose();
    model.dispose();
    quantity.dispose();
    notes.dispose();
  }

  Future<void> _switchDialog({Map<String, Object?>? sw}) async {
    final name = TextEditingController(text: '${sw?['name'] ?? 'سويتش'}');
    final model = TextEditingController(text: '${sw?['model'] ?? ''}');
    final count = TextEditingController(text: '${sw?['portCount'] ?? 8}');
    final ports = (sw?['ports'] as List?)?.cast<Map<String, Object?>>() ?? [];
    final uplinkPort = ports
        .where((p) => (p['isUplink'] as num? ?? 0) == 1)
        .firstOrNull?['portNumber'];
    final uplink = TextEditingController(text: '${uplinkPort ?? 1}');
    final notes = TextEditingController(text: '${sw?['notes'] ?? ''}');
    String speed = '${sw?['type'] ?? '1000 Mbps'}';
    int? purchaseId;
    final options =
        sw == null ? await _stockFor('switch') : const <PurchaseStock>[];
    if (!mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text(sw == null ? 'إضافة سويتش' : 'تعديل السويتش'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      if (sw == null) ...[
                        DropdownButtonFormField<int?>(
                            initialValue: purchaseId,
                            isExpanded: true,
                            decoration: fieldDecoration('المصدر من المشتريات'),
                            items: [
                              const DropdownMenuItem<int?>(
                                  value: null,
                                  child:
                                      Text('إدخال يدوي (لا يخصم من المخزون)')),
                              for (final o in options)
                                DropdownMenuItem<int?>(
                                    value: o.purchase.id,
                                    child: Text(_stockLabel(o),
                                        overflow: TextOverflow.ellipsis))
                            ],
                            onChanged: (v) => refresh(() {
                                  purchaseId = v;
                                  final picked = options
                                      .where((o) => o.purchase.id == v)
                                      .firstOrNull
                                      ?.purchase;
                                  if (picked != null && model.text.isEmpty) {
                                    model.text = picked.model;
                                  }
                                })),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                          controller: name,
                          decoration: fieldDecoration('اسم السويتش')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: model,
                          decoration: fieldDecoration('الموديل')),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                          initialValue: speed,
                          decoration: fieldDecoration('السرعة'),
                          items: const [
                            DropdownMenuItem(
                                value: '100 Mbps', child: Text('100 ميجابت')),
                            DropdownMenuItem(
                                value: '1000 Mbps', child: Text('1000 ميجابت')),
                            DropdownMenuItem(
                                value: 'Other', child: Text('أخرى'))
                          ],
                          onChanged: (v) => refresh(() => speed = v ?? speed)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: count,
                          keyboardType: TextInputType.number,
                          decoration: fieldDecoration('عدد المنافذ')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: uplink,
                          keyboardType: TextInputType.number,
                          decoration: fieldDecoration(
                              'رقم منفذ المصدر الرئيسي (Uplink)')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          decoration: fieldDecoration('ملاحظات'))
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(sw == null
                              ? 'حفظ وإنشاء المنافذ'
                              : 'حفظ التعديلات'))
                    ])));
    if (saved == true) {
      try {
        if (sw == null) {
          await DistributionService.instance.addSwitch(
              networkId: widget.networkId,
              pointId: _pointId,
              name: name.text,
              model: model.text,
              speed: speed,
              portCount: int.tryParse(count.text) ?? 0,
              uplinkPort: int.tryParse(uplink.text) ?? 0,
              notes: notes.text,
              purchaseId: purchaseId);
        } else {
          await DistributionService.instance.updateSwitch(
              switchId: sw['id'] as int,
              networkId: widget.networkId,
              pointId: _pointId,
              name: name.text,
              model: model.text,
              speed: speed,
              portCount: int.tryParse(count.text) ?? 0,
              uplinkPort: int.tryParse(uplink.text) ?? 0,
              notes: notes.text);
        }
        await _load();
      } catch (e) {
        if (mounted) {
          showSnack(context, 'تعذر حفظ السويتش: ${friendlyError(e)}', error: true);
        }
      }
    }
    name.dispose();
    model.dispose();
    count.dispose();
    uplink.dispose();
    notes.dispose();
  }

  Future<void> _deleteSwitch(Map<String, Object?> sw) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('حذف السويتش؟'),
              content: const Text(
                  'لن يُحذف إذا كانت منافذه مخصصة لعملاء أو كانت له روابط بأجهزة بث. وإن كان مأخوذًا من المشتريات فستعود وحدته إلى المخزون.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('حذف'))
              ],
            ));
    if (confirmed != true) return;
    try {
      await DistributionService.instance.deleteSwitch(
          switchId: sw['id'] as int,
          pointId: _pointId,
          networkId: widget.networkId);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _deleteAsset(Map<String, Object?> asset) async {
    final linked = asset['purchaseId'] != null;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('حذف المحتوى؟'),
              content: Text(linked
                  ? 'ستعود الكمية (${_qty((asset['quantity'] as num?) ?? 0)}) إلى المخزون المتاح.'
                  : 'سيُحذف هذا المحتوى من النقطة.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('حذف'))
              ],
            ));
    if (confirmed != true) return;
    try {
      await DistributionService.instance
          .deleteAsset(asset['id'] as int, widget.networkId);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    }
  }

  Widget _materialsCard() {
    if (_materials.isEmpty) return const SizedBox.shrink();
    final totals = <String, double>{};
    for (final line in _materials) {
      totals[line.currency] = (totals[line.currency] ?? 0) + line.cost;
    }
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('مواد النقطة من المشتريات',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          for (final line in _materials)
            Text(
                '• ${line.assetName}: ${_qty(line.quantity)} ${line.unit} — ${line.cost.toStringAsFixed(2)} ${line.currency.isEmpty ? '' : line.currency}'),
          const Divider(),
          for (final e in totals.entries)
            Text(
                'تكلفة النقطة (${currencyLabel(e.key)}): ${e.value.toStringAsFixed(2)}',
                style: const TextStyle(color: AppColors.cyan)),
        ])));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${_point['name']}'), actions: [
          IconButton(
              tooltip: 'تعديل النقطة',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                        builder: (_) => PointFormScreen(
                            networkId: widget.networkId, point: _point)));
                if (saved == true) await _load();
              }),
          IconButton(
              tooltip: 'مخطط النقطة',
              icon: const Icon(Icons.account_tree_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => PointTopologyScreen(
                      point: _point, networkId: widget.networkId))))
        ]),
        floatingActionButton: PopupMenuButton<String>(
            tooltip: 'إضافة',
            icon: const Icon(Icons.add_circle, size: 58, color: AppColors.cyan),
            onSelected: (v) {
              if (v == 'asset') _assetDialog();
              if (v == 'switch') _switchDialog();
            },
            itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'asset',
                      child: Text('إضافة مودم أو صندوق أو مادة')),
                  PopupMenuItem(
                      value: 'switch', child: Text('إضافة سويتش ومنافذه'))
                ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  _header(),
                  _materialsCard(),
                  _peopleCards(),
                  const SizedBox(height: 14),
                  const Text('المحتويات والأجهزة',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  if (_assets.where((a) => a['assetType'] != 'switch').isEmpty)
                    const AppCard(child: Text('لا توجد محتويات مسجلة.')),
                  for (final asset
                      in _assets.where((a) => a['assetType'] != 'switch'))
                    AppCard(
                        child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.devices_other,
                                color: AppColors.cyan),
                            title: Text(
                                '${assetTypes[asset['assetType']] ?? 'أخرى'} · ${asset['name']}'),
                            subtitle: Text(
                                '${asset['type']} ${asset['model']} · الكمية ${_qty((asset['quantity'] as num?) ?? 0)}${asset['purchaseId'] == null ? ' · يدوي' : ' · من المخزون'}${'${asset['conditionStatus'] ?? 'good'}' == 'good' ? '' : ' · ${DistributionService.conditionLabels['${asset['conditionStatus']}'] ?? ''}'}${asset['notes'].toString().isEmpty ? '' : ' · ${asset['notes']}'}'),
                            trailing: PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'edit') _assetDialog(asset: asset);
                                  if (v == 'delete') _deleteAsset(asset);
                                },
                                itemBuilder: (_) => const [
                                      PopupMenuItem(
                                          value: 'edit', child: Text('تعديل')),
                                      PopupMenuItem(
                                          value: 'delete', child: Text('حذف'))
                                    ]))),
                  const SizedBox(height: 12),
                  const Text('السويتشات والمنافذ',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  if (_switches.isEmpty)
                    const AppCard(child: Text('لم يُسجل سويتش في هذه النقطة.')),
                  for (final sw in _switches)
                    AppCard(
                        child: ListTile(
                            leading: const Icon(Icons.device_hub,
                                color: AppColors.blue),
                            title: Text('${sw['name']} · ${sw['model']}'),
                            subtitle: Text(
                                '${sw['type']} · منافذ: ${sw['portCount']} · شاغرة للتوزيع: ${sw['freeCount']}${sw['purchaseId'] == null ? '' : ' · من المخزون'}'),
                            trailing: PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'edit') _switchDialog(sw: sw);
                                  if (v == 'delete') _deleteSwitch(sw);
                                  if (v == 'ports')
                                    Navigator.of(context)
                                        .push(MaterialPageRoute(
                                            builder: (_) => SwitchPortsScreen(
                                                switchAsset: sw,
                                                networkId: widget.networkId)))
                                        .then((_) => _load());
                                  if (v == 'links')
                                    Navigator.of(context)
                                        .push(MaterialPageRoute(
                                            builder: (_) =>
                                                SwitchBroadcastLinksScreen(
                                                    switchAsset: sw,
                                                    pointId: _pointId,
                                                    networkId:
                                                        widget.networkId)))
                                        .then((_) => _load());
                                },
                                itemBuilder: (_) => const [
                                      PopupMenuItem(
                                          value: 'edit',
                                          child: Text('تعديل السويتش')),
                                      PopupMenuItem(
                                          value: 'delete',
                                          child: Text('حذف السويتش')),
                                      PopupMenuItem(
                                          value: 'ports',
                                          child:
                                              Text('إدارة المنافذ والعملاء')),
                                      PopupMenuItem(
                                          value: 'links',
                                          child: Text('ربط أجهزة البث'))
                                    ]))),
                ])),
      );
}
