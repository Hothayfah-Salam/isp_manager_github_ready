import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/material_usage_model.dart';
import '../models/network_model.dart';
import '../models/ready_device_model.dart';
import '../services/distribution_service.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

const _placeTypes = <String, String>{
  'house': 'منزل',
  'roof': 'سطح',
  'pole': 'عمود',
  'other': 'موقع آخر',
};
const _assetTypes = <String, String>{
  'modem': 'مودم / جهاز تغطية',
  'box': 'صندوق',
  'socket': 'أفياش وملحقات',
  'cable': 'سلك / مادة',
  'other': 'أخرى',
};

class DistributionPointsScreen extends StatefulWidget {
  const DistributionPointsScreen({super.key});

  @override
  State<DistributionPointsScreen> createState() =>
      _DistributionPointsScreenState();
}

class _DistributionPointsScreenState extends State<DistributionPointsScreen> {
  List<Network> _networks = [];
  List<Map<String, Object?>> _areas = [];
  List<Map<String, Object?>> _points = [];
  int _networkId = 1;
  int? _areaFilter;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty && !networks.any((n) => n.id == _networkId))
      _networkId = networks.first.id!;
    final areas = await DistributionService.instance.getAreas(_networkId);
    final points = await DistributionService.instance.getPoints(_networkId);
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _areas = areas;
      _points = points;
      _loading = false;
    });
  }

  Future<void> _showAreaDialog({Map<String, Object?>? area}) async {
    final name = TextEditingController(text: (area?['name'] ?? '').toString());
    String type = (area?['areaType'] ?? 'main').toString();
    int? parentId = area?['parentId'] as int?;
    final mainAreas = _areas
        .where((a) => a['areaType'] == 'main' && a['id'] != area?['id'])
        .toList();
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                  title: Text(area == null ? 'إضافة منطقة' : 'تعديل المنطقة'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: name,
                        decoration: fieldDecoration('اسم المنطقة',
                            icon: Icons.map_outlined)),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                        initialValue: type,
                        decoration: fieldDecoration('مستوى المنطقة'),
                        items: const [
                          DropdownMenuItem(
                              value: 'main', child: Text('منطقة رئيسية')),
                          DropdownMenuItem(
                              value: 'sub', child: Text('منطقة فرعية'))
                        ],
                        onChanged: (v) => refresh(() {
                              type = v ?? 'main';
                              if (type == 'main') parentId = null;
                            })),
                    if (type == 'sub') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                          initialValue:
                              mainAreas.any((a) => a['id'] == parentId)
                                  ? parentId
                                  : null,
                          decoration: fieldDecoration('تتبع المنطقة الرئيسية'),
                          items: mainAreas
                              .map((a) => DropdownMenuItem(
                                  value: a['id'] as int,
                                  child: Text('${a['name']}')))
                              .toList(),
                          onChanged: (v) => refresh(() => parentId = v)),
                    ],
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('حفظ'))
                  ],
                )));
    if (saved == true) {
      try {
        await DistributionService.instance.saveArea(
            id: area?['id'] as int?,
            networkId: _networkId,
            parentId: type == 'sub' ? parentId : null,
            name: name.text,
            areaType: type);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, 'تعذر حفظ المنطقة: $e', error: true);
      }
    }
    name.dispose();
  }

  Future<void> _showPointDialog({Map<String, Object?>? point}) async {
    final number =
        TextEditingController(text: (point?['pointNumber'] ?? '').toString());
    final name = TextEditingController(text: (point?['name'] ?? '').toString());
    final location =
        TextEditingController(text: (point?['location'] ?? '').toString());
    final notes =
        TextEditingController(text: (point?['notes'] ?? '').toString());
    final ownerName =
        TextEditingController(text: (point?['ownerName'] ?? '').toString());
    final ownerPhone =
        TextEditingController(text: (point?['ownerPhone'] ?? '').toString());
    final powerNote = TextEditingController(
        text: (point?['powerSourceNote'] ?? '').toString());
    final netNote = TextEditingController(
        text: (point?['netSourceNote'] ?? '').toString());
    int? areaId = point?['areaId'] as int?;
    String placeType = (point?['placeType'] ?? 'other').toString();
    String powerSource = (point?['powerSourceType'] ?? '').toString();
    String netSource = (point?['netSourceType'] ?? '').toString();
    String status = (point?['status'] ?? 'active').toString();
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                  title: Text(point == null
                      ? 'إضافة نقطة توزيع'
                      : 'تعديل بيانات النقطة'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: number,
                        decoration: fieldDecoration('رقم النقطة (اختياري)',
                            icon: Icons.tag)),
                    const SizedBox(height: 10),
                    TextField(
                        controller: name,
                        decoration: fieldDecoration('اسم النقطة',
                            icon: Icons.hub_outlined)),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                        initialValue: _areas.any((a) => a['id'] == areaId)
                            ? areaId
                            : null,
                        decoration:
                            fieldDecoration('المنطقة الرئيسية أو الفرعية'),
                        items: [
                          const DropdownMenuItem<int?>(
                              value: null, child: Text('غير محددة')),
                          ..._areas.map((a) {
                            final parentId = a['parentId'] as int?;
                            final parent = _areas
                                .where((p) => p['id'] == parentId)
                                .firstOrNull;
                            final label = parent == null
                                ? '${a['name']}'
                                : '${parent['name']} / ${a['name']}';
                            return DropdownMenuItem<int?>(
                                value: a['id'] as int, child: Text(label));
                          })
                        ],
                        onChanged: (v) => refresh(() => areaId = v)),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: _placeTypes.containsKey(placeType)
                            ? placeType
                            : 'other',
                        decoration: fieldDecoration('نوع الموقع'),
                        items: _placeTypes.entries
                            .map((e) => DropdownMenuItem(
                                value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) =>
                            refresh(() => placeType = v ?? 'other')),
                    const SizedBox(height: 10),
                    TextField(
                        controller: location,
                        decoration: fieldDecoration('وصف الموقع / العنوان',
                            icon: Icons.location_on_outlined)),
                    const SizedBox(height: 10),
                    TextField(
                        controller: ownerName,
                        decoration: fieldDecoration('اسم مالك الموقع',
                            icon: Icons.person_outline)),
                    const SizedBox(height: 10),
                    TextField(
                        controller: ownerPhone,
                        keyboardType: TextInputType.phone,
                        decoration: fieldDecoration('هاتف مالك الموقع',
                            icon: Icons.phone_outlined)),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: powerSource.isEmpty ? null : powerSource,
                        decoration: fieldDecoration('مصدر تغذية الكهرباء'),
                        items: const [
                          DropdownMenuItem(value: 'grid', child: Text('كهرباء عامة')),
                          DropdownMenuItem(value: 'solar', child: Text('طاقة شمسية')),
                          DropdownMenuItem(value: 'battery', child: Text('بطارية')),
                          DropdownMenuItem(value: 'generator', child: Text('مولد')),
                          DropdownMenuItem(value: 'shared', child: Text('مشترك')),
                        ],
                        onChanged: (v) => refresh(() => powerSource = v ?? '')),
                    const SizedBox(height: 10),
                    TextField(controller: powerNote, decoration: fieldDecoration('تفاصيل مصدر الكهرباء')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: netSource.isEmpty ? null : netSource,
                        decoration: fieldDecoration('مصدر تغذية الإنترنت'),
                        items: const [
                          DropdownMenuItem(value: 'wireless', child: Text('لاسلكي')),
                          DropdownMenuItem(value: 'cable', child: Text('كابل شبكة')),
                          DropdownMenuItem(value: 'fiber', child: Text('فايبر')),
                          DropdownMenuItem(value: 'router', child: Text('راوتر رئيسي')),
                        ],
                        onChanged: (v) => refresh(() => netSource = v ?? '')),
                    const SizedBox(height: 10),
                    TextField(controller: netNote, decoration: fieldDecoration('تفاصيل الربط و VLAN')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: status,
                        decoration: fieldDecoration('حالة نقطة البث'),
                        items: const [
                          DropdownMenuItem(value: 'active', child: Text('تعمل')),
                          DropdownMenuItem(value: 'maintenance', child: Text('تحت الصيانة')),
                          DropdownMenuItem(value: 'down', child: Text('متوقفة')),
                        ],
                        onChanged: (v) => refresh(() => status = v ?? 'active')),
                    const SizedBox(height: 10),
                    TextField(
                        controller: notes,
                        maxLines: 2,
                        decoration: fieldDecoration('ملاحظات')),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('حفظ'))
                  ],
                )));
    if (saved == true) {
      try {
        await DistributionService.instance.savePoint(
            id: point?['id'] as int?,
            networkId: _networkId,
            areaId: areaId,
            pointNumber: number.text,
            name: name.text,
            placeType: placeType,
            location: location.text,
            notes: notes.text,
            ownerName: ownerName.text,
            ownerPhone: ownerPhone.text,
            powerSourceType: powerSource,
            powerSourceNote: powerNote.text,
            netSourceType: netSource,
            netSourceNote: netNote.text,
            status: status);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, 'تعذر حفظ النقطة: $e', error: true);
      }
    }
    number.dispose();
    name.dispose();
    location.dispose();
    notes.dispose();
    ownerName.dispose();
    ownerPhone.dispose();
    powerNote.dispose();
    netNote.dispose();
  }

  Future<void> _deletePoint(Map<String, Object?> point) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('حذف نقطة التوزيع؟'),
                content: const Text(
                    'سيُحذف جرد النقطة ومنافذ السويتش وروابطها نهائيًا.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('حذف'))
                ]));
    if (yes != true) return;
    await DistributionService.instance
        .deletePoint(point['id'] as int, _networkId);
    await _load();
  }

  Future<void> _deleteArea(Map<String, Object?> area) async {
    try {
      await DistributionService.instance
          .deleteArea(area['id'] as int, _networkId);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _points
        .where((p) => _areaFilter == null || p['areaId'] == _areaFilter)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('نقاط البث والتوزيع'), actions: [
        IconButton(
            tooltip: 'إضافة منطقة',
            onPressed: _loading ? null : () => _showAreaDialog(),
            icon: const Icon(Icons.add_location_alt_outlined))
      ]),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading ? null : () => _showPointDialog(),
          icon: const Icon(Icons.add),
          label: const Text('إضافة نقطة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                  children: [
                    DropdownButtonFormField<int>(
                        initialValue: _networks.any((n) => n.id == _networkId)
                            ? _networkId
                            : null,
                        decoration: fieldDecoration('الشبكة',
                            icon: Icons.wifi_tethering),
                        dropdownColor: AppColors.card,
                        items: _networks
                            .map((n) => DropdownMenuItem(
                                value: n.id!, child: Text(n.name)))
                            .toList(),
                        onChanged: (v) async {
                          if (v == null) return;
                          setState(() {
                            _networkId = v;
                            _areaFilter = null;
                            _loading = true;
                          });
                          await _load();
                        }),
                    const SizedBox(height: 12),
                    Row(children: [
                      const Expanded(
                          child: Text('المناطق الرئيسية والفرعية',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold))),
                      TextButton.icon(
                          onPressed: () => _showAreaDialog(),
                          icon: const Icon(Icons.add),
                          label: const Text('إضافة'))
                    ]),
                    if (_areas.isEmpty)
                      const AppCard(
                          child: Text(
                              'أضف المناطق عند توفر التقسيم الجغرافي. ويمكن إنشاء النقاط الآن دون منطقة.')),
                    for (final area
                        in _areas.where((a) => a['areaType'] == 'main')) ...[
                      AppCard(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          child: Row(children: [
                            const Icon(Icons.map_outlined,
                                color: AppColors.cyan),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text('${area['name']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                            IconButton(
                                tooltip: 'إضافة منطقة فرعية',
                                onPressed: () => _showAreaDialog(area: {
                                      'areaType': 'sub',
                                      'parentId': area['id']
                                    }),
                                icon: const Icon(Icons.add_box_outlined)),
                            IconButton(
                                tooltip: 'تعديل المنطقة',
                                onPressed: () => _showAreaDialog(area: area),
                                icon: const Icon(Icons.edit_outlined)),
                            IconButton(
                                tooltip: 'حذف المنطقة',
                                onPressed: () => _deleteArea(area),
                                icon: const Icon(Icons.delete_outline))
                          ])),
                      for (final child
                          in _areas.where((a) => a['parentId'] == area['id']))
                        Padding(
                            padding: const EdgeInsets.only(right: 24, top: 4),
                            child: AppCard(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 2),
                                child: Row(children: [
                                  const Icon(Icons.subdirectory_arrow_left,
                                      color: AppColors.muted),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text('${child['name']}')),
                                  IconButton(
                                      onPressed: () =>
                                          _showAreaDialog(area: child),
                                      icon: const Icon(Icons.edit_outlined)),
                                  IconButton(
                                      onPressed: () => _deleteArea(child),
                                      icon: const Icon(Icons.delete_outline))
                                ]))),
                    ],
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                        initialValue: _areaFilter,
                        decoration: fieldDecoration('تصفية النقاط بالمنطقة'),
                        items: [
                          const DropdownMenuItem<int?>(
                              value: null, child: Text('كل المناطق')),
                          ..._areas.map((a) {
                            final parent = _areas
                                .where((p) => p['id'] == a['parentId'])
                                .firstOrNull;
                            return DropdownMenuItem<int?>(
                                value: a['id'] as int,
                                child: Text(parent == null
                                    ? '${a['name']}'
                                    : '${parent['name']} / ${a['name']}'));
                          })
                        ],
                        onChanged: (v) => setState(() => _areaFilter = v)),
                    const SizedBox(height: 10),
                    Text('النقاط (${visible.length})',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    if (visible.isEmpty)
                      const AppCard(
                          child: Text('لا توجد نقاط ضمن التصفية الحالية.')),
                    for (final point in visible) ...[
                      FutureBuilder<String>(
                          future: DistributionService.instance
                              .areaLabel(point['areaId'] as int?, _areas),
                          builder: (context, snapshot) => AppCard(
                              padding: EdgeInsets.zero,
                              child: ListTile(
                                onTap: () => Navigator.of(context)
                                    .push(MaterialPageRoute(
                                        builder: (_) => PointDetailScreen(
                                            point: point,
                                            networkId: _networkId)))
                                    .then((_) => _load()),
                                leading: CircleAvatar(
                                    backgroundColor:
                                        AppColors.blue.withValues(alpha: .18),
                                    child: const Icon(Icons.hub_outlined,
                                        color: AppColors.cyan)),
                                title: Text(
                                    '${point['pointNumber'] == '' ? '' : '${point['pointNumber']} — '}${point['name']}'),
                                subtitle: Text(
                                    '${snapshot.data ?? '...'} · ${_placeTypes[point['placeType']] ?? 'موقع آخر'}${(point['location'] ?? '').toString().isEmpty ? '' : ' · ${point['location']}'}${(point['powerSourceType'] ?? '').toString().isEmpty ? '' : ' · كهرباء: ${point['powerSourceType']}'}${(point['netSourceType'] ?? '').toString().isEmpty ? '' : ' · ربط: ${point['netSourceType']}'}'),
                                trailing: PopupMenuButton<String>(
                                    onSelected: (v) {
                                      if (v == 'edit')
                                        _showPointDialog(point: point);
                                      if (v == 'delete') _deletePoint(point);
                                    },
                                    itemBuilder: (_) => const [
                                          PopupMenuItem(
                                              value: 'edit',
                                              child: Text('تعديل')),
                                          PopupMenuItem(
                                              value: 'delete',
                                              child: Text('حذف'))
                                        ]),
                              ))),
                      const SizedBox(height: 8),
                    ],
                  ])),
    );
  }
}

