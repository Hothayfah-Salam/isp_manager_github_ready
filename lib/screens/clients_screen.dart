import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/network_model.dart';
import '../services/client_service.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_form_screen.dart';

class ClientsScreen extends StatefulWidget {
  final int? networkId;
  const ClientsScreen({super.key, this.networkId});
  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  List<Network> _networks = [];
  List<Map<String, Object?>> _clients = [];
  int _networkId = 1;
  String _query = '';
  bool _loading = true;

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
    final clients = networks.isEmpty
        ? <Map<String, Object?>>[]
        : await ClientService.instance.getClients(_networkId);
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _clients = clients;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isEmpty) {
      if (mounted) showSnack(context, 'أضف شبكة أولًا.', error: true);
      return;
    }
    var networkId = _networkId;
    var sites = await DistributionService.instance.getPoints(networkId);
    if (sites.isEmpty) {
      if (mounted) showSnack(context, 'أضف نقطة بث/توزيع قبل تسجيل العميل.', error: true);
      return;
    }
    int? siteId = (sites.first['id'] as num).toInt();
    final name = TextEditingController();
    final phone = TextEditingController();
    final port = TextEditingController();
    final notes = TextEditingController();
    var connection = 'wireless';
    var devices = await DbHelper.instance.getAll(networkId: networkId);
    int? linkedDeviceId;
    final result = await showDialog<(String, String, String, String, String, int, int, int?)?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('إضافة عميل'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<int>(
                  initialValue: networkId,
                  decoration: const InputDecoration(labelText: 'الشبكة'),
                  items: networks.map((n) => DropdownMenuItem(value: n.id!, child: Text(n.name))).toList(),
                  onChanged: (v) async {
                    if (v == null) return;
                    final nextSites = await DistributionService.instance.getPoints(v);
                    final nextDevices = await DbHelper.instance.getAll(networkId: v);
                    refresh(() {
                      networkId = v;
                      sites = nextSites;
                      siteId = nextSites.isEmpty ? null : (nextSites.first['id'] as num).toInt();
                      linkedDeviceId = null;
                      devices = nextDevices;
                    });
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  key: ValueKey('site-$networkId-$siteId'),
                  initialValue: sites.any((s) => (s['id'] as num).toInt() == siteId) ? siteId : null,
                  decoration: const InputDecoration(labelText: 'المنطقة / نقطة البث *'),
                  items: sites.map((s) => DropdownMenuItem<int?>(value: (s['id'] as num).toInt(), child: Text('${s['name']}'))).toList(),
                  onChanged: (v) => refresh(() { siteId = v; linkedDeviceId = null; }),
                ),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم العميل *')),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الجوال')),
                DropdownButtonFormField<String>(
                  initialValue: connection,
                  decoration: const InputDecoration(labelText: 'نوع الربط'),
                  items: const [DropdownMenuItem(value: 'wired', child: Text('كابل / سلكي')), DropdownMenuItem(value: 'wireless', child: Text('لاسلكي'))],
                  onChanged: (v) => refresh(() => connection = v ?? 'wireless'),
                ),
                TextField(controller: port, decoration: const InputDecoration(labelText: 'رقم منفذ السويتش (اختياري)')),
                DropdownButtonFormField<int?>(
                  initialValue: linkedDeviceId,
                  decoration: const InputDecoration(labelText: 'ربط جهاز موجود (اختياري)'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('بدون جهاز')),
                    ...devices.where((d) => d.id != null && d.clientId == null && (d.siteId == null || d.siteId == siteId)).map((d) => DropdownMenuItem<int?>(value: d.id, child: Text('${d.model} · ${d.macAddress.isEmpty ? d.ipAddress : d.macAddress}'))),
                  ],
                  onChanged: (v) => refresh(() => linkedDeviceId = v),
                ),
                TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty || siteId == null) {
                  showSnack(context, 'أدخل اسم العميل واختر نقطة بث.', error: true);
                  return;
                }
                Navigator.pop(dialogContext, (name.text, phone.text, port.text, notes.text, connection, networkId, siteId!, linkedDeviceId));
              },
              child: const Text('حفظ العميل'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    phone.dispose();
    port.dispose();
    notes.dispose();
    if (result == null) return;
    try {
      final clientId = await ClientService.instance.saveClient(
        networkId: result.$6,
        siteId: result.$7,
        fullName: result.$1,
        phone: result.$2,
        switchPort: result.$3,
        notes: result.$4,
        connectionType: result.$5,
      );
      if (result.$8 != null) {
        final device = devices.where((d) => d.id == result.$8).firstOrNull;
        if (device != null) {
          await DbHelper.instance.update(device.copyWith(
            siteId: result.$7,
            clientId: clientId,
            customerName: result.$1.trim(),
            phone: result.$2.trim(),
          ));
        }
      }
      await _load();
      if (!mounted) return;
      final createDevice = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('تم حفظ العميل'),
          content: const Text('هل تريد إضافة جهاز للشبكة وربطه بهذا العميل الآن؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لاحقًا')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إضافة جهاز')),
          ],
        ),
      );
      if (createDevice == true && mounted) {
        final created = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => DeviceFormScreen(networkId: result.$6, siteId: result.$7, clientId: clientId, customerName: result.$1.trim(), phone: result.$2.trim()),
        ));
        if (created == true) await _load();
      }
    } catch (e) {
      if (mounted) showSnack(context, 'تعذر حفظ العميل: ${friendlyError(e)}', error: true);
    }
  }

  Future<void> _edit(Map<String, Object?> client) async {
    final id = (client['id'] as num).toInt();
    final siteId = (client['siteId'] as num).toInt();
    final name = TextEditingController(text: '${client['fullName'] ?? ''}');
    final phone = TextEditingController(text: '${client['phone'] ?? ''}');
    final port = TextEditingController(text: '${client['switchPort'] ?? ''}');
    final notes = TextEditingController(text: '${client['notes'] ?? ''}');
    var connection = '${client['connectionType'] ?? 'wireless'}';
    final result = await showDialog<(String, String, String, String, String)?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('تعديل بيانات العميل'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم العميل *')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الجوال')),
            DropdownButtonFormField<String>(initialValue: connection, decoration: const InputDecoration(labelText: 'نوع الربط'), items: const [DropdownMenuItem(value: 'wired', child: Text('كابل / سلكي')), DropdownMenuItem(value: 'wireless', child: Text('لاسلكي'))], onChanged: (v) => refresh(() => connection = v ?? 'wireless')),
            TextField(controller: port, decoration: const InputDecoration(labelText: 'رقم منفذ السويتش')),
            TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () { if (name.text.trim().isEmpty) { showSnack(context, 'اسم العميل مطلوب.', error: true); return; } Navigator.pop(dialogContext, (name.text, phone.text, port.text, notes.text, connection)); }, child: const Text('حفظ')),
          ],
        ),
      ),
    );
    name.dispose(); phone.dispose(); port.dispose(); notes.dispose();
    if (result == null) return;
    try {
      await ClientService.instance.saveClient(
        id: id,
        networkId: _networkId,
        siteId: siteId,
        fullName: result.$1,
        phone: result.$2,
        switchPort: result.$3,
        notes: result.$4,
        connectionType: result.$5,
      );
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, 'تعذر تعديل العميل: ${friendlyError(e)}', error: true);
    }
  }

  Future<void> _delete(Map<String, Object?> client) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف العميل'),
        content: Text('حذف سجل «${client['fullName']}»؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton.tonal(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ClientService.instance.deleteClient((client['id'] as num).toInt(), _networkId);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _clients.where((c) => '${c['fullName']} ${c['phone']} ${c['siteName']}'.toLowerCase().contains(_query.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء'),
        actions: [
          if (_networks.isNotEmpty)
            DropdownButton<int>(
              value: _networks.any((n) => n.id == _networkId) ? _networkId : _networks.first.id,
              underline: const SizedBox(),
              items: _networks.map((n) => DropdownMenuItem(value: n.id!, child: Text(n.code.isEmpty ? n.name : n.code))).toList(),
              onChanged: (v) { if (v != null) setState(() { _networkId = v; _loading = true; }); _load(); },
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt_1), label: const Text('إضافة عميل')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Centered(
              maxWidth: 850,
              child: Column(children: [
                Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث بالاسم أو الهاتف أو الموقع'), onChanged: (v) => setState(() => _query = v))),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(child: Text('لا توجد سجلات عملاء مطابقة.'))
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            for (final c in filtered)
                              AppCard(
                                padding: EdgeInsets.zero,
                                child: ListTile(
                                  leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                                  title: Text('${c['fullName']}'),
                                  subtitle: Text('${c['siteName'] ?? 'موقع غير معروف'} · ${c['phone']} · ${c['connectionType'] == 'wired' ? 'سلكي' : 'لاسلكي'}${('${c['switchPort'] ?? ''}').isEmpty ? '' : ' · منفذ ${c['switchPort']}'}'),
                                  trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                                    IconButton(tooltip: 'تعديل', icon: const Icon(Icons.edit_outlined, color: AppColors.cyan), onPressed: () => _edit(c)),
                                    IconButton(tooltip: 'حذف', icon: const Icon(Icons.delete_outline, color: AppColors.orange), onPressed: () => _delete(c)),
                                  ]),
                                ),
                              ),
                          ],
                        ),
                ),
              ]),
            ),
    );
  }
}
