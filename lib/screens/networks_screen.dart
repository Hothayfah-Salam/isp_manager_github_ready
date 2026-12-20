import 'package:flutter/material.dart';

import '../models/network_model.dart';
import 'network_dashboard_screen.dart';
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
  static const _colors = ['#0D9488', '#2563EB', '#7C3AED', '#EA580C', '#DB2777', '#16A34A', '#475569'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (!mounted) return;
    setState(() { _networks = networks; _loading = false; });
  }

  Future<void> _edit([Network? network]) async {
    final name = TextEditingController(text: network?.name ?? '');
    final code = TextEditingController(text: network?.code ?? '');
    final area = TextEditingController(text: network?.area ?? '');
    final phone = TextEditingController(text: network?.phone ?? '');
    final notes = TextEditingController(text: network?.notes ?? '');
    var colorHex = _colors.contains(network?.colorHex) ? network!.colorHex : _colors.first;
    var isActive = network?.isActive ?? true;
    final data = await showDialog<(String, String, String, String, String, String, bool)?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => AlertDialog(
        title: Text(network == null ? 'إضافة شبكة' : 'تعديل بيانات الشبكة'),
        content: SizedBox(width: 450, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, maxLength: 60, decoration: const InputDecoration(labelText: 'اسم الشبكة *')),
          TextField(controller: code, maxLength: 12, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'الرمز المختصر (3–4 أحرف/أرقام)')),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: Text('لون تمييز الشبكة', style: Theme.of(context).textTheme.labelLarge)),
          Wrap(spacing: 8, children: [for (final hex in _colors) ChoiceChip(label: Text(hex), selected: colorHex == hex, avatar: CircleAvatar(backgroundColor: Color(int.parse(hex.substring(1), radix: 16) + 0xFF000000), radius: 8), onSelected: (_) => refresh(() => colorHex = hex))]),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('الشبكة نشطة'), value: isActive, onChanged: (v) => refresh(() => isActive = v)),
          TextField(controller: area, decoration: const InputDecoration(labelText: 'المنطقة الرئيسية')),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'هاتف الدعم/المسؤول')),
          TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات')),
        ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(dialogContext, (name.text.trim(), code.text.trim(), area.text.trim(), phone.text.trim(), notes.text.trim(), colorHex, isActive)), child: const Text('حفظ'))],
      )),
    );
    name.dispose(); code.dispose(); area.dispose(); phone.dispose(); notes.dispose();
    if (data == null || data.$1.isEmpty) return;
    if (data.$2.isNotEmpty && !RegExp(r'^[A-Za-z0-9]{3,4}$').hasMatch(data.$2)) {
      if (mounted) showSnack(context, 'الرمز المختصر يجب أن يتكون من 3 أو 4 أحرف أو أرقام.', error: true);
      return;
    }
    try {
      if (network == null) {
        await DbHelper.instance.insertNetwork(data.$1, code: data.$2.isEmpty ? null : data.$2, colorHex: data.$6, isActive: data.$7, area: data.$3, phone: data.$4, notes: data.$5);
      } else {
        await DbHelper.instance.updateNetwork(network.id!, data.$1, code: data.$2.isEmpty ? network.code : data.$2, colorHex: data.$6, isActive: data.$7, area: data.$3, phone: data.$4, notes: data.$5);
      }
      await _load();
      if (mounted) showSnack(context, 'تم حفظ بيانات الشبكة.');
    } catch (error) {
      if (mounted) showSnack(context, 'تعذر حفظ الشبكة: ${friendlyError(error)}', error: true);
    }
  }

  Future<void> _delete(Network network) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('حذف الشبكة'), content: Text('هل تريد حذف «${network.name}»؟ لا يمكن حذف شبكة مرتبطة بسجلات.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('حذف'))],
    ));
    if (confirmed != true) return;
    try { await DbHelper.instance.deleteNetwork(network.id!); await _load(); if (mounted) showSnack(context, 'تم حذف الشبكة.'); }
    catch (error) { if (mounted) showSnack(context, friendlyError(error), error: true); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الشبكات')),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('إضافة شبكة')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : Centered(maxWidth: 850, child: ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(child: Text('إجمالي الشبكات: ${_networks.length}  •  النشطة: ${_networks.where((n) => n.isActive).length}')),
      const SizedBox(height: 12),
      for (final network in _networks) AppCard(padding: EdgeInsets.zero, child: ListTile(
        leading: CircleAvatar(backgroundColor: Color(int.parse(network.colorHex.replaceFirst('#', ''), radix: 16) + 0xFF000000), child: const Icon(Icons.wifi_tethering, color: Colors.white)),
        title: Text('${network.name}  ·  ${network.code}', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${network.isActive ? 'نشطة' : 'متوقفة'}${network.area.isEmpty ? '' : ' · ${network.area}'}${network.phone.isEmpty ? '' : ' · ${network.phone}'}'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NetworkDashboardScreen(networkId: network.id))),
        trailing: Wrap(spacing: 0, children: [IconButton(tooltip: 'تعديل', onPressed: () => _edit(network), icon: const Icon(Icons.edit_outlined, color: AppColors.cyan)), IconButton(tooltip: 'حذف', onPressed: () => _delete(network), icon: const Icon(Icons.delete_outline, color: AppColors.orange))]),
      )),
    ])),
  );
}
