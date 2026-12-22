import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../models/network_model.dart';
import '../../services/db_helper.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/helpers.dart';
import '../../widgets/area_point_picker.dart';
import 'distribution_common.dart';

/// Box contents offered as quick counters when a point is created. Any other
/// type can be added by name below them.
const _boxPresets = <(String, String, String)>[
  ('صندوق وتر بروف', 'box', 'Waterproof Box'),
  ('سويتش D-Link 8 Port', 'switch', 'D-Link 8 Port'),
  ('فيش وأفياش', 'socket', ''),
  ('محولات PoE', 'other', 'PoE'),
];

/// Add / edit a distribution point (site).
class PointFormScreen extends StatefulWidget {
  final int networkId;
  final Map<String, Object?>? point;
  const PointFormScreen({super.key, required this.networkId, this.point});

  @override
  State<PointFormScreen> createState() => _PointFormScreenState();
}

class _PointFormScreenState extends State<PointFormScreen> {
  final _key = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c;
  Network? _network;
  List<Map<String, Object?>> _otherPoints = [];
  int? _areaId;
  String _placeType = 'other';
  String _powerType = '';
  String _netType = '';
  int? _netSourcePoint;
  int? _powerAreaId;
  int? _netAreaId;
  final List<(TextEditingController, int)> _custom = [];
  String _status = 'active';
  final List<int> _preset = List.filled(_boxPresets.length, 0);
  bool _loaded = false;
  bool _saving = false;
  bool _locating = false;

  bool get _editing => widget.point != null;

  @override
  void initState() {
    super.initState();
    final p = widget.point;
    String v(String k) => (p?[k] ?? '').toString();
    _c = {
      for (final k in [
        'pointNumber',
        'name',
        'location',
        'notes',
        'ownerName',
        'ownerPhone',
        'powerSourceNote',
        'netSourceNote',
        'latitude',
        'longitude'
      ])
        k: TextEditingController(text: v(k))
    };
    _areaId = p?['areaId'] as int?;
    _placeType = placeTypes.containsKey(v('placeType')) ? v('placeType') : 'other';
    _powerType = v('powerSourceType');
    _netType = v('netSourceType');
    _netSourcePoint = p?['netSourcePointId'] as int?;
    _powerAreaId = p?['powerSourceAreaId'] as int?;
    _netAreaId = p?['netSourceAreaId'] as int?;
    _status = DistributionService.pointStatusLabels.containsKey(v('status'))
        ? v('status')
        : 'active';
    _init();
  }

  Future<void> _init() async {
    final networks = await DbHelper.instance.getNetworks();
    final points = await DistributionService.instance.getPoints(widget.networkId);
    final network =
        networks.where((n) => n.id == widget.networkId).firstOrNull;
    if (!_editing && _c['pointNumber']!.text.isEmpty && network != null) {
      _c['pointNumber']!.text = _nextNumber(network.code, points);
    }
    if (!mounted) return;
    setState(() {
      _network = network;
      _otherPoints = points.where((p) => p['id'] != widget.point?['id']).toList();
      _loaded = true;
    });
  }

  /// Next free `CODE-NN` for the network.
  String _nextNumber(String code, List<Map<String, Object?>> points) {
    final prefix = code.isEmpty ? 'PT' : code;
    var max = 0;
    for (final p in points) {
      final m = RegExp('^${RegExp.escape(prefix)}-(\\d+)\$')
          .firstMatch('${p['pointNumber']}');
      if (m != null) {
        final n = int.parse(m.group(1)!);
        if (n > max) max = n;
      }
    }
    return '$prefix-${(max + 1).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    for (final item in _custom) {
      item.$1.dispose();
    }
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('خدمة الموقع (GPS) مغلقة على الجهاز.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('لم يُمنح إذن الوصول إلى الموقع.');
      }
      final position = await Geolocator.getCurrentPosition();
      _c['latitude']!.text = position.latitude.toStringAsFixed(6);
      _c['longitude']!.text = position.longitude.toStringAsFixed(6);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        showSnack(context, 'تعذر تحديد الموقع: ${friendlyError(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    setState(() => _saving = true);
    String t(String k) => _c[k]!.text;
    try {
      final id = await DistributionService.instance.savePoint(
        id: widget.point?['id'] as int?,
        networkId: widget.networkId,
        areaId: _areaId,
        pointNumber: t('pointNumber'),
        name: t('name'),
        placeType: _placeType,
        location: t('location'),
        notes: t('notes'),
        ownerName: t('ownerName'),
        ownerPhone: t('ownerPhone'),
        powerSourceType: _powerType,
        powerSourceNote: t('powerSourceNote'),
        netSourceType: _netType,
        netSourcePointId: _netSourcePoint,
        netSourceNote: t('netSourceNote'),
        latitude: t('latitude'),
        longitude: t('longitude'),
        status: _status,
        powerSourceAreaId:
            _powerType == DistributionService.previousAreaType ? _powerAreaId : null,
        netSourceAreaId:
            _netType == DistributionService.previousAreaType ? _netAreaId : null,
      );
      if (!_editing) {
        for (final item in _custom) {
          final label = item.$1.text.trim();
          if (label.isEmpty || item.$2 <= 0) continue;
          await DistributionService.instance.saveAsset(
              networkId: widget.networkId,
              pointId: id,
              assetType: 'other',
              name: label,
              type: '',
              model: '',
              quantity: item.$2.toDouble(),
              notes: '');
        }
        for (var i = 0; i < _boxPresets.length; i++) {
          if (_preset[i] <= 0) continue;
          final (label, type, model) = _boxPresets[i];
          await DistributionService.instance.saveAsset(
              networkId: widget.networkId,
              pointId: id,
              assetType: type,
              name: label,
              type: '',
              model: model,
              quantity: _preset[i].toDouble(),
              notes: '');
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذر حفظ النقطة: ${friendlyError(e)}', error: true);
      }
    }
  }

  /// Main area, then its sub-areas, for a source fed by an earlier area.
  Widget _previousArea(int? current, void Function(int?) onPick) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AreaPointPicker(
          networkId: widget.networkId,
          areaId: current,
          showPoint: false,
          onChanged: (area, _) => onPick(area)));

