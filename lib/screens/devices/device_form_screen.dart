import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../clients/client_form_screen.dart';

class DeviceFormScreen extends StatefulWidget {
  final int networkId;
  final DeviceKind kind;
  final Device? device;
  final int? clientId;
  const DeviceFormScreen({
    super.key,
    required this.networkId,
    required this.kind,
    this.device,
    this.clientId,
  });

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _manufacturer;
  late final TextEditingController _model;
  late final TextEditingController _deviceType;
  late final TextEditingController _mac;
  late final TextEditingController _ip;
  late final TextEditingController _vlan;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _location;
  late final TextEditingController _installDate;
  late final TextEditingController _notes;

  String? _manufacturerChoice;
  late final TextEditingController _customManufacturer;
  BroadcastType _broadcastType = BroadcastType.home;
  DeviceStatus _status = DeviceStatus.monitoring;
  int? _pointId;
  int? _clientId;
  String _clientName = '';
  bool _reveal = false;
  bool _saving = false;

  bool get _editing => widget.device != null;

  @override
  void initState() {
    super.initState();
    final d = widget.device;
    _name = TextEditingController(text: d?.name ?? '');
    _manufacturer = TextEditingController(text: d?.manufacturer ?? '');
    _model = TextEditingController(text: d?.model ?? '');
    _deviceType = TextEditingController(text: d?.deviceType ?? '');
    _mac = TextEditingController(text: d?.macAddress ?? '');
    _ip = TextEditingController(text: d?.ipAddress ?? '');
    _vlan = TextEditingController(text: d?.vlanId ?? '');
    _username = TextEditingController(text: d?.username ?? '');
    _password = TextEditingController(text: d?.password ?? '');
    _location = TextEditingController(text: d?.location ?? '');
    _installDate = TextEditingController(
        text: d?.installDate ?? formatDate(DateTime.now()));
    _notes = TextEditingController(text: d?.notes ?? '');
    _customManufacturer = TextEditingController();
    _broadcastType = d?.broadcastType ?? BroadcastType.home;
    _status = d?.status ?? DeviceStatus.monitoring;
    _pointId = d?.pointId;
    _clientId = d?.clientId ?? widget.clientId;
    if (d != null && d.manufacturer.isNotEmpty) {
      _manufacturerChoice =
          broadcastManufacturers.contains(d.manufacturer) ? d.manufacturer : 'other';
      if (_manufacturerChoice == 'other') _customManufacturer.text = d.manufacturer;
    }
    if (_clientId != null) _loadClientName();
  }

  Future<void> _loadClientName() async {
    final client = await ClientService.instance.get(_clientId!);
    if (client != null && mounted) setState(() => _clientName = client.fullName);
  }

