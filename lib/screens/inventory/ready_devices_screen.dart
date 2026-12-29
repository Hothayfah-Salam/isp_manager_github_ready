import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/inventory_service.dart';
import '../../services/ready_device_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../utils/validators.dart' as v;
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../devices/device_details_screen.dart';

/// Configured units held in stock, ready to install. Preparing a unit
/// linked to a purchase deducts one unit from that purchase immediately;
/// a standalone unit needs no purchase. Installing creates the point asset
/// (linked units) and a device record.
class ReadyDevicesScreen extends StatefulWidget {
  final int networkId;

  /// Initial filter: true shows only units still ready in stock.
  final bool readyOnly;

  /// Initial search text (e.g. opened from a global-search result).
  final String initialSearch;
  const ReadyDevicesScreen({
    super.key,
    required this.networkId,
    this.readyOnly = true,
    this.initialSearch = '',
  });

  @override
  State<ReadyDevicesScreen> createState() => _ReadyDevicesScreenState();
}

class _ReadyDevicesScreenState extends State<ReadyDevicesScreen> {
  final _search = TextEditingController();
  late bool _readyOnly;

  @override
  void initState() {
    super.initState();
    _readyOnly = widget.readyOnly;
    _search.text = widget.initialSearch;
    if (widget.initialSearch.trim().isNotEmpty) {
      // Show every unit so the searched one is visible even if already
      // installed; the search text alone narrows the list to it.
      _readyOnly = false;
    }
    AppEvents.changed.addListener(_refresh);
    _search.addListener(_refresh);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الأجهزة المبرمجة الجاهزة'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير الأجهزة الجاهزة PDF',
            loader: () async {
              final rows = await ReadyDeviceService.instance.list(
                widget.networkId,
                readyOnly: _readyOnly,
                search: _search.text,
              );
              return [
                ReportTable(
                  title: 'الأجهزة الجاهزة',
                  subtitle:
                      '${rows.length} جهاز — ${_readyOnly ? 'جاهزة بالمخزون فقط' : 'كل الحالات'}'
                      '${_search.text.trim().isEmpty ? '' : ' — بحث: «${_search.text.trim()}»'}',
                  columns: const [
                    'الصنف',
                    'الفئة',
                    'IP',
                    'MAC',
                    'VLAN',
                    'نوع البث',
                    'الموقع',
                    'الحالة',
                    'تاريخ التجهيز',
                  ],
                  rows: rows
                      .map(
                        (r) => [
                          r.itemName,
                          r.category,
                          r.ready.ipAddress,
                          r.ready.macAddress,
                          r.ready.vlanId,
                          r.ready.broadcastTypeText,
                          r.ready.location,
                          r.ready.status.label,
                          r.ready.createdAt.length >= 10
                              ? r.ready.createdAt.substring(0, 10)
                              : r.ready.createdAt,
                        ],
                      )
                      .toList(),
                ),
              ];
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(104),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  decoration: fieldDecoration(
                    'ابحث بـ IP أو MAC أو الصنف أو الموقع',
                    icon: Icons.search,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: true, label: Text('جاهزة بالمخزون')),
                      ButtonSegment(value: false, label: Text('الكل')),
                    ],
                    selected: {_readyOnly},
                    onSelectionChanged: (s) =>
                        setState(() => _readyOnly = s.first),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('تجهيز جهاز'),
      ),
      body: FutureBuilder<List<ReadyDeviceRow>>(
        future: ReadyDeviceService.instance.list(
          widget.networkId,
          readyOnly: _readyOnly,
          search: _search.text,
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Loading();
          }
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل الأجهزة الجاهزة',
              subtitle: friendlyError(snapshot.error!),
            );
          }
          final rows = snapshot.data ?? const <ReadyDeviceRow>[];
          if (rows.isEmpty) {
            return EmptyState(
              icon: Icons.tune,
              title: 'لا توجد أجهزة جاهزة',
              subtitle:
                  'جهّز جهازًا مبرمجًا (IP وMAC وVLAN) ليكون جاهزًا للتركيب '
                  'في أي نقطة — مرتبطًا ببند شراء يُخصم فورًا، أو مستقلًا بدونه.',
              action: FilledButton.icon(
                onPressed: () => _edit(context, null),
                icon: const Icon(Icons.add),
                label: const Text('تجهيز جهاز'),
              ),
            );
          }
          return Centered(
            maxWidth: 1100,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) => _tile(rows[index]),
            ),
          );
        },
      ),
    );
  }

  Widget _tile(ReadyDeviceRow row) {
    final ready = row.ready;
    final isReady = ready.status == ReadyStatus.ready;
    final isSwitch = ready.isSwitch;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: (isReady ? AppColors.green : AppColors.blue).withValues(
                alpha: 0.12,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isSwitch
                  ? Icons.device_hub
                  : (isReady ? Icons.tune : Icons.check_circle_outline),
              color: isReady ? AppColors.green : AppColors.blue,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.itemName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [
                    ready.unitKind.label,
                    row.category,
                    if (ready.ipAddress.isNotEmpty) ready.ipAddress,
                    if (ready.macAddress.isNotEmpty) ready.macAddress,
                    if (ready.vlanId.isNotEmpty) 'VLAN ${ready.vlanId}',
                    ready.broadcastTypeText,
                    if (ready.location.isNotEmpty) ready.location,
                  ].join(' • '),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          StatusBadge(
            text: ready.status.label,
            color: isReady ? AppColors.green : AppColors.blue,
          ),
          if (isReady)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) async {
                switch (value) {
                  case 'deploy':
                    await _deploy(context, ready);
                  case 'edit':
                    await _edit(context, ready);
                  case 'delete':
                    await _delete(context, ready);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'deploy',
                  child: ListTile(
                    leading: Icon(Icons.install_desktop_outlined),
                    title: Text('تركيب في نقطة'),
                  ),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('تعديل'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('حذف'),
                  ),
                ),
              ],
            )
          else
            IconButton(
              tooltip: isSwitch ? 'سويتش مركّب في نقطة' : 'فتح الجهاز المركّب',
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: (ready.deviceId == null || isSwitch)
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            DeviceDetailsScreen(deviceId: ready.deviceId!),
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, ReadyDevice ready) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف الجهاز الجاهز',
      message: ready.purchaseId == null
          ? 'سيُحذف هذا الجهاز المستقل من المخزون الجاهز.'
          : (ready.stockDeducted
                ? 'ستعود الوحدة التي خُصمت عند التجهيز إلى رصيد المشتريات.'
                : 'سيتحرر الحجز عن وحدة من رصيد المشتريات.'),
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runAction(
      context,
      () => ReadyDeviceService.instance.delete(ready.id!),
      success: 'تم حذف الجهاز الجاهز',
    );
  }

  Future<void> _edit(BuildContext context, ReadyDevice? ready) async {
    final ip = TextEditingController(text: ready?.ipAddress ?? '');
    final mac = TextEditingController(text: ready?.macAddress ?? '');
    final vlan = TextEditingController(text: ready?.vlanId ?? '');
    final location = TextEditingController(text: ready?.location ?? '');
    final notes = TextEditingController(text: ready?.notes ?? '');
    final deviceLabel = TextEditingController(text: ready?.deviceLabel ?? '');
    final manufacturer = TextEditingController(text: ready?.manufacturer ?? '');
    final model = TextEditingController(text: ready?.model ?? '');
    final formKey = GlobalKey<FormState>();
    final broadcastText = TextEditingController(
      text: ready?.broadcastTypeText ?? '',
    );
    int? purchaseId = ready?.purchaseId;
    var unitKind = ready?.unitKind ?? ReadyUnitKind.broadcast;

    await showFormSheet<void>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) => FormSheet(
          title: ready == null ? 'تجهيز جهاز جاهز' : 'تعديل الجهاز الجاهز',
          onSave: () async {
            if (!formKey.currentState!.validate()) return;
            try {
              if (ready == null) {
                await ReadyDeviceService.instance.create(
                  ReadyDevice(
                    uuid: newUuid(),
                    networkId: widget.networkId,
                    purchaseId: purchaseId,
                    deviceLabel: deviceLabel.text,
                    manufacturer: manufacturer.text,
                    model: model.text,
                    unitKind: unitKind,
                    ipAddress: ip.text,
                    macAddress: mac.text,
                    vlanId: vlan.text,
                    broadcastType: ready?.broadcastType ?? BroadcastType.home,
                    broadcastTypeLabel: broadcastText.text,
                    location: location.text,
                    notes: notes.text,
                  ),
                );
              } else {
                await ReadyDeviceService.instance.update(
                  ReadyDevice(
                    id: ready.id,
                    uuid: ready.uuid,
                    networkId: widget.networkId,
                    purchaseId: ready.purchaseId,
                    deviceLabel: deviceLabel.text,
                    manufacturer: manufacturer.text,
                    model: model.text,
                    unitKind: ready.unitKind,
                    ipAddress: ip.text,
                    macAddress: mac.text,
                    vlanId: vlan.text,
                    broadcastType: ready.broadcastType,
                    broadcastTypeLabel: broadcastText.text,
                    location: location.text,
                    notes: notes.text,
                  ),
                );
              }
              if (context.mounted) Navigator.pop(context);
            } catch (error) {
              if (context.mounted) showError(context, error);
            }
          },
          body: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ready == null)
                  DropdownButtonFormField<ReadyUnitKind>(
                    initialValue: unitKind,
                    isExpanded: true,
                    decoration: fieldDecoration(
                      'نوع الجهاز الجاهز',
                      icon: Icons.devices_other_outlined,
                    ),
                    items: [
                      for (final k in ReadyUnitKind.values)
                        DropdownMenuItem(value: k, child: Text(k.label)),
                    ],
                    onChanged: (val) => setState(() {
                      unitKind = val ?? ReadyUnitKind.broadcast;
                      purchaseId = null;
                    }),
                  ),
                if (ready == null) const SizedBox(height: 12),
                FutureBuilder<List<StockItem>>(
                  future: InventoryService.instance.stock(widget.networkId),
                  builder: (context, snapshot) {
                    final items = (snapshot.data ?? const <StockItem>[])
                        .where(
                          (i) =>
                              i.balance > 0 &&
                              ReadyDeviceService.categoryMatchesKind(
                                i.purchase,
                                unitKind,
                              ),
                        )
                        .toList();
                    if (ready != null) {
                      // Keep the original purchase selectable while editing.
                      final all = snapshot.data ?? const <StockItem>[];
                      if (!items.any((i) => i.purchase.id == purchaseId)) {
                        items.addAll(
                          all.where((i) => i.purchase.id == purchaseId),
                        );
                      }
                    }
                    final ids = items.map((i) => i.purchase.id).toSet();
                    return DropdownButtonFormField<int?>(
                      initialValue: ids.contains(purchaseId)
                          ? purchaseId
                          : null,
                      isExpanded: true,
                      decoration: fieldDecoration(
                        'بند الشراء (اختياري)',
                        icon: Icons.inventory_2_outlined,
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text(
                            'بدون بند شراء — جهاز جاهز مستقل',
                            overflow: TextOverflow.ellipsis,
                          ),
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
                      onChanged: ready == null
                          ? (val) => setState(() => purchaseId = val)
                          : null,
                    );
                  },
                ),
                if (purchaseId == null) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: deviceLabel,
                    decoration: fieldDecoration(
                      'وصف الجهاز المستقل *',
                      icon: Icons.devices_other_outlined,
                    ),
                    validator: (val) => (val == null || val.trim().isEmpty)
                        ? 'اكتب وصف الجهاز المستقل.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: manufacturer,
                    decoration: fieldDecoration(
                      'الشركة المصنّعة (اختياري)',
                      icon: Icons.factory_outlined,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: model,
                    decoration: fieldDecoration(
                      'الموديل (اختياري)',
                      icon: Icons.model_training_outlined,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: ip,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: fieldDecoration(
                    'عنوان IP (اختياري)',
                    icon: Icons.numbers,
                  ),
                  validator: (val) => v.validateIp(val),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: mac,
                  textDirection: TextDirection.ltr,
                  decoration: fieldDecoration(
                    'عنوان MAC (اختياري)',
                    icon: Icons.fingerprint,
                  ),
                  validator: (val) => v.validateMac(val),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: vlan,
                  keyboardType: TextInputType.number,
                  decoration: fieldDecoration(
                    'VLAN (اختياري)',
                    icon: Icons.lan_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: broadcastText,
                  decoration: fieldDecoration(
                    'نوع البث (اختياري)',
                    icon: Icons.broadcast_on_personal_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: location,
                  decoration: fieldDecoration(
                    'الموقع / مكان التركيب المتوقع',
                    icon: Icons.place_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notes,
                  maxLines: 2,
                  decoration: fieldDecoration('ملاحظات', icon: Icons.notes),
                ),
                const SizedBox(height: 8),
                Text(
                  purchaseId == null
                      ? (unitKind == ReadyUnitKind.switch_
                            ? 'سويتش مستقل بلا بند شراء: لن يتغير أي رصيد مخزون، وعند التركيب سيُسجَّل أصل سويتش في النقطة لتسجيل منافذه.'
                            : 'جهاز مستقل بلا بند شراء: لن يتغير أي رصيد مخزون، وعند التركيب سيُسجَّل جهازًا عاديًا في النقطة.')
                      : 'عند الربط ببند شراء يُخصم جهاز واحد من رصيد المشتريات فور التجهيز، ويُعاد تلقائيًا إذا حُذف الجهاز الجاهز قبل تركيبه.',
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deploy(BuildContext context, ReadyDevice ready) =>
      showReadyDeploySheet(context, networkId: widget.networkId, ready: ready);
}

/// Install sheet for a ready unit: pick the point (and the client for a
/// home device), then deploy. Used by the ready-stock screen and by the
/// «الأجهزة في المخزون الجاهز» filter inside broadcast devices.
Future<void> showReadyDeploySheet(
  BuildContext context, {
  required int networkId,
  required ReadyDevice ready,
}) async {
  final name = TextEditingController(text: ready.deviceLabel);
  final formKey = GlobalKey<FormState>();
  var kind = DeviceKind.broadcast;
  final isSwitch = ready.isSwitch;
  int? pointId;
  int? clientId;
  String clientName = '';
  var saving = false;

  await showFormSheet<void>(
    context,
    (context) => StatefulBuilder(
      builder: (context, setState) => FormSheet(
        title: isSwitch ? 'تركيب السويتش الجاهز' : 'تركيب الجهاز الجاهز',
        saveLabel: saving ? 'جارٍ التركيب…' : 'تركيب',
        onSave: () async {
          if (saving) return;
          if (!formKey.currentState!.validate()) return;
          if (pointId == null) {
            showSnack(context, 'اختر النقطة أولًا.', error: true);
            return;
          }
          if (!isSwitch && kind == DeviceKind.home && clientId == null) {
            showSnack(context, 'اختر العميل للجهاز المنزلي.', error: true);
            return;
          }
          setState(() => saving = true);
          try {
            final resultId = await ReadyDeviceService.instance.deploy(
              readyId: ready.id!,
              pointId: pointId!,
              clientId: isSwitch ? null : clientId,
              kind: kind,
              deviceName: name.text,
            );
            if (context.mounted) {
              Navigator.pop(context);
              if (!isSwitch) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DeviceDetailsScreen(deviceId: resultId),
                  ),
                );
              } else {
                showSnack(
                  context,
                  'رُكّب السويتش في النقطة كأصل — سجّل منافذه من ملف النقطة.',
                );
              }
            }
          } catch (error) {
            if (context.mounted) showError(context, error);
            setState(() => saving = false);
          }
        },
        body: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isSwitch
                    ? (ready.purchaseId == null
                          ? 'سويتش مستقل بلا بند شراء: سيُسجَّل أصل سويتش في النقطة دون أي حركة مخزون.'
                          : 'سيُنشأ أصل سويتش في النقطة (الوحدة خُصمت من المشتريات عند التجهيز) لتسجيل منافذه منه.')
                    : ready.purchaseId == null
                    ? 'جهاز مستقل بلا بند شراء: سيُسجَّل جهازًا في النقطة دون أي حركة مخزون.'
                    : 'سيُنشأ أصل في النقطة ويُسجَّل جهاز جديد بإعدادات هذا الجهاز الجاهز (الوحدة خُصمت من المشتريات عند التجهيز).',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              PointPicker(
                networkId: networkId,
                value: pointId,
                allowNone: false,
                label: 'النقطة *',
                onChanged: (val) => setState(() => pointId = val),
              ),
              const SizedBox(height: 12),
              if (!isSwitch) ...[
                DropdownButtonFormField<DeviceKind>(
                  initialValue: kind,
                  decoration: fieldDecoration('نوع الجهاز المركّب'),
                  items: [
                    for (final k in DeviceKind.values)
                      DropdownMenuItem(value: k, child: Text(k.label)),
                  ],
                  onChanged: (val) => setState(() {
                    kind = val ?? DeviceKind.broadcast;
                    if (kind != DeviceKind.home) {
                      clientId = null;
                      clientName = '';
                    }
                  }),
                ),
              ],
              if (!isSwitch && kind == DeviceKind.home) ...[
                const SizedBox(height: 12),
                AppCard(
                  onTap: () async {
                    final chosen = await pickClient(
                      context,
                      networkId: networkId,
                      selectedId: clientId,
                    );
                    if (chosen != null) {
                      setState(() {
                        clientId = chosen.client.id;
                        clientName = chosen.client.fullName;
                      });
                    }
                  },
                  child: Row(
                    children: [
                      const Icon(Icons.person_outline, color: AppColors.muted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          clientId == null ? 'اختر العميل (مطلوب)' : clientName,
                          style: TextStyle(
                            color: clientId == null ? AppColors.muted : null,
                          ),
                        ),
                      ),
                      const Icon(Icons.search),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: name,
                decoration: fieldDecoration(
                  isSwitch ? 'اسم السويتش (اختياري)' : 'اسم الجهاز (اختياري)',
                  icon: Icons.badge_outlined,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
