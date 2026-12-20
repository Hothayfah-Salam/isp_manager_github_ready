import 'package:flutter/material.dart';

import '../models/network_model.dart';
import '../services/alerts_service.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class AlertsScreen extends StatefulWidget {
  final int? networkId;
  const AlertsScreen({super.key, this.networkId});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  List<Network> _networks = [];
  int _networkId = 1;
  AlertsReport? _report;

  @override
  void initState() {
    super.initState();
    _networkId = widget.networkId ?? 1;
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty && !networks.any((n) => n.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final report = await AlertsService.load(_networkId);
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _report = report;
    });
  }

  Color _color(AlertSeverity s) => switch (s) {
        AlertSeverity.critical => AppColors.red,
        AlertSeverity.warning => AppColors.orange,
        AlertSeverity.info => AppColors.cyan,
      };

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('التنبيهات وإشغال السويتشات')),
      body: report == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (_networks.length > 1)
                  DropdownButtonFormField<int>(
                      initialValue: _networkId,
                      decoration: fieldDecoration('الشبكة'),
                      items: [
                        for (final n in _networks)
                          DropdownMenuItem(value: n.id!, child: Text(n.name))
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _networkId = v;
                          _report = null;
                        });
                        _load();
                      }),
                const SizedBox(height: 12),
                Text('التنبيهات (${report.alerts.length})',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                if (report.alerts.isEmpty)
                  const AppCard(child: Text('لا توجد تنبيهات حاليًا.')),
                for (final a in report.alerts)
                  AppCard(
                      borderColor: _color(a.severity).withValues(alpha: 0.6),
                      child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.warning_amber_rounded,
                              color: _color(a.severity)),
                          title: Text(a.title),
                          subtitle: Text(a.detail))),
                const SizedBox(height: 16),
                const Text('إشغال السويتشات',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (report.occupancy.isEmpty)
                  const AppCard(child: Text('لا توجد سويتشات مسجلة.')),
                for (final o in report.occupancy)
                  AppCard(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('${o.switchName} — ${o.pointName}'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                            value: o.ratio.clamp(0, 1).toDouble(),
                            minHeight: 8,
                            color: o.ratio >= 0.9
                                ? AppColors.red
                                : o.ratio >= 0.7
                                    ? AppColors.orange
                                    : AppColors.green),
                        const SizedBox(height: 4),
                        Text('${o.used} مستخدم من ${o.assignable} · شاغر ${o.free}',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted)),
                      ])),
              ]),
            ),
    );
  }
}
