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

  Color _color(String value) {
    final hex = value.replaceFirst('#', '');
    final parsed = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
    return parsed == null ? AppColors.cyan : Color(parsed);
  }

  Future<void> _edit([Network? network]) async {
    final name = TextEditingController(text: network?.name ?? '');
    final code = TextEditingController(text: network?.code ?? '');
    final area = TextEditingController(text: network?.area ?? '');
    final phone = TextEditingController(text: network?.phone ?? '');
    final notes = TextEditingController(text: network?.notes ?? '');
    var colorHex = network?.colorHex ?? '#0d9488';
    var isActive = network?.isActive ?? true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: Text(network == null ? 'إضافة شبكة جديدة' : 'تعديل بيانات الشبكة'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: fieldDecoration('اسم الشبكة', icon: Icons.wifi_tethering)),
              const SizedBox(height: 10),
              TextField(controller: code, textDirection: TextDirection.ltr, decoration: fieldDecoration('الرمز المختصر (مثل MKR)', icon: Icons.tag)),
              const SizedBox(height: 10),
              TextField(controller: area, decoration: fieldDecoration('المنطقة الرئيسية', icon: Icons.location_on_outlined)),
              const SizedBox(height: 10),
              TextField(controller: phone, keyboardType: TextInputType.phone, decoration: fieldDecoration('هاتف الدعم أو المسؤول', icon: Icons.phone_outlined)),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: colorHex,
                decoration: fieldDecoration('لون الشبكة'),
                items: const [
                  DropdownMenuItem(value: '#0d9488', child: Text('تركوازي')),
                  DropdownMenuItem(value: '#2563eb', child: Text('أزرق')),
                  DropdownMenuItem(value: '#7c3aed', child: Text('بنفسجي')),
                  DropdownMenuItem(value: '#ea580c', child: Text('برتقالي')),
                  DropdownMenuItem(value: '#16a34a', child: Text('أخضر')),
                  DropdownMenuItem(value: '#dc2626', child: Text('أحمر')),
                ],
                onChanged: (value) => refresh(() => colorHex = value ?? colorHex),
              ),
              SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, title: const Text('الشبكة نشطة'), value: isActive, onChanged: (value) => refresh(() => isActive = value)),
              TextField(controller: notes, maxLines: 3, decoration: fieldDecoration('ملاحظات الشبكة', icon: Icons.notes)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final values = [name, code, area, phone, notes];
    if (saved != true) {
      for (final controller in values) controller.dispose();
      return;
    }
    try {
      if (network == null) {
        await DbHelper.instance.insertNetwork(name.text, code: code.text, colorHex: colorHex, isActive: isActive, area: area.text, phone: phone.text, notes: notes.text);
      } else {
        await DbHelper.instance.updateNetwork(network.id!, name.text, code: code.text, colorHex: colorHex, isActive: isActive, area: area.text, phone: phone.text, notes: notes.text);
      }
      await _load();
      if (mounted) showSnack(context, 'تم حفظ بيانات الشبكة.');
    } catch (error) {
      if (mounted) showSnack(context, 'تعذر حفظ الشبكة: $error', error: true);
    } finally {
      for (final controller in values) controller.dispose();
    }
  }

  Future<void> _delete(Network network) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الشبكة'),
        content: Text('هل تريد حذف «${network.name}»؟ لا يمكن حذف شبكة مرتبطة بسجلات.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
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
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('إضافة شبكة')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Centered(
                maxWidth: 950,
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const AppCard(child: Text('كل شبكة مستقلة بسجلاتها وأجهزتها ومواقعها ومخزونها. استخدم الرمز واللون لتمييز الشبكات بسرعة.')),
                      const SizedBox(height: 12),
                      for (final network in _networks)
                        AppCard(
                          padding: EdgeInsets.zero,
                          borderColor: _color(network.colorHex).withValues(alpha: .65),
                          child: ListTile(
                            leading: CircleAvatar(backgroundColor: _color(network.colorHex), child: const Icon(Icons.wifi_tethering, color: Colors.white)),
                            title: Row(children: [
                              Expanded(child: Text(network.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                              if (network.code.isNotEmpty) Chip(label: Text(network.code), visualDensity: VisualDensity.compact),
                            ]),
                            subtitle: Text([
                              network.isActive ? 'نشطة' : 'غير نشطة',
                              if (network.area.isNotEmpty) network.area,
                              if (network.phone.isNotEmpty) network.phone,
                              if (network.notes.isNotEmpty) network.notes,
                            ].join(' · ')),
                            trailing: Wrap(spacing: 0, children: [
                              IconButton(tooltip: 'تعديل', onPressed: () => _edit(network), icon: const Icon(Icons.edit_outlined, color: AppColors.cyan)),
                              IconButton(tooltip: 'حذف', onPressed: () => _delete(network), icon: const Icon(Icons.delete_outline, color: AppColors.orange)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      );
}
