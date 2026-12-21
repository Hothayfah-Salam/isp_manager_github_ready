import 'package:flutter/material.dart';

import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class NetworksScreen extends StatefulWidget {
  const NetworksScreen({super.key});

  @override
  State<NetworksScreen> createState() => _NetworksScreenState();
}

class _NetworksScreenState extends State<NetworksScreen> {
  List<Network> _networks = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _loading = false;
    });
  }

  Future<void> _edit([Network? network]) async {
    final controller = TextEditingController(text: network?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(network == null ? 'إضافة شبكة' : 'تعديل اسم الشبكة'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'اسم الشبكة'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('حفظ')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      if (network == null) {
        await DbHelper.instance.insertNetwork(name);
      } else {
        await DbHelper.instance.updateNetwork(network.id!, name);
      }
      await _load();
      if (mounted) showSnack(context, 'تم حفظ بيانات الشبكة.');
    } catch (error) {
      if (mounted) showSnack(context, 'تعذر حفظ الشبكة: $error', error: true);
    }
  }

  Future<void> _delete(Network network) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الشبكة'),
        content: Text(
            'هل تريد حذف «${network.name}»؟ لا يمكن حذف شبكة مرتبطة بسجلات.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await DbHelper.instance.deleteNetwork(network.id!);
      await _load();
      if (mounted) showSnack(context, 'تم حذف الشبكة.');
    } catch (error) {
      if (mounted) showSnack(context, '$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إدارة الشبكات')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('إضافة شبكة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Centered(
                maxWidth: 850,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const AppCard(
                      child: Text(
                          'أضف شبكاتك، ثم اختر الشبكة عند تسجيل الأجهزة والمشتريات. لكل شبكة مخزون وسجلات مستقلة.'),
                    ),
                    const SizedBox(height: 12),
                    for (final network in _networks)
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const CircleAvatar(
                              child: Icon(Icons.wifi_tethering)),
                          title: Text(network.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(network.id == 1
                              ? 'الشبكة الافتراضية'
                              : 'شبكة مستقلة'),
                          trailing: Wrap(
                            spacing: 0,
                            children: [
                              IconButton(
                                tooltip: 'تعديل الاسم',
                                onPressed: () => _edit(network),
                                icon: const Icon(Icons.edit_outlined,
                                    color: AppColors.cyan),
                              ),
                              IconButton(
                                tooltip: 'حذف الشبكة',
                                onPressed: () => _delete(network),
                                icon: const Icon(Icons.delete_outline,
                                    color: AppColors.orange),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      );
}
