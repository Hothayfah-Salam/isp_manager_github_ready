import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_details_screen.dart';

const _scheme = 'makari://device/';

/// Shows a QR label for a device. It carries only the record number, never
/// customer data, so a lost sticker reveals nothing by itself.
Future<void> showDeviceQr(BuildContext context, Device device) {
  final id = device.id;
  if (id == null) return Future.value();
  return showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
              title: const Text('ملصق QR للجهاز'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(data: '$_scheme$id', size: 220)),
                const SizedBox(height: 8),
                Text('رقم السجل: $id'),
                Text(device.ipAddress.isEmpty ? device.customerName : device.ipAddress,
                    textDirection: TextDirection.ltr),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))
              ]));
}

int? parseDeviceQr(String raw) {
  if (!raw.startsWith(_scheme)) return null;
  return int.tryParse(raw.substring(_scheme.length));
}

/// Opens a device by scanning its QR label (mobile) or typing its record number.
class ScanDeviceScreen extends StatefulWidget {
  const ScanDeviceScreen({super.key});
  @override
  State<ScanDeviceScreen> createState() => _ScanDeviceScreenState();
}

class _ScanDeviceScreenState extends State<ScanDeviceScreen> {
  bool _handled = false;
  final _manual = TextEditingController();

  bool get _canScan => Platform.isAndroid || Platform.isIOS;

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  Future<void> _open(int id) async {
    if (_handled) return;
    _handled = true;
    final device = await DbHelper.instance.getById(id);
    if (!mounted) return;
    if (device == null) {
      _handled = false;
      showSnack(context, 'لا يوجد جهاز بهذا الرقم.', error: true);
      return;
    }
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => DeviceDetailsScreen(device: device)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مسح ملصق جهاز')),
      body: Column(children: [
        if (_canScan)
          Expanded(
              child: MobileScanner(onDetect: (capture) {
            for (final code in capture.barcodes) {
              final id = parseDeviceQr(code.rawValue ?? '');
              if (id != null) {
                _open(id);
                return;
              }
            }
          }))
        else
          const Expanded(
              child: Center(
                  child: Text('المسح بالكاميرا متاح على الهاتف فقط.',
                      style: TextStyle(color: AppColors.muted)))),
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                  child: TextField(
                      controller: _manual,
                      keyboardType: TextInputType.number,
                      decoration: fieldDecoration('أو أدخل رقم السجل'))),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: () {
                    final id = int.tryParse(_manual.text.trim());
                    if (id != null) _open(id);
                  },
                  child: const Text('فتح')),
            ])),
      ]),
    );
  }
}


/// Scans any barcode / QR code and returns its text (used for MAC labels).
class ScanTextScreen extends StatefulWidget {
  const ScanTextScreen({super.key});
  @override
  State<ScanTextScreen> createState() => _ScanTextScreenState();
}

class _ScanTextScreenState extends State<ScanTextScreen> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مسح الباركود')),
      body: MobileScanner(onDetect: (capture) {
        if (_done) return;
        for (final code in capture.barcodes) {
          final raw = code.rawValue;
          if (raw != null && raw.isNotEmpty) {
            _done = true;
            Navigator.of(context).pop(raw);
            return;
          }
        }
      }),
    );
  }
}
