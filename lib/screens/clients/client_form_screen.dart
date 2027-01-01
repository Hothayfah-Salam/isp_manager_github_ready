import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../devices/device_details_screen.dart';
import '../devices/device_form_screen.dart';

class ClientFormScreen extends StatefulWidget {
  final int networkId;
  final Client? client;
  const ClientFormScreen({super.key, required this.networkId, this.client});

  @override
  State<ClientFormScreen> createState() => _ClientFormScreenState();
}

class _ClientFormScreenState extends State<ClientFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _altPhone;
  late final TextEditingController _address;
  late final TextEditingController _notes;
  int? _areaId;
  ConnectionType _type = ConnectionType.wired;
  Client? _client;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _client = widget.client;
    _name = TextEditingController(text: _client?.fullName ?? '');
    _phone = TextEditingController(text: _client?.phone ?? '');
    _altPhone = TextEditingController(text: _client?.altPhone ?? '');
    _address = TextEditingController(text: _client?.address ?? '');
    _notes = TextEditingController(text: _client?.notes ?? '');
    _areaId = _client?.areaId;
    _type = _client?.connectionType == ConnectionType.wireless
        ? ConnectionType.wireless
        : ConnectionType.wired;
    AppEvents.changed.addListener(_refresh);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_refresh);
    for (final c in [_name, _phone, _altPhone, _address, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Client _build() => Client(
    id: _client?.id,
    uuid: _client?.uuid ?? newUuid(),
    networkId: widget.networkId,
    fullName: _name.text,
    phone: _phone.text,
    altPhone: _altPhone.text,
    areaId: _areaId,
    address: _address.text,
    connectionType: _type,
    notes: _notes.text,
  );

  Future<void> _save({bool close = true}) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      if (_client?.id == null) {
        final id = await ClientService.instance.create(_build());
        _client = await ClientService.instance.get(id);
      } else {
        await ClientService.instance.update(_build());
      }
      if (!mounted) return;
      showSnack(context, 'تم حفظ بيانات العميل');
      if (close) {
        Navigator.of(context).pop(_client?.id);
      } else {
        final add = await confirmDialog(
          context,
          title: 'جهاز منزلي',
          message: 'هل تريد إضافة جهاز منزلي لهذا العميل الآن؟',
          confirmText: 'إضافة جهاز',
        );
        if (!mounted) return;
        if (add) {
          await _addDevice();
        } else if (widget.client == null) {
          // Saving a new client is complete even when no device is wanted.
          // Return to the clients list instead of leaving the form open.
          Navigator.of(context).pop(_client?.id);
        }
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addDevice() async {
    final id = _client?.id;
    if (id == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeviceFormScreen(
          networkId: widget.networkId,
          kind: DeviceKind.home,
          clientId: id,
          clientName: _client?.fullName ?? _name.text,
          clientPhone: _client?.phone ?? _phone.text,
        ),
      ),
    );
  }

  Future<void> _deleteDevice(Device device) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف الجهاز',
      message:
          'سيُحذف جهاز «${DeviceService.displayName(device)}» من هذا العميل.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok) return;
    if (!mounted) return;
    await runAction(context, () => DeviceService.instance.delete(device));
  }

  @override
  Widget build(BuildContext context) {
    final clientId = _client?.id;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.client == null ? 'إضافة عميل' : 'تعديل العميل'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : () => _save(),
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            TextFormField(
              controller: _name,
              autofocus: widget.client == null,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration(
                'اسم العميل',
                icon: Icons.person_outline,
              ),
              validator: (value) =>
                  validateRequired(value, field: 'اسم العميل'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: fieldDecoration(
                'رقم الهاتف',
                icon: Icons.phone_outlined,
                hint: '7XXXXXXXX',
              ),
              validator: (value) => v.validatePhone(value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _altPhone,
              keyboardType: TextInputType.phone,
              decoration: fieldDecoration(
                'هاتف بديل (اختياري)',
                icon: Icons.phone_iphone,
              ),
              validator: (value) => v.validatePhone(value, required: false),
            ),
            const SizedBox(height: 12),
            AreaPicker(
              networkId: widget.networkId,
              value: _areaId,
              onChanged: (v) => setState(() => _areaId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: fieldDecoration(
                'العنوان / وصف المنزل',
                icon: Icons.place_outlined,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ConnectionType>(
              initialValue: _type,
              decoration: fieldDecoration('نوع الربط', icon: Icons.cable),
              items: [
                for (final t in const [
                  ConnectionType.wired,
                  ConnectionType.wireless,
                ])
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) =>
                  setState(() => _type = v ?? ConnectionType.wired),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 2,
              decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Text(
                  'الأجهزة المنزلية',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (clientId != null)
                  TextButton.icon(
                    onPressed: _addDevice,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة جهاز'),
                  ),
              ],
            ),
            if (clientId == null)
              const AppCard(
                child: Text(
                  'احفظ العميل أولًا، ثم أضف أجهزته المنزلية ويمكن إضافة أكثر من جهاز.',
                  style: TextStyle(color: AppColors.muted),
                ),
              )
            else
              FutureBuilder<List<DeviceRow>>(
                future: DeviceService.instance.list(
                  widget.networkId,
                  DeviceFilter(kind: DeviceKind.home, clientId: clientId),
                ),
                builder: (context, snapshot) {
                  final rows = snapshot.data ?? const <DeviceRow>[];
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Loading();
                  }
                  if (rows.isEmpty) {
                    return const AppCard(
                      child: Text(
                        'لا توجد أجهزة لهذا العميل بعد.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final row in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DeviceDetailsScreen(
                                  deviceId: row.device.id!,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.router_outlined,
                                  color: AppColors.cyan,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        DeviceService.displayName(row.device),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        [
                                          deviceSubtitle(row.device),
                                          if (row.pointName.isNotEmpty)
                                            row.pointName,
                                        ].join(' • '),
                                        style: const TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'تعديل الجهاز',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => DeviceFormScreen(
                                        networkId: widget.networkId,
                                        kind: DeviceKind.home,
                                        device: row.device,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'حذف الجهاز',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _deleteDevice(row.device),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : () => _save(close: false),
              icon: const Icon(Icons.person_add_alt),
              label: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ وإضافة جهاز منزلي'),
            ),
          ],
        ),
      ),
    );
  }
}