  @override
  void dispose() {
    for (final c in [
      _name, _manufacturer, _model, _deviceType, _mac, _ip, _vlan,
      _username, _password, _location, _installDate, _notes, _customManufacturer,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickClient() async {
    final chosen = await pickClient(context, networkId: widget.networkId, selectedId: _clientId);
    if (chosen != null && mounted) {
      setState(() {
        _clientId = chosen.client.id;
        _clientName = chosen.client.fullName;
      });
    }
  }

  Future<void> _newClient() async {
    final id = await Navigator.of(context).push<int>(
        MaterialPageRoute(builder: (_) => ClientFormScreen(networkId: widget.networkId)));
    if (id != null && mounted) {
      setState(() => _clientId = id);
      await _loadClientName();
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final manufacturer = widget.kind == DeviceKind.broadcast
          ? (_manufacturerChoice == 'other' ? _customManufacturer.text : (_manufacturerChoice ?? ''))
          : _manufacturer.text;
      final device = Device(
        id: widget.device?.id,
        uuid: widget.device?.uuid ?? newUuid(),
        networkId: widget.networkId,
        kind: widget.kind,
        clientId: widget.kind == DeviceKind.home ? _clientId : null,
        pointId: _pointId,
        name: _name.text,
        manufacturer: manufacturer,
        deviceType: _deviceType.text,
        model: _model.text,
        macAddress: _mac.text,
        ipAddress: _ip.text,
        vlanId: _vlan.text,
        broadcastType: _broadcastType,
        username: _username.text,
        password: _password.text,
        location: _location.text,
        installDate: _installDate.text,
        status: _status,
        lastCheckDate: widget.device?.lastCheckDate ?? '',
        notes: _notes.text,
      );
      await DeviceService.instance.save(device);
      if (mounted) Navigator.of(context).pop(device);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBroadcast = widget.kind == DeviceKind.broadcast;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing
            ? 'تعديل ${widget.kind.label}'
            : (isBroadcast ? 'إضافة جهاز بث' : 'إضافة جهاز منزلي')),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? 'جارٍ الحفظ' : 'حفظ'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            _section('الربط'),
            if (!isBroadcast) ...[
              AppCard(
                onTap: _pickClient,
                child: Row(children: [
                  const Icon(Icons.person_outline, color: AppColors.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(_clientId == null ? 'اختر العميل (اختياري)' : _clientName,
                        style: TextStyle(
                            color: _clientId == null ? AppColors.muted : null,
                            fontSize: 16)),
                  ),
                  TextButton(onPressed: _newClient, child: const Text('عميل جديد')),
                  const Icon(Icons.search),
                ]),
              ),
              if (_clientId == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6, right: 8),
                  child: Text('العميل اختياري؛ يمكن حفظ الجهاز الآن وإكمال العميل لاحقًا من التعديل.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                ),
              const SizedBox(height: 12),
            ],
            PointPicker(
              networkId: widget.networkId,
              value: _pointId,
              onChanged: (v) => setState(() => _pointId = v),
              label: isBroadcast ? 'النقطة المثبت عليها (اختياري)' : 'نقطة التوزيع (اختياري)',
            ),
            const SizedBox(height: 20),
            _section(isBroadcast ? 'نوع جهاز البث' : 'بيانات الجهاز'),
            if (isBroadcast) ...[
              DropdownButtonFormField<String>(
                initialValue: _manufacturerChoice,
                isExpanded: true,
                decoration: fieldDecoration('نوع الجهاز', icon: Icons.memory),
                items: [
                  for (final m in broadcastManufacturers)
                    DropdownMenuItem(value: m, child: Text(m)),
                  const DropdownMenuItem(value: 'other', child: Text('نوع آخر')),
                ],
                onChanged: (v) => setState(() => _manufacturerChoice = v),
                validator: (v) => v == null ? 'اختر نوع الجهاز.' : null,
              ),
              if (_manufacturerChoice == 'other') ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _customManufacturer,
                  decoration: fieldDecoration('اكتب نوع/شركة الجهاز', icon: Icons.edit_outlined),
                  validator: (val) => validateRequired(val, field: 'نوع الجهاز'),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<BroadcastType>(
                initialValue: _broadcastType,
                decoration: fieldDecoration('طبيعة البث'),
                items: [
                  for (final t in BroadcastType.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) => setState(() => _broadcastType = v ?? BroadcastType.home),
              ),
              const SizedBox(height: 12),
            ] else ...[
              TextFormField(
                controller: _deviceType,
                decoration: fieldDecoration('نوع الجهاز (راوتر، مودم، لاقط…)', icon: Icons.category_outlined),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration(isBroadcast ? 'اسم الجهاز (مثال: لاقط البرج)' : 'اسم الجهاز عند العميل',
                  icon: Icons.badge_outlined),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _model,
              decoration: fieldDecoration('الموديل', icon: Icons.memory_outlined),
            ),
            const SizedBox(height: 20),
            _section('العنوان والشبكة'),
            TextFormField(
              controller: _ip,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: fieldDecoration('عنوان IP', icon: Icons.numbers, hint: '192.168.1.10'),
              validator: v.validateIp,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mac,
              textDirection: TextDirection.ltr,
              decoration: fieldDecoration('عنوان MAC', icon: Icons.fingerprint, hint: 'AA:BB:CC:DD:EE:FF'),
              validator: v.validateMac,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _vlan,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration('VLAN', icon: Icons.lan_outlined),
              validator: v.validateVlan,
            ),
            const SizedBox(height: 20),
            _section('دخول الجهاز'),
            TextFormField(
              controller: _username,
              decoration: fieldDecoration('اسم المستخدم', icon: Icons.person_pin_outlined),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: !_reveal,
              decoration: fieldDecoration('كلمة المرور', icon: Icons.key_outlined).copyWith(
                suffixIcon: IconButton(
                  tooltip: _reveal ? 'إخفاء' : 'إظهار',
                  icon: Icon(_reveal ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _reveal = !_reveal),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text('اسم المستخدم وكلمة المرور يُحفظان مشفّرين على الجهاز.',
                style: TextStyle(color: AppColors.muted, fontSize: 12)),
            const SizedBox(height: 20),
            _section('التفاصيل'),
            TextFormField(
              controller: _location,
              decoration: fieldDecoration('الموقع التفصيلي', icon: Icons.place_outlined),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _installDate,
              readOnly: true,
              onTap: () async {
                final date = await pickDate(context,
                    initial: DateTime.tryParse(_installDate.text), label: 'تاريخ التركيب');
                if (date != null) setState(() => _installDate.text = date);
              },
              decoration: fieldDecoration('تاريخ التركيب', icon: Icons.event_outlined,
                  suffix: const Icon(Icons.calendar_month)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<DeviceStatus>(
              initialValue: _status,
              isExpanded: true,
              decoration: fieldDecoration('الحالة', icon: Icons.flag_outlined),
              items: [
                for (final s in DeviceStatus.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (s) => setState(() => _status = s ?? DeviceStatus.monitoring),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Text(title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.cyan)),
      );
}
