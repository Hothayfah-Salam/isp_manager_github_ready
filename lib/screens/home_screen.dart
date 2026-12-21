import 'package:flutter/material.dart';

import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../utils/active_network.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'network_dashboard_screen.dart';
import 'network_form_screen.dart';
import 'network_home_screen.dart';

/// Start screen: the list of networks and a single action, adding a network.
/// Everything else is reached by opening a network.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Network> _networks = [];
  final Map<int, NetworkStats> _stats = {};
  final _search = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    ActiveNetwork.id = null;
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    final stats = <int, NetworkStats>{};
    for (final n in networks) {
      stats[n.id!] = await DbHelper.instance.getNetworkStats(n.id!);
    }
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _stats
        ..clear()
        ..addAll(stats);
      _loading = false;
    });
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    ActiveNetwork.id = null;
    await _load();
  }

  Future<void> _delete(Network network) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('حذف الشبكة'),
                content: Text(
                    'هل تريد حذف «${network.name}»؟ لا يمكن حذف شبكة مرتبطة بسجلات.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('إلغاء')),
                  FilledButton.tonal(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('حذف'))
                ]));
    if (yes != true) return;
    try {
      await DbHelper.instance.deleteNetwork(network.id!);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _networks
        .where((n) =>
            query.isEmpty ||
            n.name.toLowerCase().contains(query) ||
            n.code.toLowerCase().contains(query))
        .toList();
    final totals = _stats.values.fold(
        const NetworkStats(),
        (a, b) => NetworkStats(
            points: a.points + b.points,
            devices: a.devices + b.devices,
            clients: a.clients + b.clients));
    return Scaffold(
      appBar: AppBar(title: const Text('الشبكات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _push(const NetworkFormScreen()),
        icon: const Icon(Icons.add),
        label: const Text('إضافة شبكة'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Centered(
                    maxWidth: 900,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            _Indicator('الشبكات', _networks.length, AppColors.cyan),
                            _Indicator('نقاط البث', totals.points, AppColors.blue),
                            _Indicator('الأجهزة', totals.devices, AppColors.green),
                            _Indicator('العملاء', totals.clients, AppColors.orange),
                          ]),
                          const SizedBox(height: 12),
                          TextField(
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              decoration: fieldDecoration('بحث عن شبكة...',
                                  icon: Icons.search)),
                          const SizedBox(height: 12),
                          if (visible.isEmpty)
                            const AppCard(
                                child: Text('لا توجد شبكات مطابقة.',
                                    style: TextStyle(color: AppColors.muted))),
                          for (final n in visible) _networkCard(n),
                        ]),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _networkCard(Network n) {
    final stats = _stats[n.id] ?? const NetworkStats();
    return AppCard(
      borderColor: n.color.withValues(alpha: 0.6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
              width: 14,
              height: 44,
              decoration: BoxDecoration(
                  color: n.color, borderRadius: BorderRadius.circular(6))),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(n.name,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Wrap(spacing: 8, children: [
                  _Chip(n.code, AppColors.muted),
                  _Chip(n.isActive ? 'نشطة' : 'متوقفة',
                      n.isActive ? AppColors.green : AppColors.orange),
                ]),
              ])),
          PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'delete') _delete(n);
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('حذف الشبكة'))
                  ]),
        ]),
        const SizedBox(height: 10),
        Text(
            'نقاط البث: ${stats.points}   ·   الأجهزة: ${stats.devices}   ·   العملاء: ${stats.clients}',
            style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  onPressed: () => _push(NetworkHomeScreen(network: n)),
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('إدارة الشبكة'))),
          const SizedBox(width: 8),
          OutlinedButton.icon(
              onPressed: () {
                ActiveNetwork.id = n.id;
                _push(const NetworkDashboardScreen());
              },
              icon: const Icon(Icons.bar_chart),
              label: const Text('إحصائيات')),
          const SizedBox(width: 8),
          OutlinedButton.icon(
              onPressed: () => _push(NetworkFormScreen(network: n)),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تعديل')),
        ]),
      ]),
    );
  }
}

class _Indicator extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  const _Indicator(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) => Expanded(
          child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.4))),
        child: Column(children: [
          Text('$value',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      ));
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  const _Chip(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(fontSize: 12, color: color)));
}
