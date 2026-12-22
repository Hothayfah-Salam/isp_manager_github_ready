import 'dart:io';

import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../utils/active_network.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import '../utils/validators.dart';
import 'device_qr.dart';

/// Equipment types offered in the form. "Other" lets the user type any name.
const deviceTypes = <String>[
  'راوتر',
  'سويتش',
  'أكسس بوينت',
  'نانو ستيشن',
  'باور بيم',
  'مودم',
  'محول PoE',
];
const _otherType = 'نوع آخر';

/// Add or edit a network device: type, model, MAC, IP, VLAN and name.
/// Pops with the new device id when a device was created, or `true` when an
/// existing one was updated.
class DeviceFormScreen extends StatefulWidget {
  final Device? device;
  final int? networkId;
  const DeviceFormScreen({super.key, this.device, this.networkId});

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _customType;
  late final TextEditingController _model;
  late final TextEditingController _mac;
  late final TextEditingController _ip;
  late final TextEditingController _vlan;
  late final TextEditingController _name;
  late final TextEditingController _password;
  late final TextEditingController _notes;
  late String _type;
  late DeviceStatus _status;
  late int _networkId;
  bool _obscure = true;
  bool _saving = false;

  bool get _isEdit => widget.device != null;

  @override
  void initState() {
    super.initState();
    final d = widget.device;
    _networkId = d?.networkId ?? widget.networkId ?? ActiveNetwork.id ?? 1;
    final known = d != null && deviceTypes.contains(d.deviceType);
    _type = d == null || d.deviceType.isEmpty
        ? deviceTypes.first
        : (known ? d.deviceType : _otherType);
    _customType = TextEditingController(text: known ? '' : d?.deviceType ?? '');
    _model = TextEditingController(text: d?.model ?? '');
    _mac = TextEditingController(text: d?.macAddress ?? '');
    _ip = TextEditingController(text: d?.ipAddress ?? '');
    _vlan = TextEditingController(text: d?.vlanId ?? '');
    _name = TextEditingController(text: d?.deviceName ?? '');
    _password = TextEditingController(text: d?.password ?? '');
    _notes = TextEditingController(text: d?.notes ?? '');
    _status = d?.status ?? DeviceStatus.active;
  }

  @override
  void dispose() {
    for (final c in [
      _customType,
      _model,
      _mac,
      _ip,
      _vlan,
      _name,
      _password,
      _notes
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v, String label) =>
      (v ?? '').trim().isEmpty ? 'أدخل $label' : null;

  Future<void> _scanMac() async {
    final raw = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScanTextScreen()));
    if (raw == null) return;
    final match =
        RegExp(r'(?:[0-9A-Fa-f]{2}[:\-]?){5}[0-9A-Fa-f]{2}').firstMatch(raw);
    final mac = match == null ? null : normalizeMac(match.group(0)!);
    if (mac == null) {
      if (mounted) {
        showSnack(context, 'لم يُعثر على عنوان MAC في الباركود.', error: true);
      }
      return;
    }
    setState(() => _mac.text = mac);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final old = widget.device;
    final type = _type == _otherType ? _customType.text.trim() : _type;
    final device = Device(
      id: old?.id,
      networkId: _networkId,
      deviceType: type,
      deviceName: _name.text.trim(),
      model: _model.text.trim(),
      macAddress: normalizeMac(_mac.text) ?? '',
      ipAddress: normalizeIp(_ip.text) ?? '',
      vlanId: _vlan.text.trim(),
      password: _password.text,
      notes: _notes.text.trim(),
      status: _status,
      broadcastType: old?.broadcastType ?? BroadcastType.home,
      customerName: old?.customerName ?? '',
      phone: old?.phone ?? '',
      location: old?.location ?? '',
      installDate: old?.installDate ?? formatDate(DateTime.now()),
      pointId: old?.pointId,
      clientId: old?.clientId,
      statusChangedAt: old?.statusChangedAt ?? '',
    );
    try {
      int? newId;
      if (old == null) {
        newId = await DbHelper.instance.insert(device);
      } else {
        await DbHelper.instance.update(device);
      }
      if (mounted) Navigator.of(context).pop(newId ?? true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذر حفظ الجهاز: ${friendlyError(e)}', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mobile = Platform.isAndroid || Platform.isIOS;
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'تعديل الجهاز' : 'إضافة جهاز للشبكة')),
      body: Form(
        key: _formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: fieldDecoration('نوع الجهاز', icon: Icons.category_outlined),
              items: [
                for (final t in [...deviceTypes, _otherType])
                  DropdownMenuItem(value: t, child: Text(t))
              ],
              onChanged: (v) => setState(() => _type = v ?? deviceTypes.first)),
          if (_type == _otherType) ...[
            const SizedBox(height: 10),
            TextFormField(
                controller: _customType,
                decoration: fieldDecoration('اكتب نوع الجهاز'),
                validator: (v) => _required(v, 'نوع الجهاز')),
          ],
          const SizedBox(height: 10),
          TextFormField(
              controller: _model,
              decoration: fieldDecoration('الموديل', icon: Icons.memory),
              validator: (v) => _required(v, 'الموديل')),
          const SizedBox(height: 10),
          TextFormField(
              controller: _mac,
              textDirection: TextDirection.ltr,
              decoration: fieldDecoration('عنوان MAC',
                  icon: Icons.devices,
                  hint: 'XX:XX:XX:XX:XX:XX',
                  suffix: mobile
                      ? IconButton(
                          tooltip: 'مسح باركود',
                          icon: const Icon(Icons.qr_code_scanner),
                          onPressed: _scanMac)
                      : null),
              validator: (v) => normalizeMac(v ?? '') == null
                  ? 'أدخل عنوان MAC بصيغة صحيحة'
                  : null),
          const SizedBox(height: 10),
          TextFormField(
              controller: _ip,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration('عنوان IP', icon: Icons.lan),
              validator: (v) =>
                  normalizeIp(v ?? '') == null ? 'أدخل عنوان IP صحيحًا' : null),
          const SizedBox(height: 10),
          TextFormField(
              controller: _vlan,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration('رقم الفيلان (VLAN)',
                  icon: Icons.settings_ethernet, hint: '1 إلى 4094'),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return null;
                final n = int.tryParse(t);
                return n == null || n < 1 || n > 4094
                    ? 'رقم VLAN بين 1 و4094'
                    : null;
              }),
          const SizedBox(height: 10),
          TextFormField(
              controller: _name,
              decoration: fieldDecoration('اسم الجهاز', icon: Icons.label_outline),
              validator: (v) => _required(v, 'اسم الجهاز')),
          const SizedBox(height: 10),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('حقول إضافية (اختيارية)'),
            children: [
              TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: fieldDecoration('كلمة مرور الجهاز',
                      icon: Icons.lock_outline,
                      suffix: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () => setState(() => _obscure = !_obscure)))),
              const SizedBox(height: 10),
              DropdownButtonFormField<DeviceStatus>(
                  initialValue: _status,
                  decoration: fieldDecoration('حالة الجهاز'),
                  items: [
                    for (final s in DeviceStatus.values)
                      DropdownMenuItem(value: s, child: Text(statusText(s)))
                  ],
                  onChanged: (v) =>
                      setState(() => _status = v ?? DeviceStatus.active)),
              const SizedBox(height: 10),
              TextFormField(
                  controller: _notes,
                  maxLines: 3,
                  decoration: fieldDecoration('ملاحظات')),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
              height: 50,
              child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                  label: const Text('حفظ الجهاز'))),
        ]),
      ),
    );
  }
}
