import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../services/distribution_service.dart';
import '../../services/inventory_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../devices/device_details_screen.dart';
import '../devices/device_form_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/purchase_details_screen.dart';
import '../qr/qr_screen.dart';
import 'client_form_screen.dart';

class ClientDetailsScreen extends StatefulWidget {
  final int clientId;
  const ClientDetailsScreen({super.key, required this.clientId});

  @override
  State<ClientDetailsScreen> createState() => _ClientDetailsScreenState();
}

class _ClientDetailsScreenState extends State<ClientDetailsScreen> {
  Client? _client;
  String _area = '';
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
      final client = await ClientService.instance.get(widget.clientId);
      var area = '';
      if (client?.areaId != null) {
        area =
            (await DistributionService.instance.areaNames(
              client!.networkId,
            ))[client.areaId] ??
            '';
      }
      if (!mounted) return;
      setState(() {
        _client = client;
        _area = area;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _delete() async {
    final client = _client;
    if (client == null) return;
    final ok = await confirmDialog(
      context,
      title: 'حذف العميل',
      message:
          'سيتم حذف العميل ${client.fullName}. لا يمكن حذف عميل يملك أجهزة منزلية.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ClientService.instance.delete(client);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = _client;
    return Scaffold(
      appBar: AppBar(
        title: Text(client?.fullName ?? 'تفاصيل العميل'),
        actions: [
          if (client != null) ...[
            PdfExportButton(
              tooltip: 'تصدير ملف العميل PDF',
              loader: () => ReportService.instance.clientFileTables(client.id!),
            ),
            IconButton(
              tooltip: 'ملصق QR',
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => openQrLabel(
                context,
                networkId: client.networkId,
                entityType: 'client',
                entityId: client.id!,
                title: client.fullName,
                subtitle: client.phone,
              ),
            ),
            IconButton(
              tooltip: 'تعديل',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ClientFormScreen(
                    networkId: client.networkId,
                    client: client,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
          ],
        ],
      ),
      floatingActionButton: client == null
          ? null
          : FloatingActionButton.small(
              tooltip: 'إضافة جهاز منزلي',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DeviceFormScreen(
                    networkId: client.networkId,
                    kind: DeviceKind.home,
                    clientId: client.id,
                  ),
                ),
              ),
              child: const Icon(Icons.add),
            ),
      body: _error != null
          ? EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل العميل',
              subtitle: friendlyError(_error!),
            )
          : client == null
          ? const Loading()
          : Centered(
              maxWidth: 900,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                children: [
                  AppCard(
                    child: Column(
                      children: [
                        _row(
                          Icons.phone_outlined,
                          'الهاتف',
                          client.phone,
                          copy: true,
                        ),
                        if (client.altPhone.isNotEmpty)
                          _row(
                            Icons.phone_iphone,
                            'هاتف بديل',
                            client.altPhone,
                            copy: true,
                          ),
                        if (_area.isNotEmpty)
                          _row(Icons.map_outlined, 'المنطقة', _area),
                        if (client.address.isNotEmpty)
                          _row(Icons.place_outlined, 'العنوان', client.address),
                        _row(
                          Icons.cable,
                          'نوع الربط',
                          client.connectionType.label,
                        ),
                        if (client.notes.isNotEmpty)
                          _row(Icons.notes, 'ملاحظات', client.notes),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _devices(client),
                  const SizedBox(height: 12),
                  _clientPorts(client),
                  const SizedBox(height: 12),
                  _clientStock(client),
                  const SizedBox(height: 12),
                  AttachmentsSection(
                    entityType: 'client',
                    entityId: client.id!,
                    networkId: client.networkId,
                  ),
                ],
              ),
            ),
    );
  }

  Widget _row(IconData icon, String label, String value, {bool copy = false}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(icon, size: 20, color: AppColors.muted),
        title: Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        subtitle: Text(value, style: const TextStyle(fontSize: 15)),
        trailing: copy && value.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.copy, size: 18),
                tooltip: 'نسخ',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: value));
                  showSnack(context, 'تم النسخ');
                },
              )
            : null,
      );

  Widget _devices(Client client) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'الأجهزة المنزلية',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DeviceFormScreen(
                    networkId: client.networkId,
                    kind: DeviceKind.home,
                    clientId: client.id,
                  ),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('إضافة جهاز'),
            ),
          ],
        ),
        FutureBuilder<List<DeviceRow>>(
          future: DeviceService.instance.list(
            client.networkId,
            DeviceFilter(kind: DeviceKind.home, clientId: client.id),
          ),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <DeviceRow>[];
            if (rows.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'لا توجد أجهزة منزلية لهذا العميل.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return Column(
              children: [
                for (final row in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.router_outlined,
                      color: AppColors.cyan,
                    ),
                    title: Text(DeviceService.displayName(row.device)),
                    subtitle: Text(
                      [
                        row.device.status.label,
                        if (row.broadcastDeviceName.isNotEmpty)
                          'جهاز البث: ${row.broadcastDeviceName}',
                        if (row.pointName.isNotEmpty)
                          'النقطة: ${row.pointName}',
                        if (row.device.ipAddress.isNotEmpty)
                          row.device.ipAddress,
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
            );
          },
        ),
      ],
    ),
  );

  /// Switch ports linked to this client, with a live jump to the point file.
  Widget _clientPorts(Client client) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'منافذ على السويتشات',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<PortRow>>(
          future: DistributionService.instance.portsForClient(client.id!),
          builder: (context, snapshot) {
            final ports = snapshot.data ?? const <PortRow>[];
            if (ports.isEmpty) {
              return const Text(
                'لا توجد منافذ سويتش مرتبطة بهذا العميل بعد.',
                style: TextStyle(color: AppColors.muted),
              );
            }
            return Column(
              children: [
                for (final p in ports)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.cable, color: AppColors.cyan),
                    title: Text('منفذ ${p.port.portNumber} — ${p.switchName}'),
                    subtitle: Text(
                      [
                        p.pointName,
                        if (p.deviceName.isNotEmpty) p.deviceName,
                      ].join(' • '),
                    ),
                    trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
                    onTap: p.port.pointId == 0
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  PointDetailScreen(pointId: p.port.pointId),
                            ),
                          ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _clientStock(Client client) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'مخزون مصروف لهذا العميل',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<PointStock>>(
          future: InventoryService.instance.clientStock(client.id!),
          builder: (context, snapshot) {
            final items = snapshot.data ?? const <PointStock>[];
            if (items.isEmpty) {
              return const Text(
                'لم يُصرف له مخزون حتى الآن.',
                style: TextStyle(color: AppColors.muted),
              );
            }
            return Column(
              children: [
                for (final item in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(item.purchase.itemName),
                    subtitle: Text(item.purchase.category),
                    trailing: Text(
                      '${formatQuantity(item.quantity)} ${item.purchase.unit}',
                    ),
                    onTap: item.purchase.id == null
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PurchaseDetailsScreen(
                                purchaseId: item.purchase.id!,
                              ),
                            ),
                          ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
