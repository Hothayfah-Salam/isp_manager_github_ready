import 'package:flutter/material.dart';

import '../../models/device_model.dart';
import '../../services/db_helper.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/helpers.dart';
import '../device_form_screen.dart';
import 'distribution_common.dart';

class SwitchPortsScreen extends StatefulWidget {
  final Map<String, Object?> switchAsset;
  final int networkId;
  const SwitchPortsScreen(
      {super.key, required this.switchAsset, required this.networkId});
  @override
  State<SwitchPortsScreen> createState() => _SwitchPortsScreenState();
}

class _SwitchPortsScreenState extends State<SwitchPortsScreen> {
  List<Map<String, Object?>> _ports = [];
  List<Device> _devices = [];
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ports = await DistributionService.instance
        .getSwitchPorts(widget.switchAsset['id'] as int);
    final devices =
        await DistributionService.instance.getNetworkDevices(widget.networkId);
    if (!mounted) return;
    setState(() {
      _ports = ports;
      _devices = devices;
      _loading = false;
    });
  }

  String? _deviceLabel(int? id) {
    final d = _devices.where((x) => x.id == id).firstOrNull;
    if (d == null) return null;
    return '${d.customerName.isEmpty ? d.model : d.customerName}${d.vlanId.isEmpty ? '' : ' · VLAN ${d.vlanId}'}';
  }

  /// Searchable list of the network's devices (by customer name, VLAN, IP,
  /// MAC or phone) with a shortcut to register a new one by name and phone.
  Future<Device?> _pickDevice(int? pointId) async {
    final query = TextEditingController();
    final result = await showDialog<Object>(
        context: context,
        builder: (c) => StatefulBuilder(builder: (context, refresh) {
              final q = query.text.trim().toLowerCase();
              final matches = _devices.where((d) {
                if (q.isEmpty) return true;
                return d.customerName.toLowerCase().contains(q) ||
                    d.vlanId.toLowerCase().contains(q) ||
                    d.ipAddress.toLowerCase().contains(q) ||
                    d.macAddress.toLowerCase().contains(q) ||
                    d.phone.contains(q);
              }).take(60).toList();
              return AlertDialog(
                title: const Text('اختر العميل / الجهاز'),
                content: SizedBox(
                    width: 440,
                    height: 420,
                    child: Column(children: [
                      TextField(
                          controller: query,
                          autofocus: true,
                          onChanged: (_) => refresh(() {}),
                          decoration: fieldDecoration(
                              'بحث باسم العميل أو VLAN أو IP',
                              icon: Icons.search)),
                      const SizedBox(height: 8),
                      ListTile(
                          leading: const Icon(Icons.add_circle,
                              color: AppColors.cyan),
                          title: const Text('إضافة عميل وجهاز جديد'),
                          subtitle: const Text('الاسم ورقم الجوال فقط'),
                          onTap: () => Navigator.pop(c, 'new')),
                      const Divider(height: 1),
                      Expanded(
                          child: matches.isEmpty
                              ? const Center(child: Text('لا توجد نتائج'))
                              : ListView.builder(
                                  itemCount: matches.length,
                                  itemBuilder: (context, i) {
                                    final d = matches[i];
                                    return ListTile(
                                        title: Text(d.customerName.isEmpty
                                            ? d.model
                                            : d.customerName),
                                        subtitle: Text(
                                            'VLAN ${d.vlanId.isEmpty ? '-' : d.vlanId} · ${d.ipAddress.isEmpty ? 'بدون IP' : d.ipAddress}',
                                            textDirection: TextDirection.ltr),
                                        onTap: () => Navigator.pop(c, d));
                                  })),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('إلغاء'))
                ],
              );
            }));
    query.dispose();
    if (result is Device) return result;
    if (result == 'new' && mounted) {
      final newId = await Navigator.of(context).push<Object?>(MaterialPageRoute(
          builder: (_) => DeviceFormScreen(
              quick: true, networkId: widget.networkId, pointId: pointId)));
      if (newId is int) {
        DbHelper.clearCache();
        await _load();
        return DbHelper.instance.getById(newId);
      }
    }
    return null;
  }

  Future<void> _editPort(Map<String, Object?> port) async {
    if ((port['isUplink'] as num? ?? 0) == 1) {
      showSnack(context, 'هذا المنفذ مخصص للمصدر الرئيسي (Uplink).');
      return;
    }
    final customer =
        TextEditingController(text: '${port['customerName'] ?? ''}');
    final modem =
        TextEditingController(text: '${port['modemReference'] ?? ''}');
    final notes = TextEditingController(text: '${port['notes'] ?? ''}');
    int? deviceId = port['deviceId'] as int?;
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text('إعداد المنفذ ${port['portNumber']}'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await _pickDevice(
                                      port['pointId'] as int?);
                                  if (picked == null) return;
                                  refresh(() {
                                    deviceId = picked.id;
                                    customer.text = picked.customerName;
                                  });
                                },
                                icon: const Icon(Icons.person_search),
                                label: Text(
                                    _deviceLabel(deviceId) ??
                                        'ربط بعميل مسجل (بحث بالاسم أو VLAN)',
                                    overflow: TextOverflow.ellipsis))),
                        if (deviceId != null)
                          IconButton(
                              tooltip: 'إلغاء الربط',
                              onPressed: () => refresh(() => deviceId = null),
                              icon: const Icon(Icons.link_off)),
                      ]),
                      const SizedBox(height: 10),
                      TextField(
                          controller: customer,
                          decoration: fieldDecoration('اسم العميل')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: modem,
                          decoration:
                              fieldDecoration('رقم المودم / مرجع الخدمة')),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          decoration: fieldDecoration('ملاحظات'))
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      TextButton(
                          onPressed: () {
                            customer.clear();
                            modem.clear();
                            notes.clear();
                            deviceId = null;
                            Navigator.pop(c, true);
                          },
                          child: const Text('تفريغ المنفذ')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('حفظ'))
                    ])));
    if (saved == true) {
      try {
        await DistributionService.instance.updateSwitchPort(
            networkId: widget.networkId,
            id: port['id'] as int,
            customerName: customer.text,
            modemReference: modem.text,
            deviceId: deviceId,
            notes: notes.text);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, '$e', error: true);
      }
    }
    customer.dispose();
    modem.dispose();
    notes.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('منافذ ${widget.switchAsset['name']}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const AppCard(
                  child: Text(
                    'المنافذ المحجوزة للمصدر الرئيسي لا تُخصص للعملاء. '
                    'المنافذ الأخرى تُعد مشغولة عند ربط عميل أو مودم أو جهاز.',
                  ),
                ),
                const SizedBox(height: 12),
                for (final port in _ports) ...[
                  Builder(builder: (context) {
                    final uplink = (port['isUplink'] as num? ?? 0) == 1;
                    final device = _devices
                        .where((d) => d.id == port['deviceId'])
                        .firstOrNull;
                    final customer = '${port['customerName'] ?? ''}';
                    final modem = '${port['modemReference'] ?? ''}';
                    final used = device != null ||
                        customer.isNotEmpty ||
                        modem.isNotEmpty;
                    final details = <String>[
                      if (device != null)
                        '${device.customerName} · ${device.ipAddress}',
                      if (customer.isNotEmpty) customer,
                      if (modem.isNotEmpty) 'مودم: $modem',
                      if ('${port['notes']}'.isNotEmpty) '${port['notes']}',
                    ];
                    return AppCard(
                      borderColor: uplink
                          ? AppColors.blue
                          : used
                              ? AppColors.orange
                              : AppColors.green,
                      child: ListTile(
                        onTap: uplink ? null : () => _editPort(port),
                        leading: Icon(
                          uplink
                              ? Icons.call_made
                              : used
                                  ? Icons.person
                                  : Icons.portable_wifi_off,
                          color: uplink
                              ? AppColors.blue
                              : used
                                  ? AppColors.orange
                                  : AppColors.green,
                        ),
                        title: Text(
                          'منفذ ${port['portNumber']} — '
                          '${uplink ? 'Uplink / مصدر رئيسي' : used ? 'مستخدم' : 'شاغر'}',
                        ),
                        subtitle: Text(details
                            .join(' · ')
                            .ifEmpty('اضغط لتخصيص المنفذ أو ربطه بعميل')),
                        trailing: uplink
                            ? null
                            : IconButton(
                                onPressed: () => _editPort(port),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}
