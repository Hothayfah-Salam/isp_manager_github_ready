import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../models/entities.dart';
import '../../services/alert_service.dart';
import '../../services/notification_service.dart';
import '../../services/network_service.dart';
import '../../services/report_service.dart';
import '../../services/settings_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../add/add_chooser.dart';
import '../alerts/alerts_screen.dart';
import '../devices/devices_screen.dart';
import '../distribution/distribution_screen.dart';
import '../home_screen.dart';
import '../inventory/inventory_screen.dart';
import '../inventory/purchases_screen.dart';
import '../inventory/ready_stock_screen.dart';
import '../reports/reports_screen.dart';
import '../search/search_screen.dart';
import '../clients/clients_screen.dart';
import '../clients/client_details_screen.dart';
import '../devices/device_details_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/purchase_details_screen.dart';
import '../settings/settings_screen.dart';

enum _Dest {
  dashboard,
  broadcast,
  clients,
  points,
  readyDevices,
  inventory,
  purchases,
  reports,
  alerts,
}

class NetworkHomeScreen extends StatefulWidget {
  final int networkId;
  const NetworkHomeScreen({super.key, required this.networkId});

  @override
  State<NetworkHomeScreen> createState() => _NetworkHomeScreenState();
}

class _NetworkHomeScreenState extends State<NetworkHomeScreen> {
  Network? _network;
  NetworkStats _stats = const NetworkStats();
  List<Currency> _currencies = const [];
  Map<Currency, double> _values = const {};
  int _alerts = 0;

