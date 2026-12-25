import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/inventory_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'movement_sheet.dart';
import 'movement_tile.dart';
import 'purchases_screen.dart';

class InventoryScreen extends StatefulWidget {
  final int networkId;
  const InventoryScreen({super.key, required this.networkId});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  bool _lowOnly = false;
  MovementType? _type;
  String? _from;
  String? _to;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون'),
        actions: [
          IconButton(
            tooltip: 'المشتريات',
            icon: const Icon(Icons.shopping_cart_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PurchasesScreen(networkId: widget.networkId))),
          ),
        ],
        bottom: TabBar(controller: _tabs, tabs: const [
          Tab(icon: Icon(Icons.inventory_2_outlined), text: 'الأرصدة'),
          Tab(icon: Icon(Icons.history), text: 'سجل الحركات'),
        ]),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showMovementSheet(context, networkId: widget.networkId),
        icon: const Icon(Icons.swap_horiz),
        label: const Text('تسجيل حركة'),
      ),
      body: TabBarView(controller: _tabs, children: [_balances(), _history()]),
    );
  }

  Widget _balances() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              decoration: fieldDecoration('ابحث عن صنف', icon: Icons.search),
            ),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('المنخفض فقط'),
            selected: _lowOnly,
            onSelected: (v) => setState(() => _lowOnly = v),
          ),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<StockItem>>(
          future: InventoryService.instance.stock(widget.networkId,
              search: _search.text, lowOnly: _lowOnly),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Loading();
            final items = snapshot.data ?? const <StockItem>[];
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.inventory_2_outlined,
                title: 'لا توجد أصناف',
                subtitle: 'أضف المشتريات أو الرصيد الافتتاحي أولًا.',
              );
            }
            return Centered(
              maxWidth: 1100,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
                children: [for (final item in items)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: PurchaseTile(item: item))],
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _history() {
    return Column(children: [
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            FilterChip(
              label: Text(_from == null ? 'من تاريخ' : _from!),
              avatar: const Icon(Icons.event, size: 16),
              selected: _from != null,
              onSelected: (_) async {
                final d = await pickDate(context, label: 'من تاريخ');
                if (d != null) setState(() => _from = d);
              },
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: Text(_to == null ? 'إلى تاريخ' : _to!),
              avatar: const Icon(Icons.event, size: 16),
              selected: _to != null,
              onSelected: (_) async {
                final d = await pickDate(context, label: 'إلى تاريخ');
                if (d != null) setState(() => _to = d);
              },
            ),
            const SizedBox(width: 8),
            for (final t in MovementType.values)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: Text(t.label),
                  selected: _type == t,
                  onSelected: (_) => setState(() => _type = _type == t ? null : t),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<List<MovementRow>>(
          future: InventoryService.instance.history(widget.networkId,
              type: _type, from: _from, to: _to),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Loading();
            final rows = snapshot.data ?? const <MovementRow>[];
            if (rows.isEmpty) {
              return const EmptyState(
                icon: Icons.history,
                title: 'لا توجد حركات',
                subtitle: 'كل صرف أو إرجاع أو تحويل أو تسوية يُسجَّل هنا بتاريخه.',
              );
            }
            return Centered(
              maxWidth: 1100,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                children: [for (final row in rows) MovementTile(row: row)],
              ),
            );
          },
        ),
      ),
    ]);
  }
}
