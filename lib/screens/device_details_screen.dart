import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_form_screen.dart';

class DeviceDetailsScreen extends StatefulWidget {
  final Device device;
  const DeviceDetailsScreen({super.key, required this.device});

  @override
  State<DeviceDetailsScreen> createState() => _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends State<DeviceDetailsScreen> {
  late Device _device;

  @override
  void initState() {
    super.initState();
    _device = widget.device;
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
  }

  Future<void> _copy(String label, String value) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    showSnack(context, 'تم نسخ $label');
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
        content: Text('هل تريد حذف "${_device.modemId}" نهائياً؟'),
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
      appBar: AppBar(title: Text(device.modemId)),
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
                      label: 'رقم / معرّف المودم',
                      value: device.modemId,
                      ltr: true,
                      onCopy: () => _copy('معرّف المودم', device.modemId),
                    ),
                    _InfoTile(
                      icon: Icons.account_tree,
                      label: 'رقم VLAN',
                      value: device.vlanId,
                      ltr: true,
                      onCopy: () => _copy('VLAN', device.vlanId),
                    ),
                    _InfoTile(
                        icon: Icons.person,
                        label: 'اسم العميل',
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
                    _InfoTile(
                        icon: Icons.category,
                        label: 'نوع / موديل الجهاز',
                        value: device.model),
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
  final VoidCallback? onCopy;

  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.ltr = false,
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
                  value.isEmpty ? '-' : value,
                  textDirection: ltr ? TextDirection.ltr : null,
                  textAlign: TextAlign.start,
                  style: const TextStyle(fontSize: 15),
                ),
              ],
            ),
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