  @override
  void initState() {
    super.initState();
    SettingsService.instance.setActiveNetwork(widget.networkId);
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
      final network = await ReportService.instance.network(widget.networkId);
      final stats = await ReportService.instance.stats(widget.networkId);
      final values = await ReportService.instance.stockValue(widget.networkId);
      final days = await SettingsService.instance.followUpDays();
      final alerts = await AlertService.instance.active(
        widget.networkId,
        followUpDays: days,
      );
      if (await SettingsService.instance.notificationsEnabled()) {
        await NotificationService.instance.notifyNew(widget.networkId, alerts);
      }
      if (!mounted) return;
      setState(() {
        _network = network;
        _stats = stats;
        _values = values;
        _currencies = Currency.values
            .where((c) => (values[c] ?? 0) > 0)
            .toList();
        _alerts = alerts.where((a) => !a.isSnoozed).length;
      });
    } catch (_) {
      // The home screen stays usable; individual screens show their errors.
    }
  }

  /// Bottom sheet listing every section that does not fit in the
  /// four-destination bottom bar. Each row shows the same icon, title and
  /// live badge as the dashboard cards, so nothing is ever hidden.
  void _showMoreSections(BuildContext context) {
    final entries = <(IconData, String, int?, _Dest?)>[
      (Icons.cell_tower, 'أجهزة البث', null, _Dest.broadcast),
      (Icons.people_outline, 'العملاء', _stats.clients, _Dest.clients),
      (Icons.account_tree_outlined, 'نقاط البث والتوزيع', null, _Dest.points),
      (Icons.tune, 'المخزون الجاهز', null, _Dest.readyDevices),
      (Icons.inventory_2_outlined, 'المخزون', _stats.lowStock, _Dest.inventory),
      (Icons.bar_chart, 'التقارير', null, _Dest.reports),
      (Icons.search, 'البحث الشامل', null, null), // null dest => search
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
          children: [
            for (final (icon, title, badge, dest) in entries)
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                trailing: (badge != null && badge > 0)
                    ? StatusBadge(text: '$badge', color: AppColors.red)
                    : null,
                onTap: () {
                  Navigator.of(context).pop();
                  if (dest == null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            SearchScreen(networkId: widget.networkId),
                      ),
                    );
                  } else {
                    _open(dest);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  void _open(_Dest dest) {
    final Widget screen = switch (dest) {
      _Dest.dashboard => const SizedBox.shrink(),
      _Dest.broadcast => DevicesScreen(
        networkId: widget.networkId,
        initialKind: DeviceKind.broadcast,
      ),
      _Dest.clients => ClientsScreen(networkId: widget.networkId),
      _Dest.points => DistributionScreen(networkId: widget.networkId),
      _Dest.readyDevices => ReadyStockScreen(networkId: widget.networkId),
      _Dest.inventory => InventoryScreen(networkId: widget.networkId),
      _Dest.purchases => PurchasesScreen(networkId: widget.networkId),
      _Dest.reports => ReportsScreen(networkId: widget.networkId),
      _Dest.alerts => AlertsScreen(networkId: widget.networkId),
    };
    if (dest == _Dest.dashboard) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final wide = Breakpoints.isWide(context);
    final appBar = AppBar(
      title: Text(_network?.name ?? 'إدارة الشبكة'),
      actions: [
        IconButton(
          tooltip: 'البحث الشامل',
          icon: const Icon(Icons.search),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SearchScreen(networkId: widget.networkId),
            ),
          ),
        ),
        IconButton(
          tooltip: 'التنبيهات',
          icon: Badge(
            isLabelVisible: _alerts > 0,
            label: Text('$_alerts'),
            child: const Icon(Icons.notifications_none),
          ),
          onPressed: () => _open(_Dest.alerts),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          tooltip: 'خيارات',
          onSelected: (value) async {
            if (value == 'edit') {
              final network = await ReportService.instance.network(
                widget.networkId,
              );
              if (network != null && context.mounted) {
                await showNetworkForm(context, network: network);
              }
            } else if (value == 'settings') {
              if (context.mounted) {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                );
              }
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'edit',
              child: ListTile(
                leading: Icon(Icons.edit_outlined),
                title: Text('تعديل الشبكة'),
              ),
            ),
            PopupMenuItem(
              value: 'settings',
              child: ListTile(
                leading: Icon(Icons.settings_outlined),
                title: Text('الإعدادات والنسخ'),
              ),
            ),
          ],
        ),
      ],
    );
    final body = _Dashboard(
      network: _network,
      stats: _stats,
      values: _values,
      currencies: _currencies,
      alerts: _alerts,
      onOpen: _open,
      onSearch: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SearchScreen(networkId: widget.networkId),
        ),
      ),
    );
    return Scaffold(
      appBar: appBar,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (i) {
                // Explicit mapping: the bar order (dashboard, alerts,
                // purchases, more) differs from the _Dest enum order, so
                // index-based lookup would open the wrong sections.
                switch (i) {
                  case 0:
                    break; // already on the dashboard
                  case 1:
                    _open(_Dest.alerts);
                  case 2:
                    _open(_Dest.purchases);
                  case 3:
                    _showMoreSections(context);
                }
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  label: 'الرئيسية',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: _alerts > 0,
                    label: Text('$_alerts'),
                    child: const Icon(Icons.notifications_none),
                  ),
                  label: 'التنبيهات',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.shopping_cart_outlined),
                  label: 'المشتريات',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.more_horiz),
                  label: 'المزيد',
                  tooltip: 'كل الأقسام',
                  // Keep the "more" affordance reachable at any text scale.
                  enabled: true,
                ),
              ],
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FloatingActionButton.extended(
          onPressed: () => showAddChooser(context, networkId: widget.networkId),
          icon: const Icon(Icons.add),
          label: const Text('إضافة'),
        ),
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: 0,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) {
                    // Explicit mapping: the rail order below differs from
                    // the _Dest enum order (no home destination: the home
                    // devices section stays reachable via search, not from
                    // this main screen), so index lookup would be wrong.
                    const railDestinations = [
                      _Dest.dashboard,
                      _Dest.broadcast,
                      _Dest.clients,
                      _Dest.points,
                      _Dest.readyDevices,
                      _Dest.inventory,
                      _Dest.purchases,
                      _Dest.reports,
                      _Dest.alerts,
                    ];
                    _open(railDestinations[i]);
                  },
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      label: Text('الرئيسية'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.cell_tower),
                      label: Text('أجهزة البث'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.people_outline),
                      label: Text('العملاء'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.location_on_outlined),
                      label: Text('نقاط البث والتوزيع'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.tune),
                      label: Text('المخزون الجاهز'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.inventory_2_outlined),
                      label: Text('المخزون'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.shopping_cart_outlined),
                      label: Text('المشتريات'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.bar_chart),
                      label: Text('التقارير'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.notifications_none),
                      label: Text('التنبيهات'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
    );
  }
}

class _Dashboard extends StatelessWidget {
  final Network? network;
  final NetworkStats stats;
  final Map<Currency, double> values;
  final List<Currency> currencies;
  final int alerts;
  final void Function(_Dest) onOpen;
  final VoidCallback onSearch;
  const _Dashboard({
    required this.network,
    required this.stats,
    required this.values,
    required this.currencies,
    required this.alerts,
    required this.onOpen,
    required this.onSearch,
  });

