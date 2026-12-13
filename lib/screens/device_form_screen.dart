import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class DeviceFormScreen extends StatefulWidget {
  final Device? device;
  const DeviceFormScreen({super.key, this.device});

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  static const _types = ['راوتر', 'سويتش', 'نقطة وصول', 'نانو/لاقط'];
  static final _ipRegex =
      RegExp(r'^((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)$');

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ssid;
  late final TextEditingController _vlan;
  late final TextEditingController _ip;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late final TextEditingController _location;
  late final TextEditingController _phone;
  late String _type;
  late DateTime _installDate;
  bool _obscure = true;
  bool _saving = false;

  bool get _isEdit => widget.device != null;

  @override
  void initState() {
    super.initState();
    final d = widget.device;
    _ssid = TextEditingController(text: d?.ssid ?? '');
    _vlan = TextEditingController(text: d?.vlanId ?? '');
    _ip = TextEditingController(text: d?.ipAddress ?? '');
    _user = TextEditingController(text: d?.username ?? '');
    _pass = TextEditingController(text: d?.password ?? '');
    _location = TextEditingController(text: d?.location ?? '');
    _phone = TextEditingController(text: d?.clientPhone ?? '');
    _type = d?.deviceType ?? _types.first;
    _installDate = DateTime.tryParse(d?.installDate ?? '') ?? DateTime.now();
  }

  @override
  void dispose() {
    for (final c in [_ssid, _vlan, _ip, _user, _pass, _location, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v, String label) =>
      (v == null || v.trim().isEmpty) ? 'الرجاء إدخال $label' : null;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _installDate,
      firstDate: DateTime(2010),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _installDate = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final old = widget.device;
      final device = Device(
        id: old?.id,
        ssid: _ssid.text.trim(),
        vlanId: _vlan.text.trim(),
        ipAddress: _ip.text.trim(),
        username: _user.text.trim(),
        password: _pass.text,
        location: _location.text.trim(),
        clientPhone: _phone.text.trim(),
        deviceType: _type,
        installDate: formatDate(_installDate),
        lastBytesTotal: old?.lastBytesTotal ?? 0,
        // New devices start their "idle clock" from the moment they are added.
        lastActiveDate: old?.lastActiveDate ?? DateTime.now().toIso8601String(),
      );
      if (old == null) {
        await DbHelper.instance.insert(device);
      } else {
        await DbHelper.instance.update(device);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'تعذر حفظ الجهاز: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final types = _types.contains(_type) ? _types : [..._types, _type];

    final fields = <Widget>[
      TextFormField(
        controller: _ssid,
        decoration:
            fieldDecoration('اسم الجهاز / الشبكة (SSID)', icon: Icons.wifi),
        validator: (v) => _required(v, 'اسم الجهاز'),
      ),
      TextFormField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('رقم هاتف العميل', icon: Icons.phone),
        validator: (v) {
          final r = _required(v, 'رقم الهاتف');
          if (r != null) return r;
          if (!RegExp(r'^[+\d\s-]{6,}$').hasMatch(v!.trim())) {
            return 'رقم هاتف غير صالح';
          }
          return null;
        },
      ),
      TextFormField(
        controller: _ip,
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('عنوان IP الثابت',
            icon: Icons.lan, hint: '192.168.88.10'),
        validator: (v) {
          final r = _required(v, 'عنوان IP');
          if (r != null) return r;
          if (!_ipRegex.hasMatch(v!.trim())) return 'عنوان IP غير صالح';
          return null;
        },
      ),
      TextFormField(
        controller: _vlan,
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('رقم VLAN', icon: Icons.account_tree),
        validator: (v) {
          final r = _required(v, 'رقم VLAN');
          if (r != null) return r;
          final n = int.tryParse(v!.trim());
          if (n == null || n < 1 || n > 4094)
            return 'VLAN يجب أن يكون بين 1 و 4094';
          return null;
        },
      ),
      TextFormField(
        controller: _user,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('اسم مستخدم الجهاز', icon: Icons.person),
        validator: (v) => _required(v, 'اسم المستخدم'),
      ),
      TextFormField(
        controller: _pass,
        obscureText: _obscure,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration(
          'كلمة مرور الجهاز',
          icon: Icons.lock,
          suffix: IconButton(
            icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        validator: (v) =>
            (v == null || v.isEmpty) ? 'الرجاء إدخال كلمة المرور' : null,
      ),
      TextFormField(
        controller: _location,
        decoration:
            fieldDecoration('موقع التركيب / العنوان', icon: Icons.location_on),
        validator: (v) => _required(v, 'الموقع'),
      ),
      DropdownButtonFormField<String>(
        // ignore: deprecated_member_use
        value: _type,
        decoration: fieldDecoration('نوع الجهاز', icon: Icons.category),
        dropdownColor: AppColors.card,
        items: types
            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
            .toList(),
        onChanged: (v) => setState(() => _type = v ?? _type),
      ),
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _pickDate,
        child: InputDecorator(
          decoration: fieldDecoration('تاريخ التركيب', icon: Icons.event),
          child: Text(formatDate(_installDate)),
        ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'تعديل الجهاز' : 'إضافة جهاز جديد')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Centered(
          maxWidth: 900,
          child: Form(
            key: _formKey,
            child: LayoutBuilder(builder: (context, c) {
              const gap = 16.0;
              final twoCols = c.maxWidth >= 720;
              final w = twoCols ? (c.maxWidth - gap) / 2 : c.maxWidth;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final f in fields) SizedBox(width: w, child: f),
                    ],
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save),
                      label: Text(_isEdit ? 'حفظ التعديلات' : 'حفظ الجهاز'),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}
