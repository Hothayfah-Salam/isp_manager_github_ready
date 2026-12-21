import 'package:flutter/material.dart';

import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';

class _TopoChild {
  final String label;
  final Color color;
  const _TopoChild(this.label, this.color);
}

class _TopoSwitch {
  final String title;
  final String subtitle;
  final double ratio;
  final List<_TopoChild> children;
  const _TopoSwitch(this.title, this.subtitle, this.ratio, this.children);
}

/// Diagram of one distribution point: point -> switches -> assigned ports and
/// linked broadcast devices. Pan and zoom with the usual gestures.
class PointTopologyScreen extends StatefulWidget {
  final Map<String, Object?> point;
  final int networkId;
  const PointTopologyScreen(
      {super.key, required this.point, required this.networkId});
  @override
  State<PointTopologyScreen> createState() => _PointTopologyScreenState();
}

class _PointTopologyScreenState extends State<PointTopologyScreen> {
  List<_TopoSwitch>? _switches;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = DistributionService.instance;
    final pointId = widget.point['id'] as int;
    final switches = await service.getSwitches(pointId);
    final devices = await service.getNetworkDevices(widget.networkId);
    final result = <_TopoSwitch>[];
    for (final sw in switches) {
      final ports = (sw['ports'] as List?)?.cast<Map<String, Object?>>() ?? [];
      final assignable = ports.where((p) => (p['isUplink'] as num? ?? 0) == 0);
      final children = <_TopoChild>[];
      var used = 0;
      for (final port in assignable) {
        final customer = '${port['customerName'] ?? ''}';
        final deviceId = port['deviceId'] as int?;
        final device = devices.where((d) => d.id == deviceId).firstOrNull;
        final label = customer.isNotEmpty
            ? customer
            : (device?.customerName ?? '${port['modemReference'] ?? ''}');
        if (label.isNotEmpty || deviceId != null) {
          used++;
          children.add(_TopoChild(
              'منفذ ${port['portNumber']}: $label', AppColors.green));
        }
      }
      final links = await service.getBroadcastLinks(sw['id'] as int);
      for (final link in links) {
        final d = devices.where((x) => x.id == link['deviceId']).firstOrNull;
        children.add(_TopoChild(
            'بث: ${d?.customerName ?? 'جهاز محذوف'} ${d?.ipAddress ?? ''}',
            AppColors.cyan));
      }
      final total = assignable.length;
      result.add(_TopoSwitch(
          '${sw['name']}',
          'مستخدم $used من $total',
          total == 0 ? 1 : used / total,
          children));
    }
    if (mounted) setState(() => _switches = result);
  }

  @override
  Widget build(BuildContext context) {
    final switches = _switches;
    return Scaffold(
      appBar: AppBar(title: Text('مخطط ${widget.point['name']}')),
      body: switches == null
          ? const Center(child: CircularProgressIndicator())
          : switches.isEmpty
              ? const Center(
                  child: Text('أضف سويتشًا للنقطة ليظهر المخطط.',
                      style: TextStyle(color: AppColors.muted)))
              : LayoutBuilder(builder: (context, box) {
                  final painter = _TopologyPainter(
                      '${widget.point['name']}', switches);
                  return InteractiveViewer(
                    constrained: false,
                    minScale: 0.4,
                    maxScale: 2.5,
                    boundaryMargin: const EdgeInsets.all(120),
                    child: CustomPaint(
                        size: painter.size(box.maxWidth), painter: painter),
                  );
                }),
    );
  }
}

class _TopologyPainter extends CustomPainter {
  final String pointName;
  final List<_TopoSwitch> switches;
  _TopologyPainter(this.pointName, this.switches);

  static const colWidth = 230.0;
  static const gap = 20.0;
  static const rowHeight = 34.0;
  static const top = 110.0;

  Size size(double minWidth) {
    final width = switches.length * (colWidth + gap) + gap;
    final maxChildren = switches
        .map((s) => s.children.length)
        .fold<int>(0, (a, b) => a > b ? a : b);
    return Size(width < minWidth ? minWidth : width,
        top + 90 + maxChildren * (rowHeight + 8) + 40);
  }

  void _text(Canvas canvas, String text, Offset center, double maxWidth,
      {Color color = Colors.white, double fontSize = 13, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _box(Canvas canvas, Rect rect, Color color, {bool fill = true}) {
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    if (fill) {
      canvas.drawRRect(rr, Paint()..color = color.withValues(alpha: 0.18));
    }
    canvas.drawRRect(
        rr,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.border
      ..strokeWidth = 2;
    final rootRect =
        Rect.fromCenter(center: Offset(size.width / 2, 40), width: 260, height: 48);
    _box(canvas, rootRect, AppColors.orange);
    _text(canvas, pointName, rootRect.center, 240, bold: true);
    final total = switches.length * (colWidth + gap) - gap;
    var x = (size.width - total) / 2;
    for (final sw in switches) {
      final cx = x + colWidth / 2;
      final swRect = Rect.fromLTWH(x, top - 20, colWidth, 60);
      canvas.drawLine(rootRect.bottomCenter, Offset(cx, swRect.top), line);
      _box(canvas, swRect, AppColors.blue);
      _text(canvas, sw.title, swRect.center - const Offset(0, 12), colWidth - 16,
          bold: true);
      _text(canvas, sw.subtitle, swRect.center + const Offset(0, 8),
          colWidth - 16,
          color: AppColors.muted, fontSize: 12);
      final bar = Rect.fromLTWH(x + 12, swRect.bottom - 8, colWidth - 24, 4);
      canvas.drawRect(bar, Paint()..color = AppColors.border);
      final fillColor = sw.ratio >= 0.9
          ? AppColors.red
          : sw.ratio >= 0.7
              ? AppColors.orange
              : AppColors.green;
      canvas.drawRect(
          Rect.fromLTWH(bar.left, bar.top, bar.width * sw.ratio.clamp(0, 1), 4),
          Paint()..color = fillColor);
      var y = swRect.bottom + 28;
      for (final child in sw.children) {
        final r = Rect.fromLTWH(x + 14, y, colWidth - 28, rowHeight);
        canvas.drawLine(Offset(cx, y - 8), Offset(cx, y), line);
        _box(canvas, r, child.color);
        _text(canvas, child.label, r.center, r.width - 12, fontSize: 12);
        y += rowHeight + 8;
      }
      x += colWidth + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _TopologyPainter old) => true;
}