  @override
  Widget build(BuildContext context) {
    return Centered(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
        children: [
          if (network != null && network!.owner.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'صاحب الشبكة: ${network!.owner}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
          if (currencies.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Wrap(
                spacing: 20,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 18,
                        color: AppColors.muted,
                      ),
                      SizedBox(width: 6),
                      Text('قيمة المخزون:'),
                    ],
                  ),
                  for (final c in currencies)
                    Text(
                      '${formatMoney(values[c]!, c, withSymbol: false)} ${c.label}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          const Text(
            'الأقسام',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          ResponsiveGrid(
            children: [
              SectionCard(
                icon: Icons.cell_tower,
                title: 'أجهزة البث',
                subtitle: 'UBNT، OpenWrt، D-Link، TP-Link، Netis',
                color: AppColors.cyan,
                onTap: () => onOpen(_Dest.broadcast),
              ),
              SectionCard(
                icon: Icons.people_outline,
                title: 'عملاء',
                subtitle: 'عرض العملاء وإضافة عميل وربطه بأجهزته المنزلية',
                color: AppColors.green,
                onTap: () => onOpen(_Dest.clients),
              ),
              SectionCard(
                icon: Icons.account_tree_outlined,
                title: 'نقاط البث والتوزيع',
                subtitle: 'الأصول والمنافذ والمخزون في كل نقطة',
                color: AppColors.orange,
                onTap: () => onOpen(_Dest.points),
              ),
              SectionCard(
                icon: Icons.tune,
                title: 'المخزون الجاهز',
                subtitle: 'الأجهزة المبرمجة الجاهزة والمركّبة',
                color: AppColors.cyan,
                onTap: () => onOpen(_Dest.readyDevices),
              ),
              SectionCard(
                icon: Icons.inventory_2_outlined,
                title: 'المخزون',
                subtitle: 'الأرصدة وحركات الصرف والتحويل',
                color: AppColors.yellow,
                onTap: () => onOpen(_Dest.inventory),
                badge: stats.lowStock,
              ),
              SectionCard(
                icon: Icons.shopping_cart_outlined,
                title: 'المشتريات',
                subtitle: 'الوارد وسعره بالريال اليمني أو السعودي أو الدولار',
                color: AppColors.green,
                onTap: () => onOpen(_Dest.purchases),
              ),
              SectionCard(
                icon: Icons.bar_chart,
                title: 'التقارير',
                subtitle: 'PDF وExcel وCSV',
                color: AppColors.purple,
                onTap: () => onOpen(_Dest.reports),
              ),
              SectionCard(
                icon: Icons.notifications_active_outlined,
                title: 'التنبيهات',
                subtitle: 'كل تنبيه يفتح سجله للتعامل معه',
                color: AppColors.red,
                onTap: () => onOpen(_Dest.alerts),
                badge: alerts,
              ),
              SectionCard(
                icon: Icons.search,
                title: 'البحث الشامل',
                subtitle: 'الأجهزة والعملاء والنقاط والمشتريات',
                color: AppColors.blue,
                onTap: onSearch,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'آخر العمليات',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          _RecentOperations(networkId: network?.id),
        ],
      ),
    );
  }
}

/// Latest audit entries on the dashboard; each row opens the entity file
/// it happened on. (The excluded "يحتاج إجراءً الآن" section is not added.)
class _RecentOperations extends StatelessWidget {
  final int? networkId;
  const _RecentOperations({required this.networkId});

  @override
  Widget build(BuildContext context) {
    if (networkId == null) return const SizedBox.shrink();
    return FutureBuilder<List<AuditEntry>>(
      future: Audit.recent(networkId, limit: 8),
      builder: (context, snapshot) {
        final entries = snapshot.data ?? const <AuditEntry>[];
        if (entries.isEmpty) {
          return const AppCard(
            child: Text(
              'لا توجد عمليات مسجلة بعد.',
              style: TextStyle(color: AppColors.muted),
            ),
          );
        }
        return AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              for (final e in entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(
                    Icons.history,
                    size: 18,
                    color: AppColors.muted,
                  ),
                  title: Text(
                    e.summary.isEmpty ? '${e.action} ${e.entity}' : e.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(formatIsoDateTime(e.at)),
                  trailing: e.entityId == null
                      ? null
                      : const Icon(Icons.arrow_back_ios_new, size: 13),
                  onTap: e.entityId == null ? null : () => _open(context, e),
                ),
            ],
          ),
        );
      },
    );
  }

  void _open(BuildContext context, AuditEntry e) {
    final id = e.entityId;
    if (id == null) return;
    final Widget? target = switch (e.entity) {
      'device' => DeviceDetailsScreen(deviceId: id),
      'client' => ClientDetailsScreen(clientId: id),
      'point' => PointDetailScreen(pointId: id),
      'purchase' || 'stock_movement' => PurchaseDetailsScreen(purchaseId: id),
      _ => null,
    };
    if (target == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => target));
  }
}
