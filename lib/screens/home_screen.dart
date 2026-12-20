import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_form_screen.dart';
import 'clients_screen.dart';
import 'devices_screen.dart';
import 'backup_restore_screen.dart';
import 'alerts_screen.dart';
import 'audit_log_screen.dart';
import 'device_qr.dart';
import 'distribution/distribution_points_screen.dart';
import 'security_settings_screen.dart';
import 'inventory_screen.dart';
import 'network_dashboard_screen.dart';
import 'networks_screen.dart';
import 'purchases_screen.dart';
import 'reports_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Device> _devices = [];
  List<Network> _networks = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final devices = await DbHelper.instance.getAll();
    final networks = await DbHelper.instance.getNetworks();
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _networks = networks;
      _loading = false;
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مكاري سوفت لإدارة الشبكة')),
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
                      LayoutBuilder(builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 700 ? 3 : 2;
                        final width =
                            (constraints.maxWidth - 12 * (columns - 1)) /
                                columns;
                        final counts = <(String, int, Color, String)>[
                          ('الشبكات', _networks.length, AppColors.green, 'networks'),
                          (
                            'إجمالي الأجهزة',
                            _devices.length,
                            AppColors.cyan,
                            'all'
                          ),
                          for (final status in DeviceStatus.values)
                            (
                              statusText(status),
                              _devices.where((d) => d.status == status).length,
                              statusColor(status),
                              status.name,
                            ),
                        ];
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final item in counts)
                              SizedBox(
                                width: width,
                                child: _StatCard(
                                  label: item.$1,
                                  value: item.$2,
                                  color: item.$3,
                                ),
                              ),
                          ],
                        );
                      }),
                      const SizedBox(height: 24),
                      Row(children: [
                        Expanded(child: _ActionCard(
                          icon: Icons.router_outlined,
                          title: 'إضافة جهاز للشبكة',
                          subtitle: 'تسجيل جهاز بث أو توزيع',
                          color: AppColors.blue,
                          onTap: () => _open(const DeviceFormScreen()),
                        )),
                        const SizedBox(width: 12),
                        Expanded(child: _ActionCard(
                          icon: Icons.person_add_alt_1,
                          title: 'إضافة عميل',
                          subtitle: 'العميل والمنطقة وربط جهاز',
                          color: AppColors.green,
                          onTap: () => _open(const ClientsScreen()),
                        )),
                      ]),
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
                        icon: Icons.hub_outlined,
                        title: 'إدارة الشبكات',
                        subtitle:
                            'إضافة شبكة وتعديل اسمها وإدارة سجلاتها بشكل مستقل',
                        color: AppColors.blue,
                        onTap: () => _open(const NetworksScreen()),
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
                        icon: Icons.people_alt_outlined,
                        title: 'العملاء',
                        subtitle: 'إدارة العملاء وربطهم بنقاط البث والأجهزة',
                        color: AppColors.green,
                        onTap: () => _open(const ClientsScreen()),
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

class _StatCard extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      borderColor: color.withValues(alpha: 0.45),
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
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
