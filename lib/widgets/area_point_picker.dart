import 'package:flutter/material.dart';

import '../services/distribution_service.dart';
import '../utils/app_theme.dart';

/// Cascading selector: main area -> sub-area -> distribution point.
/// Reports the most specific area chosen and, when [showPoint] is set, the
/// point. Reloads when [networkId] changes.
class AreaPointPicker extends StatefulWidget {
  final int networkId;
  final int? areaId;
  final int? pointId;
  final bool showPoint;
  final bool pointRequired;
  final void Function(int? areaId, int? pointId) onChanged;

  const AreaPointPicker({
    super.key,
    required this.networkId,
    required this.onChanged,
    this.areaId,
    this.pointId,
    this.showPoint = true,
    this.pointRequired = false,
  });

  @override
  State<AreaPointPicker> createState() => _AreaPointPickerState();
}

class _AreaPointPickerState extends State<AreaPointPicker> {
  List<Map<String, Object?>> _areas = [];
  List<Map<String, Object?>> _points = [];
  int? _main;
  int? _sub;
  int? _point;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _point = widget.pointId;
    _load(initialArea: widget.areaId);
  }

  @override
  void didUpdateWidget(covariant AreaPointPicker old) {
    super.didUpdateWidget(old);
    if (old.networkId != widget.networkId) {
      _main = _sub = _point = null;
      _load();
    }
  }

  Future<void> _load({int? initialArea}) async {
    final service = DistributionService.instance;
    final areas = await service.getAreas(widget.networkId);
    final points = await service.getPoints(widget.networkId);
    if (!mounted) return;
    int? areaId = initialArea;
    if (_point != null) {
      final p = points.where((x) => x['id'] == _point).firstOrNull;
      if (p == null) {
        _point = null;
      } else {
        areaId ??= p['areaId'] as int?;
      }
    }
    int? main;
    int? sub;
    final area = areas.where((a) => a['id'] == areaId).firstOrNull;
    if (area != null) {
      if (area['parentId'] == null) {
        main = area['id'] as int;
      } else {
        main = area['parentId'] as int;
        sub = area['id'] as int;
      }
    }
    setState(() {
      _areas = areas;
      _points = points;
      _main = main;
      _sub = sub;
      _loaded = true;
    });
  }

  List<Map<String, Object?>> get _mains =>
      _areas.where((a) => a['parentId'] == null).toList();

  List<Map<String, Object?>> get _subs =>
      _areas.where((a) => a['parentId'] == _main && _main != null).toList();

  List<Map<String, Object?>> get _visiblePoints {
    if (_sub != null) return _points.where((p) => p['areaId'] == _sub).toList();
    if (_main != null) {
      final ids = {_main, ..._subs.map((s) => s['id'])};
      return _points.where((p) => ids.contains(p['areaId'])).toList();
    }
    return _points;
  }

  void _emit() => widget.onChanged(_sub ?? _main, _point);

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Padding(
          padding: EdgeInsets.all(12),
          child: LinearProgressIndicator(minHeight: 2));
    }
    final visible = _visiblePoints;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<int?>(
          key: ValueKey('main-${widget.networkId}-$_main'),
          initialValue: _main,
          isExpanded: true,
          decoration: fieldDecoration('المنطقة الرئيسية', icon: Icons.map_outlined),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('غير محددة')),
            for (final a in _mains)
              DropdownMenuItem<int?>(value: a['id'] as int, child: Text('${a['name']}'))
          ],
          onChanged: (v) {
            setState(() {
              _main = v;
              _sub = null;
              if (_point != null && !_visiblePoints.any((p) => p['id'] == _point)) {
                _point = null;
              }
            });
            _emit();
          }),
      if (_main != null && _subs.isNotEmpty) ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<int?>(
            key: ValueKey('sub-$_main-$_sub'),
            initialValue: _sub,
            isExpanded: true,
            decoration: fieldDecoration('المنطقة الفرعية', icon: Icons.subdirectory_arrow_left),
            items: [
              const DropdownMenuItem<int?>(
                  value: null, child: Text('كل المناطق الفرعية')),
              for (final a in _subs)
                DropdownMenuItem<int?>(
                    value: a['id'] as int, child: Text('${a['name']}'))
            ],
            onChanged: (v) {
              setState(() {
                _sub = v;
                if (_point != null &&
                    !_visiblePoints.any((p) => p['id'] == _point)) {
                  _point = null;
                }
              });
              _emit();
            }),
      ],
      if (widget.showPoint) ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<int?>(
            key: ValueKey('point-$_main-$_sub-$_point'),
            initialValue: visible.any((p) => p['id'] == _point) ? _point : null,
            isExpanded: true,
            decoration: fieldDecoration(
                widget.pointRequired ? 'نقطة البث *' : 'نقطة البث',
                icon: Icons.hub_outlined),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('بدون نقطة')),
              for (final p in visible)
                DropdownMenuItem<int?>(
                    value: p['id'] as int,
                    child: Text(
                        '${p['pointNumber'] == '' ? '' : '${p['pointNumber']} — '}${p['name']}',
                        overflow: TextOverflow.ellipsis))
            ],
            validator: (v) =>
                widget.pointRequired && v == null ? 'اختر نقطة البث' : null,
            onChanged: (v) {
              setState(() => _point = v);
              _emit();
            }),
      ],
    ]);
  }
}
