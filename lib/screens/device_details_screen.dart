import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_form_screen.dart';
import 'device_photos_section.dart';
import 'device_qr.dart';

class DeviceDetailsScreen extends StatefulWidget {
  final Device device;
  const DeviceDetailsScreen({super.key, required this.device});

  @override
  State<DeviceDetailsScreen> createState() => _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends State<DeviceDetailsScreen> {
  late Device _device;
  bool _showPassword = false;
  String _areaPath = '';
  String _pointLabel = '';

  @override
  void initState() {
    super.initState();
    _device = widget.device;
    _loadPlacement();
  }

  /// Which area and distribution point this device belongs to.
  Future<void> _loadPlacement() async {
    final pointId = _device.pointId;
    if (pointId == null) {
      if (mounted) setState(() => _areaPath = _pointLabel = '');
      return;
    }
    final service = DistributionService.instance;
    final point = await service.getPoint(pointId, _device.networkId);
    final areas = await service.getAreas(_device.networkId);
    final area = areas.where((a) => a['id'] == point?['areaId']).firstOrNull;
    final parent = areas.where((a) => a['id'] == area?['parentId']).firstOrNull;
    if (!mounted) return;
    setState(() {
      _pointLabel = point == null
          ? ''
          : '${point['pointNumber'] == '' ? '' : '${point['pointNumber']} — '}${point['name']}';
      _areaPath = area == null
          ? ''
          : parent == null
              ? '${area['name']}'
              : '${parent['name']} / ${area['name']}';
    });
  }

  Future<void> _reload() async {
    final id = _device.id;
    if (id == null) return;
    final device = await DbHelper.instance.getById(id);
    if (!mounted) return;
    if (device == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _device = device);
    await _loadPlacement();
  }

  Future<void> _copy(String label, String value) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (label == 'كلمة المرور') {
      // Do not leave a device password on the clipboard.
      Timer(const Duration(seconds: 30), () async {
        final current = await Clipboard.getData(Clipboard.kTextPlain);
        if (current?.text == value) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
      });
    }
    if (!mounted) return;
    showSnack(context,
        label == 'كلمة المرور' ? 'تم نسخ $label (تُمسح بعد 30 ثانية)' : 'تم نسخ $label');
  }

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => DeviceFormScreen(device: _device)),
    );
    if (changed == true) await _reload();
  }

  Future<void> _delete() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الجهاز'),
        content: Text('هل تريد حذف "${_device.ipAddress}" نهائياً؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (accepted != true || _device.id == null) return;
    await DbHelper.instance.delete(_device.id!);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    final color = statusColor(device.status);
    return Scaffold(
      appBar: AppBar(
        title: Text(
            device.deviceName.isEmpty
                ? (device.ipAddress.isEmpty ? device.customerName : device.ipAddress)
                : device.deviceName),
        actions: [
          IconButton(
              tooltip: 'ملصق QR',
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => showDeviceQr(context, device)),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Centered(
          maxWidth: 800,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                borderColor: color.withValues(alpha: 0.6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: StatusBadge(
                        text: statusText(device.status),
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(statusDescription(device.status),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.muted)),
                    ),
                    const Divider(height: 28),
                    _InfoTile(
                      icon: Icons.router,
                      label: 'عنوان IP الجهاز',
                      value: device.ipAddress,
                      ltr: true,
                      onCopy: device.ipAddress.isEmpty
                          ? null
                          : () => _copy('عنوان IP', device.ipAddress),
                    ),
                    _InfoTile(
                      icon: Icons.devices,
                      label: 'عنوان MAC',
                      value: device.macAddress,
                      ltr: true,
                      onCopy: device.macAddress.isEmpty
                          ? null
                          : () => _copy('عنوان MAC', device.macAddress),
                    ),
                    _InfoTile(
                      icon: Icons.wifi_tethering,
                      label: 'نوع البث',
                      value: device.broadcastType.label,
                    ),
                    _InfoTile(
                      icon: Icons.account_tree,
                      label: 'رقم VLAN',
                      value: device.vlanId,
                      ltr: true,
                      onCopy: () => _copy('VLAN', device.vlanId),
                    ),
                    _InfoTile(
                        icon: Icons.label_outline,
                        label: 'اسم الجهاز',
                        value: device.deviceName),
                    _InfoTile(
                        icon: Icons.category_outlined,
                        label: 'نوع الجهاز',
                        value: device.deviceType),
                    _InfoTile(
                        icon: Icons.person,
                        label: 'العميل المرتبط',
                        value: device.customerName),
                    _InfoTile(
                      icon: Icons.phone,
                      label: 'رقم الهاتف',
                      value: device.phone,
                      ltr: true,
                      onCopy: () => _copy('الهاتف', device.phone),
                    ),
                    _InfoTile(
                        icon: Icons.location_on,
                        label: 'موقع / قطاع التركيب',
                        value: device.location),
                    if (_pointLabel.isNotEmpty)
                      _InfoTile(
                          icon: Icons.hub_outlined,
                          label: 'نقطة البث التابع لها',
                          value: _pointLabel),
                    if (_areaPath.isNotEmpty)
                      _InfoTile(
                          icon: Icons.map_outlined,
                          label: 'المنطقة (رئيسية / فرعية)',
                          value: _areaPath),
                    _InfoTile(
                        icon: Icons.category,
                        label: 'نوع / موديل الجهاز',
                        value: device.model),
                    _InfoTile(
                      icon: Icons.lock_outline,
                      label: 'كلمة مرور الجهاز',
                      value: device.password.isEmpty
                          ? 'غير مسجلة'
                          : device.password,
                      ltr: true,
                      obscured: device.password.isNotEmpty && !_showPassword,
                      onToggleVisibility: device.password.isEmpty
                          ? null
                          : () => setState(
                                () => _showPassword = !_showPassword,
                              ),
                      onCopy: _showPassword && device.password.isNotEmpty
                          ? () => _copy('كلمة المرور', device.password)
                          : null,
                    ),
                    _InfoTile(
                        icon: Icons.event,
                        label: 'تاريخ التسجيل',
                        value: device.installDate),
                    if (device.notes.isNotEmpty)
                      _InfoTile(
                          icon: Icons.notes,
                          label: 'ملاحظات',
                          value: device.notes),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DevicePhotosSection(device: device),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit),
                      label: const Text('تعديل'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red,
                        side: const BorderSide(color: AppColors.red),
                      ),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete),
                      label: const Text('حذف'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool ltr;
  final bool obscured;
  final VoidCallback? onToggleVisibility;
  final VoidCallback? onCopy;

  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.ltr = false,
    this.obscured = false,
    this.onToggleVisibility,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.cyan),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 2),
                Text(
                  obscured ? '••••••••' : (value.isEmpty ? '-' : value),
                  textDirection: ltr ? TextDirection.ltr : null,
                  textAlign: TextAlign.start,
                  style: const TextStyle(fontSize: 15),
                ),
              ],
            ),
          ),
          if (onToggleVisibility != null)
            IconButton(
              tooltip: obscured ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
              icon: Icon(
                obscured ? Icons.visibility : Icons.visibility_off,
                size: 20,
              ),
              onPressed: onToggleVisibility,
            ),
          if (onCopy != null)
            IconButton(
              tooltip: 'نسخ',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}
