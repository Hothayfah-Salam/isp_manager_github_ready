import 'package:flutter/material.dart';

import '../models/client_model.dart';
import '../models/device_model.dart';
import '../services/clients_service.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import '../widgets/area_point_picker.dart';
import 'device_form_screen.dart';

/// Add or edit a client device record: name, phone, main area then sub-area,
/// and the equipment, chosen from the network's devices or created on the spot.
class ClientFormScreen extends StatefulWidget {
  final int networkId;
  final Client? client;
  const ClientFormScreen({super.key, required this.networkId, this.client});

  @override
  State<ClientFormScreen> createState() => _ClientFormScreenState();
}

class _ClientFormScreenState extends State<ClientFormScreen> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  final _search = TextEditingController();
  List<Device> _devices = [];
  int? _areaId;
  int? _deviceId;
  String _mode = 'existing';
  bool _areaError = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.client;
    _name = TextEditingController(text: c?.fullName ?? '');
    _phone = TextEditingController(text: c?.phone ?? '');
    _areaId = c?.areaId;
    _deviceId = c?.deviceId;
    _loadDevices();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    DbHelper.clearCache();
    final all = await DbHelper.instance.getAll(networkId: widget.networkId);
    if (!mounted) return;
    setState(() => _devices = all);
  }

  Device? get _selected => _devices.where((d) => d.id == _deviceId).firstOrNull;

  String _deviceLabel(Device d) => [
        d.deviceName.isEmpty ? d.model : d.deviceName,
        if (d.deviceType.isNotEmpty) d.deviceType,
        if (d.macAddress.isNotEmpty) d.macAddress,
      ].join(' · ');

  Future<void> _addNewDevice() async {
    final result = await Navigator.of(context).push<Object?>(MaterialPageRoute(
        builder: (_) => DeviceFormScreen(networkId: widget.networkId)));
    if (result is int) {
      await _loadDevices();
      setState(() {
        _deviceId = result;
        _mode = 'existing';
      });
    }
  }

  Future<void> _save() async {
    final valid = _key.currentState!.validate();
    setState(() => _areaError = _areaId == null);
    if (!valid || _areaId == null) return;
    setState(() => _saving = true);
    final old = widget.client;
    try {
      await ClientsService.instance.saveClient(Client(
        id: old?.id,
        networkId: widget.networkId,
        pointId: old?.pointId,
        fullName: _name.text,
        phone: _phone.text,
        connectionType: old?.connectionType ?? 'wireless',
        switchPort: old?.switchPort ?? '',
        notes: old?.notes ?? '',
        areaId: _areaId,
        deviceId: _deviceId,
      ));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذر الحفظ: ${friendlyError(e)}', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final candidates = _devices
        .where((d) => d.clientId == null || d.clientId == widget.client?.id)
        .where((d) =>
            q.isEmpty ||
            d.deviceName.toLowerCase().contains(q) ||
            d.model.toLowerCase().contains(q) ||
            d.deviceType.toLowerCase().contains(q) ||
            d.macAddress.toLowerCase().contains(q) ||
            d.ipAddress.contains(q))
        .take(8)
        .toList();
    final selected = _selected;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.client == null ? 'إضافة جهاز عميل' : 'تعديل العميل')),
      body: Form(
        key: _key,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(
              controller: _name,
              decoration: fieldDecoration('اسم العميل', icon: Icons.person_outline),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'أدخل اسم العميل' : null),
          const SizedBox(height: 10),
          TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: fieldDecoration('رقم العميل', icon: Icons.phone_outlined)),
          const SizedBox(height: 14),
          const Text('المنطقة التي ينتمي إليها',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          AreaPointPicker(
              networkId: widget.networkId,
              areaId: _areaId,
              showPoint: false,
              onChanged: (area, _) => setState(() {
                    _areaId = area;
                    _areaError = false;
                  })),
          if (_areaError)
            const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('اختر المنطقة الرئيسية للعميل',
                    style: TextStyle(color: AppColors.red, fontSize: 12))),
          const SizedBox(height: 18),
          const Text('نوع الجهاز', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'existing',
                  icon: Icon(Icons.search),
                  label: Text('اختيار من الأجهزة الموجودة')),
              ButtonSegment(
                  value: 'new',
                  icon: Icon(Icons.add),
                  label: Text('إضافة جهاز جديد')),
            ],
            selected: {_mode},
            onSelectionChanged: (v) {
              setState(() => _mode = v.first);
              if (v.first == 'new') _addNewDevice();
            },
          ),
          const SizedBox(height: 10),
          if (selected != null)
            AppCard(
                borderColor: AppColors.cyan.withValues(alpha: 0.6),
                child: Row(children: [
                  const Icon(Icons.router_outlined, color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_deviceLabel(selected))),
                  IconButton(
                      tooltip: 'إلغاء الاختيار',
                      onPressed: () => setState(() => _deviceId = null),
                      icon: const Icon(Icons.close)),
                ])),
          if (_mode == 'existing') ...[
            TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: fieldDecoration('ابحث باسم الجهاز', icon: Icons.search)),
            const SizedBox(height: 6),
            if (candidates.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('لا توجد أجهزة متاحة. أضف جهازًا للشبكة أولًا.',
                      style: TextStyle(color: AppColors.muted))),
            for (final d in candidates)
              ListTile(
                  dense: true,
                  selected: d.id == _deviceId,
                  leading: const Icon(Icons.router_outlined),
                  title: Text(_deviceLabel(d)),
                  onTap: () => setState(() => _deviceId = d.id)),
          ],
          const SizedBox(height: 20),
          SizedBox(
              height: 50,
              child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                  label: const Text('حفظ العميل'))),
        ]),
      ),
    );
  }
}
