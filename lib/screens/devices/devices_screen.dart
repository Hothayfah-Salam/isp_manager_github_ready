import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/device_excel_service.dart';
import '../../services/device_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../services/ready_device_service.dart';
import '../inventory/ready_devices_screen.dart';
import 'device_form_screen.dart';
import 'device_details_screen.dart';

class DevicesScreen extends StatefulWidget {
  final int networkId;
  final DeviceKind? initialKind;
  const DevicesScreen({super.key, required this.networkId, this.initialKind});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final _search = TextEditingController();
  DeviceKind? _kind;
  String _statusFilter = 'all';
  DeviceStatus? get _status =>
      (_statusFilter == 'all' || _statusFilter == 'readyStock')
      ? null
      : DeviceStatus.values.firstWhere(
          (s) => s.name == _statusFilter,
          orElse: () => DeviceStatus.monitoring,
        );
  bool get _readyStockOnly => _statusFilter == 'readyStock';
  String _manufacturer = '';

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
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

  Future<void> _addDevice() async {
    if (_kind != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              DeviceFormScreen(networkId: widget.networkId, kind: _kind!),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.cell_tower),
              title: const Text('إضافة جهاز بث'),
              subtitle: const Text('اختر طبيعة البث: منزلي أو شوارع'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DeviceFormScreen(
                      networkId: widget.networkId,
                      kind: DeviceKind.broadcast,
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.router_outlined),
              title: const Text('إضافة جهاز منزلي'),
              subtitle: const Text('جهاز عميل مرتبط بجهاز بث'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DeviceFormScreen(
                      networkId: widget.networkId,
                      kind: DeviceKind.home,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportDevices() async {
    if (_readyStockOnly) {
      showSnack(
        context,
        'الأجهزة الجاهزة بالمخزون تُدار من شاشة المخزون الجاهز.',
        error: true,
      );
      return;
    }
    try {
      final rows = await DeviceService.instance.list(
        widget.networkId,
        DeviceFilter(
          kind: _kind,
          status: _status,
          search: _search.text,
          manufacturer: _manufacturer,
        ),
      );
      final bytes = DeviceExcelService.instance.createBytes(rows);
      final path = await FilePicker.saveFile(
        dialogTitle: 'تصدير الأجهزة إلى Excel',
        fileName: 'devices_${widget.networkId}.xlsx',
        bytes: bytes,
      );
      if (path != null && mounted) {
        showSnack(context, 'تم تصدير ${rows.length} جهاز: $path');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _importDevices() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );
    if (file == null || !mounted) return;
    List<DeviceImportRow> parsed;
    try {
      final bytes = await file.readAsBytes();
      parsed = DeviceExcelService.instance.readBytes(bytes);
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (!mounted) return;
    final valid = parsed.where((r) => r.isValid).length;
    // The import target kind comes from this screen: broadcast imports land
    // in «أجهزة البث» and home imports in «الأجهزة المنزلية». When the
    // «الكل» filter is active the user must pick the kind explicitly.
    DeviceKind? targetKind = _kind;
    if (targetKind == null) {
      targetKind = await showDialog<DeviceKind>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('نوع الأجهزة المستوردة'),
          content: const Text(
            'أنت في عرض «الكل». اختر نوع الأجهزة التي سيستوردها هذا الملف، وستظهر في قسمها مباشرة.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, DeviceKind.home),
              child: const Text('الأجهزة المنزلية'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, DeviceKind.broadcast),
              child: const Text('أجهزة البث'),
            ),
          ],
        ),
      );
      if (targetKind == null || !mounted) return;
    }
    final mode = await showDialog<ImportDuplicateMode>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('معاينة استيراد Excel'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'صفوف صالحة: $valid من ${parsed.length} — ستُستورد كـ${targetKind!.label}',
                ),
                const SizedBox(height: 8),
                const Text(
                  'الصفوف ذات القيم غير الصالحة (IP أو MAC أو VLAN خاطئ) ستُتخطى. الحقول الفارغة تُستورد فارغة ويمكن إكمالها لاحقًا من تعديل الجهاز. الأجهزة المكررة (نفس IP أو MAC) تُتخطى افتراضيًا ويمكن تحديثها بدلًا من ذلك.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                for (final row in parsed.take(30))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      row.isValid
                          ? 'سطر ${row.rowNumber}: ${row.values['customerName'] ?? ''} — ${row.values['ipAddress'] ?? ''}${row.warnings.isEmpty ? '' : ' (${row.warnings.join('، ')})'}'
                          : 'سطر ${row.rowNumber}: ${row.errors.join('، ')}',
                      style: TextStyle(
                        color: row.isValid ? null : AppColors.red,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (parsed.length > 30)
                  const Text(
                    '…توجد صفوف إضافية ستُعالج كلها.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ImportDuplicateMode.update),
            child: const Text('استيراد وتحديث المكرر'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ImportDuplicateMode.skip),
            child: const Text('استيراد وتخطي المكرر'),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    try {
      final summary = await DeviceExcelService.instance.importRows(
        widget.networkId,
        parsed,
        kind: targetKind,
        mode: mode,
      );
      if (mounted) {
        showSnack(
          context,
          'اكتمل الاستيراد: جديد ${summary.inserted}، محدّث ${summary.updated}، متخطى ${summary.skipped}',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// «الأجهزة في المخزون الجاهز» filter view: programmed units still in
  /// stock. Installing one from here records it as a network device.
  Widget _readyStockBody() {
    return FutureBuilder<List<ReadyDeviceRow>>(
      future: ReadyDeviceService.instance.list(
        widget.networkId,
        readyOnly: true,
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
            title: 'لا توجد أجهزة جاهزة بالمخزون',
            subtitle:
                'جهّز جهازًا مبرمجًا من المخزون الجاهز، ثم ركّبه من هنا ليصبح ضمن أجهزة الشبكة.',
            action: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      ReadyDevicesScreen(networkId: widget.networkId),
                ),
              ),
              icon: const Icon(Icons.tune),
              label: const Text('فتح المخزون الجاهز'),
            ),
          );
        }
        return Centered(
          maxWidth: 1100,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final row = rows[index];
              final ready = row.ready;
              return AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.green.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.tune, color: AppColors.green),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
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
                              row.category,
                              if (ready.ipAddress.isNotEmpty) ready.ipAddress,
                              if (ready.macAddress.isNotEmpty) ready.macAddress,
                              if (ready.vlanId.isNotEmpty)
                                'VLAN ${ready.vlanId}',
                              ready.broadcastTypeText,
                              if (ready.location.isNotEmpty) ready.location,
                            ].join(' • '),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const StatusBadge(
                      text: 'جاهز بالمخزون',
                      color: AppColors.green,
                    ),
                    IconButton(
                      tooltip: 'تركيب في نقطة',
                      icon: const Icon(Icons.install_desktop_outlined),
                      onPressed: () => showReadyDeploySheet(
                        context,
                        networkId: widget.networkId,
                        ready: ready,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _kind == null ? 'الأجهزة' : _kind!.plural;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          PdfExportButton(
            tooltip: _readyStockOnly
                ? 'تصدير الأجهزة الجاهزة PDF'
                : 'تصدير الأجهزة PDF',
            loader: () async {
              if (_readyStockOnly) {
                final rows = await ReadyDeviceService.instance.list(
                  widget.networkId,
                  readyOnly: true,
                  search: _search.text,
                );
                return [
                  ReportTable(
                    title: 'الأجهزة في المخزون الجاهز',
                    subtitle: '${rows.length} جهاز مُجهّز بانتظار التركيب',
                    columns: const [
                      'الصنف',
                      'الفئة',
                      'IP',
                      'MAC',
                      'VLAN',
                      'نوع البث',
                      'الموقع',
                      'الحالة',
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
                          ],
                        )
                        .toList(),
                  ),
                ];
              }
              final table = await ReportService.instance.devices(
                widget.networkId,
                kind: _kind,
                status: _status,
              );
              if (_search.text.trim().isEmpty && _manufacturer.isEmpty) {
                return [table];
              }
              final rows = await DeviceService.instance.list(
                widget.networkId,
                DeviceFilter(
                  kind: _kind,
                  status: _status,
                  search: _search.text,
                  manufacturer: _manufacturer,
                ),
              );
              return [
                ReportTable(
                  title: table.title,
                  subtitle:
                      '${table.subtitle} — بحث: «${_search.text.trim()}»'
                      '${_manufacturer.isEmpty ? '' : ' — ${_manufacturer}'}'
                      ' (${rows.length} نتيجة)',
                  columns: table.columns,
                  rows: rows
                      .map(
                        (r) => [
                          DeviceService.displayName(r.device),
                          r.device.kind.label,
                          [
                            r.device.manufacturer,
                            r.device.model,
                          ].where((e) => e.isNotEmpty).join(' / '),
                          r.clientName,
                          r.clientPhone,
                          [
                            if (r.broadcastDeviceName.isNotEmpty)
                              r.broadcastDeviceName,
                            if (r.broadcastDeviceIp.isNotEmpty)
                              r.broadcastDeviceIp,
                          ].join(' • '),
                          r.areaName,
                          r.pointName,
                          r.device.ipAddress,
                          r.device.macAddress,
                          r.device.vlanId,
                          r.device.status.label,
                          r.device.lastCheckDate.length >= 10
                              ? r.device.lastCheckDate.substring(0, 10)
                              : r.device.lastCheckDate,
                        ],
                      )
                      .toList(),
                ),
              ];
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'استيراد وتصدير Excel',
            onSelected: (value) async {
              if (value == 'import') {
                await _importDevices();
              } else if (value == 'export') {
                await _exportDevices();
              } else if (value == 'template') {
                await _exportDevices();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.file_upload_outlined),
                  title: Text('استيراد من Excel'),
                ),
              ),
              PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.file_download_outlined),
                  title: Text('تصدير الأجهزة Excel'),
                ),
              ),
              PopupMenuItem(
                value: 'template',
                child: ListTile(
                  leading: Icon(Icons.table_chart_outlined),
                  title: Text('تصدير حسب الفلاتر الحالية'),
                ),
              ),
            ],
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
                    'ابحث بالاسم أو IP أو MAC أو العميل أو النقطة',
                    icon: Icons.search,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      SegmentedButton<DeviceKind?>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: null, label: Text('الكل')),
                          ButtonSegment(
                            value: DeviceKind.broadcast,
                            label: Text('بث'),
                          ),
                          ButtonSegment(
                            value: DeviceKind.home,
                            label: Text('منزلية'),
                          ),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (s) => setState(() {
                          _kind = s.first;
                          _manufacturer = '';
                          if (_kind != DeviceKind.broadcast &&
                              _statusFilter == 'readyStock') {
                            _statusFilter = 'all';
                          }
                        }),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: _statusFilter,
                        hint: const Text('كل الحالات'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text('كل الحالات'),
                          ),
                          for (final s in DeviceStatus.values)
                            DropdownMenuItem(
                              value: s.name,
                              child: Text(s.label),
                            ),
                          if (_kind == DeviceKind.broadcast)
                            const DropdownMenuItem(
                              value: 'readyStock',
                              child: Text('الأجهزة في المخزون الجاهز'),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _statusFilter = v ?? 'all'),
                      ),
                      if (_kind == DeviceKind.broadcast &&
                          !_readyStockOnly) ...[
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: _manufacturer.isEmpty ? null : _manufacturer,
                          hint: const Text('كل الشركات'),
                          underline: const SizedBox(),
                          items: [
                            for (final m in broadcastManufacturers)
                              DropdownMenuItem(value: m, child: Text(m)),
                          ],
                          onChanged: (v) =>
                              setState(() => _manufacturer = v ?? ''),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDevice,
        icon: const Icon(Icons.add),
        label: Text(
          _kind == DeviceKind.home
              ? 'إضافة جهاز منزلي'
              : _kind == DeviceKind.broadcast
              ? 'إضافة جهاز بث'
              : 'إضافة جهاز',
        ),
      ),
      body: _readyStockOnly
          ? _readyStockBody()
          : FutureBuilder<List<DeviceRow>>(
              future: DeviceService.instance.list(
                widget.networkId,
                DeviceFilter(
                  kind: _kind,
                  status: _status,
                  search: _search.text,
                  manufacturer: _manufacturer,
                ),
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Loading();
                }
                if (snapshot.hasError) {
                  return EmptyState(
                    icon: Icons.error_outline,
                    title: 'تعذر تحميل الأجهزة',
                    subtitle: friendlyError(snapshot.error!),
                  );
                }
                final rows = snapshot.data ?? const <DeviceRow>[];
                if (rows.isEmpty) {
                  return const EmptyState(
                    icon: Icons.devices_other,
                    title: 'لا توجد أجهزة مطابقة',
                    subtitle: 'استخدم زر «إضافة» لتسجيل جهاز بث أو جهاز منزلي.',
                  );
                }
                return Centered(
                  maxWidth: 1100,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        DeviceTile(row: rows[index]),
                  ),
                );
              },
            ),
    );
  }
}

class DeviceTile extends StatelessWidget {
  final DeviceRow row;
  const DeviceTile({super.key, required this.row});

  @override
  Widget build(BuildContext context) {
    final device = row.device;
    final context_ = [
      if (row.clientName.isNotEmpty) row.clientName,
      if (row.broadcastDeviceName.isNotEmpty)
        'جهاز البث: ${row.broadcastDeviceName}',
      if (row.areaName.isNotEmpty) row.areaName,
      if (row.pointName.isNotEmpty) row.pointName,
      if (device.manufacturer.isNotEmpty) device.manufacturer,
      if (device.model.isNotEmpty) device.model,
      if (device.ipAddress.isNotEmpty) device.ipAddress,
    ].join(' • ');
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DeviceDetailsScreen(deviceId: device.id!),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.blue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(deviceKindIcon(device.kind), color: AppColors.cyan),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DeviceService.displayName(device),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (context_.isNotEmpty)
                  Text(
                    context_,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusBadge(
            text: device.status.label,
            color: statusColor(device.status),
          ),
        ],
      ),
    );
  }
}
