import 'package:material_ui/material_ui.dart';

import '../core/audit.dart';
import '../models/entities.dart';
import '../services/network_service.dart';
import '../services/report_service.dart';
import '../utils/app_utils.dart';
import '../widgets/common.dart';
import 'network/network_home_screen.dart';
import 'settings/settings_screen.dart';
import '../../utils/validators.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مكاري سوفت لإدارة الشبكات'),
        actions: [
          IconButton(
            tooltip: 'الإعدادات والنسخ الاحتياطي',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNetworkForm(context),
        icon: const Icon(Icons.add),
        label: const Text('إضافة شبكة'),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: AppEvents.changed,
        builder: (context, _, _) => FutureBuilder<List<Network>>(
          future: NetworkService.instance.list(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Loading();
            }
            if (snapshot.hasError) {
              return EmptyState(
                icon: Icons.error_outline,
                title: 'تعذر تحميل الشبكات',
                subtitle: friendlyError(snapshot.error!),
              );
            }
            final networks = snapshot.data ?? const <Network>[];
            if (networks.isEmpty) {
              return EmptyState(
                icon: Icons.lan_outlined,
                title: 'لا توجد شبكات بعد',
                subtitle: 'أضف شبكتك لتبدأ بتسجيل الأجهزة والنقاط والمخزون.',
                action: FilledButton.icon(
                  onPressed: () => showNetworkForm(context),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة شبكة'),
                ),
              );
            }
            return Centered(
              maxWidth: 900,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: networks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) =>
                    _NetworkCard(network: networks[index]),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _NetworkCard extends StatelessWidget {
  final Network network;
  const _NetworkCard({required this.network});

  static Color colorOf(String hex) {
    try {
      final cleaned = hex.trim().replaceFirst('#', '');
      if (cleaned.length == 6) {
        return Color(int.parse('FF$cleaned', radix: 16));
      }
    } catch (_) {}
    return AppColors.cyan;
  }

  @override
  Widget build(BuildContext context) {
    final accent = colorOf(network.colorHex);
    final subtitle = [
      if (network.code.trim().isNotEmpty) network.code.trim().toUpperCase(),
      network.owner,
      if (network.area.trim().isNotEmpty) network.area,
      network.location,
      if (network.phone.trim().isNotEmpty) network.phone,
    ].where((e) => e.trim().isNotEmpty).join(' • ');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 16, 14),
      onTap: () => _open(context),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.hub_outlined, color: accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        network.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!network.isActive)
                      const StatusBadge(text: 'موقوفة', color: AppColors.red),
                  ],
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (Breakpoints.isCompact(context))
            IconButton.filledTonal(
              tooltip: 'إدارة الشبكة',
              icon: const Icon(Icons.settings_suggest_outlined),
              onPressed: () => _open(context),
            )
          else
            FilledButton.tonalIcon(
              onPressed: () => _open(context),
              icon: const Icon(Icons.settings_suggest_outlined, size: 18),
              label: const Text('إدارة الشبكة'),
            ),
          PopupMenuButton<String>(
            tooltip: 'خيارات الشبكة',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) async {
              switch (value) {
                case 'stats':
                  showNetworkStats(context, network);
                case 'edit':
                  showNetworkForm(context, network: network);
                case 'delete':
                  await _delete(context);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'stats',
                child: ListTile(
                  leading: Icon(Icons.insights_outlined),
                  title: Text('الإحصائيات'),
                ),
              ),
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('تعديل الشبكة'),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  leading: Icon(Icons.delete_outline),
                  title: Text('حذف الشبكة'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NetworkHomeScreen(networkId: network.id!),
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف الشبكة «${network.name}»',
      message:
          'سيتم حذف كل الأجهزة والعملاء والنقاط والمشتريات وحركات المخزون '
          'التابعة لهذه الشبكة نهائيًا. هذا الإجراء لا يمكن التراجع عنه.',
      confirmText: 'حذف كل البيانات',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runAction(
      context,
      () => NetworkService.instance.delete(network.id!),
      success: 'تم حذف الشبكة',
    );
  }
}

/// Add/edit network form as a keyboard-aware bottom sheet: the sheet
/// grows with the soft keyboard (viewInsets), the body scrolls, and the
/// Save/Cancel actions stay pinned and visible while typing. See
/// area_form_sheet.dart for why dialogs clip in this situation.
Future<void> showNetworkForm(BuildContext context, {Network? network}) async {
  final nameController = TextEditingController(text: network?.name ?? '');
  final ownerController = TextEditingController(text: network?.owner ?? '');
  final codeController = TextEditingController(text: network?.code ?? '');
  final phoneController = TextEditingController(text: network?.phone ?? '');
  final areaController = TextEditingController(text: network?.area ?? '');
  final locationController = TextEditingController(
    text: network?.location ?? '',
  );
  final notesController = TextEditingController(text: network?.notes ?? '');
  final formKey = GlobalKey<FormState>();
  var saving = false;
  var selectedColor = network?.colorHex.trim().isNotEmpty == true
      ? network!.colorHex.trim()
      : '#0d9488';
  var isActive = network?.isActive ?? true;
  const palette = <String>[
    '#0d9488',
    '#2563eb',
    '#16a34a',
    '#d97706',
    '#dc2626',
    '#7c3aed',
    '#0891b2',
    '#db2777',
  ];

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.92,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          network == null ? 'إضافة شبكة' : 'تعديل الشبكة',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'إغلاق',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Form(
                      key: formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: nameController,
                            autofocus: true,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'اسم الشبكة',
                              icon: Icons.lan_outlined,
                            ),
                            validator: (v) =>
                                validateRequired(v, field: 'اسم الشبكة'),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: codeController,
                            textDirection: TextDirection.ltr,
                            textCapitalization: TextCapitalization.characters,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'رمز الشبكة (3-4 أحرف)',
                              icon: Icons.tag,
                              hint: 'MKR',
                            ),
                            validator: (v) {
                              final code = (v ?? '').trim().toUpperCase();
                              if (code.isEmpty) return null;
                              if (!RegExp(r'^[A-Z]{3,4}$').hasMatch(code)) {
                                return 'رمز الشبكة يجب أن يكون 3 أو 4 أحرف إنجليزية.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              'لون الشبكة',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final hex in palette)
                                InkWell(
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: () =>
                                      setState(() => selectedColor = hex),
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: _NetworkCard.colorOf(hex),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color:
                                            selectedColor.toLowerCase() == hex
                                            ? Colors.white
                                            : Colors.transparent,
                                        width: 3,
                                      ),
                                    ),
                                    child: selectedColor.toLowerCase() == hex
                                        ? const Icon(
                                            Icons.check,
                                            color: Colors.white,
                                            size: 18,
                                          )
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: isActive,
                            onChanged: (v) => setState(() => isActive = v),
                            title: const Text('الشبكة نشطة'),
                            subtitle: const Text(
                              'الشبكات الموقوفة تبقى محفوظة ولا تُستخدم عادةً',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: ownerController,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'صاحب الشبكة',
                              icon: Icons.person_outline,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: phoneController,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'هاتف صاحب الشبكة',
                              icon: Icons.phone_outlined,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: areaController,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'المنطقة / الحي',
                              icon: Icons.map_outlined,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: locationController,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              'الموقع / المدينة',
                              icon: Icons.place_outlined,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: notesController,
                            maxLines: 2,
                            textInputAction: TextInputAction.done,
                            decoration: fieldDecoration(
                              'ملاحظات',
                              icon: Icons.notes,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('إلغاء'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setState(() => saving = true);
                                  try {
                                    if (network == null) {
                                      await NetworkService.instance.create(
                                        name: nameController.text,
                                        code: codeController.text,
                                        colorHex: selectedColor,
                                        isActive: isActive,
                                        owner: ownerController.text,
                                        phone: phoneController.text,
                                        area: areaController.text,
                                        location: locationController.text,
                                        notes: notesController.text,
                                      );
                                    } else {
                                      await NetworkService.instance.update(
                                        network.copyWith(
                                          name: nameController.text,
                                          code: codeController.text,
                                          colorHex: selectedColor,
                                          isActive: isActive,
                                          owner: ownerController.text,
                                          phone: phoneController.text,
                                          area: areaController.text,
                                          location: locationController.text,
                                          notes: notesController.text,
                                        ),
                                      );
                                    }
                                    if (context.mounted) Navigator.pop(context);
                                  } catch (error) {
                                    if (context.mounted) {
                                      showError(context, error);
                                    }
                                    setState(() => saving = false);
                                  }
                                },
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(saving ? 'جارٍ الحفظ…' : 'حفظ'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> showNetworkStats(BuildContext context, Network network) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => FutureBuilder(
        future: Future.wait([
          ReportService.instance.stats(network.id!),
          ReportService.instance.stockValue(network.id!),
        ]),
        builder: (context, snapshot) {
          final data = snapshot.data;
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text(
                'إحصائيات «${network.name}»',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (data == null)
                const Loading()
              else ...[
                MetricsGrid(
                  children: [
                    MetricCard(
                      icon: Icons.cell_tower,
                      label: 'أجهزة بث',
                      value: '${_statsOf(data).broadcastDevices}',
                      color: AppColors.cyan,
                    ),
                    MetricCard(
                      icon: Icons.router_outlined,
                      label: 'أجهزة منزلية',
                      value: '${_statsOf(data).homeDevices}',
                      color: AppColors.blue,
                    ),
                    MetricCard(
                      icon: Icons.location_on_outlined,
                      label: 'النقاط',
                      value: '${_statsOf(data).points}',
                      color: AppColors.orange,
                    ),
                    MetricCard(
                      icon: Icons.map_outlined,
                      label: 'المناطق',
                      value: '${_statsOf(data).areas}',
                      color: AppColors.purple,
                    ),
                    MetricCard(
                      icon: Icons.inventory_2_outlined,
                      label: 'المشتريات',
                      value: '${_statsOf(data).purchases}',
                      color: AppColors.yellow,
                    ),
                    MetricCard(
                      icon: Icons.warning_amber_outlined,
                      label: 'مخزون منخفض',
                      value: '${_statsOf(data).lowStock}',
                      color: AppColors.red,
                    ),
                    MetricCard(
                      icon: Icons.build_outlined,
                      label: 'تحتاج متابعة',
                      value: '${_statsOf(data).followUp}',
                      color: AppColors.orange,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'قيمة المخزون',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...Currency.values
                          .where((c) => _valuesOf(data)[c]! > 0)
                          .map(
                            (c) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                '${formatMoney(_valuesOf(data)[c]!, c, withSymbol: false)} ${c.label}',
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

NetworkStats _statsOf(List<Object> data) => data[0] as NetworkStats;
Map<Currency, double> _valuesOf(List<Object> data) =>
    data[1] as Map<Currency, double>;
