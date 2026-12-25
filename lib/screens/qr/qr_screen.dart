import 'dart:io';
import 'dart:typed_data';

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/db.dart';
import '../../models/entities.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../clients/client_details_screen.dart';
import '../devices/device_details_screen.dart';
import '../distribution/point_detail_screen.dart';

const String _prefix = 'MKS|';

String qrPayload(String entityType, String uuid) => '$_prefix$entityType|$uuid';

Future<void> openQrLabel(
  BuildContext context, {
  required int networkId,
  required String entityType,
  required int entityId,
  required String title,
  String subtitle = '',
}) async {
  final db = await MakariDb.instance.database;
  final table = switch (entityType) {
    'device' => 'devices',
    'client' => 'clients',
    'point' => 'points',
    _ => throw ArgumentError('نوع غير مدعوم'),
  };
  final rows = await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [entityId], limit: 1);
  if (rows.isEmpty || !context.mounted) return;
  final payload = qrPayload(entityType, rows.first['uuid'].toString());
  if (!context.mounted) return;
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => QrLabelScreen(payload: payload, title: title, subtitle: subtitle, entityType: entityType)));
}

class QrLabelScreen extends StatelessWidget {
  final String payload;
  final String title;
  final String subtitle;
  final String entityType;
  const QrLabelScreen({
    super.key,
    required this.payload,
    required this.title,
    required this.subtitle,
    required this.entityType,
  });

  String get _typeLabel => switch (entityType) {
        'device' => 'جهاز',
        'client' => 'عميل',
        'point' => 'نقطة',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ملصق QR')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: QrImageView(data: payload, size: 260, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            if (subtitle.isNotEmpty) Text(subtitle, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 4),
            Text('مكاري سوفت — $_typeLabel', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _share(context),
              icon: const Icon(Icons.share),
              label: const Text('مشاركة الملصق'),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _share(BuildContext context) async {
    try {
      final data = await _renderPng();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/qr_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(data);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: title));
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<Uint8List> _renderPng() async {
    final painter = QrPainter(data: payload, gapless: true, version: QrVersions.auto);
    final bytes = await painter.toImageData(800, format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }
}

class QrScannerScreen extends StatefulWidget {
  final int networkId;
  const QrScannerScreen({super.key, required this.networkId});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || !raw.startsWith(_prefix)) return;
    _handled = true;
    final parts = raw.substring(_prefix.length).split('|');
    if (parts.length != 2) {
      _handled = false;
      return;
    }
    final type = parts[0];
    final uuid = parts[1];
    final table = switch (type) {
      'device' => 'devices',
      'client' => 'clients',
      'point' => 'points',
      _ => null,
    };
    if (table == null) {
      _handled = false;
      return;
    }
    final db = await MakariDb.instance.database;
    final rows = await db.query(table,
        columns: ['id', 'networkId'], where: 'uuid = ?', whereArgs: [uuid], limit: 1);
    if (rows.isEmpty) {
      if (mounted) {
        showSnack(context, 'السجل الممسوح غير موجود في هذا التطبيق.', error: true);
        _handled = false;
      }
      return;
    }
    final networkId = asIntOr(rows.first['networkId'], widget.networkId);
    final id = asIntOr(rows.first['id'], 0);
    if (!mounted) return;
    final route = switch (type) {
      'device' => MaterialPageRoute(builder: (_) => DeviceDetailsScreen(deviceId: id)),
      'client' => MaterialPageRoute(builder: (_) => ClientDetailsScreen(clientId: id)),
      _ => MaterialPageRoute(builder: (_) => PointDetailScreen(pointId: id)),
    };
    await Navigator.of(context).pushReplacement(route);
    if (networkId != widget.networkId) {
      // The record screen reads its own network, so switching is implicit.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return Scaffold(
        appBar: AppBar(title: const Text('مسح QR')),
        body: const EmptyState(
          icon: Icons.no_photography_outlined,
          title: 'المسح متاح على الجوال فقط',
          subtitle: 'على الحاسوب ابحث عن السجل مباشرة.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('مسح QR'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            tooltip: 'الفلاش',
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(children: [
        MobileScanner(controller: _controller, onDetect: _onDetect),
        const Center(
          child: SizedBox(
            width: 250,
            height: 250,
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.cyan, width: 3), bottom: BorderSide(color: AppColors.cyan, width: 3))),
            ),
          ),
        ),
      ]),
    );
  }
}