class PointDetailScreen extends StatefulWidget {
  final Map<String, Object?> point;
  final int networkId;
  const PointDetailScreen(
      {super.key, required this.point, required this.networkId});
  @override
  State<PointDetailScreen> createState() => _PointDetailScreenState();
}

class _PointDetailScreenState extends State<PointDetailScreen> {
  List<Map<String, Object?>> _assets = [];
  List<Map<String, Object?>> _switches = [];
  List<ReadyDevice> _readyDevices = [];
  List<MaterialUsage> _materialUsages = [];
  bool _loading = true;
  int get _pointId => widget.point['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final assets = await DistributionService.instance.getAssets(_pointId);
    final switches = await DistributionService.instance.getSwitches(_pointId);
    final readyDevices = await DbHelper.instance.getReadyDevices(
        networkId: widget.networkId, pointId: _pointId);
    final materialUsages = await DbHelper.instance.getMaterialUsages(
        networkId: widget.networkId, pointId: _pointId);
    if (!mounted) return;
    setState(() {
      _assets = assets;
      _switches = switches;
      _readyDevices = readyDevices;
      _materialUsages = materialUsages;
      _loading = false;
    });
  }

  Future<void> _assetDialog({Map<String, Object?>? asset}) async {
    final name = TextEditingController(text: '${asset?['name'] ?? ''}');
    final type = TextEditingController(text: '${asset?['type'] ?? ''}');
    final model = TextEditingController(text: '${asset?['model'] ?? ''}');
    final quantity =
        TextEditingController(text: '${asset?['quantity'] ?? '1'}');
    final notes = TextEditingController(text: '${asset?['notes'] ?? ''}');
    String assetType = '${asset?['assetType'] ?? 'modem'}';
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text(
                        asset == null ? 'إضافة محتوى للنقطة' : 'تعديل المحتوى'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<String>(
                          initialValue: _assetTypes.containsKey(assetType)
                              ? assetType
                              : 'other',
                          decoration: fieldDecoration('نوع المحتوى'),
                          items: _assetTypes.entries
                              .map((e) => DropdownMenuItem(
                                  value: e.key, child: Text(e.value)))
                              .toList(),
                          onChanged: (v) =>
                              refresh(() => assetType = v ?? 'other')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: name,
                          decoration: fieldDecoration('الاسم / الصنف')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: type,
                          decoration: fieldDecoration('النوع')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: model,
                          decoration: fieldDecoration('الموديل / المقاس')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: fieldDecoration('الكمية')),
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
            quantity: double.tryParse(quantity.text.replaceAll(',', '.')) ?? 0,
            notes: notes.text);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, 'تعذر حفظ المحتوى: $e', error: true);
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
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text(sw == null ? 'إضافة سويتش' : 'تعديل السويتش'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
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
              notes: notes.text);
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
        if (mounted) showSnack(context, 'تعذر حفظ السويتش: $e', error: true);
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
                  'لن يُحذف إذا كانت منافذه مخصصة لعملاء أو كانت له روابط بأجهزة بث.'),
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
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _deleteAsset(Map<String, Object?> asset) async {
    try {
      await DistributionService.instance
          .deleteAsset(asset['id'] as int, widget.networkId);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${widget.point['name']}')),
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
                  AppCard(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(
                            'رقم النقطة: ${widget.point['pointNumber'] ?? ''}'),
                        Text('الموقع: ${widget.point['location'] ?? ''}'),
                        Text('ملاحظات: ${widget.point['notes'] ?? ''}')
                          ])),
                  const SizedBox(height: 14),
                  const Text('الاستهلاك المرتبط بالمشتريات',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('أجهزة/سويتشات مصروفة: ${_readyDevices.length}'),
                        Text('سجلات مواد مركبة: ${_materialUsages.length}'),
                        if (_readyDevices.isEmpty && _materialUsages.isEmpty)
                          const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text('لم تُسجل مواد أو أجهزة مشتراة لهذه النقطة بعد.')),
                        for (final device in _readyDevices)
                          Text('• جهاز بث مرتبط — ${device.createdAt}'),
                        for (final usage in _materialUsages)
                          Text('• مادة مستخدمة: ${usage.quantityUsed}${usage.location.isEmpty ? '' : ' — ${usage.location}'}'),
                      ],
                    ),
                  ),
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
                                '${_assetTypes[asset['assetType']] ?? 'أخرى'} · ${asset['name']}'),
                            subtitle: Text(
                                '${asset['type']} ${asset['model']} · الكمية ${asset['quantity']}${asset['notes'].toString().isEmpty ? '' : ' · ${asset['notes']}'}'),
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
                                '${sw['type']} · منافذ: ${sw['portCount']} · شاغرة للتوزيع: ${sw['freeCount']}'),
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

