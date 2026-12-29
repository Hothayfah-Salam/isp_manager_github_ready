import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/client_service.dart';
import '../../services/device_service.dart';
import '../../services/distribution_service.dart';
import '../../services/inventory_service.dart';
import '../../services/ready_device_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../devices/device_details_screen.dart';
import '../devices/device_form_screen.dart';
import '../inventory/movement_sheet.dart';
import '../inventory/movement_tile.dart';
import '../inventory/purchase_details_screen.dart';
import '../qr/qr_screen.dart';
import 'point_form_sheet.dart';

class PointDetailScreen extends StatefulWidget {
  final int pointId;
  const PointDetailScreen({super.key, required this.pointId});

  @override
  State<PointDetailScreen> createState() => _PointDetailScreenState();
}

class _PointDetailScreenState extends State<PointDetailScreen> {
  final Map<int, String> _broadcastNames = {};
  PointRow? _row;
  Object? _error;
  String _powerSourceLabel = '';
  String _netSourceLabel = '';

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
      final row = await DistributionService.instance.pointRow(widget.pointId);
      var powerLabel = '';
      var netLabel = '';
      if (row != null) {
        final point = row.point;
        final service = DistributionService.instance;
        final areaNames = await service.areaNames(point.networkId);
        final allPoints = await service.points(point.networkId);
        String labelFor(int? pointId, int? areaId) {
          if (pointId != null) {
            for (final r in allPoints) {
              if (r.point.id == pointId) {
                final number = r.point.pointNumber.trim();
                return number.isEmpty
                    ? r.point.name
                    : '$number — ${r.point.name}';
              }
            }
          }
          if (areaId != null) return areaNames[areaId] ?? '';
          return '';
        }

        powerLabel = labelFor(
          point.powerSourcePointId,
          point.powerSourceAreaId,
        );
        netLabel = labelFor(point.netSourcePointId, point.netSourceAreaId);
      }
      if (!mounted) return;
      setState(() {
        _row = row;
        _error = null;
        _powerSourceLabel = powerLabel;
        _netSourceLabel = netLabel;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _launch(String url) async {
    final uri = Uri.parse(url);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('لا يوجد تطبيق لفتح هذا الرابط على الجهاز.');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _callOwner(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) return;
    _launch('tel:$digits');
  }

  void _whatsappOwner(String phone) {
    var digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.startsWith('+')) digits = digits.substring(1);
    if (digits.isEmpty) return;
    _launch('https://wa.me/$digits');
  }

  Future<void> _delete() async {
    final row = _row;
    if (row == null) return;
    final ok = await confirmDialog(
      context,
      title: 'حذف النقطة',
      message:
          'لا يمكن حذف نقطة عليها أجهزة. الأصول المرتبطة بالمخزون تُرجع للمخزن.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await DistributionService.instance.deletePoint(row.point);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = _row;
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('النقطة')),
        body: EmptyState(
          icon: Icons.error_outline,
          title: 'تعذر تحميل النقطة',
          subtitle: friendlyError(_error!),
        ),
      );
    }
    if (row == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('النقطة')),
        body: const Loading(),
      );
    }
    final point = row.point;
    final networkId = point.networkId;
    final id = point.id!;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          point.pointNumber.trim().isEmpty
              ? point.name
              : '${point.pointNumber} — ${point.name}',
        ),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير ملف النقطة PDF',
            loader: () => ReportService.instance.pointFileTables(id),
          ),
          IconButton(
            tooltip: 'ملصق QR',
            icon: const Icon(Icons.qr_code_2),
            onPressed: () => openQrLabel(
              context,
              networkId: networkId,
              entityType: 'point',
              entityId: id,
              title: point.name,
              subtitle: row.areaPath,
            ),
          ),
          IconButton(
            tooltip: 'تعديل',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () =>
                showPointForm(context, networkId: networkId, point: point),
          ),
          IconButton(
            tooltip: 'حذف',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      body: Centered(
        maxWidth: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            AppCard(
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: AppColors.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      placeIcon(point.placeType),
                      color: AppColors.orange,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${point.placeTypeText} — ${row.areaPath}',
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        if (point.location.isNotEmpty)
                          Text(
                            point.location,
                            style: const TextStyle(fontSize: 15),
                          ),
                        if (point.notes.isNotEmpty)
                          Text(
                            point.notes,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _pointInfoCard(point),
            const SizedBox(height: 16),
            _devicesSection(networkId, id),
            const SizedBox(height: 12),
            _assetsSection(networkId, id),
            const SizedBox(height: 12),
            _portsSection(networkId, id),
            const SizedBox(height: 12),
            _broadcastLinksSection(networkId, id),
            const SizedBox(height: 12),
            _readySection(networkId, id),
            const SizedBox(height: 12),
            _stockSection(networkId, id),
            const SizedBox(height: 12),
            _historySection(networkId, id),
            const SizedBox(height: 12),
            AttachmentsSection(
              entityType: 'point',
              entityId: id,
              networkId: networkId,
              title: 'صور النقطة',
            ),
          ],
        ),
      ),
    );
  }

  static Color _statusColor(PointStatus status) => switch (status) {
    PointStatus.active => AppColors.green,
    PointStatus.maintenance => AppColors.orange,
    PointStatus.down => AppColors.red,
  };

  Widget _infoRow(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Icon(icon, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  /// "متصل بـ X" replaces the generic previous-point wording when the
  /// linked point/area is known.
  String _sourceText(String type, String linkedLabel, String note) {
    final parts = <String>[];
    if (type == previousAreaType && linkedLabel.trim().isNotEmpty) {
      parts.add('متصل بـ ${linkedLabel.trim()}');
    } else {
      parts.add(type);
    }
    if (note.trim().isNotEmpty) parts.add(note.trim());
    return parts.join(' — ');
  }

  Widget _pointInfoCard(Point point) {
    final hasDetails =
        point.pointNumber.trim().isNotEmpty ||
        point.ownerName.isNotEmpty ||
        point.powerSourceType.isNotEmpty ||
        point.netSourceType.isNotEmpty ||
        point.hasGps;
    if (!hasDetails) return const SizedBox.shrink();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(Icons.info_outline, 'بيانات النقطة'),
          if (point.pointNumber.trim().isNotEmpty)
            _infoRow(Icons.tag, 'رقم النقطة', point.pointNumber),
          _infoRow(Icons.flag_outlined, 'الحالة', point.status.label),
          if (point.ownerName.isNotEmpty)
            _infoRow(Icons.person_outline, 'مالك الموقع', point.ownerName),
          if (point.ownerPhone.isNotEmpty) ...[
            _infoRow(Icons.phone_outlined, 'هاتف المالك', point.ownerPhone),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _callOwner(point.ownerPhone),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('اتصال'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _whatsappOwner(point.ownerPhone),
                    icon: const Icon(Icons.chat_outlined, size: 18),
                    label: const Text('واتساب'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (point.powerSourceType.isNotEmpty)
            _infoRow(
              Icons.bolt_outlined,
              'مصدر الكهرباء',
              _sourceText(
                point.powerSourceType,
                _powerSourceLabel,
                point.powerSourceNote,
              ),
            ),
          if (point.netSourceType.isNotEmpty)
            _infoRow(
              Icons.wifi_outlined,
              'مصدر الإنترنت',
              _sourceText(
                point.netSourceType,
                _netSourceLabel,
                point.netSourceNote,
              ),
            ),
          if (point.hasGps)
            _infoRow(
              Icons.explore_outlined,
              'الإحداثيات',
              '${point.latitude}, ${point.longitude}',
            ),
          const SizedBox(height: 4),
          StatusBadge(
            text: point.status.label,
            color: _statusColor(point.status),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(IconData icon, String title, {Widget? action}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.cyan),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            ?action,
          ],
        ),
      );

  Widget _devicesSection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(
          Icons.devices_other,
          'الأجهزة المثبتة',
          action: IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'إضافة جهاز',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DeviceFormScreen(
                  networkId: networkId,
                  kind: DeviceKind.broadcast,
                ),
              ),
            ),
          ),
        ),
        FutureBuilder<List<DeviceRow>>(
          future: DeviceService.instance.list(
            networkId,
            DeviceFilter(pointId: pointId),
          ),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <DeviceRow>[];
            if (rows.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'لا توجد أجهزة على هذه النقطة.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
              );
            }
            return Column(
              children: [
                for (final row in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(deviceKindIcon(row.device.kind)),
                    title: Text(DeviceService.displayName(row.device)),
                    subtitle: Text(
                      [
                        row.device.kind.label,
                        if (row.clientName.isNotEmpty) row.clientName,
                        if (row.device.ipAddress.isNotEmpty)
                          row.device.ipAddress,
                      ].join(' • '),
                    ),
                    trailing: StatusBadge(
                      text: row.device.status.label,
                      color: statusColor(row.device.status),
                    ),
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

  Widget _assetsSection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(
          Icons.settings_input_component,
          'الأصول المركّبة',
          action: IconButton(
            tooltip: 'إضافة أصل',
            icon: const Icon(Icons.add),
            onPressed: () => _editAsset(networkId, pointId, null),
          ),
        ),
        FutureBuilder<List<PointAsset>>(
          future: DistributionService.instance.assets(pointId),
          builder: (context, snapshot) {
            final assets = snapshot.data ?? const <PointAsset>[];
            if (assets.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'أضف السويتشات والراوترات المثبتة هنا، واربطها بالمخزون.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return Column(
              children: [
                for (final asset in assets)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(assetIcon(asset.assetType)),
                    title: Text(
                      '${asset.name}${asset.model.isEmpty ? '' : ' — ${asset.model}'}',
                    ),
                    subtitle: Text(
                      '${asset.assetType.label} • الكمية ${formatQuantity(asset.quantity)} • الحالة ${asset.conditionStatus.label}'
                      '${asset.purchaseId == null ? '' : ' • من المشتريات'}',
                    ),
                    onTap: asset.purchaseId == null
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PurchaseDetailsScreen(
                                purchaseId: asset.purchaseId!,
                              ),
                            ),
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusBadge(
                          text: asset.isManual
                              ? 'يدوي / قديم'
                              : 'مرتبط بالمخزون',
                          color: asset.isManual
                              ? AppColors.orange
                              : AppColors.green,
                        ),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert),
                          onSelected: (value) async {
                            if (value == 'edit') {
                              await _editAsset(networkId, pointId, asset);
                            } else if (value == 'delete') {
                              final ok = await confirmDialog(
                                context,
                                title: 'حذف الأصل',
                                message:
                                    'إذا كان مرتبطًا بالمخزون سيُرجَع للمخزن تلقائيًا.',
                                confirmText: 'حذف',
                                destructive: true,
                              );
                              if (!ok || !context.mounted) return;
                              await runAction(
                                context,
                                () => DistributionService.instance.deleteAsset(
                                  asset,
                                ),
                              );
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(value: 'edit', child: Text('تعديل')),
                            PopupMenuItem(value: 'delete', child: Text('حذف')),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _broadcastLinksSection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(
          Icons.link,
          'ربط أجهزة البث بالسويتش',
          action: IconButton(
            tooltip: 'إضافة ربط',
            icon: const Icon(Icons.add),
            onPressed: () => _editBroadcastLink(networkId, pointId, null),
          ),
        ),
        FutureBuilder<List<SwitchBroadcastLink>>(
          future: DistributionService.instance.broadcastLinks(pointId),
          builder: (context, snapshot) {
            final links = snapshot.data ?? const <SwitchBroadcastLink>[];
            if (links.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'اربط جهاز البث بالسويتش الذي يغذيه في هذه النقطة.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return FutureBuilder<List<PointAsset>>(
              future: DistributionService.instance.assets(pointId),
              builder: (context, assetsSnapshot) {
                final assets = assetsSnapshot.data ?? const <PointAsset>[];
                String assetName(int id) =>
                    assets.where((a) => a.id == id).firstOrNull?.name ??
                    'سويتش $id';
                return Column(
                  children: [
                    for (final link in links)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.cell_tower,
                          color: AppColors.cyan,
                        ),
                        title: Text('سويتش: ${assetName(link.switchAssetId)}'),
                        subtitle: Text(
                          [
                            _broadcastName(link.deviceId),
                            if (link.notes.isNotEmpty) link.notes,
                          ].where((e) => e.isNotEmpty).join(' • '),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                DeviceDetailsScreen(deviceId: link.deviceId),
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: 'فك الربط',
                          icon: const Icon(Icons.link_off),
                          onPressed: () async {
                            final ok = await confirmDialog(
                              context,
                              title: 'فك الربط',
                              message: 'سيتم فك ربط جهاز البث عن هذا السويتش.',
                              confirmText: 'فك الربط',
                              destructive: true,
                            );
                            if (!ok || !context.mounted) return;
                            await runAction(
                              context,
                              () => DistributionService.instance
                                  .deleteBroadcastLink(link),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ],
    ),
  );

  Future<void> _editBroadcastLink(
    int networkId,
    int pointId,
    SwitchBroadcastLink? link,
  ) async {
    final assets = await DistributionService.instance.assets(pointId);
    final switches = assets
        .where((a) => a.assetType == AssetType.switch_)
        .toList();
    if (switches.isEmpty) {
      if (mounted) {
        showSnack(context, 'أضف سويتشًا في الأصول أولًا.', error: true);
      }
      return;
    }
    final devices = (await DeviceService.instance.list(
      networkId,
      DeviceFilter(pointId: pointId),
    )).where((r) => r.device.kind == DeviceKind.broadcast).toList();
    if (devices.isEmpty) {
      if (mounted) {
        showSnack(
          context,
          'لا توجد أجهزة بث على هذه النقطة للربط.',
          error: true,
        );
      }
      return;
    }
    if (!mounted) return;
    final notes = TextEditingController(text: link?.notes ?? '');
    final formKey = GlobalKey<FormState>();
    var switchId = switches.first.id!;
    int? deviceId = devices.first.device.id;
    final saved = await showFormSheet<bool>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) => FormSheet(
          title: 'ربط جهاز بث بسويتش',
          saveLabel: 'حفظ الربط',
          onSave: () async {
            if (!formKey.currentState!.validate() || deviceId == null) {
              return;
            }
            try {
              await DistributionService.instance.saveBroadcastLink(
                SwitchBroadcastLink(
                  id: link?.id,
                  uuid: link?.uuid ?? newUuid(),
                  networkId: networkId,
                  pointId: pointId,
                  switchAssetId: switchId,
                  deviceId: deviceId!,
                  notes: notes.text,
                ),
              );
              if (context.mounted) Navigator.pop(context, true);
            } catch (error) {
              if (context.mounted) showError(context, error);
            }
          },
          body: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: switchId,
                  decoration: fieldDecoration('السويتش'),
                  items: [
                    for (final s in switches)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => switchId = v ?? switchId),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: deviceId,
                  isExpanded: true,
                  decoration: fieldDecoration('جهاز البث'),
                  items: [
                    for (final d in devices)
                      DropdownMenuItem<int?>(
                        value: d.device.id,
                        child: Text(
                          DeviceService.displayName(d.device),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => deviceId = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notes,
                  textInputAction: TextInputAction.done,
                  decoration: fieldDecoration(
                    'ملاحظات الربط',
                    icon: Icons.notes,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) showSnack(context, 'تم حفظ الربط');
  }

  Future<void> _editAsset(int networkId, int pointId, PointAsset? asset) async {
    final name = TextEditingController(text: asset?.name ?? '');
    final model = TextEditingController(text: asset?.model ?? '');
    final qty = TextEditingController(
      text: asset == null ? '1' : formatQuantity(asset.quantity),
    );
    final notes = TextEditingController(text: asset?.notes ?? '');
    final formKey = GlobalKey<FormState>();
    var type = asset?.assetType ?? AssetType.switch_;
    var condition = asset?.conditionStatus ?? AssetCondition.good;
    int? purchaseId = asset?.purchaseId;
    final saved = await showFormSheet<bool>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) => FormSheet(
          title: asset == null ? 'إضافة أصل للنقطة' : 'تعديل الأصل',
          onSave: () async {
            if (!formKey.currentState!.validate()) return;
            try {
              await DistributionService.instance.saveAsset(
                PointAsset(
                  id: asset?.id,
                  uuid: asset?.uuid ?? newUuid(),
                  networkId: networkId,
                  pointId: pointId,
                  purchaseId: purchaseId,
                  name: name.text,
                  assetType: type,
                  model: model.text,
                  quantity: v.parseDecimal(qty.text) ?? 1,
                  isManual: purchaseId == null,
                  conditionStatus: condition,
                  notes: notes.text,
                ),
              );
              if (context.mounted) Navigator.pop(context, true);
            } catch (error) {
              if (context.mounted) showError(context, error);
            }
          },
          body: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: name,
                  autofocus: true,
                  decoration: fieldDecoration(
                    'اسم الجهاز',
                    icon: Icons.badge_outlined,
                  ),
                  validator: (value) =>
                      validateRequired(value, field: 'اسم الجهاز'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AssetType>(
                  initialValue: type,
                  decoration: fieldDecoration('نوع الأصل'),
                  items: [
                    for (final t in AssetType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) => setState(() => type = v ?? AssetType.other),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AssetCondition>(
                  initialValue: condition,
                  decoration: fieldDecoration('حالة الأصل'),
                  items: [
                    for (final c in AssetCondition.values)
                      DropdownMenuItem(value: c, child: Text(c.label)),
                  ],
                  onChanged: (v) =>
                      setState(() => condition = v ?? AssetCondition.good),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: model,
                  decoration: fieldDecoration(
                    'الموديل',
                    icon: Icons.memory_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: qty,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: fieldDecoration('الكمية', icon: Icons.numbers),
                  validator: (value) => v.validateNonNegativeNumber(value),
                ),
                const SizedBox(height: 12),
                FutureBuilder<List<StockItem>>(
                  future: InventoryService.instance.stock(networkId),
                  builder: (context, snapshot) {
                    final items = snapshot.data ?? const <StockItem>[];
                    final ids = items.map((i) => i.purchase.id).toSet();
                    return DropdownButtonFormField<int?>(
                      initialValue: ids.contains(purchaseId)
                          ? purchaseId
                          : null,
                      isExpanded: true,
                      decoration: fieldDecoration('ربط بالمخزون (اختياري)'),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('بدون ربط — جهاز قديم / يدوي'),
                        ),
                        for (final item in items)
                          DropdownMenuItem<int?>(
                            value: item.purchase.id,
                            child: Text(
                              '${item.purchase.itemName} — المتاح ${formatQuantity(item.balance)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => purchaseId = value),
                    );
                  },
                ),
                const SizedBox(height: 6),
                const Text(
                  'عند الربط بالمخزون يُخصم تركيب الجهاز من الرصيد ويُسجَّل كحركة صرف للنقطة.',
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notes,
                  maxLines: 2,
                  decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) showSnack(context, 'تم حفظ الأصل');
  }

  Widget _portsSection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(
          Icons.cable,
          'منافذ السويتش',
          action: IconButton(
            tooltip: 'إضافة منفذ',
            icon: const Icon(Icons.add),
            onPressed: () => _editPort(networkId, pointId, null),
          ),
        ),
        FutureBuilder<List<PointAsset>>(
          future: DistributionService.instance.assets(pointId),
          builder: (context, assetsSnapshot) {
            final switches = (assetsSnapshot.data ?? const <PointAsset>[])
                .where((a) => a.assetType == AssetType.switch_)
                .toList();
            if (switches.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'أضف سويتشًا في الأصول أولًا لتسجيل منافذه.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return FutureBuilder<List<SwitchPort>>(
              future: DistributionService.instance.ports(pointId),
              builder: (context, snapshot) {
                final ports = snapshot.data ?? const <SwitchPort>[];
                return Column(
                  children: [
                    for (final sw in switches)
                      Builder(
                        builder: (context) {
                          final own =
                              ports
                                  .where((p) => p.switchAssetId == sw.id)
                                  .toList()
                                ..sort(
                                  (a, b) =>
                                      a.portNumber.compareTo(b.portNumber),
                                );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sw.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (own.isEmpty)
                                  const Text(
                                    'لا توجد منافذ مسجلة.',
                                    style: TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 12,
                                    ),
                                  )
                                else
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final port in own)
                                        ActionChip(
                                          avatar: Icon(
                                            port.isUplink
                                                ? Icons.call_made
                                                : (port.deviceId == null
                                                      ? Icons
                                                            .radio_button_unchecked
                                                      : Icons.link),
                                            size: 16,
                                            color: port.deviceId == null
                                                ? AppColors.muted
                                                : AppColors.cyan,
                                          ),
                                          label: Text('م${port.portNumber}'),
                                          onPressed: () => _editPort(
                                            networkId,
                                            pointId,
                                            port,
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            );
          },
        ),
      ],
    ),
  );

  Future<void> _editPort(int networkId, int pointId, SwitchPort? port) async {
    final assets = await DistributionService.instance.assets(pointId);
    final switches = assets
        .where((a) => a.assetType == AssetType.switch_)
        .toList();
    if (switches.isEmpty) {
      if (mounted) {
        showSnack(context, 'أضف سويتشًا في الأصول أولًا.', error: true);
      }
      return;
    }
    final point = await DistributionService.instance.getPoint(pointId);
    final service = DistributionService.instance;
    final allAreas = await service.areasOf(networkId);
    final areaById = {for (final a in allAreas) a.id!: a};
    final pointAreaId = point?.areaId;
    final parentAreaId = pointAreaId == null
        ? null
        : areaById[pointAreaId]?.parentId;
    bool inScopeArea(int? areaId) =>
        areaId != null &&
        (areaId == pointAreaId ||
            (parentAreaId != null &&
                parentAreaId != 0 &&
                areaId == parentAreaId));

    final clients = (await ClientService.instance.list(
      networkId,
    )).where((c) => inScopeArea(c.client.areaId)).toList();
    final devices =
        (await DeviceService.instance.list(networkId, const DeviceFilter()))
            .where(
              (r) =>
                  r.device.pointId == pointId ||
                  (r.device.clientId != null &&
                      clients.any((c) => c.client.id == r.device.clientId)),
            )
            .toList();
    if (!mounted) return;
    final number = TextEditingController(
      text: port == null ? '' : '${port.portNumber}',
    );
    final notes = TextEditingController(text: port?.notes ?? '');
    final customer = TextEditingController(text: port?.customerName ?? '');
    final modem = TextEditingController(text: port?.modemReference ?? '');
    final search = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var switchId = port?.switchAssetId ?? switches.first.id!;
    int? deviceId = port?.deviceId;
    int? clientId = port?.clientId;
    var uplink = port?.isUplink ?? false;

    String deviceLabel(DeviceRow row) {
      final parts = <String>[DeviceService.displayName(row.device)];
      if (row.device.model.isNotEmpty) parts.add(row.device.model);
      if (row.device.ipAddress.isNotEmpty) parts.add(row.device.ipAddress);
      if (row.device.macAddress.isNotEmpty) parts.add(row.device.macAddress);
      if (row.device.vlanId.isNotEmpty) parts.add('VLAN ${row.device.vlanId}');
      if (row.clientName.isNotEmpty) parts.add(row.clientName);
      return parts.join(' • ');
    }

    bool matches(String text, String q) =>
        q.isEmpty || text.toLowerCase().contains(q.toLowerCase());

    final saved = await showFormSheet<bool>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) => FormSheet(
          title: port == null ? 'إضافة منفذ' : 'تعديل المنفذ',
          leadingAction: port == null
              ? null
              : TextButton(
                  onPressed: () async {
                    await DistributionService.instance.deletePort(port);
                    if (context.mounted) Navigator.pop(context, true);
                  },
                  child: const Text(
                    'حذف المنفذ',
                    style: TextStyle(color: AppColors.red),
                  ),
                ),
          onSave: () async {
            if (!formKey.currentState!.validate()) return;
            try {
              await DistributionService.instance.assignPort(
                SwitchPort(
                  id: port?.id,
                  uuid: port?.uuid ?? newUuid(),
                  networkId: networkId,
                  pointId: pointId,
                  switchAssetId: switchId,
                  portNumber: int.parse(number.text),
                  isUplink: uplink,
                  deviceId: deviceId,
                  clientId: clientId,
                  customerName: customer.text,
                  modemReference: modem.text,
                  notes: notes.text,
                ),
              );
              if (context.mounted) Navigator.pop(context, true);
            } catch (error) {
              if (context.mounted) showError(context, error);
            }
          },
          body: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: switches.any((s) => s.id == switchId)
                      ? switchId
                      : switches.first.id,
                  decoration: fieldDecoration('السويتش'),
                  items: [
                    for (final s in switches)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => switchId = v ?? switchId),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: number,
                  keyboardType: TextInputType.number,
                  decoration: fieldDecoration(
                    'رقم المنفذ',
                    icon: Icons.numbers,
                  ),
                  validator: (value) {
                    final n = int.tryParse(value ?? '');
                    if (n == null || n <= 0 || n > 96) {
                      return 'أدخل رقم منفذ صحيحًا.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: uplink,
                  onChanged: (v) => setState(() => uplink = v),
                  title: const Text('منفذ Uplink / تغذية'),
                ),
                TextField(
                  controller: search,
                  decoration: fieldDecoration(
                    'ابحث بالاسم أو IP أو MAC أو VLAN',
                    icon: Icons.search,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'العميل على المنفذ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<int?>(
                  initialValue: clients.any((c) => c.client.id == clientId)
                      ? clientId
                      : null,
                  isExpanded: true,
                  decoration: fieldDecoration('عميل المنطقة'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('بدون عميل'),
                    ),
                    for (final c in clients.where(
                      (c) => matches(
                        '${c.client.fullName} ${c.client.phone}',
                        search.text,
                      ),
                    ))
                      DropdownMenuItem<int?>(
                        value: c.client.id,
                        child: Text(
                          '${c.client.fullName}${c.client.phone.isEmpty ? '' : ' — ${c.client.phone}'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => clientId = v),
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'الجهاز على المنفذ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<int?>(
                  initialValue: devices.any((d) => d.device.id == deviceId)
                      ? deviceId
                      : null,
                  isExpanded: true,
                  decoration: fieldDecoration('جهاز المنطقة / النقطة'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('منفذ حر'),
                    ),
                    for (final d in devices.where(
                      (d) => matches(
                        '${deviceLabel(d)} ${d.device.deviceType} ${d.device.manufacturer}',
                        search.text,
                      ),
                    ))
                      DropdownMenuItem<int?>(
                        value: d.device.id,
                        child: Text(
                          deviceLabel(d),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => deviceId = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: customer,
                  decoration: fieldDecoration(
                    'اسم العميل على المنفذ',
                    icon: Icons.person_outline,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: modem,
                  decoration: fieldDecoration(
                    'مرجع المودم / الجهاز',
                    icon: Icons.router_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notes,
                  decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) showSnack(context, 'تم حفظ المنفذ');
  }

  /// Live broadcast-device name for a switch broadcast link row.
  String _broadcastName(int deviceId) {
    final cached = _broadcastNames[deviceId];
    if (cached != null) return cached;
    // Fire-and-forget refresh; the row repaints with the name once loaded.
    DeviceService.instance.get(deviceId).then((device) {
      if (device != null && mounted) {
        setState(() {
          _broadcastNames[deviceId] = DeviceService.displayName(device);
        });
      }
    });
    return 'جهاز بث';
  }

  /// Ready units assigned to this point (ready or already installed here).
  Widget _readySection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(Icons.tune, 'أجهزة جاهزة مخصصة للنقطة'),
        FutureBuilder<List<ReadyDeviceRow>>(
          future: ReadyDeviceService.instance.list(networkId, pointId: pointId),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <ReadyDeviceRow>[];
            if (rows.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'لا توجد أجهزة جاهزة مخصصة لهذه النقطة.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return Column(
              children: [
                for (final r in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.tune,
                      color: r.ready.isReady ? AppColors.green : AppColors.blue,
                    ),
                    title: Text(r.itemName),
                    subtitle: Text(
                      [
                        r.ready.status.label,
                        if (r.ready.ipAddress.isNotEmpty) r.ready.ipAddress,
                        if (r.ready.macAddress.isNotEmpty) r.ready.macAddress,
                        r.ready.broadcastTypeText,
                      ].join(' • '),
                    ),
                    trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
                    onTap: r.ready.deviceId == null
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => DeviceDetailsScreen(
                                deviceId: r.ready.deviceId!,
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

  Widget _stockSection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(
          Icons.inventory_2_outlined,
          'المخزون في النقطة',
          action: TextButton.icon(
            onPressed: () => showMovementSheet(
              context,
              networkId: networkId,
              type: MovementType.issue,
              pointId: pointId,
            ),
            icon: const Icon(Icons.outbox_outlined),
            label: const Text('صرف'),
          ),
        ),
        FutureBuilder<List<PointStock>>(
          future: InventoryService.instance.pointStock(pointId),
          builder: (context, snapshot) {
            final items = snapshot.data ?? const <PointStock>[];
            if (items.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'لم يُصرف شيء لهذه النقطة.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return Column(
              children: [
                for (final item in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(categoryIcon(item.purchase.category)),
                    title: Text(item.purchase.itemName),
                    subtitle: Text(item.purchase.category),
                    trailing: Text(
                      '${formatQuantity(item.quantity)} ${item.purchase.unit}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.cyan,
                      ),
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

  Widget _historySection(int networkId, int pointId) => AppCard(
    child: Column(
      children: [
        _sectionHeader(Icons.history, 'آخر الحركات'),
        FutureBuilder<List<MovementRow>>(
          future: InventoryService.instance.history(
            networkId,
            pointId: pointId,
            limit: 30,
          ),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <MovementRow>[];
            if (rows.isEmpty) {
              return const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'لا توجد حركات.',
                  style: TextStyle(color: AppColors.muted),
                ),
              );
            }
            return Column(
              children: [for (final row in rows) MovementTile(row: row)],
            );
          },
        ),
      ],
    ),
  );
}
