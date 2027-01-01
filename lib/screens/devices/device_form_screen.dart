import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class DeviceFormScreen extends StatefulWidget {
  final int networkId;
  final DeviceKind kind;
  final Device? device;
  final int? clientId;

  /// Prefilled customer name/phone copied onto the device (home devices).
  final String? clientName;
  final String? clientPhone;

  /// When true the form always records a broadcast device (used by the
  /// home form's "add a new broadcast device" shortcut), so the nature
  /// picker is hidden and streets/broadcast is preselected.
  final bool lockToBroadcast;
  const DeviceFormScreen({
    super.key,
    required this.networkId,
    required this.kind,
    this.device,
    this.clientId,
    this.clientName,
    this.clientPhone,
    this.lockToBroadcast = false,
  });

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  final _formKey = GlobalKey<FormState>();

  // Broadcast-device fields.
  String? _manufacturerChoice;
  late final TextEditingController _customManufacturer;
  late final TextEditingController _name;
  late final TextEditingController _model;
  late final TextEditingController _mac;
  late final TextEditingController _ip;
  late final TextEditingController _vlan;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _location;
  late final TextEditingController _installDate;
  late final TextEditingController _notes;
  BroadcastType _broadcastType = BroadcastType.home;
  DeviceStatus _status = DeviceStatus.monitoring;
  int? _pointId;
  bool _reveal = false;

  // Home-device fields: customer name, phone, area and the linked
  // broadcast device — nothing else (owner request).
  late final TextEditingController _clientNameField;
  late final TextEditingController _clientPhoneField;
  late final TextEditingController _broadcastSearch;
  int? _clientId;
  int? _areaId;
  int? _broadcastDeviceId;
  String _broadcastDeviceLabel = '';

  bool _saving = false;

  bool get _editing => widget.device != null;

  /// General add flow: the selected broadcast nature determines whether the
  /// saved row is a home device or a streets/broadcast device.
  bool get _chooseByNature =>
      widget.device == null &&
      widget.clientId == null &&
      widget.clientName == null &&
      !widget.lockToBroadcast;

  DeviceKind get _effectiveKind {
    if (widget.device != null) return widget.device!.kind;
    if (_chooseByNature) {
      return _broadcastType == BroadcastType.home
          ? DeviceKind.home
          : DeviceKind.broadcast;
    }
    return widget.kind;
  }

  bool get _isBroadcast => _effectiveKind == DeviceKind.broadcast;

  @override
  void initState() {
    super.initState();
    final d = widget.device;
    _customManufacturer = TextEditingController();
    _name = TextEditingController(text: d?.name ?? '');
    _model = TextEditingController(text: d?.model ?? '');
    _mac = TextEditingController(text: d?.macAddress ?? '');
    _ip = TextEditingController(text: d?.ipAddress ?? '');
    _vlan = TextEditingController(text: d?.vlanId ?? '');
    _username = TextEditingController(text: d?.username ?? '');
    _password = TextEditingController(text: d?.password ?? '');
    _location = TextEditingController(text: d?.location ?? '');
    _installDate = TextEditingController(
      text: d?.installDate ?? formatDate(DateTime.now()),
    );
    _notes = TextEditingController(text: d?.notes ?? '');
    _clientNameField = TextEditingController(
      text: d?.clientName ?? widget.clientName ?? '',
    );
    _clientPhoneField = TextEditingController(
      text: d?.clientPhone ?? widget.clientPhone ?? '',
    );
    _broadcastSearch = TextEditingController();
    _broadcastType = d?.broadcastType ?? BroadcastType.home;
    if (widget.lockToBroadcast) _broadcastType = BroadcastType.streets;
    _status = d?.status ?? DeviceStatus.monitoring;
    _pointId = d?.pointId;
    _clientId = d?.clientId ?? widget.clientId;
    _broadcastDeviceId = d?.broadcastDeviceId;
    if (d != null && d.manufacturer.isNotEmpty) {
      final storedManufacturer = d.manufacturer == 'VBNT'
          ? 'UBNT'
          : d.manufacturer;
      _manufacturerChoice = broadcastManufacturers.contains(storedManufacturer)
          ? storedManufacturer
          : 'other';
      if (_manufacturerChoice == 'other') {
        _customManufacturer.text = d.manufacturer;
      }
    }
    if (_clientId != null) _loadClient();
    if (_broadcastDeviceId != null) _loadBroadcastLabel();
  }

  Future<void> _loadClient() async {
    final client = await ClientService.instance.get(_clientId!);
    if (client != null && mounted) {
      setState(() {
        // The client record is the source of truth. A device may carry an
        // older copied snapshot; never let it overwrite the client on save.
        _clientNameField.text = client.fullName;
        _clientPhoneField.text = client.phone;
        _areaId ??= client.areaId;
      });
    }
  }

  Future<void> _pickHomeClient() async {
    final chosen = await pickClient(
      context,
      networkId: widget.networkId,
      selectedId: _clientId,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _clientId = chosen.client.id;
      _clientNameField.text = chosen.client.fullName;
      _clientPhoneField.text = chosen.client.phone;
      _areaId = chosen.client.areaId;
    });
  }

  Future<void> _loadBroadcastLabel() async {
    final linked = await DeviceService.instance.get(_broadcastDeviceId!);
    if (linked != null && mounted) {
      setState(() => _broadcastDeviceLabel = DeviceService.displayName(linked));
    }
  }

  @override
  void dispose() {
    for (final c in [
      _customManufacturer,
      _name,
      _model,
      _mac,
      _ip,
      _vlan,
      _username,
      _password,
      _location,
      _installDate,
      _notes,
      _clientNameField,
      _clientPhoneField,
      _broadcastSearch,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Opens the broadcast-device form immediately; on save the new device is
  /// selected automatically and linked to this home device.
  Future<void> _addBroadcastDevice() async {
    final created = await Navigator.of(context).push<Device>(
      MaterialPageRoute(
        builder: (_) => DeviceFormScreen(
          networkId: widget.networkId,
          kind: DeviceKind.broadcast,
          lockToBroadcast: true,
        ),
      ),
    );
    if (created?.id != null && mounted) {
      setState(() {
        _broadcastDeviceId = created!.id;
        _broadcastDeviceLabel = DeviceService.displayName(created);
      });
    }
  }

  /// Links the selected client, an existing client found by phone, or creates
  /// a new client from the entered name/phone.
  Future<int?> _resolveClientId() async {
    final name = _clientNameField.text.trim();
    final phone = _clientPhoneField.text.trim();
    if (name.isEmpty && phone.isEmpty) return _clientId;
    if (_clientId != null) {
      final existing = await ClientService.instance.get(_clientId!);
      if (existing != null) return existing.id;
    }
    final byPhone = phone.isEmpty
        ? null
        : await ClientService.instance.findByPhone(widget.networkId, phone);
    if (byPhone != null) return byPhone.id;
    return ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: widget.networkId,
        fullName: name,
        phone: phone,
        areaId: _areaId,
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final kind = _effectiveKind;
      final old = widget.device;
      final clientId = kind == DeviceKind.home
          ? await _resolveClientId()
          : null;
      if (kind == DeviceKind.home && clientId == null) {
        throw ArgumentError('اختر عميلًا موجودًا أو أدخل اسمه ورقمه أولًا.');
      }
      final manufacturer = _manufacturerChoice == 'other'
          ? _customManufacturer.text
          : (_manufacturerChoice ?? old?.manufacturer ?? '');
      final customerName = _clientNameField.text.trim();
      final device = Device(
        id: old?.id,
        uuid: old?.uuid ?? newUuid(),
        networkId: widget.networkId,
        kind: kind,
        clientId: clientId,
        pointId: _pointId,
        broadcastDeviceId: kind == DeviceKind.home ? _broadcastDeviceId : null,
        clientName: kind == DeviceKind.home ? customerName : '',
        clientPhone: kind == DeviceKind.home ? _clientPhoneField.text : '',
        name: kind == DeviceKind.home ? customerName : _name.text,
        manufacturer: manufacturer,
        deviceType: kind == DeviceKind.home && _name.text.trim().isNotEmpty
            ? _name.text.trim()
            : (old?.deviceType ?? ''),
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
        lastCheckDate: old?.lastCheckDate ?? '',
        notes: _notes.text,
      );
      final savedId = await DeviceService.instance.save(device);
      // Pop with the persisted row so callers (a new home device linking to
      // this broadcast device) receive the real database id.
      final saved = await DeviceService.instance.get(savedId);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing
              ? 'تعديل ${widget.kind.label}'
              : (_isBroadcast ? 'إضافة جهاز بث' : 'إضافة جهاز منزلي'),
        ),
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
            if (_chooseByNature) ...[
              _natureSection(),
              const SizedBox(height: 20),
            ],
            if (!_isBroadcast) ..._homeFields(),
            ..._broadcastFields(),
          ],
        ),
      ),
    );
  }

  /// Nature picker: منزلي rows are stored as home devices and شوارع rows as
  /// broadcast devices; both use the same technical details form.
  Widget _natureSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _section('طبيعة البث'),
      SegmentedButton<BroadcastType>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: BroadcastType.home,
            label: Text('منزلي'),
            icon: Icon(Icons.home_outlined),
          ),
          ButtonSegment(
            value: BroadcastType.streets,
            label: Text('شوارع'),
            icon: Icon(Icons.cell_tower),
          ),
        ],
        selected: {_broadcastType},
        onSelectionChanged: (s) => setState(() => _broadcastType = s.first),
      ),
      const SizedBox(height: 8),
      Text(
        _broadcastType == BroadcastType.home
            ? 'سيُحفظ الجهاز ضمن الأجهزة المنزلية ويرتبط بالعميل المحدد أدناه.'
            : 'سيُحفظ الجهاز ضمن أجهزة البث باستخدام حقول البيانات نفسها.',
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      ),
    ],
  );

  /// Customer assignment for home devices. Existing clients can be searched
  /// by name or phone; entering a new name and phone creates a client on save.
  List<Widget> _homeFields() => [
    OutlinedButton.icon(
      onPressed: _pickHomeClient,
      icon: const Icon(Icons.person_search_outlined),
      label: Text(
        _clientId == null
            ? 'ابحث عن عميل بالاسم أو الرقم'
            : 'تغيير العميل المرتبط',
      ),
    ),
    if (_clientId != null)
      TextButton.icon(
        onPressed: () => setState(() {
          _clientId = null;
          _clientNameField.clear();
          _clientPhoneField.clear();
        }),
        icon: const Icon(Icons.link_off),
        label: const Text('فك ارتباط العميل وإدخال بيانات جديدة'),
      ),
    if (_clientId != null) ...[
      const SizedBox(height: 8),
      Text(
        'العميل المحدد: ${_clientNameField.text} — ${_clientPhoneField.text}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      ),
    ],
    const SizedBox(height: 12),
    TextFormField(
      controller: _clientNameField,
      readOnly: _clientId != null,
      textInputAction: TextInputAction.next,
      decoration: fieldDecoration('اسم العميل', icon: Icons.person_outline),
      validator: (value) => validateRequired(value, field: 'اسم العميل'),
    ),
    const SizedBox(height: 12),
    TextFormField(
      controller: _clientPhoneField,
      readOnly: _clientId != null,
      keyboardType: TextInputType.phone,
      textInputAction: TextInputAction.next,
      decoration: fieldDecoration(
        'رقم العميل (الجوال)',
        icon: Icons.phone_outlined,
        hint: '7XXXXXXXX',
      ),
      validator: (value) => v.validatePhone(value),
    ),
    const SizedBox(height: 12),
    AreaPicker(
      networkId: widget.networkId,
      value: _areaId,
      onChanged: (v) => setState(() => _areaId = v),
    ),
    const SizedBox(height: 20),
    _broadcastLinkSection(),
  ];

  List<Widget> _broadcastFields() => [
    PointPicker(
      networkId: widget.networkId,
      value: _pointId,
      onChanged: (v) => setState(() => _pointId = v),
      label: 'النقطة المثبت عليها (اختياري)',
    ),
    const SizedBox(height: 20),
    _section('نوع جهاز البث'),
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
        decoration: fieldDecoration(
          'اكتب نوع/شركة الجهاز',
          icon: Icons.edit_outlined,
        ),
        validator: (val) => validateRequired(val, field: 'نوع الجهاز'),
      ),
    ],
    const SizedBox(height: 12),
    TextFormField(
      controller: _name,
      textInputAction: TextInputAction.next,
      decoration: fieldDecoration(
        'رقم الجهاز (مثال: لاقط البرج ١)',
        icon: Icons.badge_outlined,
      ),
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
      decoration: fieldDecoration(
        'عنوان IP',
        icon: Icons.numbers,
        hint: '192.168.1.10',
      ),
      validator: v.validateIp,
    ),
    const SizedBox(height: 12),
    TextFormField(
      controller: _mac,
      textDirection: TextDirection.ltr,
      decoration: fieldDecoration(
        'عنوان MAC',
        icon: Icons.fingerprint,
        hint: 'AA:BB:CC:DD:EE:FF',
      ),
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
      decoration: fieldDecoration(
        'اسم المستخدم',
        icon: Icons.person_pin_outlined,
      ),
    ),
    const SizedBox(height: 12),
    TextFormField(
      controller: _password,
      obscureText: !_reveal,
      decoration: fieldDecoration('كلمة المرور', icon: Icons.key_outlined)
          .copyWith(
            suffixIcon: IconButton(
              tooltip: _reveal ? 'إخفاء' : 'إظهار',
              icon: Icon(_reveal ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _reveal = !_reveal),
            ),
          ),
    ),
    const SizedBox(height: 6),
    const Text(
      'اسم المستخدم وكلمة المرور يُحفظان مشفّرين على الجهاز.',
      style: TextStyle(color: AppColors.muted, fontSize: 12),
    ),
    const SizedBox(height: 20),
    _section('التفاصيل'),
    TextFormField(
      controller: _location,
      decoration: fieldDecoration(
        'الموقع التفصيلي',
        icon: Icons.place_outlined,
      ),
    ),
    const SizedBox(height: 12),
    TextFormField(
      controller: _installDate,
      readOnly: true,
      onTap: () async {
        final date = await pickDate(
          context,
          initial: DateTime.tryParse(_installDate.text),
          label: 'تاريخ التركيب',
        );
        if (date != null) setState(() => _installDate.text = date);
      },
      decoration: fieldDecoration(
        'تاريخ التركيب',
        icon: Icons.event_outlined,
        suffix: const Icon(Icons.calendar_month),
      ),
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
  ];

  /// Broadcast-device link: search existing devices (name/model/type/MAC/IP
  /// via DeviceService.list) or add a new one through its own form.
  Widget _broadcastLinkSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'جهاز البث المرتبط',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _broadcastSearch,
          decoration: fieldDecoration('ابحث باسم الجهاز', icon: Icons.search),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        if (_broadcastDeviceId != null)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.cell_tower, color: AppColors.cyan),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _broadcastDeviceLabel.isEmpty
                        ? 'جهاز بث مرتبط'
                        : 'مرتبط: $_broadcastDeviceLabel',
                  ),
                ),
                IconButton(
                  tooltip: 'إلغاء الربط',
                  icon: const Icon(Icons.link_off),
                  onPressed: () => setState(() {
                    _broadcastDeviceId = null;
                    _broadcastDeviceLabel = '';
                  }),
                ),
              ],
            ),
          )
        else
          FutureBuilder<List<DeviceRow>>(
            future: DeviceService.instance.list(
              widget.networkId,
              DeviceFilter(
                kind: DeviceKind.broadcast,
                search: _broadcastSearch.text,
              ),
            ),
            builder: (context, snapshot) {
              final rows = snapshot.data ?? const <DeviceRow>[];
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Loading();
              }
              if (rows.isEmpty) {
                return const Text(
                  'لا توجد أجهزة بث مطابقة للبحث.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                );
              }
              return Column(
                children: [
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        onTap: () => setState(() {
                          _broadcastDeviceId = row.device.id;
                          _broadcastDeviceLabel = DeviceService.displayName(
                            row.device,
                          );
                        }),
                        child: Row(
                          children: [
                            const Icon(Icons.cell_tower, color: AppColors.cyan),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                [
                                  DeviceService.displayName(row.device),
                                  if (row.device.model.isNotEmpty)
                                    row.device.model,
                                  if (row.device.ipAddress.isNotEmpty)
                                    row.device.ipAddress,
                                ].join(' • '),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(
                              Icons.link,
                              size: 18,
                              color: AppColors.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _addBroadcastDevice,
          icon: const Icon(Icons.add),
          label: const Text('إضافة جهاز جديد'),
        ),
      ],
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 4),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: AppColors.cyan,
      ),
    ),
  );
}
