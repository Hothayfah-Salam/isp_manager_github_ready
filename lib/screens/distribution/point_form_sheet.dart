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
  late final _location = TextEditingController(text: widget.point?.location ?? '');
  late final _notes = TextEditingController(text: widget.point?.notes ?? '');
  late PlaceType _type = widget.point?.placeType ?? PlaceType.other;
  int? _areaId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _areaId = widget.point?.areaId;
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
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
        name: _name.text,
        placeType: _type,
        location: _location.text,
        notes: _notes.text,
      ));
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.point == null ? 'إضافة نقطة' : 'تعديل النقطة'),
      content: SizedBox(
        width: 420,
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
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                maxLines: 2,
                decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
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
