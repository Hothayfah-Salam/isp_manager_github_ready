import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../services/network_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

/// Box contents offered as quick counters when a point is created. Any other
/// type can be added by name below them.
const _boxPresets = <(String, AssetType, String)>[
  ('صندوق وتر بروف', AssetType.other, 'Waterproof Box'),
  ('سويتش D-Link 8 Port', AssetType.switch_, 'D-Link 8 Port'),
  ('فيش وأفياش', AssetType.other, ''),
  ('محولات PoE', AssetType.other, 'PoE'),
];

/// Opens the add/edit point form as a full screen (matching the reference
/// build) and returns the saved point id.
Future<int?> showPointForm(
  BuildContext context, {
  required int networkId,
  Point? point,
}) {
  return Navigator.of(context).push<int>(
    MaterialPageRoute(
      builder: (_) => PointFormScreen(networkId: networkId, point: point),
    ),
  );
}

/// Add / edit a distribution point (site), matching the reference form:
/// network card, basics, GPS, owner, power/internet source chips with the
/// cascading area picker, box contents at creation, then notes.
class PointFormScreen extends StatefulWidget {
  final int networkId;
  final Point? point;
  const PointFormScreen({super.key, required this.networkId, this.point});

  @override
  State<PointFormScreen> createState() => _PointFormScreenState();
}

class _PointFormScreenState extends State<PointFormScreen> {
  final _key = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c;
  Network? _network;
  List<PointRow> _otherPoints = [];
  int? _areaId;
  PlaceType _placeType = PlaceType.other;
  String _powerType = '';
  String _netType = '';
  int? _netSourcePoint;
  int? _powerSourcePoint;
  int? _powerAreaId;
  int? _netAreaId;
  final List<(TextEditingController, int)> _custom = [];
  PointStatus _status = PointStatus.active;
  final List<int> _preset = List.filled(_boxPresets.length, 0);
  bool _loaded = false;
  bool _saving = false;
  bool _locating = false;

  bool get _editing => widget.point != null;

  @override
  void initState() {
    super.initState();
    final p = widget.point;
    _c = {
      'pointNumber': TextEditingController(text: p?.pointNumber ?? ''),
      'name': TextEditingController(text: p?.name ?? ''),
      'location': TextEditingController(text: p?.location ?? ''),
      'notes': TextEditingController(text: p?.notes ?? ''),
      'ownerName': TextEditingController(text: p?.ownerName ?? ''),
      'ownerPhone': TextEditingController(text: p?.ownerPhone ?? ''),
      'placeTypeLabel': TextEditingController(text: p?.placeTypeLabel ?? ''),
      'powerSourceNote': TextEditingController(text: p?.powerSourceNote ?? ''),
      'netSourceNote': TextEditingController(text: p?.netSourceNote ?? ''),
      'latitude': TextEditingController(text: p?.latitude ?? ''),
      'longitude': TextEditingController(text: p?.longitude ?? ''),
    };
    _areaId = p?.areaId;
    _placeType = p?.placeType ?? PlaceType.other;
    _powerType = p?.powerSourceType ?? '';
    _netType = p?.netSourceType ?? '';
    _netSourcePoint = p?.netSourcePointId;
    _powerSourcePoint = p?.powerSourcePointId;
    _powerAreaId = p?.powerSourceAreaId;
    _netAreaId = p?.netSourceAreaId;
    _status = p?.status ?? PointStatus.active;
    _init();
  }

