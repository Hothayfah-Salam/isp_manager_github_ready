import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../core/db.dart';
import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../services/distribution_service.dart';
import '../../services/inventory_service.dart';
import '../../services/ready_device_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../clients/client_details_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/purchase_details_screen.dart';
import '../qr/qr_screen.dart';
import 'device_form_screen.dart';

class DeviceDetailsScreen extends StatefulWidget {
  final int deviceId;
  const DeviceDetailsScreen({super.key, required this.deviceId});

  @override
  State<DeviceDetailsScreen> createState() => _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends State<DeviceDetailsScreen> {
  Device? _device;
  Client? _client;
  Device? _broadcastDevice;
  String _areaName = '';
  Point? _point;
  SwitchPort? _port;
  ReadyDeviceRow? _readySource;
  List<DeviceRow> _dependents = const [];
  List<MovementRow> _movements = const [];
  bool _reveal = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
    AppEvents.changed.addListener(_load);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final device = await DeviceService.instance.get(widget.deviceId);
      Client? client;
      Device? broadcastDevice;
      var areaName = '';
      Point? point;
      SwitchPort? port;
      ReadyDeviceRow? readySource;
      List<DeviceRow> dependents = const [];
      List<MovementRow> movements = const [];
      if (device != null) {
        if (device.clientId != null) {
          client = await ClientService.instance.get(device.clientId!);
        }
        if (device.broadcastDeviceId != null) {
          broadcastDevice = await DeviceService.instance.get(
            device.broadcastDeviceId!,
          );
        }
        if (client?.areaId != null) {
          areaName =
              (await DistributionService.instance.areaNames(
                client!.networkId,
              ))[client.areaId] ??
              '';
        }
        if (device.pointId != null) {
          point = await DistributionService.instance.getPoint(device.pointId!);
        }
        final db = await MakariDb.instance.database;
        final ports = await db.query(
          'switch_ports',
          where: 'deviceId = ?',
          whereArgs: [device.id],
          limit: 1,
        );
        if (ports.isNotEmpty) port = SwitchPort.fromMap(ports.first);
        if (port == null && device.clientId != null) {
          // A home device whose client is linked to a switch port shows
          // that port's point even before the device row is synced.
          final clientPorts = await db.query(
            'switch_ports',
            where: 'clientId = ?',
            whereArgs: [device.clientId],
            limit: 1,
          );
          if (clientPorts.isNotEmpty) {
            port = SwitchPort.fromMap(clientPorts.first);
          }
        }
        point ??= port == null
            ? null
            : await DistributionService.instance.getPoint(port.pointId);
        readySource = await ReadyDeviceService.instance.forDevice(device.id!);
        movements = await InventoryService.instance.history(
          device.networkId,
          deviceId: device.id,
        );
        if (device.kind == DeviceKind.broadcast) {
          dependents = await DeviceService.instance.list(
            device.networkId,
            DeviceFilter(broadcastDeviceId: device.id),
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _device = device;
        _client = client;
        _broadcastDevice = broadcastDevice;
        _areaName = areaName;
        _point = point;
        _port = port;
        _readySource = readySource;
        _dependents = dependents;
        _movements = movements;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _setStatus(DeviceStatus status) async {
    final device = _device;
    if (device == null) return;
    await runAction(
      context,
      () => DeviceService.instance.changeStatus(device, status),
      success: 'تم تغيير الحالة إلى ${status.label}',
    );
  }

  Future<void> _delete() async {
    final device = _device;
    if (device == null) return;
    final ok = await confirmDialog(
      context,
      title: 'حذف الجهاز',
      message:
          'سيُحذف ${DeviceService.displayName(device)} مع صوره، ويُحرَّر منفذه.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runAction(context, () => DeviceService.instance.delete(device));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    return Scaffold(
      appBar: AppBar(
        title: Text(device == null ? 'تفاصيل الجهاز' : device.kind.label),
        actions: [
          if (device != null) ...[
            PdfExportButton(
              tooltip: 'تصدير ملف الجهاز PDF',
              loader: () => ReportService.instance.deviceFileTables(device.id!),
            ),
            IconButton(
              tooltip: 'ملصق QR',
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => openQrLabel(
                context,
                networkId: device.networkId,
                entityType: 'device',
                entityId: device.id!,
                title: DeviceService.displayName(device),
                subtitle: device.kind.label,
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) async {
                if (v == 'edit') {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DeviceFormScreen(
                        networkId: device.networkId,
                        kind: device.kind,
                        device: device,
                      ),
                    ),
                  );
                } else if (v == 'delete') {
                  await _delete();
                } else {
                  await _setStatus(
                    DeviceStatus.values.firstWhere((s) => s.name == v),
                  );
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('تعديل'),
                  ),
                ),
                for (final s in DeviceStatus.values)
                  PopupMenuItem(
                    value: s.name,
                    child: ListTile(
                      leading: Icon(Icons.flag_outlined),
                      title: Text('الحالة: ${s.label}'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('حذف'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      body: _error != null
          ? EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل الجهاز',
              subtitle: friendlyError(_error!),
            )
          : device == null
          ? const Loading()
          : Centered(
              maxWidth: 900,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                DeviceService.displayName(device),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            StatusBadge(
                              text: device.status.label,
                              color: statusColor(device.status),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          device.status.description,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () async {
                                final note = await _askNote(
                                  'ملاحظة الفحص (اختياري)',
                                );
                                if (!context.mounted) return;
                                await runAction(
                                  context,
                                  () => DeviceService.instance.markChecked(
                                    device,
                                    note: note,
                                  ),
                                  success: 'تم تسجيل الفحص',
                                );
                              },
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('تسجيل فحص'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _setStatus(DeviceStatus.followUp),
                              icon: const Icon(Icons.assignment_late_outlined),
                              label: const Text('يحتاج متابعة'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      children: [
                        if (device.kind == DeviceKind.home)
                          _InfoRow(
                            icon: Icons.person_outline,
                            label: 'العميل',
                            value: _client?.fullName ?? 'غير محدد',
                            onTap: _client == null
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ClientDetailsScreen(
                                        clientId: _client!.id!,
                                      ),
                                    ),
                                  ),
                          ),
                        if (device.kind == DeviceKind.home &&
                            _client != null &&
                            _client!.phone.isNotEmpty)
                          _InfoRow(
                            icon: Icons.phone_outlined,
                            label: 'هاتف العميل',
                            value: _client!.phone,
                            copyable: true,
                          ),
                        if (_broadcastDevice != null)
                          _InfoRow(
                            icon: Icons.cell_tower,
                            label: 'جهاز البث المرتبط',
                            value: [
                              DeviceService.displayName(_broadcastDevice!),
                              if (_broadcastDevice!.model.isNotEmpty)
                                _broadcastDevice!.model,
                              if (_broadcastDevice!.ipAddress.isNotEmpty)
                                _broadcastDevice!.ipAddress,
                            ].join(' • '),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DeviceDetailsScreen(
                                  deviceId: _broadcastDevice!.id!,
                                ),
                              ),
                            ),
                          )
                        else if (device.kind == DeviceKind.home)
                          const _InfoRow(
                            icon: Icons.cell_tower,
                            label: 'جهاز البث المرتبط',
                            value: 'غير مرتبط',
                          ),
                        if (_areaName.isNotEmpty)
                          _InfoRow(
                            icon: Icons.map_outlined,
                            label: 'المنطقة',
                            value: _areaName,
                          ),
                        _InfoRow(
                          icon: Icons.location_on_outlined,
                          label: 'النقطة',
                          value: _point?.name ?? 'بدون نقطة',
                          onTap: _point == null
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        PointDetailScreen(pointId: _point!.id!),
                                  ),
                                ),
                        ),
                        if (device.manufacturer.isNotEmpty)
                          _InfoRow(
                            icon: Icons.memory,
                            label: 'الشركة / النوع',
                            value: device.manufacturer,
                          ),
                        if (device.deviceType.isNotEmpty)
                          _InfoRow(
                            icon: Icons.category_outlined,
                            label: 'نوع الجهاز',
                            value: device.deviceType,
                          ),
                        if (device.model.isNotEmpty)
                          _InfoRow(
                            icon: Icons.memory_outlined,
                            label: 'الموديل',
                            value: device.model,
                          ),
                        if (device.ipAddress.isNotEmpty)
                          _InfoRow(
                            icon: Icons.numbers,
                            label: 'IP',
                            value: device.ipAddress,
                            copyable: true,
                          ),
                        if (device.macAddress.isNotEmpty)
                          _InfoRow(
                            icon: Icons.fingerprint,
                            label: 'MAC',
                            value: device.macAddress,
                            copyable: true,
                          ),
                        if (device.vlanId.isNotEmpty)
                          _InfoRow(
                            icon: Icons.lan_outlined,
                            label: 'VLAN',
                            value: device.vlanId,
                          ),
                        if (device.kind == DeviceKind.broadcast)
                          _InfoRow(
                            icon: Icons.wifi_tethering,
                            label: 'طبيعة البث',
                            value: device.broadcastType.label,
                          ),
                        if (_port != null)
                          _InfoRow(
                            icon: Icons.cable,
                            label: 'المنفذ',
                            value: 'منفذ ${_port!.portNumber} في النقطة',
                          ),
                        if (device.username.isNotEmpty)
                          _InfoRow(
                            icon: Icons.person_pin_outlined,
                            label: 'اسم المستخدم',
                            value: device.username,
                            copyable: true,
                          ),
                        if (device.password.isNotEmpty)
                          _InfoRow(
                            icon: Icons.key_outlined,
                            label: 'كلمة المرور',
                            value: _reveal ? device.password : '••••••••',
                            copyable: _reveal,
                            trailing: IconButton(
                              icon: Icon(
                                _reveal
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                                size: 20,
                              ),
                              onPressed: () =>
                                  setState(() => _reveal = !_reveal),
                            ),
                          ),
                        if (device.location.isNotEmpty)
                          _InfoRow(
                            icon: Icons.place_outlined,
                            label: 'الموقع',
                            value: device.location,
                          ),
                        if (device.installDate.isNotEmpty)
                          _InfoRow(
                            icon: Icons.event_outlined,
                            label: 'تاريخ التركيب',
                            value: device.installDate,
                          ),
                        _InfoRow(
                          icon: Icons.fact_check_outlined,
                          label: 'آخر فحص',
                          value: formatIsoDateTime(device.lastCheckDate).isEmpty
                              ? 'لم يُسجَّل'
                              : formatIsoDateTime(device.lastCheckDate),
                        ),
                        if (device.notes.isNotEmpty)
                          _InfoRow(
                            icon: Icons.notes,
                            label: 'ملاحظات',
                            value: device.notes,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _sourceCard(context, device),
                  if (device.kind == DeviceKind.broadcast)
                    _dependentsCard(context),
                  _movementsCard(context),
                  const SizedBox(height: 12),
                  AttachmentsSection(
                    entityType: 'device',
                    entityId: device.id!,
                    networkId: device.networkId,
                  ),
                ],
              ),
            ),
    );
  }

  /// «مصدر الجهاز»: شراء ← جهاز جاهز ← تركيب، بروابط حية للطرفين.
  Widget _sourceCard(BuildContext context, Device device) {
    final ready = _readySource;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'مصدر الجهاز',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (ready == null)
            const Text(
              'أُدخل يدويًا مباشرة — لا يوجد جهاز جاهز خلفه.',
              style: TextStyle(color: AppColors.muted),
            )
          else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune, color: AppColors.green),
              title: Text(ready.itemName),
              subtitle: Text(
                [
                  ready.category,
                  if (ready.ready.ipAddress.isNotEmpty) ready.ready.ipAddress,
                  if (ready.ready.macAddress.isNotEmpty) ready.ready.macAddress,
                  'جُهِّز ${ready.ready.createdAt.length >= 10 ? ready.ready.createdAt.substring(0, 10) : ready.ready.createdAt}',
                ].join(' • '),
              ),
              trailing: ready.ready.purchaseId == null
                  ? const StatusBadge(text: 'مستقل', color: AppColors.orange)
                  : const Icon(Icons.arrow_back_ios_new, size: 14),
              onTap: ready.ready.purchaseId == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PurchaseDetailsScreen(
                          purchaseId: ready.ready.purchaseId!,
                        ),
                      ),
                    ),
            ),
            if (ready.ready.purchaseId == null)
              const Text(
                'جهاز جاهز مستقل بلا بند شراء — لم يُخصم من أي رصيد.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
          ],
        ],
      ),
    );
  }

  /// Home devices fed by this broadcast device (reverse link).
  Widget _dependentsCard(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'أجهزة منزلية تابعة (${_dependents.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (_dependents.isEmpty)
            const Text(
              'لا توجد أجهزة منزلية مرتبطة بجهاز البث هذا بعد.',
              style: TextStyle(color: AppColors.muted),
            )
          else
            for (final row in _dependents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.router_outlined,
                  color: AppColors.cyan,
                ),
                title: Text(DeviceService.displayName(row.device)),
                subtitle: Text(
                  [
                    if (row.clientName.isNotEmpty) row.clientName,
                    if (row.pointName.isNotEmpty) row.pointName,
                    if (row.device.ipAddress.isNotEmpty) row.device.ipAddress,
                    row.device.status.label,
                  ].join(' • '),
                ),
                trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        DeviceDetailsScreen(deviceId: row.device.id!),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// Stock movements recorded against this device.
  Widget _movementsCard(BuildContext context) {
    if (_movements.isEmpty) return const SizedBox.shrink();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'حركات مخزون هذا الجهاز',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          for (final m in _movements.take(10))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                movementIcon(m.movement.type),
                color: movementColor(m.movement.type),
              ),
              title: Text('${m.movement.type.label} — ${m.itemName}'),
              subtitle: Text(
                [
                  formatIsoDateTime(m.movement.createdAt),
                  if (m.movement.note.isNotEmpty) m.movement.note,
                ].join(' • '),
              ),
              trailing: Text(
                '${m.movement.quantity > 0 ? '+' : ''}${formatQuantity(m.movement.quantity)} ${m.unit}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: m.movement.quantity > 0
                      ? AppColors.green
                      : AppColors.orange,
                ),
              ),
              onTap: m.movement.purchaseId == 0
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PurchaseDetailsScreen(
                          purchaseId: m.movement.purchaseId,
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Future<String> _askNote(String title) async {
    final controller = TextEditingController();
    final result = await showFormSheet<String>(
      context,
      (context) => FormSheet(
        title: title,
        saveLabel: 'تسجيل',
        onSave: () => Navigator.pop(context, controller.text),
        body: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: 'اكتب هنا'),
        ),
      ),
    );
    controller.dispose();
    return result ?? '';
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool copyable;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.copyable = false,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      onTap: onTap,
      leading: Icon(icon, size: 20, color: AppColors.muted),
      title: Text(
        label,
        style: const TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      subtitle: Text(value, style: const TextStyle(fontSize: 15)),
      trailing:
          trailing ??
          (copyable
              ? IconButton(
                  tooltip: 'نسخ',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: value));
                    showSnack(context, 'تم النسخ');
                  },
                )
              : onTap == null
              ? null
              : const Icon(Icons.arrow_back_ios_new, size: 14)),
    );
  }
}
