import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../models/entities.dart';
import '../../services/export_service.dart';
import '../../services/report_service.dart';
import '../../services/settings_service.dart';
import '../../utils/app_utils.dart';
import '../../services/device_service.dart';
import '../../services/distribution_service.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class ReportsScreen extends StatelessWidget {
  final int networkId;
  const ReportsScreen({super.key, required this.networkId});

  @override
  Widget build(BuildContext context) {
    final reports =
        <
          (
            String,
            String,
            IconData,
            Color,
            Future<List<ReportTable>> Function(),
          )
        >[
          (
            'كل الأجهزة',
            'مع العميل والنقطة والحالة',
            Icons.devices_other,
            AppColors.blue,
            () async => [await ReportService.instance.devices(networkId)],
          ),
          (
            'أجهزة البث',
            'UBNT وOpenWrt وغيرها',
            Icons.cell_tower,
            AppColors.cyan,
            () async => [
              await ReportService.instance.devices(
                networkId,
                kind: DeviceKind.broadcast,
              ),
            ],
          ),
          (
            'الأجهزة المنزلية',
            'أجهزة العملاء',
            Icons.router_outlined,
            AppColors.blue,
            () async => [
              await ReportService.instance.devices(
                networkId,
                kind: DeviceKind.home,
              ),
            ],
          ),
          (
            'الأجهزة التي تحتاج متابعة',
            'متابعة، متوقفة، تالفة',
            Icons.build_outlined,
            AppColors.orange,
            () async => [
              await ReportService.instance.devices(
                networkId,
                status: DeviceStatus.followUp,
              ),
              await ReportService.instance.devices(
                networkId,
                status: DeviceStatus.stopped,
              ),
              await ReportService.instance.devices(
                networkId,
                status: DeviceStatus.damaged,
              ),
            ],
          ),
          (
            'العملاء',
            'مع عدد الأجهزة',
            Icons.people_outline,
            AppColors.green,
            () async => [await ReportService.instance.clients(networkId)],
          ),
          (
            'النقاط والمناطق',
            'الأجهزة والمخزون لكل نقطة',
            Icons.location_on_outlined,
            AppColors.orange,
            () async => [await ReportService.instance.pointsReport(networkId)],
          ),
          (
            'الأجهزة الجاهزة',
            'الوحدات المهيأة بالمخزون وحالة تركيبها',
            Icons.tune,
            AppColors.cyan,
            () async => [await ReportService.instance.readyDevices(networkId)],
          ),
          (
            'رصيد المخزون',
            'المستلم والمصروف والمتبقي',
            Icons.inventory_2_outlined,
            AppColors.yellow,
            () async => [await ReportService.instance.inventory(networkId)],
          ),
          (
            'حركات المخزون',
            'صرف وإرجاع وتحويل وتسوية',
            Icons.history,
            AppColors.cyan,
            () async {
              final range = await _pickRange(context);
              if (range == null) return const [];
              return [
                await ReportService.instance.movements(
                  networkId,
                  from: range.$1,
                  to: range.$2,
                ),
              ];
            },
          ),
          (
            'المشتريات',
            'الإجمالي بكل عملة',
            Icons.shopping_cart_outlined,
            AppColors.green,
            () async {
              final range = await _pickRange(context);
              if (range == null) return const [];
              return [
                await ReportService.instance.purchases(
                  networkId,
                  from: range.$1,
                  to: range.$2,
                ),
              ];
            },
          ),
          (
            'التنبيهات',
            'الحالة الحالية',
            Icons.notifications_active_outlined,
            AppColors.red,
            () async {
              final days = await SettingsService.instance.followUpDays();
              return [
                await ReportService.instance.alerts(
                  networkId,
                  followUpDays: days,
                ),
              ];
            },
          ),
          (
            'سلسلة أي جهاز',
            'من الشراء حتى العميل والنقطة والمنفذ',
            Icons.link,
            AppColors.cyan,
            () async {
              final deviceId = await _pickDevice(context, networkId);
              if (deviceId == null) return const [];
              return await ReportService.instance.deviceFileTables(deviceId);
            },
          ),
          (
            'نقطة شامل',
            'كل ما في النقطة في ملف واحد',
            Icons.location_on_outlined,
            AppColors.orange,
            () async {
              final pointId = await _pickPoint(context, networkId);
              if (pointId == null) return const [];
              return await ReportService.instance.pointFileTables(pointId);
            },
          ),
          (
            'ملف عميل',
            'أجهزته ومنافذه ومخزونه',
            Icons.person_outline,
            AppColors.green,
            () async {
              final client = await pickClient(context, networkId: networkId);
              if (client == null) return const [];
              return await ReportService.instance.clientFileTables(
                client.client.id!,
              );
            },
          ),
          (
            'التقرير الشامل',
            'كل التقارير في ملف واحد',
            Icons.summarize_outlined,
            AppColors.purple,
            () async => [
              await ReportService.instance.devices(networkId),
              await ReportService.instance.clients(networkId),
              await ReportService.instance.pointsReport(networkId),
              await ReportService.instance.inventory(networkId),
              await ReportService.instance.purchases(networkId),
              await ReportService.instance.movements(networkId),
            ],
          ),
        ];
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: Centered(
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          itemCount: reports.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final r = reports[index];
            return AppCard(
              onTap: () => _open(context, r.$5),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: r.$4.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(r.$3, color: r.$4),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.$1,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          r.$2,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_back_ios_new, size: 14),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    Future<List<ReportTable>> Function() loader,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final tables = await loader();
      if (tables.isEmpty || !context.mounted) return;
      final network = await ReportService.instance.network(networkId);
      navigator.push(
        MaterialPageRoute(
          builder: (_) => ReportPreviewScreen(
            tables: tables,
            networkName: network?.name ?? '',
            networkId: networkId,
          ),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(error)),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }
}

Future<int?> _pickDevice(BuildContext context, int networkId) async {
  final query = TextEditingController();
  int? picked;
  final result = await showFormSheet<int?>(
    context,
    (context) => FormSheet(
      title: 'اختر جهازًا لسلسلته',
      saveLabel: 'عرض السلسلة',
      onSave: () => Navigator.pop(context, picked),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: query,
            decoration: fieldDecoration(
              'ابحث بالاسم أو IP أو MAC أو العميل',
              icon: Icons.search,
            ),
            onChanged: (_) => (context as Element).markNeedsBuild(),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 320,
            child: FutureBuilder<List<DeviceRow>>(
              future: DeviceService.instance.list(
                networkId,
                DeviceFilter(search: query.text),
              ),
              builder: (context, snapshot) {
                final rows = snapshot.data ?? const <DeviceRow>[];
                if (rows.isEmpty) {
                  return const EmptyState(
                    icon: Icons.devices_other,
                    title: 'لا توجد نتائج',
                    subtitle: 'جرّب كلمة بحث أخرى.',
                  );
                }
                return ListView(
                  children: [
                    RadioGroup<int?>(
                      groupValue: picked,
                      onChanged: (v) {
                        picked = v;
                        (context as Element).markNeedsBuild();
                      },
                      child: Column(
                        children: [
                          for (final r in rows.take(60))
                            RadioListTile<int?>(
                              value: r.device.id,
                              title: Text(DeviceService.displayName(r.device)),
                              subtitle: Text(
                                [
                                  r.device.kind.label,
                                  if (r.clientName.isNotEmpty) r.clientName,
                                  if (r.pointName.isNotEmpty) r.pointName,
                                  if (r.device.ipAddress.isNotEmpty)
                                    r.device.ipAddress,
                                ].join(' • '),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  query.dispose();
  return result;
}

Future<int?> _pickPoint(BuildContext context, int networkId) async {
  final query = TextEditingController();
  int? picked;
  final result = await showFormSheet<int?>(
    context,
    (context) => FormSheet(
      title: 'اختر نقطة للتقرير الشامل',
      saveLabel: 'عرض التقرير',
      onSave: () => Navigator.pop(context, picked),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: query,
            decoration: fieldDecoration(
              'ابحث عن نقطة أو منطقة',
              icon: Icons.search,
            ),
            onChanged: (_) => (context as Element).markNeedsBuild(),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 320,
            child: FutureBuilder<List<PointRow>>(
              future: DistributionService.instance.points(
                networkId,
                search: query.text,
              ),
              builder: (context, snapshot) {
                final rows = snapshot.data ?? const <PointRow>[];
                if (rows.isEmpty) {
                  return const EmptyState(
                    icon: Icons.location_on_outlined,
                    title: 'لا توجد نتائج',
                    subtitle: 'جرّب كلمة بحث أخرى.',
                  );
                }
                return ListView(
                  children: [
                    RadioGroup<int?>(
                      groupValue: picked,
                      onChanged: (v) {
                        picked = v;
                        (context as Element).markNeedsBuild();
                      },
                      child: Column(
                        children: [
                          for (final r in rows.take(60))
                            RadioListTile<int?>(
                              value: r.point.id,
                              title: Text(r.point.name),
                              subtitle: Text(
                                [
                                  r.areaPath,
                                  r.point.status.label,
                                  '${r.deviceCount} جهاز',
                                ].join(' • '),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  query.dispose();
  return result;
}

Future<(String?, String?)?> _pickRange(BuildContext context) async {
  final from = TextEditingController(
    text: formatDate(DateTime.now().subtract(const Duration(days: 30))),
  );
  final to = TextEditingController(text: formatDate(DateTime.now()));
  final ok = await showFormSheet<bool>(
    context,
    (context) => FormSheet(
      title: 'الفترة',
      saveLabel: 'عرض',
      onSave: () => Navigator.pop(context, true),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: from,
            readOnly: true,
            decoration: fieldDecoration('من', icon: Icons.event),
            onTap: () async {
              final d = await pickDate(context, label: 'من');
              if (d != null) from.text = d;
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: to,
            readOnly: true,
            decoration: fieldDecoration('إلى', icon: Icons.event),
            onTap: () async {
              final d = await pickDate(context, label: 'إلى');
              if (d != null) to.text = d;
            },
          ),
        ],
      ),
    ),
  );
  final result = ok == true ? (from.text, to.text) : null;
  from.dispose();
  to.dispose();
  return result;
}

class ReportPreviewScreen extends StatefulWidget {
  final List<ReportTable> tables;
  final String networkName;
  final int networkId;
  const ReportPreviewScreen({
    super.key,
    required this.tables,
    required this.networkName,
    required this.networkId,
  });

  @override
  State<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends State<ReportPreviewScreen> {
  ReportTable? _table;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _table = widget.tables.first;
  }

  Future<void> _save(String kind) async {
    setState(() => _busy = true);
    try {
      final tables = _table == null ? widget.tables : [_table!];
      final Uint8List bytes;
      final String extension;
      switch (kind) {
        case 'pdf':
          bytes = await ExportService.instance.toPdf(
            tables,
            networkName: widget.networkName,
          );
          extension = 'pdf';
        case 'xlsx':
          bytes = ExportService.instance.toXlsx(tables);
          extension = 'xlsx';
        default:
          bytes = ExportService.instance.toCsv(_table ?? widget.tables.first);
          extension = 'csv';
      }
      if (!mounted) return;
      final name =
          '${widget.networkName.isEmpty ? 'makari' : widget.networkName}_'
          '${(_table?.title ?? 'report').replaceAll(RegExp(r'[\\/:*?"<>| ]'), '_')}_'
          '${formatDate(DateTime.now())}.$extension';
      if (kind == 'pdf') {
        await Printing.sharePdf(bytes: bytes, filename: name);
      } else {
        final path = await FilePicker.saveFile(
          dialogTitle: 'حفظ التقرير',
          fileName: name,
          bytes: bytes,
        );
        if (path != null && mounted) showSnack(context, 'تم حفظ الملف: $path');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final table = _table;
    return Scaffold(
      appBar: AppBar(
        title: Text(_table?.title ?? 'التقرير'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.ios_share),
            tooltip: 'تصدير',
            enabled: !_busy,
            onSelected: _save,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'pdf',
                child: ListTile(
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: Text('PDF ومشاركة'),
                ),
              ),
              const PopupMenuItem(
                value: 'xlsx',
                child: ListTile(
                  leading: Icon(Icons.table_chart_outlined),
                  title: Text('Excel'),
                ),
              ),
              if (_table != null)
                const PopupMenuItem(
                  value: 'csv',
                  child: ListTile(
                    leading: Icon(Icons.text_snippet_outlined),
                    title: Text('CSV'),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (widget.tables.length > 1)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                children: [
                  ChoiceChip(
                    label: const Text('الكل'),
                    selected: _table == null,
                    onSelected: (_) => setState(() => _table = null),
                  ),
                  const SizedBox(width: 8),
                  for (final t in widget.tables)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(t.title),
                        selected: _table == t,
                        onSelected: (_) => setState(() => _table = t),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: table == null
                ? ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final t in widget.tables)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            child: Text('${t.title}: ${t.rows.length} سجل'),
                          ),
                        ),
                    ],
                  )
                : _TableView(table: table),
          ),
        ],
      ),
    );
  }
}

class _TableView extends StatelessWidget {
  final ReportTable table;
  const _TableView({required this.table});

  @override
  Widget build(BuildContext context) {
    if (table.rows.isEmpty) {
      return EmptyState(
        icon: Icons.inbox_outlined,
        title: 'لا توجد بيانات',
        subtitle: table.subtitle,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            table.subtitle,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(AppColors.raised),
                columns: [
                  for (final c in table.columns)
                    DataColumn(
                      label: Text(
                        c,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
                rows: [
                  for (final row in table.rows.take(300))
                    DataRow(
                      cells: [
                        for (final cell in row)
                          DataCell(Text(cell, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        if (table.rows.length > 300)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'المعاينة تعرض 300 سجل؛ التصدير يشمل كل السجلات (${table.rows.length}).',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
