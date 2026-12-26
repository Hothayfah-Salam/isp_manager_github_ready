import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';

/// Shows the add/edit area form as a keyboard-aware bottom sheet.
///
/// A bottom sheet (instead of a centered AlertDialog) is used on purpose:
/// with the soft keyboard open, a dialog is squeezed into the small space
/// above the keyboard, clipping its actions and overlapping the segmented
/// control with the cancel button. The sheet instead:
///  * grows with `viewInsets` (keyboard height) so every field stays
///    reachable and scrollable while typing,
///  * keeps the title and the Save/Cancel actions pinned and always
///    visible above the keyboard,
///  * lets the form body scroll when the screen is short or the font
///    scale is large.
Future<int?> showAreaForm(
  BuildContext context, {
  required int networkId,
  Area? area,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _AreaFormSheet(networkId: networkId, area: area),
  );
}

class _AreaFormSheet extends StatefulWidget {
  final int networkId;
  final Area? area;
  const _AreaFormSheet({required this.networkId, this.area});

  @override
  State<_AreaFormSheet> createState() => _AreaFormSheetState();
}

class _AreaFormSheetState extends State<_AreaFormSheet> {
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
      final id = await DistributionService.instance.saveArea(
        Area(
          id: widget.area?.id,
          uuid: widget.area?.uuid ?? newUuid(),
          networkId: widget.networkId,
          name: _name.text,
          code: _code.text,
          parentId: _type == AreaType.main ? 0 : _parentId!,
          areaType: _type,
          notes: _notes.text,
        ),
      );
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Lift the sheet above the soft keyboard: viewInsets.bottom is the
    // keyboard height, so the pinned action bar never hides behind it.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---- pinned title ----
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.area == null ? 'إضافة منطقة' : 'تعديل المنطقة',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // ---- scrollable form body ----
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Form(
                  key: _formKey,
                  child: FutureBuilder<List<AreaRow>>(
                    future: DistributionService.instance.areas(
                      widget.networkId,
                    ),
                    builder: (context, snapshot) {
                      final mains = (snapshot.data ?? const <AreaRow>[])
                          .where(
                            (a) =>
                                a.area.areaType == AreaType.main &&
                                a.area.id != widget.area?.id,
                          )
                          .toList();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _name,
                            autofocus: true,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'اسم المنطقة',
                              icon: Icons.map_outlined,
                            ),
                            validator: (v) =>
                                validateRequired(v, field: 'اسم المنطقة'),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _code,
                            textDirection: TextDirection.ltr,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'رمز المنطقة (اختياري)',
                              icon: Icons.tag,
                              hint: 'مثال: A-01',
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              'نوع المنطقة',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Full-width segmented control: both segments get
                          // an equal share of the width, so the labels can
                          // never overlap the action buttons below.
                          SegmentedButton<AreaType>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              minimumSize: WidgetStatePropertyAll(Size(0, 48)),
                              textStyle: WidgetStatePropertyAll(
                                TextStyle(fontSize: 15),
                              ),
                            ),
                            segments: const [
                              ButtonSegment(
                                value: AreaType.main,
                                label: Text('رئيسية'),
                              ),
                              ButtonSegment(
                                value: AreaType.sub,
                                label: Text('فرعية'),
                              ),
                            ],
                            selected: {_type},
                            onSelectionChanged: (s) {
                              setState(() {
                                _type = s.first;
                                if (_type == AreaType.main) _parentId = null;
                              });
                            },
                          ),
                          if (_type == AreaType.sub) ...[
                            const SizedBox(height: 12),
                            DropdownButtonFormField<int>(
                              initialValue:
                                  mains.any((a) => a.area.id == _parentId)
                                  ? _parentId
                                  : null,
                              isExpanded: true,
                              decoration: fieldDecoration(
                                'تابعة للمنطقة',
                                icon: Icons.account_tree_outlined,
                              ),
                              items: [
                                for (final a in mains)
                                  DropdownMenuItem(
                                    value: a.area.id,
                                    child: Text(
                                      a.area.code.isEmpty
                                          ? a.area.name
                                          : '${a.area.name} (${a.area.code})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _parentId = v),
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _notes,
                            maxLines: 2,
                            textInputAction: TextInputAction.done,
                            decoration: fieldDecoration(
                              'ملاحظات',
                              icon: Icons.notes,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            // ---- pinned actions (always visible above the keyboard) ----
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
                    ),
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
