import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

Future<int?> showPointForm(BuildContext context, {required int networkId, Point? point}) {
  return showDialog<int>(
    context: context,
    builder: (context) => _PointFormDialog(networkId: networkId, point: point),
  );
}

class _PointFormDialog extends StatefulWidget {
  final int networkId;
  final Point? point;
  const _PointFormDialog({required this.networkId, this.point});

  @override
  State<_PointFormDialog> createState() => _PointFormDialogState();
}

class _PointFormDialogState extends State<_PointFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.point?.name ?? '');
  late final _pointNumber = TextEditingController(text: widget.point?.pointNumber ?? '');
  late final _location = TextEditingController(text: widget.point?.location ?? '');
  late final _ownerName = TextEditingController(text: widget.point?.ownerName ?? '');
  late final _ownerPhone = TextEditingController(text: widget.point?.ownerPhone ?? '');
  late final _powerNote = TextEditingController(text: widget.point?.powerSourceNote ?? '');
  late final _netNote = TextEditingController(text: widget.point?.netSourceNote ?? '');
  late final _latitude = TextEditingController(text: widget.point?.latitude ?? '');
  late final _longitude = TextEditingController(text: widget.point?.longitude ?? '');
  late final _notes = TextEditingController(text: widget.point?.notes ?? '');

  late PlaceType _type = widget.point?.placeType ?? PlaceType.other;
  late PointStatus _status = widget.point?.status ?? PointStatus.active;
  String _powerType = '';
  String _netType = '';
  int? _areaId;
  int? _powerAreaId;
  int? _netAreaId;
  int? _netPointId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _areaId = widget.point?.areaId;
    _powerAreaId = widget.point?.powerSourceAreaId;
    _netAreaId = widget.point?.netSourceAreaId;
    _netPointId = widget.point?.netSourcePointId;
    _powerType = widget.point?.powerSourceType ?? '';
    _netType = widget.point?.netSourceType ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _pointNumber.dispose();
    _location.dispose();
    _ownerName.dispose();
    _ownerPhone.dispose();
    _powerNote.dispose();
    _netNote.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final id = await DistributionService.instance.savePoint(Point(
        id: widget.point?.id,
        uuid: widget.point?.uuid ?? newUuid(),
        networkId: widget.networkId,
        areaId: _areaId,
        pointNumber: _pointNumber.text,
        name: _name.text,
        placeType: _type,
        location: _location.text,
        status: _status,
        ownerName: _ownerName.text,
        ownerPhone: _ownerPhone.text,
        powerSourceType: _powerType,
        powerSourceNote: _powerNote.text,
        netSourceType: _netType,
        netSourceNote: _netNote.text,
        netSourcePointId: _netType == previousAreaType ? null : _netPointId,
        powerSourceAreaId:
            _powerType == previousAreaType ? _powerAreaId : null,
        netSourceAreaId: _netType == previousAreaType ? _netAreaId : null,
        latitude: _latitude.text,
        longitude: _longitude.text,
        notes: _notes.text,
      ));
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(title,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.cyan)),
      );

  DropdownButtonFormField<String> _sourceField(
    String label,
    IconData icon,
    List<String> options,
    String value,
    ValueChanged<String> onChanged,
  ) =>
      DropdownButtonFormField<String>(
        initialValue: options.contains(value) ? value : '',
        isExpanded: true,
        decoration: fieldDecoration(label, icon: icon),
        items: [
          const DropdownMenuItem(value: '', child: Text('غير محدد')),
          for (final o in options) DropdownMenuItem(value: o, child: Text(o)),
        ],
        onChanged: (v) => onChanged(v ?? ''),
      );

  Future<void> _captureLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          showSnack(context, 'خدمة الموقع غير مفعّلة على الجهاز.', error: true);
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          showSnack(context, 'صلاحية الموقع مطلوبة لتسجيل إحداثيات النقطة.', error: true);
        }
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      setState(() {
        _latitude.text = position.latitude.toStringAsFixed(6);
        _longitude.text = position.longitude.toStringAsFixed(6);
      });
      showSnack(context, 'تم التقاط موقع النقطة الحالي');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.point != null;
    return AlertDialog(
      title: Text(editing ? 'تعديل النقطة' : 'إضافة نقطة'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                decoration: fieldDecoration('اسم النقطة', icon: Icons.location_on_outlined),
                validator: (v) => validateRequired(v, field: 'اسم النقطة'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _pointNumber,
                textDirection: TextDirection.ltr,
                decoration: fieldDecoration('رقم النقطة (اختياري)',
                    icon: Icons.tag, hint: 'يُولّد تلقائيًا مثل MKR-01'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PlaceType>(
                initialValue: _type,
                decoration: fieldDecoration('نوع المكان', icon: Icons.category_outlined),
                items: [
                  for (final t in PlaceType.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) => setState(() => _type = v ?? PlaceType.other),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PointStatus>(
                initialValue: _status,
                decoration: fieldDecoration('حالة النقطة', icon: Icons.flag_outlined),
                items: [
                  for (final s in PointStatus.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (v) => setState(() => _status = v ?? PointStatus.active),
              ),
              const SizedBox(height: 12),
              AreaPicker(
                networkId: widget.networkId,
                value: _areaId,
                onChanged: (v) => setState(() => _areaId = v),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _location,
                decoration: fieldDecoration('الموقع التفصيلي', icon: Icons.place_outlined),
              ),
              _section('مالك الموقع'),
              TextFormField(
                controller: _ownerName,
                decoration: fieldDecoration('اسم المالك', icon: Icons.person_outline),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ownerPhone,
                keyboardType: TextInputType.phone,
                decoration: fieldDecoration('هاتف المالك', icon: Icons.phone_outlined),
              ),
              _section('مصدر الكهرباء'),
              _sourceField('نوع مصدر الكهرباء', Icons.bolt_outlined,
                  powerSourceTypes, _powerType, (v) => setState(() => _powerType = v)),
              if (_powerType == previousAreaType) ...[
                const SizedBox(height: 12),
                AreaPicker(
                  networkId: widget.networkId,
                  value: _powerAreaId,
                  onChanged: (v) => setState(() => _powerAreaId = v),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _powerNote,
                decoration: fieldDecoration('تفاصيل مصدر الكهرباء (اختياري)',
                    icon: Icons.notes, hint: 'مثال: ألواح شمسية 550W + بطارية 200Ah'),
              ),
              _section('مصدر الإنترنت'),
              _sourceField('نوع مصدر الإنترنت', Icons.wifi_outlined,
                  netSourceTypes, _netType, (v) => setState(() => _netType = v)),
              if (_netType == previousAreaType) ...[
                const SizedBox(height: 12),
                AreaPicker(
                  networkId: widget.networkId,
                  value: _netAreaId,
                  onChanged: (v) => setState(() => _netAreaId = v),
                ),
              ] else if (_netType.isNotEmpty) ...[
                const SizedBox(height: 12),
                PointPicker(
                  networkId: widget.networkId,
                  value: _netPointId,
                  onChanged: (v) => setState(() => _netPointId = v),
                  label: 'النقطة المصدر (اختياري)',
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _netNote,
                decoration: fieldDecoration('تفاصيل مصدر الإنترنت (اختياري)',
                    icon: Icons.notes, hint: 'مثال: لاقط على برج المنطقة المجاورة'),
              ),
              _section('الموقع على الخريطة (GPS)'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _captureLocation,
                  icon: const Icon(Icons.my_location_outlined),
                  label: const Text('استخدام موقعي الحالي'),
                ),
              ),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _latitude,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    textDirection: TextDirection.ltr,
                    decoration: fieldDecoration('خط العرض', icon: Icons.explore_outlined),
                    validator: (v) {
                      if ((v ?? '').trim().isEmpty && _longitude.text.trim().isEmpty) return null;
                      final n = double.tryParse((v ?? '').trim());
                      if (n == null || n < -90 || n > 90) return 'خط عرض غير صحيح';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _longitude,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    textDirection: TextDirection.ltr,
                    decoration: fieldDecoration('خط الطول', icon: Icons.explore_outlined),
                    validator: (v) {
                      if ((v ?? '').trim().isEmpty && _latitude.text.trim().isEmpty) return null;
                      final n = double.tryParse((v ?? '').trim());
                      if (n == null || n < -180 || n > 180) return 'خط طول غير صحيح';
                      return null;
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: fieldDecoration(
                    'محتويات الصندوق وملاحظات أخرى',
                    icon: Icons.inventory_2_outlined,
                    hint: 'مثال: صندوق وتر بروف، سويتش D-Link 8 Port، فيش وأفياش، محولات PoE'),
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
        ),
      ],
    );
  }
}
