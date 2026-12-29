import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../services/alert_service.dart';
import '../../services/notification_service.dart';
import '../../services/report_service.dart';
import '../../services/settings_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../devices/device_details_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/purchase_details_screen.dart';

class AlertsScreen extends StatefulWidget {
  final int networkId;
  const AlertsScreen({super.key, required this.networkId});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  bool _showSnoozed = true;
  bool _showResolved = false;
  List<AppAlert>? _alerts;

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
    final days = await SettingsService.instance.followUpDays();
    final alerts = await AlertService.instance.active(
      widget.networkId,
      followUpDays: days,
      includeSnoozed: _showSnoozed,
      includeResolved: _showResolved,
    );
    if (mounted) setState(() => _alerts = alerts);
  }

  Future<void> _open(AppAlert alert) async {
    // Incomplete-link alerts open the file where the link is fixed:
    // devices open the device file, ports and points open the point file.
    final target = switch (alert.type) {
      AlertType.lowStock => PurchaseDetailsScreen(purchaseId: alert.entityId),
      AlertType.followUp ||
      AlertType.unassigned ||
      AlertType.noClient ||
      AlertType.noBroadcast ||
      AlertType.noPointDevice => DeviceDetailsScreen(deviceId: alert.entityId),
      AlertType.portFree || AlertType.noNetSource => PointDetailScreen(
        pointId: alert.pointId ?? alert.entityId,
      ),
    };
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => target));
    // The detail screen recomputes alerts through AppEvents; loading again
    // guarantees a handled condition disappears immediately on return.
    await _load();
  }

  Future<void> _resolve(AppAlert alert) async {
    final ok = await confirmDialog(
      context,
      title: 'تم تنفيذ التنبيه؟',
      message:
          'سيختفي التنبيه «${alert.title}» من القائمة والعدّاد والإشعارات. '
          'سيظهر مجددًا فقط إذا تغيّرت حالته (مثل رصيد جديد أو حالة جهاز مختلفة).',
      confirmText: 'تم التنفيذ — إخفاء التنبيه',
    );
    if (!ok || !mounted) return;
    await runAction(context, () async {
      await AlertService.instance.resolve(alert);
      await NotificationService.instance.cancelAlert(
        alert.networkId,
        alert.key,
      );
    }, success: 'تم تنفيذ التنبيه وإخفاؤه');
  }

  Future<void> _snooze(AppAlert alert) async {
    final note = TextEditingController();
    final choice = await showFormSheet<Duration>(
      context,
      (context) => FormSheet(
        title: alert.title,
        saveLabel: 'تأجيل أسبوع',
        onSave: () => Navigator.pop(context, const Duration(days: 7)),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'اختر مدة التأجيل. يظهر التنبيه تلقائيًا عند تغيّر الحالة (مثل تغيّر الرصيد).',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              textInputAction: TextInputAction.done,
              decoration: fieldDecoration('سبب التأجيل (اختياري)'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        Navigator.pop(context, const Duration(days: 1)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('يوم'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        Navigator.pop(context, const Duration(days: 3)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('3 أيام'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    final text = note.text;
    note.dispose();
    if (choice == null || !mounted) return;
    await runAction(
      context,
      () => AlertService.instance.snooze(alert, choice, note: text),
      success: 'تم تأجيل التنبيه',
    );
  }

  @override
  Widget build(BuildContext context) {
    final alerts = _alerts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('التنبيهات'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير التنبيهات PDF',
            loader: () async {
              final days = await SettingsService.instance.followUpDays();
              return [
                await ReportService.instance.alerts(
                  widget.networkId,
                  followUpDays: days,
                ),
              ];
            },
          ),
          TextButton.icon(
            onPressed: () async {
              setState(() => _showSnoozed = !_showSnoozed);
              await _load();
            },
            icon: Icon(
              _showSnoozed
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            label: Text(_showSnoozed ? 'إخفاء المؤجلة' : 'إظهار المؤجلة'),
          ),
          TextButton.icon(
            onPressed: () async {
              setState(() => _showResolved = !_showResolved);
              await _load();
            },
            icon: Icon(
              _showResolved
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            label: Text(_showResolved ? 'إخفاء المنفّذة' : 'إظهار المنفّذة'),
          ),
        ],
      ),
      body: alerts == null
          ? const Loading()
          : alerts.isEmpty
          ? const EmptyState(
              icon: Icons.notifications_none,
              title: 'لا توجد تنبيهات',
              subtitle:
                  'ستظهر هنا الأصناف تحت الحد الأدنى والأجهزة التي تحتاج متابعة.',
            )
          : Centered(
              maxWidth: 900,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: alerts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final alert = alerts[index];
                  final color = switch (alert.type) {
                    AlertType.lowStock => AppColors.red,
                    AlertType.followUp => AppColors.orange,
                    AlertType.unassigned ||
                    AlertType.noClient ||
                    AlertType.noBroadcast ||
                    AlertType.noPointDevice ||
                    AlertType.portFree ||
                    AlertType.noNetSource => AppColors.purple,
                  };
                  final icon = switch (alert.type) {
                    AlertType.lowStock => Icons.inventory_2_outlined,
                    AlertType.followUp => Icons.build_outlined,
                    AlertType.unassigned ||
                    AlertType.noClient ||
                    AlertType.noBroadcast ||
                    AlertType.noPointDevice => Icons.link_off,
                    AlertType.portFree => Icons.cable,
                    AlertType.noNetSource => Icons.wifi_off_outlined,
                  };
                  return AppCard(
                    borderColor: alert.isSnoozed
                        ? AppColors.border
                        : color.withValues(alpha: 0.5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(icon, color: color),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    alert.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    alert.type.label,
                                    style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (alert.isSnoozed)
                              StatusBadge(
                                text:
                                    'مؤجل حتى ${alert.snoozedUntil!.substring(0, 10)}',
                                color: AppColors.muted,
                              ),
                            if (alert.isResolved)
                              const StatusBadge(
                                text: 'تم التنفيذ',
                                color: AppColors.green,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(alert.detail),
                        if (alert.snoozeNote.isNotEmpty)
                          Text(
                            'السبب: ${alert.snoozeNote}',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => _open(alert),
                              icon: const Icon(Icons.open_in_new, size: 18),
                              label: const Text('فتح السجل'),
                            ),
                            if (alert.isResolved)
                              OutlinedButton.icon(
                                onPressed: () => runAction(
                                  context,
                                  () => AlertService.instance.reopen(alert),
                                  success: 'تمت إعادة فتح التنبيه',
                                ),
                                icon: const Icon(Icons.restart_alt, size: 18),
                                label: const Text('إعادة فتح التنبيه'),
                              )
                            else ...[
                              FilledButton.icon(
                                onPressed: () => _resolve(alert),
                                icon: const Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                ),
                                label: const Text('تم التنفيذ'),
                              ),
                              if (alert.isSnoozed)
                                OutlinedButton.icon(
                                  onPressed: () => runAction(
                                    context,
                                    () => AlertService.instance.unsnooze(alert),
                                    success: 'تم إلغاء التأجيل',
                                  ),
                                  icon: const Icon(
                                    Icons.notifications_active_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('إلغاء التأجيل'),
                                )
                              else
                                OutlinedButton.icon(
                                  onPressed: () => _snooze(alert),
                                  icon: const Icon(Icons.snooze, size: 18),
                                  label: const Text('تأجيل'),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
