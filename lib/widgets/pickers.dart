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

/// Dropdown of points of the network, with an optional "no point" entry.
class PointPicker extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return FutureBuilder<List<PointRow>>(
      future: DistributionService.instance.points(networkId),
      builder: (context, snapshot) {
        final points = snapshot.data ?? const <PointRow>[];
        final ids = points.map((p) => p.point.id).toSet();
        final current = ids.contains(value) ? value : null;
        return DropdownButtonFormField<int?>(
          initialValue: current,
          isExpanded: true,
          decoration: fieldDecoration(label, icon: Icons.location_on_outlined),
          items: [
            if (allowNone)
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('بدون نقطة'),
              ),
            for (final p in points)
              DropdownMenuItem<int?>(
                value: p.point.id,
                child: Text(
                  '${p.point.name}${p.areaName.isEmpty ? '' : ' — ${p.areaPath}'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: onChanged,
          validator: (v) => !allowNone && v == null ? 'اختر النقطة.' : null,
        );
      },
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
