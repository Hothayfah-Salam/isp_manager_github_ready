import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../services/settings_service.dart';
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
  int _idleDays = 7;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _device = widget.device;
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final s = await SettingsService.load();
    if (!mounted) return;
    setState(() => _idleDays = s.idleDays);
  }

  Future<void> _reload() async {
    final d = await DbHelper.instance.getById(_device.id!);
    if (!mounted) return;
    if (d == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _device = d);
  }

  Future<void> _copy(String label, String value) async {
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الجهاز'),
        content: Text('هل تريد حذف "${_device.ssid}" نهائياً؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await DbHelper.instance.delete(_device.id!);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final d = _device;
    final color = statusColor(d, _idleDays);
    final last = d.lastActive;

    final infoCard = AppCard(
      child: Column(
        children: [
          _InfoTile(
            icon: Icons.lan,
            label: 'عنوان IP',
            value: d.ipAddress,
            ltr: true,
            onCopy: () => _copy('عنوان IP', d.ipAddress),
          ),
          _InfoTile(
            icon: Icons.person,
            label: 'اسم المستخدم',
            value: d.username,
            ltr: true,
            onCopy: () => _copy('اسم المستخدم', d.username),
          ),
          _InfoTile(
            icon: Icons.lock,
            label: 'كلمة المرور',
            value: _showPassword ? d.password : '••••••••',
            ltr: true,
            trailing: IconButton(
              tooltip: _showPassword ? 'إخفاء' : 'إظهار',
              icon:
                  Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
          _InfoTile(
              icon: Icons.account_tree,
              label: 'VLAN',
              value: d.vlanId,
              ltr: true),
          _InfoTile(
              icon: Icons.phone,
              label: 'هاتف العميل',
              value: d.clientPhone,
              ltr: true),
          _InfoTile(
              icon: Icons.location_on, label: 'الموقع', value: d.location),
          _InfoTile(
              icon: Icons.category, label: 'نوع الجهاز', value: d.deviceType),
          _InfoTile(
              icon: Icons.event, label: 'تاريخ التركيب', value: d.installDate),
        ],
      ),
    );

    final trafficCard = AppCard(
      borderColor: color.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'إحصائيات الميكروتك',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          _InfoTile(
            icon: Icons.data_usage,
            label: 'آخر استهلاك مسجّل',
            value: formatBytes(d.lastBytesTotal),
          ),
          _InfoTile(
            icon: Icons.update,
            label: 'آخر نشاط فعلي',
            value: last == null ? 'غير معروف' : formatDateTime(last),
          ),
          _InfoTile(
            icon: Icons.schedule,
            label: 'منذ آخر نشاط',
            value: '${d.daysSinceActive} يوم',
          ),
          const SizedBox(height: 8),
          StatusBadge(text: statusText(d, _idleDays), color: color),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(d.ssid)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Centered(
          maxWidth: 1000,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(builder: (context, c) {
                if (c.maxWidth >= 800) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: infoCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: trafficCard),
                    ],
                  );
                }
                return Column(
                  children: [trafficCard, const SizedBox(height: 16), infoCard],
                );
              }),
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
  final Widget? trailing;
  final VoidCallback? onCopy;

  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.ltr = false,
    this.trailing,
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
          if (trailing != null) trailing!,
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