class SwitchPortsScreen extends StatefulWidget {
  final Map<String, Object?> switchAsset;
  final int networkId;
  const SwitchPortsScreen(
      {super.key, required this.switchAsset, required this.networkId});
  @override
  State<SwitchPortsScreen> createState() => _SwitchPortsScreenState();
}

class _SwitchPortsScreenState extends State<SwitchPortsScreen> {
  List<Map<String, Object?>> _ports = [];
  List<Device> _devices = [];
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ports = await DistributionService.instance
        .getSwitchPorts(widget.switchAsset['id'] as int);
    final devices =
        await DistributionService.instance.getNetworkDevices(widget.networkId);
    if (!mounted) return;
    setState(() {
      _ports = ports;
      _devices = devices;
      _loading = false;
    });
  }

  Future<void> _editPort(Map<String, Object?> port) async {
    if ((port['isUplink'] as num? ?? 0) == 1) {
      showSnack(context, 'هذا المنفذ مخصص للمصدر الرئيسي (Uplink).');
      return;
    }
    final customer =
        TextEditingController(text: '${port['customerName'] ?? ''}');
    final modem =
        TextEditingController(text: '${port['modemReference'] ?? ''}');
    final notes = TextEditingController(text: '${port['notes'] ?? ''}');
    int? deviceId = port['deviceId'] as int?;
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text('إعداد المنفذ ${port['portNumber']}'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<int?>(
                          initialValue: _devices.any((d) => d.id == deviceId)
                              ? deviceId
                              : null,
                          decoration:
                              fieldDecoration('ربط بجهاز مسجل (اختياري)'),
                          items: [
                            const DropdownMenuItem<int?>(
                                value: null, child: Text('بدون ربط مباشر')),
                            ..._devices.map((d) => DropdownMenuItem<int?>(
                                value: d.id,
                                child:
                                    Text('${d.customerName} · ${d.ipAddress}')))
                          ],
                          onChanged: (v) => refresh(() => deviceId = v)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: customer,
                          decoration: fieldDecoration('اسم العميل')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: modem,
                          decoration:
                              fieldDecoration('رقم المودم / مرجع الخدمة')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          decoration: fieldDecoration('ملاحظات'))
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      TextButton(
                          onPressed: () {
                            customer.clear();
                            modem.clear();
                            notes.clear();
                            deviceId = null;
                            Navigator.pop(c, true);
                          },
                          child: const Text('تفريغ المنفذ')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('حفظ'))
                    ])));
    if (saved == true) {
      try {
        await DistributionService.instance.updateSwitchPort(
            id: port['id'] as int,
            customerName: customer.text,
            modemReference: modem.text,
            deviceId: deviceId,
            notes: notes.text);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, '$e', error: true);
      }
    }
    customer.dispose();
    modem.dispose();
    notes.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('منافذ ${widget.switchAsset['name']}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const AppCard(
                  child: Text(
                    'المنافذ المحجوزة للمصدر الرئيسي لا تُخصص للعملاء. '
                    'المنافذ الأخرى تُعد مشغولة عند ربط عميل أو مودم أو جهاز.',
                  ),
                ),
                const SizedBox(height: 12),
                for (final port in _ports) ...[
                  Builder(builder: (context) {
                    final uplink = (port['isUplink'] as num? ?? 0) == 1;
                    final device = _devices
                        .where((d) => d.id == port['deviceId'])
                        .firstOrNull;
                    final customer = '${port['customerName'] ?? ''}';
                    final modem = '${port['modemReference'] ?? ''}';
                    final used = device != null ||
                        customer.isNotEmpty ||
                        modem.isNotEmpty;
                    final details = <String>[
                      if (device != null)
                        '${device.customerName} · ${device.ipAddress}',
                      if (customer.isNotEmpty) customer,
                      if (modem.isNotEmpty) 'مودم: $modem',
                      if ('${port['notes']}'.isNotEmpty) '${port['notes']}',
                    ];
                    return AppCard(
                      borderColor: uplink
                          ? AppColors.blue
                          : used
                              ? AppColors.orange
                              : AppColors.green,
                      child: ListTile(
                        onTap: uplink ? null : () => _editPort(port),
                        leading: Icon(
                          uplink
                              ? Icons.call_made
                              : used
                                  ? Icons.person
                                  : Icons.portable_wifi_off,
                          color: uplink
                              ? AppColors.blue
                              : used
                                  ? AppColors.orange
                                  : AppColors.green,
                        ),
                        title: Text(
                          'منفذ ${port['portNumber']} — '
                          '${uplink ? 'Uplink / مصدر رئيسي' : used ? 'مستخدم' : 'شاغر'}',
                        ),
                        subtitle: Text(details
                            .join(' · ')
                            .ifEmpty('اضغط لتخصيص المنفذ أو ربطه بعميل')),
                        trailing: uplink
                            ? null
                            : IconButton(
                                onPressed: () => _editPort(port),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}

class SwitchBroadcastLinksScreen extends StatefulWidget {
  final Map<String, Object?> switchAsset;
  final int pointId;
  final int networkId;
  const SwitchBroadcastLinksScreen(
      {super.key,
      required this.switchAsset,
      required this.pointId,
      required this.networkId});
  @override
  State<SwitchBroadcastLinksScreen> createState() =>
      _SwitchBroadcastLinksScreenState();
}

class _SwitchBroadcastLinksScreenState
    extends State<SwitchBroadcastLinksScreen> {
  List<Map<String, Object?>> _links = [];
  List<Device> _devices = [];
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final links = await DistributionService.instance
        .getBroadcastLinks(widget.switchAsset['id'] as int);
    final devices =
        await DistributionService.instance.getNetworkDevices(widget.networkId);
    if (!mounted) return;
    setState(() {
      _links = links;
      _devices = devices;
      _loading = false;
    });
  }

  Future<void> _add() async {
    if (_devices.isEmpty) {
      showSnack(context, 'لا توجد أجهزة مسجلة لهذه الشبكة.');
      return;
    }
    int? selected = _devices.first.id;
    final notes = TextEditingController();
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: const Text('ربط جهاز بث بالسويتش'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<int>(
                          initialValue: selected,
                          isExpanded: true,
                          decoration: fieldDecoration('جهاز البث'),
                          items: _devices
                              .map((d) => DropdownMenuItem(
                                  value: d.id,
                                  child: Text(
                                      '${d.customerName} · ${d.ipAddress} · ${d.location}',
                                      overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) => refresh(() => selected = v)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          decoration: fieldDecoration('ملاحظات عن مسار الربط'))
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('ربط'))
                    ])));
    if (saved == true && selected != null) {
      try {
        await DistributionService.instance.addBroadcastLink(
            networkId: widget.networkId,
            pointId: widget.pointId,
            switchId: widget.switchAsset['id'] as int,
            deviceId: selected!,
            notes: notes.text);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, '$e', error: true);
      }
    }
    notes.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text('أجهزة البث المرتبطة بـ ${widget.switchAsset['name']}')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add_link),
          label: const Text('ربط جهاز')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const AppCard(
                  child:
                      Text('توضح هذه الروابط أجهزة البث التي يغذيها السويتش.')),
              const SizedBox(height: 12),
              if (_links.isEmpty)
                const AppCard(
                    child: Text('لا توجد أجهزة بث مرتبطة بهذا السويتش.')),
              for (final link in _links) ...[
                () {
                  final device = _devices
                      .where((d) => d.id == link['deviceId'])
                      .firstOrNull;
                  return AppCard(
                      child: ListTile(
                          leading: const Icon(Icons.wifi_tethering,
                              color: AppColors.cyan),
                          title: Text(device == null
                              ? 'جهاز محذوف أو غير متاح'
                              : '${device.customerName} · ${device.ipAddress}'),
                          subtitle: Text(
                              '${device?.location ?? ''}${'${link['notes']}'.isEmpty ? '' : ' · ${link['notes']}'}'),
                          trailing: IconButton(
                              onPressed: () async {
                                await DistributionService.instance
                                    .deleteBroadcastLink(link['id'] as int);
                                await _load();
                              },
                              icon: const Icon(Icons.link_off,
                                  color: AppColors.orange))));
                }(),
                const SizedBox(height: 8)
              ]
            ]));
}

extension _NonEmptyString on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
