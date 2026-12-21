import 'dart:io';

import 'package:flutter/material.dart';

import '../models/client_model.dart';
import '../models/device_model.dart';
import '../models/network_model.dart';
import '../services/clients_service.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/active_network.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import '../utils/validators.dart';
import '../widgets/area_point_picker.dart';
import 'clients_screen.dart';
import 'device_qr.dart';

class DeviceFormScreen extends StatefulWidget {
  final Device? device;
  final int? networkId;
  /// Quick mode shows only the customer's name and phone; everything else
  /// gets neutral defaults and can be completed later.
  final bool quick;
  final int? pointId;
  const DeviceFormScreen(
      {super.key, this.device, this.networkId, this.quick = false, this.pointId});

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
  int _networkId = 1;
  bool _obscurePassword = true;
  int? _pointId;
  int? _areaId;
  int? _clientId;
  List<Client> _clients = [];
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
    _networkId = device?.networkId ?? widget.networkId ?? ActiveNetwork.id ?? 1;
    _pointId = device?.pointId ?? widget.pointId;
    _clientId = device?.clientId;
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
    await _loadClients();
  }

  Future<void> _loadClients() async {
    final clients = await ClientsService.instance.getClients(_networkId);
    if (!mounted) return;
    setState(() {
      _clients = clients;
      if (!clients.any((c) => c.id == _clientId)) _clientId = null;
    });
  }

  void _applyClient(Client? client) {
    setState(() => _clientId = client?.id);
    if (client == null) return;
    _customer.text = client.fullName;
    _phone.text = client.phone;
    if (client.pointId != null && _pointId == null) {
      _pointId = client.pointId;
    }
  }

  Future<void> _scanMac() async {
    final raw = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScanTextScreen()));
    if (raw == null) return;
    final match = RegExp(r'(?:[0-9A-Fa-f]{2}[:\-]?){5}[0-9A-Fa-f]{2}').firstMatch(raw);
    final mac = match == null ? null : normalizeMac(match.group(0)!);
    if (mac == null) {
      if (mounted) {
        showSnack(context, 'لم يُعثر على عنوان MAC في الباركود.', error: true);
      }
      return;
    }
    setState(() => _macAddress.text = mac);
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
    if (input.isEmpty || normalizeIp(input) != null) return null;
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

  Future<String> _pointLabel() async {
    final id = _pointId;
    if (id == null) return 'غير محدد';
    final point = await DistributionService.instance.getPoint(id, _networkId);
    return point == null ? 'غير محدد' : '${point['name']}';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final old = widget.device;
      final device = Device(
        id: old?.id,
        networkId: _networkId,
        pointId: _pointId,
        clientId: _clientId,
        ipAddress: normalizeIp(_ipAddress.text) ?? '',
        macAddress: normalizeMac(_macAddress.text) ?? '',
        broadcastType: _broadcastType,
        vlanId: _vlan.text.trim(),
        customerName: _customer.text.trim(),
        phone: _phone.text.trim(),
        location: _location.text.trim().isEmpty && widget.quick
            ? await _pointLabel()
            : _location.text.trim(),
        model: _model.text.trim().isEmpty && widget.quick
            ? 'غير محدد'
            : _model.text.trim(),
        password: _password.text,
        installDate: formatDate(_installDate),
        status: _status,
        notes: _notes.text.trim(),
      );
      int? newId;
      if (old == null) {
        newId = await DbHelper.instance.insert(device);
      } else {
        await DbHelper.instance.update(device);
      }
      if (!mounted) return;
      Navigator.of(context).pop(widget.quick ? newId : true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'تعذر حفظ الجهاز: ${friendlyError(error)}',
          error: true);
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
          if (value != null) setState(() => _networkId = value);
        },
        validator: (value) => value == null ? 'أضف شبكة أولًا' : null,
      ),
      AreaPointPicker(
        networkId: _networkId,
        areaId: _areaId,
        pointId: _pointId,
        onChanged: (area, point) {
          _areaId = area;
          _pointId = point;
          if (point != null && _location.text.trim().isEmpty) {
            _pointLabel().then((label) {
              if (mounted && _location.text.trim().isEmpty) {
                setState(() => _location.text = label);
              }
            });
          }
        },
      ),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<int?>(
            key: ValueKey('client-$_networkId-$_clientId-${_clients.length}'),
            initialValue: _clients.any((c) => c.id == _clientId) ? _clientId : null,
            isExpanded: true,
            decoration: fieldDecoration('العميل (اختياري)', icon: Icons.person_search),
            dropdownColor: AppColors.card,
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('بدون عميل')),
              for (final c in _clients)
                DropdownMenuItem<int?>(
                    value: c.id,
                    child: Text('${c.fullName}${c.phone.isEmpty ? '' : ' — ${c.phone}'}',
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (id) =>
                _applyClient(_clients.where((c) => c.id == id).firstOrNull),
          ),
        ),
        IconButton(
          tooltip: 'عميل جديد',
          icon: const Icon(Icons.person_add_alt_1, color: AppColors.cyan),
          onPressed: () async {
            final created = await showClientDialog(context,
                networkId: _networkId, pointId: _pointId);
            if (created == null) return;
            await _loadClients();
            _applyClient(created);
          },
        ),
      ]),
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
        decoration: fieldDecoration('عنوان MAC (اختياري)',
            icon: Icons.devices,
            suffix: (Platform.isAndroid || Platform.isIOS)
                ? IconButton(
                    tooltip: 'مسح باركود',
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scanMac)
                : null),
        validator: (value) {
          final input = value?.trim() ?? '';
          if (input.isEmpty) return null;
          return normalizeMac(input) == null
              ? 'أدخل عنوان MAC بصيغة صحيحة'
              : null;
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

    final quickFields = <Widget>[
      TextFormField(
        controller: _customer,
        autofocus: true,
        decoration: fieldDecoration('اسم العميل', icon: Icons.person),
        validator: (value) => _required(value, 'اسم العميل'),
      ),
      TextFormField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        decoration: fieldDecoration('رقم الجوال', icon: Icons.phone),
      ),
    ];
    final shown = widget.quick ? quickFields : fields;
    return Scaffold(
      appBar: AppBar(
          title: Text(_isEdit
              ? 'تعديل الجهاز'
              : widget.quick
                  ? 'إضافة عميل وجهاز جديد'
                  : 'إضافة جهاز جديد')),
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
                      for (var index = 0; index < shown.length; index++)
                        SizedBox(
                          width: widget.quick || index <= 2 || index >= 9
                              ? constraints.maxWidth
                              : fieldWidth,
                          child: shown[index],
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
