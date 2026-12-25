import 'package:material_ui/material_ui.dart';

import '../models/entities.dart';
import '../services/client_service.dart';
import '../services/distribution_service.dart';
import '../utils/app_utils.dart';
import 'common.dart';

/// Searchable client selection dialog.
Future<ClientSummary?> pickClient(BuildContext context,
    {required int networkId, int? selectedId}) {
  return showDialog<ClientSummary?>(
    context: context,
    builder: (context) => _ClientPickerDialog(networkId: networkId, selectedId: selectedId),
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
    return AlertDialog(
      title: const Text('اختيار العميل'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: fieldDecoration('ابحث بالاسم أو الهاتف', icon: Icons.search),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<ClientSummary>>(
                future: ClientService.instance.list(widget.networkId, search: _query),
                builder: (context, snapshot) {
                  final clients = snapshot.data;
                  if (clients == null) return const Loading();
                  if (clients.isEmpty) {
                    return const EmptyState(
                        icon: Icons.people_outline, title: 'لا يوجد عملاء',
                        subtitle: 'أضف العميل أولًا من شاشة العملاء.');
                  }
                  return ListView.builder(
                    itemCount: clients.length,
                    itemBuilder: (context, index) {
                      final c = clients[index];
                      return ListTile(
                        selected: c.client.id == widget.selectedId,
                        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                        title: Text(c.client.fullName),
                        subtitle: Text([
                          if (c.client.phone.isNotEmpty) c.client.phone,
                          if (c.areaName.isNotEmpty) c.areaName,
                          '${c.deviceCount} جهاز',
                        ].join(' • ')),
                        onTap: () => Navigator.pop(context, c),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
      ],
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
              const DropdownMenuItem<int?>(value: null, child: Text('بدون نقطة')),
            for (final p in points)
              DropdownMenuItem<int?>(
                value: p.point.id,
                child: Text('${p.point.name}${p.areaName.isEmpty ? '' : ' — ${p.areaPath}'}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
          validator: (v) => !allowNone && v == null ? 'اختر النقطة.' : null,
        );
      },
    );
  }
}

class AreaPicker extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return FutureBuilder<List<AreaRow>>(
      future: DistributionService.instance.areas(networkId),
      builder: (context, snapshot) {
        final areas = (snapshot.data ?? const <AreaRow>[])
            .where((a) => !mainOnly || a.area.areaType == AreaType.main)
            .toList();
        final ids = areas.map((a) => a.area.id).toSet();
        return DropdownButtonFormField<int?>(
          initialValue: ids.contains(value) ? value : null,
          isExpanded: true,
          decoration: fieldDecoration('المنطقة', icon: Icons.map_outlined),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('بدون منطقة')),
            for (final a in areas)
              DropdownMenuItem<int?>(
                value: a.area.id,
                child: Text(a.parentName.isEmpty ? a.area.name : '${a.parentName} / ${a.area.name}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        );
      },
    );
  }
}
