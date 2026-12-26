import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/device_excel_service.dart';
import '../../services/device_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../add/add_chooser.dart';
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
  DeviceStatus? _status;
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

  Future<void> _exportDevices() async {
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

  @override
  Widget build(BuildContext context) {
    final title = _kind == null ? 'الأجهزة' : _kind!.plural;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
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
                        }),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<DeviceStatus?>(
                        value: _status,
                        hint: const Text('كل الحالات'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('كل الحالات'),
                          ),
                          for (final s in DeviceStatus.values)
                            DropdownMenuItem(value: s, child: Text(s.label)),
                        ],
                        onChanged: (v) => setState(() => _status = v),
                      ),
                      if (_kind == DeviceKind.broadcast) ...[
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
        onPressed: () => showAddChooser(context, networkId: widget.networkId),
        icon: const Icon(Icons.add),
        label: const Text('إضافة'),
      ),
      body: FutureBuilder<List<DeviceRow>>(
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
              itemBuilder: (context, index) => DeviceTile(row: rows[index]),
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
