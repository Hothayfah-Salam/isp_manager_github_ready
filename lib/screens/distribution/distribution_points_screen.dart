import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../models/network_model.dart';
import '../../services/db_helper.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/helpers.dart';
import 'distribution_common.dart';
import 'point_detail_screen.dart';

class DistributionPointsScreen extends StatefulWidget {
  final int? networkId;
  const DistributionPointsScreen({super.key, this.networkId});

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
    _networkId = widget.networkId ?? 1;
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
    final regionCode = TextEditingController(text: (point?['regionCode'] ?? '').toString());
    final powerNotes = TextEditingController(text: (point?['powerSourceNotes'] ?? '').toString());
    final internetNotes = TextEditingController(text: (point?['internetSourceNotes'] ?? '').toString());
    final siteCode = TextEditingController(text: (point?['siteCode'] ?? point?['pointNumber'] ?? '').toString());
    final ownerName = TextEditingController(text: (point?['ownerName'] ?? '').toString());
    final ownerPhone = TextEditingController(text: (point?['ownerPhone'] ?? '').toString());
    final latitude = TextEditingController(text: (point?['latitude'] ?? '').toString());
    final longitude = TextEditingController(text: (point?['longitude'] ?? '').toString());
    final powerSourceNote = TextEditingController(text: (point?['powerSourceNote'] ?? '').toString());
    final netSourceNote = TextEditingController(text: (point?['netSourceNote'] ?? '').toString());
    int? areaId = point?['areaId'] as int?;
    int? powerSourceAreaId = point?['powerSourceAreaId'] as int?;
    int? internetSourceAreaId = point?['internetSourceAreaId'] as int?;
    int? netSourceSiteId = point?['netSourceSiteId'] as int?;
    String powerSourceType = (point?['powerSourceType'] ?? '').toString();
    String netSourceType = (point?['netSourceType'] ?? '').toString();
    String pointStatus = (point?['status'] ?? 'active').toString();
    String placeType = (point?['placeType'] ?? 'other').toString();
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, refresh) {
              final selectedArea = _areas.where((a) => a['id'] == areaId).firstOrNull;
              final mainAreaId = selectedArea == null
                  ? null
                  : selectedArea['areaType'] == 'main'
                      ? selectedArea['id']
                      : selectedArea['parentId'];
              final sourceAreas = _areas.where((a) =>
                  (a['areaType'] == 'sub' &&
                      (mainAreaId == null || a['parentId'] == mainAreaId)) ||
                  a['id'] == powerSourceAreaId ||
                  a['id'] == internetSourceAreaId);
              return AlertDialog(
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
                    TextField(controller: siteCode, decoration: fieldDecoration('رمز نقطة البث (site_code)', icon: Icons.tag)),
                    const SizedBox(height: 10),
                    TextField(controller: regionCode, decoration: fieldDecoration('رمز المنطقة الفرعية (اختياري)', icon: Icons.pin_outlined)),
                    const SizedBox(height: 10),
                    TextField(controller: ownerName, decoration: fieldDecoration('اسم المالك')),
                    const SizedBox(height: 10),
                    TextField(controller: ownerPhone, keyboardType: TextInputType.phone, decoration: fieldDecoration('رقم جوال المالك')),
                    const SizedBox(height: 10),
                    TextField(controller: latitude, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), textDirection: TextDirection.ltr, decoration: fieldDecoration('خط العرض GPS')),
                    const SizedBox(height: 10),
                    TextField(controller: longitude, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), textDirection: TextDirection.ltr, decoration: fieldDecoration('خط الطول GPS')),
                    Align(alignment: Alignment.centerRight, child: TextButton.icon(
                      icon: const Icon(Icons.my_location), label: const Text('تحديد الموقع الحالي عبر GPS'),
                      onPressed: () async {
                        try {
                          if (!await Geolocator.isLocationServiceEnabled()) throw StateError('فعّل خدمة الموقع على الجهاز ثم أعد المحاولة.');
                          var permission = await Geolocator.checkPermission();
                          if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
                          if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw StateError('لم يُمنح التطبيق إذن الوصول إلى الموقع.');
                          final position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
                          refresh(() { latitude.text = position.latitude.toStringAsFixed(7); longitude.text = position.longitude.toStringAsFixed(7); });
                        } catch (e) { if (context.mounted) showSnack(context, friendlyError(e), error: true); }
                      },
                    )),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        initialValue: placeTypes.containsKey(placeType)
                            ? placeType
                            : 'other',
                        decoration: fieldDecoration('نوع الموقع'),
                        items: placeTypes.entries
                            .map((e) => DropdownMenuItem(
                                value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) =>
                            refresh(() => placeType = v ?? 'other')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                        initialValue: _areas.any((a) => a['id'] == powerSourceAreaId) ? powerSourceAreaId : null,
                        decoration: fieldDecoration('مصدر الكهرباء (منطقة/نقطة فرعية)'),
                        items: [const DropdownMenuItem<int?>(value: null, child: Text('غير محدد')), ...sourceAreas.map((a) => DropdownMenuItem<int?>(value: a['id'] as int, child: Text('${a['name']}')))],
                        onChanged: (v) => refresh(() => powerSourceAreaId = v)),
                    TextField(controller: powerNotes, maxLines: 2, decoration: fieldDecoration('ملاحظات مصدر الكهرباء')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                        initialValue: _areas.any((a) => a['id'] == internetSourceAreaId) ? internetSourceAreaId : null,
                        decoration: fieldDecoration('مصدر الإنترنت / الربط الخلفي'),
                        items: [const DropdownMenuItem<int?>(value: null, child: Text('غير محدد')), ...sourceAreas.map((a) => DropdownMenuItem<int?>(value: a['id'] as int, child: Text('${a['name']}')))],
                        onChanged: (v) => refresh(() => internetSourceAreaId = v)),
                    TextField(controller: internetNotes, maxLines: 2, decoration: fieldDecoration('ملاحظات مصدر الإنترنت')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(initialValue: powerSourceType.isEmpty ? null : powerSourceType, decoration: fieldDecoration('نوع مصدر الكهرباء'), items: const [DropdownMenuItem(value: 'public', child: Text('كهرباء عامة')), DropdownMenuItem(value: 'solar', child: Text('طاقة شمسية')), DropdownMenuItem(value: 'battery', child: Text('بطارية')), DropdownMenuItem(value: 'generator', child: Text('مولد')), DropdownMenuItem(value: 'shared', child: Text('مشترك'))], onChanged: (v) => refresh(() => powerSourceType = v ?? '')),
                    TextField(controller: powerSourceNote, maxLines: 2, decoration: fieldDecoration('تفاصيل مصدر الكهرباء')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(initialValue: netSourceType.isEmpty ? null : netSourceType, decoration: fieldDecoration('نوع مصدر الإنترنت / الربط'), items: const [DropdownMenuItem(value: 'wireless', child: Text('لاسلكي')), DropdownMenuItem(value: 'cable', child: Text('كابل شبكة')), DropdownMenuItem(value: 'fiber', child: Text('فايبر')), DropdownMenuItem(value: 'satellite', child: Text('قمر صناعي')), DropdownMenuItem(value: 'router', child: Text('فاير/راوتر رئيسي'))], onChanged: (v) => refresh(() => netSourceType = v ?? '')),
                    DropdownButtonFormField<int?>(initialValue: _points.any((p) => (p['id'] as num).toInt() == netSourceSiteId) ? netSourceSiteId : null, decoration: fieldDecoration('النقطة المرسلة (اختياري)'), items: [const DropdownMenuItem<int?>(value: null, child: Text('لا يوجد')), ..._points.where((p) => p['id'] != point?['id']).map((p) => DropdownMenuItem<int?>(value: (p['id'] as num).toInt(), child: Text('${p['pointNumber']} · ${p['name']}')))], onChanged: (v) => refresh(() => netSourceSiteId = v)),
                    TextField(controller: netSourceNote, maxLines: 2, decoration: fieldDecoration('تفاصيل الربط الخلفي / VLAN')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(initialValue: ['active', 'maintenance', 'down'].contains(pointStatus) ? pointStatus : 'active', decoration: fieldDecoration('حالة نقطة البث'), items: const [DropdownMenuItem(value: 'active', child: Text('تعمل')), DropdownMenuItem(value: 'maintenance', child: Text('تحت الصيانة')), DropdownMenuItem(value: 'down', child: Text('متوقفة'))], onChanged: (v) => refresh(() => pointStatus = v ?? 'active')),
                    const SizedBox(height: 10),
                    TextField(
                        controller: location,
                        decoration: fieldDecoration('وصف الموقع / العنوان',
                            icon: Icons.location_on_outlined)),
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
                );
            }));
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
            regionCode: regionCode.text,
            powerSourceAreaId: powerSourceAreaId,
            powerSourceNotes: powerNotes.text,
            internetSourceAreaId: internetSourceAreaId,
            internetSourceNotes: internetNotes.text,
            siteCode: siteCode.text,
            ownerName: ownerName.text,
            ownerPhone: ownerPhone.text,
            latitude: double.tryParse(latitude.text.trim().replaceAll(',', '.')),
            longitude: double.tryParse(longitude.text.trim().replaceAll(',', '.')),
            powerSourceType: powerSourceType,
            powerSourceNote: powerSourceNote.text,
            netSourceType: netSourceType,
            netSourceSiteId: netSourceSiteId,
            netSourceNote: netSourceNote.text,
            status: pointStatus);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, 'تعذر حفظ النقطة: $e', error: true);
      }
    }
    number.dispose();
    name.dispose();
    location.dispose();
    notes.dispose();
    regionCode.dispose();
    powerNotes.dispose();
    internetNotes.dispose();
    siteCode.dispose(); ownerName.dispose(); ownerPhone.dispose(); latitude.dispose(); longitude.dispose(); powerSourceNote.dispose(); netSourceNote.dispose();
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
                                    '${snapshot.data ?? '...'} · ${placeTypes[point['placeType']] ?? 'موقع آخر'}${(point['location'] ?? '').toString().isEmpty ? '' : ' · ${point['location']}'}'),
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
