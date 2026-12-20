import 'dart:io';

import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class DeviceFormScreen extends StatefulWidget {
  final Device? device;
  final int? networkId;
  const DeviceFormScreen({super.key, this.device, this.networkId});

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ipAddress;
  late final TextEditingController _macAddress;
  late final TextEditingController _vlan;
  late final TextEditingController _customer;
  late final TextEditingController _phone;
  late final TextEditingController _location;
  late final TextEditingController _model;
  late final TextEditingController _password;
  late final TextEditingController _notes;
  late DateTime _installDate;
  late DeviceStatus _status;
  late BroadcastType _broadcastType;
  List<Network> _networks = [];
  List<Map<String, Object?>> _points = [];
  int _networkId = 1;
  int? _siteId;
  bool _obscurePassword = true;
  bool _saving = false;

  bool get _isEdit => widget.device != null;

  @override
  void initState() {
    super.initState();
    final device = widget.device;
    _ipAddress = TextEditingController(text: device?.ipAddress ?? '');
    _macAddress = TextEditingController(text: device?.macAddress ?? '');
    _vlan = TextEditingController(text: device?.vlanId ?? '');
    _customer = TextEditingController(text: device?.customerName ?? '');
    _phone = TextEditingController(text: device?.phone ?? '');
    _location = TextEditingController(text: device?.location ?? '');
    _model = TextEditingController(text: device?.model ?? '');
    _password = TextEditingController(text: device?.password ?? '');
    _notes = TextEditingController(text: device?.notes ?? '');
    _installDate =
        DateTime.tryParse(device?.installDate ?? '') ?? DateTime.now();
    _status = device?.status ?? DeviceStatus.monitoring;
    _broadcastType = device?.broadcastType ?? BroadcastType.home;
    _networkId = device?.networkId ?? widget.networkId ?? 1;
    _siteId = device?.siteId;
    _loadNetworks();
  }

  Future<void> _loadNetworks() async {
    final networks = await DbHelper.instance.getNetworks();
    if (!mounted) return;
    setState(() {
      _networks = networks;
      if (!networks.any((network) => network.id == _networkId)) {
        _networkId = networks.isEmpty ? 1 : networks.first.id!;
      }
    });
    final points = await DistributionService.instance.getPoints(_networkId);
    if (!mounted) return;
    setState(() {
      _points = points;
      if (!_points.any((point) => point['id'] == _siteId)) _siteId = null;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _ipAddress,
      _macAddress,
      _vlan,
      _customer,
      _phone,
      _location,
      _model,
      _password,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? 'الرجاء إدخال $label' : null;

  String? _validateIp(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty || InternetAddress.tryParse(input) != null) return null;
    return 'أدخل عنوان IP صحيحًا';
  }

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
          networkId: _networkId,
          siteId: _siteId,
        ipAddress: _ipAddress.text.trim(),
        macAddress: _macAddress.text.trim(),
        broadcastType: _broadcastType,
        vlanId: _vlan.text.trim(),
        customerName: _customer.text.trim(),
        phone: _phone.text.trim(),
        location: _location.text.trim(),
        model: _model.text.trim(),
        password: _password.text,
        installDate: formatDate(_installDate),
        status: _status,
        notes: _notes.text.trim(),
      );
      if (old == null) {
        await DbHelper.instance.insert(device);
      } else {
        await DbHelper.instance.update(device);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'تعذر حفظ الجهاز: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = <Widget>[
      DropdownButtonFormField<int>(
        initialValue: _networks.any((network) => network.id == _networkId)
            ? _networkId
            : null,
        decoration: fieldDecoration('الشبكة', icon: Icons.wifi_tethering),
        dropdownColor: AppColors.card,
        items: _networks
            .map((network) => DropdownMenuItem(
                  value: network.id!,
                  child: Text(network.name),
                ))
            .toList(),
        onChanged: (value) {
          if (value != null) {
            setState(() {
              _networkId = value;
              _siteId = null;
              _points = [];
            });
            _loadNetworks();
          }
        },
        validator: (value) => value == null ? 'أضف شبكة أولًا' : null,
      ),
      DropdownButtonFormField<int?>(
        initialValue: _points.any((point) => point['id'] == _siteId) ? _siteId : null,
        decoration: fieldDecoration('نقطة البث / الموقع (اختياري)', icon: Icons.hub_outlined),
        dropdownColor: AppColors.card,
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('غير محددة')),
          ..._points.map((point) => DropdownMenuItem<int?>(
                value: point['id'] as int,
                child: Text('${point['pointNumber'] ?? ''} ${point['name']}'),
              )),
        ],
        onChanged: (value) => setState(() => _siteId = value),
      ),
      TextFormField(
        controller: _ipAddress,
        keyboardType: TextInputType.url,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('عنوان IP الجهاز', icon: Icons.router),
        validator: _validateIp,
      ),
      TextFormField(
        controller: _macAddress,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('عنوان MAC (اختياري)', icon: Icons.devices),
        validator: (value) {
          final input = value?.trim() ?? '';
          if (input.isEmpty) return null;
          final normalized = input.replaceAll('-', ':');
          return RegExp(r'^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$')
                  .hasMatch(normalized)
              ? null
              : 'أدخل عنوان MAC بصيغة صحيحة';
        },
      ),
      DropdownButtonFormField<BroadcastType>(
        initialValue: _broadcastType,
        decoration: fieldDecoration('نوع البث', icon: Icons.wifi_tethering),
        dropdownColor: AppColors.card,
        items: BroadcastType.values
            .map((type) => DropdownMenuItem(
                  value: type,
                  child: Text(type.label),
                ))
            .toList(),
        onChanged: (value) {
          if (value != null) setState(() => _broadcastType = value);
        },
      ),
      TextFormField(
        controller: _vlan,
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('رقم VLAN', icon: Icons.account_tree),
        validator: (value) {
          final input = value?.trim() ?? '';
          if (input.isEmpty) return null;
          final number = int.tryParse(input);
          if (number == null || number < 1 || number > 4094) {
            return 'VLAN يجب أن يكون بين 1 و 4094';
          }
          return null;
        },
      ),
      TextFormField(
        controller: _customer,
        decoration: fieldDecoration('اسم العميل', icon: Icons.person),
        validator: (value) => _required(value, 'اسم العميل'),
      ),
      TextFormField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('رقم الهاتف (اختياري)', icon: Icons.phone),
      ),
      TextFormField(
        controller: _location,
        decoration:
            fieldDecoration('مكان / قطاع التركيب', icon: Icons.location_on),
        validator: (value) => _required(value, 'مكان التركيب'),
      ),
      TextFormField(
        controller: _model,
        decoration: fieldDecoration('نوع / موديل الجهاز',
            icon: Icons.category, hint: 'أدخل أي موديل تريده'),
        validator: (value) => _required(value, 'نوع أو موديل الجهاز'),
      ),
      TextFormField(
        controller: _password,
        obscureText: _obscurePassword,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.visiblePassword,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration(
          'كلمة مرور الجهاز (اختياري)',
          icon: Icons.lock_outline,
          suffix: IconButton(
            tooltip:
                _obscurePassword ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            icon: Icon(
              _obscurePassword ? Icons.visibility : Icons.visibility_off,
            ),
          ),
        ),
      ),
      DropdownButtonFormField<DeviceStatus>(
        initialValue: _status,
        decoration: fieldDecoration('حالة الجهاز', icon: Icons.fact_check),
        dropdownColor: AppColors.card,
        items: DeviceStatus.values.map((status) {
          return DropdownMenuItem(
            value: status,
            child: Text(statusText(status)),
          );
        }).toList(),
        onChanged: (status) {
          if (status != null) setState(() => _status = status);
        },
      ),
      TextFormField(
        controller: _notes,
        minLines: 2,
        maxLines: 4,
        decoration:
            fieldDecoration('ملاحظات إضافية (اختياري)', icon: Icons.notes),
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
            child: LayoutBuilder(builder: (context, constraints) {
              const gap = 16.0;
              final twoColumns = constraints.maxWidth >= 720;
              final fieldWidth = twoColumns
                  ? (constraints.maxWidth - gap) / 2
                  : constraints.maxWidth;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var index = 0; index < fields.length; index++)
                        SizedBox(
                          width: index >= 7 ? constraints.maxWidth : fieldWidth,
                          child: fields[index],
                        ),
                      SizedBox(
                        width: constraints.maxWidth,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: _pickDate,
                          child: InputDecorator(
                            decoration: fieldDecoration('تاريخ التسجيل',
                                icon: Icons.event),
                            child: Text(formatDate(_installDate)),
                          ),
                        ),
                      ),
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
