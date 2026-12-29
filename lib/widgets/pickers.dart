import 'package:material_ui/material_ui.dart';

import '../models/entities.dart';
import '../services/client_service.dart';
import '../services/distribution_service.dart';
import '../utils/app_utils.dart';
import 'common.dart';

/// Searchable client selection dialog.
Future<ClientSummary?> pickClient(
  BuildContext context, {
  required int networkId,
  int? selectedId,
}) {
  return showModalBottomSheet<ClientSummary?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) =>
        _ClientPickerDialog(networkId: networkId, selectedId: selectedId),
  );
}

class _ClientPickerDialog extends StatefulWidget {
  final int networkId;
  final int? selectedId;
  const _ClientPickerDialog({required this.networkId, this.selectedId});

  @override
  State<_ClientPickerDialog> createState() => _ClientPickerDialogState();
}

class _ClientPickerDialogState extends State<_ClientPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'اختيار العميل',
                      style: TextStyle(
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                autofocus: true,
                decoration: fieldDecoration(
                  'ابحث بالاسم أو الهاتف',
                  icon: Icons.search,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Flexible(
              child: FutureBuilder<List<ClientSummary>>(
                future: ClientService.instance.list(
                  widget.networkId,
                  search: _query,
                ),
                builder: (context, snapshot) {
                  final clients = snapshot.data;
                  if (clients == null) return const Loading();
                  if (clients.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(20),
                      child: EmptyState(
                        icon: Icons.people_outline,
                        title: 'لا يوجد عملاء',
                        subtitle: 'أضف العميل أولًا من شاشة العملاء.',
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: clients.length,
                    itemBuilder: (context, index) {
                      final c = clients[index];
                      return ListTile(
                        selected: c.client.id == widget.selectedId,
                        leading: const CircleAvatar(
                          child: Icon(Icons.person_outline),
                        ),
                        title: Text(
                          c.client.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (c.client.phone.isNotEmpty) c.client.phone,
                            if (c.areaName.isNotEmpty) c.areaName,
                            '${c.deviceCount} جهاز',
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(context, c),
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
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
          ],
        ),
      ),
    );
  }
}

/// Searchable point selection: tapping the field opens a sheet where the
/// point can be found by name, point number/code, area, owner or location.
/// The public API (networkId/value/onChanged/allowNone/label) is unchanged
/// so existing forms keep working.
class PointPicker extends StatefulWidget {
  final int networkId;
  final int? value;
  final ValueChanged<int?> onChanged;
  final bool allowNone;
  final String label;
  const PointPicker({
    super.key,
    required this.networkId,
    required this.value,
    required this.onChanged,
    this.allowNone = true,
    this.label = 'النقطة',
  });

  @override
  State<PointPicker> createState() => _PointPickerState();
}

class _PointPickerState extends State<PointPicker> {
  List<PointRow>? _points;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PointPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.networkId != widget.networkId) _load();
  }

  Future<void> _load() async {
    try {
      final points = await DistributionService.instance.points(
        widget.networkId,
      );
      if (mounted) {
        setState(() {
          _points = points;
          _error = '';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    }
  }

  PointRow? get _selected {
    final points = _points;
    if (points == null || widget.value == null) return null;
    for (final p in points) {
      if (p.point.id == widget.value) return p;
    }
    return null;
  }

  String _pointTitle(PointRow row) {
    final code = row.point.pointNumber.trim();
    return code.isEmpty ? row.point.name : '${row.point.name} ($code)';
  }

  Future<void> _open() async {
    final points = _points;
    if (points == null) return;
    final picked = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _PointPickerSheet(
        points: points,
        selectedId: widget.value,
        allowNone: widget.allowNone,
        titleFor: _pointTitle,
      ),
    );
    // A null result means the sheet was dismissed; the "no point" choice is
    // reported through the sheet's sentinel below.
    if (picked == _noPointSentinel) {
      widget.onChanged(null);
    } else if (picked != null) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final valueText = _error.isNotEmpty
        ? _error
        : _points == null
        ? 'جارٍ تحميل النقاط…'
        : selected != null
        ? _pointTitle(selected)
        : widget.allowNone
        ? 'بدون نقطة'
        : 'اختر النقطة';
    final subtitle = selected == null
        ? null
        : [
            if (selected.areaName.isNotEmpty) selected.areaPath,
            if (selected.point.location.isNotEmpty) selected.point.location,
            '${selected.deviceCount} جهاز • ${selected.assetCount} أصل',
          ].join(' • ');
    return FormField<int?>(
      initialValue: widget.value,
      validator: (v) => !widget.allowNone && (v == null || _selected == null)
          ? 'اختر النقطة.'
          : null,
      builder: (state) => InkWell(
        onTap: _points == null || _error.isNotEmpty ? null : _open,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: fieldDecoration(
            widget.label,
            icon: Icons.location_on_outlined,
            suffix: const Icon(Icons.search, size: 20),
          ).copyWith(errorText: state.errorText, filled: true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                valueText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected == null ? AppColors.muted : null,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Returned by the point sheet when the user explicitly picks «بدون نقطة»
/// (distinct from dismissing the sheet, which returns null).
const int _noPointSentinel = -1;

class _PointPickerSheet extends StatefulWidget {
  final List<PointRow> points;
  final int? selectedId;
  final bool allowNone;
  final String Function(PointRow) titleFor;
  const _PointPickerSheet({
    required this.points,
    required this.selectedId,
    required this.allowNone,
    required this.titleFor,
  });

  @override
  State<_PointPickerSheet> createState() => _PointPickerSheetState();
}

class _PointPickerSheetState extends State<_PointPickerSheet> {
  String _query = '';

  List<PointRow> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.points;
    return widget.points.where((row) {
      final p = row.point;
      final haystack =
          '${p.name} ${p.pointNumber} ${row.areaPath} ${p.location} '
                  '${p.ownerName} ${p.ownerPhone} ${p.placeTypeText}'
              .toLowerCase();
      return haystack.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final rows = _filtered;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'اختيار النقطة',
                      style: TextStyle(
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                autofocus: true,
                decoration: fieldDecoration(
                  'ابحث باسم النقطة أو رمزها',
                  icon: Icons.search,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (widget.allowNone)
              ListTile(
                leading: const Icon(Icons.location_off_outlined),
                title: const Text('بدون نقطة'),
                selected: widget.selectedId == null,
                onTap: () => Navigator.pop(context, _noPointSentinel),
              ),
            Flexible(
              child: rows.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: EmptyState(
                        icon: Icons.location_on_outlined,
                        title: 'لا توجد نقاط مطابقة',
                        subtitle: 'جرّب اسم نقطة آخر أو رمزها.',
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final p = row.point;
                        return ListTile(
                          selected: p.id == widget.selectedId,
                          leading: const CircleAvatar(
                            child: Icon(Icons.location_on_outlined),
                          ),
                          title: Text(
                            widget.titleFor(row),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              if (row.areaName.isNotEmpty) row.areaPath,
                              if (p.location.isNotEmpty) p.location,
                              '${row.deviceCount} جهاز • ${row.assetCount} أصل',
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.pop(context, p.id),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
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
          ],
        ),
      ),
    );
  }
}

/// Cascading area selector: the main area is picked first, and the sub-area
/// dropdown only appears after a main area is chosen, listing just that
/// main area's subs. The reported value is the sub-area when one is picked,
/// otherwise the main area (null = no area).
class AreaPicker extends StatefulWidget {
  final int networkId;
  final int? value;
  final ValueChanged<int?> onChanged;
  final bool mainOnly;
  const AreaPicker({
    super.key,
    required this.networkId,
    required this.value,
    required this.onChanged,
    this.mainOnly = false,
  });

  @override
  State<AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<AreaPicker> {
  int? _mainId;
  int? _subId;
  bool _loaded = false;

  void _derive(List<AreaRow> rows) {
    int? main;
    int? sub;
    for (final row in rows) {
      if (row.area.id == widget.value) {
        if (row.area.areaType == AreaType.main || row.area.parentId == 0) {
          main = row.area.id;
        } else {
          main = row.area.parentId;
          sub = row.area.id;
        }
        break;
      }
    }
    _mainId = main;
    _subId = sub;
  }

  void _emit() => widget.onChanged(_subId ?? _mainId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AreaRow>>(
      future: DistributionService.instance.areas(widget.networkId),
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <AreaRow>[];
        if (!_loaded && snapshot.hasData) {
          _loaded = true;
          _derive(rows);
        }
        final mains = rows
            .where(
              (a) => a.area.areaType == AreaType.main || a.area.parentId == 0,
            )
            .toList();
        final subs = _mainId == null || widget.mainOnly
            ? const <AreaRow>[]
            : rows.where((a) => a.area.parentId == _mainId).toList();
        final mainIds = mains.map((a) => a.area.id).toSet();
        final subIds = subs.map((a) => a.area.id).toSet();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int?>(
              key: ValueKey('area-main-${widget.networkId}-$_mainId'),
              initialValue: mainIds.contains(_mainId) ? _mainId : null,
              isExpanded: true,
              decoration: fieldDecoration(
                'المنطقة الرئيسية',
                icon: Icons.map_outlined,
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('بدون منطقة'),
                ),
                for (final a in mains)
                  DropdownMenuItem<int?>(
                    value: a.area.id,
                    child: Text(
                      a.area.code.isEmpty
                          ? a.area.name
                          : '${a.area.name} (${a.area.code})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) {
                setState(() {
                  _mainId = v;
                  _subId = null;
                });
                _emit();
              },
            ),
            if (_mainId != null && subs.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int?>(
                key: ValueKey('area-sub-$_mainId-$_subId'),
                initialValue: subIds.contains(_subId) ? _subId : null,
                isExpanded: true,
                decoration: fieldDecoration(
                  'المنطقة الفرعية',
                  icon: Icons.subdirectory_arrow_left,
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('كل المناطق الفرعية'),
                  ),
                  for (final a in subs)
                    DropdownMenuItem<int?>(
                      value: a.area.id,
                      child: Text(
                        a.area.code.isEmpty
                            ? a.area.name
                            : '${a.area.name} (${a.area.code})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _subId = v);
                  _emit();
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
