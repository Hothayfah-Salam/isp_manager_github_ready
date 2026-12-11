import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../services/settings_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_form_screen.dart';
import 'devices_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Device> _devices = [];
  int _idleDays = 7;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await SettingsService.load();
    final devices = await DbHelper.instance.getAll();
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _idleDays = settings.idleDays;
      _loading = false;
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final total = _devices.length;
    final idle = _devices.where((d) => d.isIdle(_idleDays)).length;
    final active = total - idle;

    return Scaffold(
      appBar: AppBar(
        title: const Text('مكاري سوفت لإدارة الشبكة'),
        actions: [
          IconButton(
            tooltip: 'إعدادات الميكروتك',
            icon: const Icon(Icons.settings),
            onPressed: () => _open(const SettingsScreen()),
          ),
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
                      Row(
                        children: [
                          _StatCard(
                            emoji: '📦',
                            label: 'إجمالي الأجهزة',
                            value: total,
                            color: AppColors.cyan,
                          ),
                          const SizedBox(width: 10),
                          _StatCard(
                            emoji: '🟢',
                            label: 'نشطة',
                            value: active,
                            color: AppColors.green,
                          ),
                          const SizedBox(width: 10),
                          _StatCard(
                            emoji: '🟠',
                            label: 'خاملة - اسحب المودم',
                            value: idle,
                            color: AppColors.orange,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      LayoutBuilder(builder: (context, c) {
                        final addCard = _ActionCard(
                          icon: Icons.add_circle_outline,
                          title: 'إضافة جهاز جديد',
                          subtitle: 'تسجيل مودم أو جهاز عميل جديد',
                          color: AppColors.blue,
                          onTap: () => _open(const DeviceFormScreen()),
                        );
                        final viewCard = _ActionCard(
                          icon: Icons.list_alt,
                          title: 'عرض الأجهزة',
                          subtitle: 'بحث، فلترة، ومراقبة الاستهلاك',
                          color: AppColors.cyan,
                          onTap: () => _open(const DevicesScreen()),
                        );
                        if (c.maxWidth >= 700) {
                          return Row(
                            children: [
                              Expanded(child: addCard),
                              const SizedBox(width: 16),
                              Expanded(child: viewCard),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            addCard,
                            const SizedBox(height: 14),
                            viewCard,
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String emoji;
  final String label;
  final int value;
  final Color color;

  const _StatCard({
    required this.emoji,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        borderColor: color.withValues(alpha: 0.45),
        child: Column(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(height: 6),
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
                    Text(
                      subtitle,
                      style: const TextStyle(color: AppColors.muted),
                    ),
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
