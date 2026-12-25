import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';

Future<int?> showAreaForm(BuildContext context, {required int networkId, Area? area}) {
  return showDialog<int>(
    context: context,
    builder: (context) => _AreaFormDialog(networkId: networkId, area: area),
  );
}

class _AreaFormDialog extends StatefulWidget {
  final int networkId;
  final Area? area;
  const _AreaFormDialog({required this.networkId, this.area});

  @override
  State<_AreaFormDialog> createState() => _AreaFormDialogState();
}

class _AreaFormDialogState extends State<_AreaFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.area?.name ?? '');
  late final _code = TextEditingController(text: widget.area?.code ?? '');
  late final _notes = TextEditingController(text: widget.area?.notes ?? '');
  late AreaType _type;
  int? _parentId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _type = widget.area?.areaType ?? AreaType.main;
    _parentId = widget.area?.parentId == 0 ? null : widget.area?.parentId;
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_type == AreaType.sub && _parentId == null) {
      showSnack(context, 'اختر المنطقة الرئيسية', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await DistributionService.instance.saveArea(Area(
        id: widget.area?.id,
        uuid: widget.area?.uuid ?? newUuid(),
        networkId: widget.networkId,
        name: _name.text,
        code: _code.text,
        parentId: _type == AreaType.main ? 0 : _parentId!,
        areaType: _type,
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
      title: Text(widget.area == null ? 'إضافة منطقة' : 'تعديل المنطقة'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: FutureBuilder<List<AreaRow>>(
            future: DistributionService.instance.areas(widget.networkId),
            builder: (context, snapshot) {
              final mains = (snapshot.data ?? const <AreaRow>[])
                  .where((a) => a.area.areaType == AreaType.main && a.area.id != widget.area?.id)
                  .toList();
              return Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: fieldDecoration('اسم المنطقة', icon: Icons.map_outlined),
                  validator: (v) => validateRequired(v, field: 'اسم المنطقة'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _code,
                  textDirection: TextDirection.ltr,
                  decoration: fieldDecoration('رمز المنطقة (اختياري)',
                      icon: Icons.tag,
                      hint: 'مثال: A-01'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<AreaType>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: AreaType.main, label: Text('رئيسية')),
                    ButtonSegment(value: AreaType.sub, label: Text('فرعية')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                if (_type == AreaType.sub) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: mains.any((a) => a.area.id == _parentId) ? _parentId : null,
                    isExpanded: true,
                    decoration: fieldDecoration('تابعة للمنطقة', icon: Icons.account_tree_outlined),
                    items: [
                      for (final a in mains)
                        DropdownMenuItem(
                            value: a.area.id,
                            child: Text(a.area.code.isEmpty
                                ? a.area.name
                                : '${a.area.name} (${a.area.code})')),
                    ],
                    onChanged: (v) => setState(() => _parentId = v),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
                ),
              ]);
            },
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