  Widget _section(String title) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)));

  Widget _chips(List<String> options, String selected, ValueChanged<String> onPick) =>
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final o in options)
          ChoiceChip(
              label: Text(o),
              selected: selected == o,
              onSelected: (on) => onPick(on ? o : '')),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(_editing ? 'تعديل نقطة البث' : 'إضافة نقطة بث جديدة')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _key,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                AppCard(
                    child: Row(children: [
                  Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                          color: _network?.color ?? AppColors.cyan,
                          shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text('الشبكة: ${_network?.name ?? ''}'),
                ])),
                _section('الأساسيات'),
                TextFormField(
                    controller: _c['pointNumber'],
                    textDirection: TextDirection.ltr,
                    decoration: fieldDecoration('رمز النقطة', icon: Icons.tag)),
                const SizedBox(height: 10),
                TextFormField(
                    controller: _c['name'],
                    decoration: fieldDecoration('اسم النقطة *', icon: Icons.hub_outlined),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'اسم النقطة مطلوب' : null),
                const SizedBox(height: 10),
                AreaPointPicker(
                    networkId: widget.networkId,
                    areaId: _areaId,
                    showPoint: false,
                    onChanged: (area, _) => _areaId = area),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                    initialValue: _placeType,
                    decoration: fieldDecoration('نوع الموقع'),
                    items: placeTypes.entries
                        .map((e) =>
                            DropdownMenuItem(value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: (v) => setState(() => _placeType = v ?? 'other')),
                if (_editing) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: fieldDecoration('حالة النقطة'),
                      items: DistributionService.pointStatusLabels.entries
                          .map((e) => DropdownMenuItem(
                              value: e.key, child: Text(e.value)))
                          .toList(),
                      onChanged: (v) => setState(() => _status = v ?? 'active')),
                ],
                _section('الموقع (GPS)'),
                TextFormField(
                    controller: _c['location'],
                    decoration: fieldDecoration('وصف الموقع / العنوان',
                        icon: Icons.location_on_outlined)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: TextFormField(
                          controller: _c['latitude'],
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          decoration: fieldDecoration('خط العرض'),
                          validator: _coordinate(90))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: TextFormField(
                          controller: _c['longitude'],
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          decoration: fieldDecoration('خط الطول'),
                          validator: _coordinate(180))),
                ]),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    onPressed: _locating ? null : _locate,
                    icon: _locating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: const Text('تحديد موقعي الحالي عبر GPS')),
                _section('بيانات المالك والوصول'),
                TextFormField(
                    controller: _c['ownerName'],
                    decoration: fieldDecoration('اسم صاحب المكان / المسؤول',
                        icon: Icons.person_outline)),
                const SizedBox(height: 10),
                TextFormField(
                    controller: _c['ownerPhone'],
                    keyboardType: TextInputType.phone,
                    decoration: fieldDecoration('رقم الجوال', icon: Icons.phone_outlined)),
                _section('مصدر تغذية الكهرباء'),
                _chips(DistributionService.powerSourceTypes, _powerType,
                    (v) => setState(() => _powerType = v)),
                const SizedBox(height: 10),
                if (_powerType == DistributionService.previousAreaType)
                  _previousArea(_powerAreaId, (v) => _powerAreaId = v),
                const SizedBox(height: 10),
                TextFormField(
                    controller: _c['powerSourceNote'],
                    decoration: fieldDecoration(
                        _powerType == DistributionService.previousAreaType
                            ? 'ملاحظات أخرى'
                            : 'تفاصيل المصدر',
                        hint: 'مثال: عداد بيت فلان، فيش خارجي بالسطح')),
                _section('مصدر تغذية الإنترنت (الربط / Backhaul)'),
                _chips(DistributionService.netSourceTypes, _netType,
                    (v) => setState(() => _netType = v)),
                if (_netType == DistributionService.previousAreaType)
                  _previousArea(_netAreaId, (v) => _netAreaId = v),
                const SizedBox(height: 10),
                if (_netType != DistributionService.previousAreaType)
                  DropdownButtonFormField<int?>(
                    initialValue:
                        _otherPoints.any((p) => p['id'] == _netSourcePoint)
                            ? _netSourcePoint
                            : null,
                    isExpanded: true,
                    decoration: fieldDecoration('النقطة المرسِلة للنت (اختياري)'),
                    items: [
                      const DropdownMenuItem<int?>(
                          value: null, child: Text('بدون')),
                      for (final p in _otherPoints)
                        DropdownMenuItem<int?>(
                            value: p['id'] as int,
                            child: Text(
                                '${p['pointNumber'] == '' ? '' : '${p['pointNumber']} — '}${p['name']}',
                                overflow: TextOverflow.ellipsis))
                    ],
                    onChanged: (v) => setState(() => _netSourcePoint = v)),
                const SizedBox(height: 10),
                TextFormField(
                    controller: _c['netSourceNote'],
                    decoration: fieldDecoration(
                        _netType == DistributionService.previousAreaType
                            ? 'ملاحظات أخرى'
                            : 'تفاصيل الربط',
                        hint: 'مثال: PowerBeam M5 على VLAN 105')),
                if (!_editing) ...[
                  _section('محتويات الصندوق والتأسيس'),
                  for (var i = 0; i < _boxPresets.length; i++)
                    Row(children: [
                      Expanded(child: Text(_boxPresets[i].$1)),
                      IconButton(
                          onPressed: _preset[i] > 0
                              ? () => setState(() => _preset[i]--)
                              : null,
                          icon: const Icon(Icons.remove_circle_outline)),
                      SizedBox(
                          width: 28,
                          child: Text('${_preset[i]}',
                              textAlign: TextAlign.center)),
                      IconButton(
                          onPressed: () => setState(() => _preset[i]++),
                          icon: const Icon(Icons.add_circle_outline)),
                    ]),
                  for (var i = 0; i < _custom.length; i++)
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: _custom[i].$1,
                              decoration: fieldDecoration('اسم النوع'))),
                      IconButton(
                          onPressed: _custom[i].$2 > 0
                              ? () => setState(() =>
                                  _custom[i] = (_custom[i].$1, _custom[i].$2 - 1))
                              : null,
                          icon: const Icon(Icons.remove_circle_outline)),
                      SizedBox(
                          width: 28,
                          child: Text('${_custom[i].$2}',
                              textAlign: TextAlign.center)),
                      IconButton(
                          onPressed: () => setState(() =>
                              _custom[i] = (_custom[i].$1, _custom[i].$2 + 1)),
                          icon: const Icon(Icons.add_circle_outline)),
                      IconButton(
                          tooltip: 'حذف',
                          onPressed: () => setState(() {
                                _custom[i].$1.dispose();
                                _custom.removeAt(i);
                              }),
                          icon: const Icon(Icons.close, color: AppColors.red)),
                    ]),
                  TextButton.icon(
                      onPressed: () => setState(
                          () => _custom.add((TextEditingController(), 1))),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة نوع آخر إلى المحتويات')),
                ],
                _section('ملاحظات إضافية'),
                TextFormField(
                    controller: _c['notes'],
                    maxLines: 3,
                    decoration: fieldDecoration('ملاحظات الوصول والتركيب')),
                const SizedBox(height: 20),
                SizedBox(
                    height: 50,
                    child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.check),
                        label: const Text('حفظ وإضافة النقطة'))),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('إلغاء')),
              ]),
            ),
    );
  }

  String? Function(String?) _coordinate(double limit) => (value) {
        final text = (value ?? '').trim();
        if (text.isEmpty) return null;
        final n = double.tryParse(text);
        if (n == null || n.abs() > limit) return 'قيمة غير صالحة';
        return null;
      };
}
