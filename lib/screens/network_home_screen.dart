import 'package:flutter/material.dart';

import '../models/network_model.dart';
import '../utils/active_network.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'devices_screen.dart';
import 'backup_restore_screen.dart';
import 'alerts_screen.dart';
import 'audit_log_screen.dart';
import 'device_qr.dart';
import 'distribution/distribution_points_screen.dart';
import 'security_settings_screen.dart';
import 'inventory_screen.dart';
import 'network_dashboard_screen.dart';
import 'add_device_chooser.dart';
import 'clients_screen.dart';
import 'purchases_screen.dart';
import 'reports_screen.dart';

/// Control panel of one network. Opening it makes that network the active
/// one, so every screen reached from here starts filtered to it.
class NetworkHomeScreen extends StatefulWidget {
  final Network network;
  const NetworkHomeScreen({super.key, required this.network});

  @override
  State<NetworkHomeScreen> createState() => _NetworkHomeScreenState();
}

class _NetworkHomeScreenState extends State<NetworkHomeScreen> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    ActiveNetwork.id = widget.network.id;
    ActiveNetwork.name = widget.network.name;
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                  color: widget.network.color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Flexible(
              child: Text(widget.network.name, overflow: TextOverflow.ellipsis)),
          if (widget.network.code.isNotEmpty)
            Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(widget.network.code,
                    style:
                        const TextStyle(fontSize: 13, color: AppColors.muted))),
        ]),
        actions: [
          TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.logout),
              label: const Text('خروج من الشبكة')),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Centered(
                  maxWidth: 1000,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ActionCard(
                        icon: Icons.add_circle_outline,
                        title: 'إضافة جهاز جديد',
                        subtitle: 'جهاز للشبكة أو جهاز عميل',
                        color: AppColors.blue,
                        onTap: () => showAddDeviceChooser(context, widget.network.id!),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.list_alt,
                        title: 'عرض الأجهزة',
                        subtitle: 'البحث والتصفية والتعديل والتصدير',
                        color: AppColors.cyan,
                        onTap: () => _open(const DevicesScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.shopping_bag_outlined,
                        title: 'المشتريات',
                        subtitle: 'إضافة السجلات وتعديلها وتصديرها',
                        color: AppColors.green,
                        onTap: () => _open(const PurchasesScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.inventory_2_outlined,
                        title: 'المخزون الجاهز',
                        subtitle: 'الأجهزة المبرمجة والمواد المركبة',
                        color: AppColors.orange,
                        onTap: () => _open(const InventoryScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.people_alt_outlined,
                        title: 'العملاء',
                        subtitle: 'المشتركون ومناطقهم وأجهزتهم',
                        color: AppColors.blue,
                        onTap: () =>
                            _open(ClientsScreen(networkId: widget.network.id!)),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.dashboard_outlined,
                        title: 'ملخص الشبكة',
                        subtitle:
                            'حالات الأجهزة والمشتريات والمخزون والتنبيهات',
                        color: AppColors.cyan,
                        onTap: () => _open(const NetworkDashboardScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.assessment_outlined,
                        title: 'التقارير',
                        subtitle: 'تقارير حسب الشبكة والفترة بصيغتي Excel وPDF',
                        color: AppColors.green,
                        onTap: () => _open(const ReportsScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.hub,
                        title: 'نقاط البث والتوزيع',
                        subtitle:
                            'المناطق والنقاط والأصول ومنافذ السويتش ومسارات البث',
                        color: AppColors.orange,
                        onTap: () => _open(const DistributionPointsScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.notifications_active_outlined,
                        title: 'التنبيهات وإشغال السويتشات',
                        subtitle:
                            'مخزون منخفض، سويتشات ممتلئة، أجهزة متأخرة المتابعة',
                        color: AppColors.red,
                        onTap: () => _open(const AlertsScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.qr_code_scanner,
                        title: 'مسح ملصق جهاز',
                        subtitle: 'افتح بطاقة الجهاز مباشرة من ملصق QR',
                        color: AppColors.cyan,
                        onTap: () => _open(const ScanDeviceScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.history,
                        title: 'سجل التغييرات',
                        subtitle: 'من أضاف أو عدّل أو حذف، ومتى',
                        color: AppColors.green,
                        onTap: () => _open(const AuditLogScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.lock_outline,
                        title: 'الأمان وقفل التطبيق',
                        subtitle: 'رمز قفل وبصمة وقفل تلقائي',
                        color: AppColors.orange,
                        onTap: () => _open(const SecuritySettingsScreen()),
                      ),
                      const SizedBox(height: 14),
                      _ActionCard(
                        icon: Icons.backup_outlined,
                        title: 'النسخ الاحتياطي والاستعادة',
                        subtitle:
                            'نسخة محمولة مشفرة مع فحص وتحذير قبل الاستعادة',
                        color: AppColors.blue,
                        onTap: () => _open(const BackupRestoreScreen()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color.withValues(alpha: 0.5)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 36, color: color),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(subtitle,
                        style: const TextStyle(color: AppColors.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_left, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
