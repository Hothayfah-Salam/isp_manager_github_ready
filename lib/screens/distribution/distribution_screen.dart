import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_utils.dart';
import '../../services/report_service.dart';
import '../../widgets/common.dart';
import '../../widgets/pdf_export.dart';
import 'area_form_sheet.dart';
import 'point_detail_screen.dart';
import 'point_form_sheet.dart';

class DistributionScreen extends StatefulWidget {
  final int networkId;

  /// Optional area context; the screen opens on the areas tab by default.
  final int? initialAreaId;
  const DistributionScreen({
    super.key,
    required this.networkId,
    this.initialAreaId,
  });

  @override
  State<DistributionScreen> createState() => _DistributionScreenState();
}

class _DistributionScreenState extends State<DistributionScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: 0,
  );
  final _search = TextEditingController();
  final Set<int> _expandedAreaIds = {};

  @override
  void initState() {
    super.initState();
    AppEvents.changed.addListener(_refresh);
    _search.addListener(_refresh);
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_refresh);
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _deleteArea(AreaRow row) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف المنطقة',
      message:
          'سيتم حذف «${row.area.name}» فقط إذا كانت فارغة من النقاط والعملاء والمناطق الفرعية.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runAction(
      context,
      () => DistributionService.instance.deleteArea(row.area),
    );
  }

  Future<void> _deletePoint(PointRow row) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف النقطة',
      message:
          'لا يمكن حذف نقطة عليها أجهزة. أصولها المرتبطة بالمخزون تُرجع للمخزن.',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runAction(
      context,
      () => DistributionService.instance.deletePoint(row.point),
    );
  }

  /// Add directly to the currently open tab: no intermediate chooser.
  Future<void> _showAddOptions() async {
    if (_tabs.index == 0) {
      await showAreaForm(context, networkId: widget.networkId);
    } else {
      await showPointForm(context, networkId: widget.networkId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('نقاط البث والتوزيع'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير PDF',
            loader: () async {
              // Each tab exports on its own, honoring the points search.
              if (_tabs.index == 0) {
                return [
                  await ReportService.instance.areasTable(widget.networkId),
                ];
              }
              final table = await ReportService.instance.pointsReport(
                widget.networkId,
              );
              if (_search.text.trim().isEmpty) return [table];
              final rows = await DistributionService.instance.points(
                widget.networkId,
                search: _search.text,
              );
              // Match by pointNumber (first report column, may be text).
              final numbers = rows.map((r) => r.point.pointNumber).toSet();
              return [
                ReportTable(
                  title: table.title,
                  subtitle:
                      '${table.subtitle} — بحث: «${_search.text.trim()}» (${rows.length} نتيجة)',
                  columns: table.columns,
                  rows: [
                    for (final row in table.rows)
                      if (numbers.contains(row.first)) row,
                  ],
                ),
              ];
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.map_outlined), text: 'المناطق'),
            Tab(icon: Icon(Icons.location_on_outlined), text: 'نقاط التوزيع'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddOptions,
        icon: const Icon(Icons.add),
        label: const Text('إضافة'),
      ),
      body: TabBarView(controller: _tabs, children: [_areas(), _points()]),
    );
  }

  Widget _points() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            controller: _search,
            decoration: fieldDecoration(
              'ابحث عن نقطة أو منطقة',
              icon: Icons.search,
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<PointRow>>(
            future: DistributionService.instance.points(
              widget.networkId,
              search: _search.text,
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Loading();
              }
              final rows = snapshot.data ?? const <PointRow>[];
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.location_on_outlined,
                  title: 'لا توجد نقاط',
                  subtitle: 'سجّل الأبراج والمواقع التي يوزَّع منها الإنترنت.',
                );
              }
              return Centered(
                maxWidth: 1000,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    return AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              PointDetailScreen(pointId: row.point.id!),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            placeIcon(row.point.placeType),
                            color: AppColors.orange,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.point.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                Text(
                                  row.areaPath,
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusBadge(
                            text: '${row.deviceCount} جهاز',
                            color: AppColors.blue,
                          ),
                          const SizedBox(width: 6),
                          StatusBadge(
                            text: '${row.assetCount} أصل',
                            color: AppColors.green,
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert),
                            onSelected: (value) async {
                              if (value == 'edit') {
                                await showPointForm(
                                  context,
                                  networkId: widget.networkId,
                                  point: row.point,
                                );
                              } else if (value == 'delete') {
                                await _deletePoint(row);
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('تعديل'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('حذف'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _areas() {
    return FutureBuilder<List<AreaRow>>(
      future: DistributionService.instance.areas(widget.networkId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Loading();
        }
        final rows = snapshot.data ?? const <AreaRow>[];
        final mains = rows
            .where((row) => row.area.areaType == AreaType.main)
            .toList();
        final mainIds = mains.map((row) => row.area.id).toSet();
        final orphanSubs = rows
            .where(
              (row) =>
                  row.area.areaType == AreaType.sub &&
                  !mainIds.contains(row.area.parentId),
            )
            .toList();
        if (rows.isEmpty) {
          return const EmptyState(
            icon: Icons.map_outlined,
            title: 'لا توجد مناطق',
            subtitle: 'أضف منطقة رئيسية ثم مناطق فرعية داخلها.',
          );
        }
        return Centered(
          maxWidth: 1000,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
            itemCount: mains.length + (orphanSubs.isEmpty ? 0 : 1),
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              if (index >= mains.length) {
                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'مناطق فرعية غير مصنفة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      for (final row in orphanSubs)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _areaEntry(row, isSub: true),
                        ),
                    ],
                  ),
                );
              }
              final row = mains[index];
              final children = rows
                  .where(
                    (child) =>
                        child.area.areaType == AreaType.sub &&
                        child.area.parentId == row.area.id,
                  )
                  .toList();
              final id = row.area.id;
              final expanded = id != null && _expandedAreaIds.contains(id);
              return AppCard(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: children.isEmpty || id == null
                                ? null
                                : () => setState(() {
                                    if (expanded) {
                                      _expandedAreaIds.remove(id);
                                    } else {
                                      _expandedAreaIds.add(id);
                                    }
                                  }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: _areaInfo(row, isSub: false),
                            ),
                          ),
                        ),
                        if (children.isNotEmpty)
                          IconButton(
                            tooltip: expanded
                                ? 'إخفاء المناطق الفرعية'
                                : 'عرض المناطق الفرعية',
                            icon: Icon(
                              expanded ? Icons.expand_less : Icons.expand_more,
                            ),
                            onPressed: id == null
                                ? null
                                : () => setState(() {
                                    if (expanded) {
                                      _expandedAreaIds.remove(id);
                                    } else {
                                      _expandedAreaIds.add(id);
                                    }
                                  }),
                          ),
                        _areaMenu(row),
                      ],
                    ),
                    if (expanded)
                      for (final child in children)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 20,
                            top: 4,
                          ),
                          child: _areaEntry(child, isSub: true),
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

  Widget _areaEntry(AreaRow row, {required bool isSub}) => AppCard(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Row(
      children: [
        Expanded(child: _areaInfo(row, isSub: isSub)),
        _areaMenu(row),
      ],
    ),
  );

  Widget _areaInfo(AreaRow row, {required bool isSub}) => Row(
    children: [
      Icon(
        isSub ? Icons.subdirectory_arrow_left : Icons.map_outlined,
        color: isSub ? AppColors.purple : AppColors.cyan,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.area.code.isEmpty
                  ? row.area.name
                  : '${row.area.name} (${row.area.code})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            Text(
              [
                row.area.areaType.label,
                if (row.area.code.isNotEmpty) 'الرمز: ${row.area.code}',
                if (row.parentName.isNotEmpty) 'داخل ${row.parentName}',
                '${row.pointCount} نقطة',
                '${row.clientCount} عميل',
              ].join(' • '),
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _areaMenu(AreaRow row) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert),
    onSelected: (value) async {
      if (value == 'edit') {
        await showAreaForm(
          context,
          networkId: widget.networkId,
          area: row.area,
        );
      } else if (value == 'delete') {
        await _deleteArea(row);
      }
    },
    itemBuilder: (context) => const [
      PopupMenuItem(value: 'edit', child: Text('تعديل')),
      PopupMenuItem(value: 'delete', child: Text('حذف')),
    ],
  );
}