  Future<void> _init() async {
    final network = await NetworkService.instance.get(widget.networkId);
    final points = await DistributionService.instance.points(widget.networkId);
    if (!_editing && _c['pointNumber']!.text.isEmpty && network != null) {
      _c['pointNumber']!.text = DistributionService.nextPointNumber(
        network.code,
        points.map((p) => p.point.pointNumber),
      );
    }
    if (!mounted) return;
    setState(() {
      _network = network;
      _otherPoints = points
          .where((p) => p.point.id != widget.point?.id)
          .toList();
      _loaded = true;
    });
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
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      _c['latitude']!.text = position.latitude.toStringAsFixed(6);
      _c['longitude']!.text = position.longitude.toStringAsFixed(6);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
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
        Point(
          id: widget.point?.id,
          uuid: widget.point?.uuid ?? newUuid(),
          networkId: widget.networkId,
          areaId: _areaId,
          pointNumber: t('pointNumber'),
          name: t('name'),
          placeType: _placeType,
          placeTypeLabel: _placeType == PlaceType.other
              ? t('placeTypeLabel')
              : '',
          location: t('location'),
          status: _status,
          ownerName: t('ownerName'),
          ownerPhone: t('ownerPhone'),
          powerSourceType: _powerType,
          powerSourceNote: t('powerSourceNote'),
          netSourceType: _netType,
          powerSourcePointId: _powerType == previousAreaType
              ? _powerSourcePoint
              : null,
          netSourcePointId: _netType == previousAreaType
              ? null
              : _netSourcePoint,
          netSourceNote: t('netSourceNote'),
          latitude: t('latitude'),
          longitude: t('longitude'),
          powerSourceAreaId: _powerType == previousAreaType
              ? _powerAreaId
              : null,
          netSourceAreaId: _netType == previousAreaType ? _netAreaId : null,
          notes: t('notes'),
        ),
      );
      if (!_editing) {
        for (final item in _custom) {
          final label = item.$1.text.trim();
          if (label.isEmpty || item.$2 <= 0) continue;
          await DistributionService.instance.saveAsset(
            PointAsset(
              uuid: newUuid(),
              networkId: widget.networkId,
              pointId: id,
              name: label,
              assetType: AssetType.other,
              quantity: item.$2.toDouble(),
              isManual: true,
            ),
          );
        }
        for (var i = 0; i < _boxPresets.length; i++) {
          if (_preset[i] <= 0) continue;
          final (label, type, model) = _boxPresets[i];
          await DistributionService.instance.saveAsset(
            PointAsset(
              uuid: newUuid(),
              networkId: widget.networkId,
              pointId: id,
              name: label,
              assetType: type,
              model: model,
              quantity: _preset[i].toDouble(),
              isManual: true,
            ),
          );
        }
      }
      if (mounted) Navigator.of(context).pop(id);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showError(context, error);
      }
    }
  }

  /// Main area, then its sub-areas, for a source fed by an earlier area.
  Widget _previousArea(int? current, void Function(int?) onPick) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: AreaPicker(
      networkId: widget.networkId,
      value: current,
      onChanged: onPick,
    ),
  );

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
    ),
  );

  Widget _chips(
    List<String> options,
    String selected,
    ValueChanged<String> onPick,
  ) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      for (final o in options)
        ChoiceChip(
          label: Text(o),
          selected: selected == o,
          onSelected: (on) => onPick(on ? o : ''),
        ),
    ],
  );

  String? Function(String?) _coordinate(double limit) => (value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final n = double.tryParse(text);
    if (n == null || n.abs() > limit) return 'قيمة غير صالحة';
    return null;
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'تعديل نقطة البث' : 'إضافة نقطة بث جديدة'),
      ),
      bottomNavigationBar: Material(
        elevation: 8,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    child: const Text('إلغاء'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    icon: const Icon(Icons.check),
                    label: Text(
                      _saving
                          ? 'جارٍ الحفظ…'
                          : (_editing ? 'حفظ التعديلات' : 'حفظ وإضافة النقطة'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _key,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  AppCard(
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: _networkColor(),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'الشبكة: ${_network?.name ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _section('الأساسيات'),
                  TextFormField(
                    controller: _c['pointNumber'],
                    textDirection: TextDirection.ltr,
                    decoration: fieldDecoration('رمز النقطة', icon: Icons.tag),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _c['name'],
                    decoration: fieldDecoration(
                      'اسم النقطة *',
                      icon: Icons.hub_outlined,
                    ),
                    validator: (v) => validateRequired(v, field: 'اسم النقطة'),
                  ),
                  const SizedBox(height: 10),
                  AreaPicker(
                    networkId: widget.networkId,
                    value: _areaId,
                    onChanged: (v) => _areaId = v,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<PlaceType>(
                    initialValue: placeTypeOptions.contains(_placeType)
                        ? _placeType
                        : PlaceType.other,
                    decoration: fieldDecoration('نوع الموقع'),
                    items: [
                      for (final t in placeTypeOptions)
                        DropdownMenuItem(value: t, child: Text(t.label)),
                    ],
                    onChanged: (v) =>
                        setState(() => _placeType = v ?? PlaceType.other),
                  ),
                  if (_placeType == PlaceType.other) ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _c['placeTypeLabel'],
                      decoration: fieldDecoration(
                        'اكتب نوع الموقع',
                        icon: Icons.edit_outlined,
                      ),
                    ),
                  ],
                  if (_editing) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<PointStatus>(
                      initialValue: _status,
                      decoration: fieldDecoration('حالة النقطة'),
                      items: [
                        for (final s in PointStatus.values)
                          DropdownMenuItem(value: s, child: Text(s.label)),
                      ],
                      onChanged: (v) =>
                          setState(() => _status = v ?? PointStatus.active),
                    ),
                  ],
                  _section('الموقع (GPS)'),
                  TextFormField(
                    controller: _c['location'],
                    decoration: fieldDecoration(
                      'وصف الموقع / العنوان',
                      icon: Icons.location_on_outlined,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _c['latitude'],
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: fieldDecoration('خط العرض'),
                          validator: _coordinate(90),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _c['longitude'],
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: fieldDecoration('خط الطول'),
                          validator: _coordinate(180),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _locating ? null : _locate,
                    icon: _locating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: const Text('تحديد موقعي الحالي عبر GPS'),
                  ),
                  _section('بيانات المالك والوصول'),
                  TextFormField(
                    controller: _c['ownerName'],
                    decoration: fieldDecoration(
                      'اسم صاحب المكان / المسؤول',
                      icon: Icons.person_outline,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _c['ownerPhone'],
                    keyboardType: TextInputType.phone,
                    decoration: fieldDecoration(
                      'رقم الجوال',
                      icon: Icons.phone_outlined,
                    ),
                  ),
                  _section('مصدر تغذية الكهرباء'),
                  _chips(
                    powerSourceTypes,
                    _powerType,
                    (v) => setState(() => _powerType = v),
                  ),
                  const SizedBox(height: 10),
                  if (_powerType == previousAreaType) ...[
                    _previousArea(_powerAreaId, (v) => _powerAreaId = v),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      initialValue:
                          _otherPoints.any(
                            (p) => p.point.id == _powerSourcePoint,
                          )
                          ? _powerSourcePoint
                          : null,
                      isExpanded: true,
                      decoration: fieldDecoration(
                        'النقطة المتصل بها للكهرباء (اختياري)',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('بدون — بالمنطقة فقط'),
                        ),
                        for (final p in _otherPoints)
                          DropdownMenuItem<int?>(
                            value: p.point.id,
                            child: Text(
                              '${p.point.pointNumber.isEmpty ? '' : '${p.point.pointNumber} — '}${p.point.name}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _powerSourcePoint = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _c['powerSourceNote'],
                    decoration: fieldDecoration(
                      _powerType == previousAreaType
                          ? 'ملاحظات أخرى'
                          : 'تفاصيل المصدر',
                      icon: Icons.notes,
                      hint: 'مثال: عداد بيت فلان، فيش خارجي بالسطح',
                    ),
                  ),
                  _section('مصدر تغذية الإنترنت (الربط / Backhaul)'),
                  _chips(
                    netSourceTypes,
                    _netType,
                    (v) => setState(() => _netType = v),
                  ),
                  if (_netType == previousAreaType)
                    _previousArea(_netAreaId, (v) => _netAreaId = v),
                  const SizedBox(height: 10),
                  if (_netType != previousAreaType)
                    DropdownButtonFormField<int?>(
                      initialValue:
                          _otherPoints.any((p) => p.point.id == _netSourcePoint)
                          ? _netSourcePoint
                          : null,
                      isExpanded: true,
                      decoration: fieldDecoration(
                        'النقطة المرسِلة للنت (اختياري)',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('بدون'),
                        ),
                        for (final p in _otherPoints)
                          DropdownMenuItem<int?>(
                            value: p.point.id,
                            child: Text(
                              '${p.point.pointNumber.isEmpty ? '' : '${p.point.pointNumber} — '}${p.point.name}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _netSourcePoint = v),
                    ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _c['netSourceNote'],
                    decoration: fieldDecoration(
                      _netType == previousAreaType
                          ? 'ملاحظات أخرى'
                          : 'تفاصيل الربط',
                      icon: Icons.notes,
                      hint: 'مثال: PowerBeam M5 على VLAN 105',
                    ),
                  ),
                  if (!_editing) ...[
                    _section('محتويات الصندوق والتأسيس'),
                    for (var i = 0; i < _boxPresets.length; i++)
                      Row(
                        children: [
                          Expanded(child: Text(_boxPresets[i].$1)),
                          IconButton(
                            onPressed: _preset[i] > 0
                                ? () => setState(() => _preset[i]--)
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          SizedBox(
                            width: 28,
                            child: Text(
                              '${_preset[i]}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            onPressed: () => setState(() => _preset[i]++),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    for (var i = 0; i < _custom.length; i++)
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _custom[i].$1,
                              decoration: fieldDecoration('اسم النوع'),
                            ),
                          ),
                          IconButton(
                            onPressed: _custom[i].$2 > 0
                                ? () => setState(
                                    () => _custom[i] = (
                                      _custom[i].$1,
                                      _custom[i].$2 - 1,
                                    ),
                                  )
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          SizedBox(
                            width: 28,
                            child: Text(
                              '${_custom[i].$2}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            onPressed: () => setState(
                              () => _custom[i] = (
                                _custom[i].$1,
                                _custom[i].$2 + 1,
                              ),
                            ),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                          IconButton(
                            tooltip: 'حذف',
                            onPressed: () => setState(() {
                              _custom[i].$1.dispose();
                              _custom.removeAt(i);
                            }),
                            icon: const Icon(Icons.close, color: AppColors.red),
                          ),
                        ],
                      ),
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _custom.add((TextEditingController(), 1)),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة نوع آخر إلى المحتويات'),
                    ),
                  ],
                  _section('ملاحظات إضافية'),
                  TextFormField(
                    controller: _c['notes'],
                    maxLines: 3,
                    decoration: fieldDecoration('ملاحظات الوصول والتركيب'),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  Color _networkColor() {
    final hex = _network?.colorHex ?? '';
    if (hex.length == 7 && hex.startsWith('#')) {
      final value = int.tryParse(hex.substring(1), radix: 16);
      if (value != null) return Color(0xFF000000 | value);
    }
    return AppColors.cyan;
  }
}
