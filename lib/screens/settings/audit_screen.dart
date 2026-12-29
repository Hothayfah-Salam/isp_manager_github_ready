import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../clients/client_details_screen.dart';
import '../devices/device_details_screen.dart';
import '../distribution/point_detail_screen.dart';
import '../inventory/purchase_details_screen.dart';

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  /// Every audit row opens the file of the entity it happened on.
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل النشاط')),
      body: ValueListenableBuilder<int>(
        valueListenable: AppEvents.changed,
        builder: (context, _, _) => FutureBuilder<List<AuditEntry>>(
          future: Audit.recent(null),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Loading();
            }
            final entries = snapshot.data ?? const <AuditEntry>[];
            if (entries.isEmpty) {
              return const EmptyState(
                icon: Icons.history,
                title: 'لا يوجد نشاط بعد',
              );
            }
            return Centered(
              maxWidth: 900,
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (context, index) {
                  final e = entries[index];
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.history,
                      size: 20,
                      color: AppColors.muted,
                    ),
                    title: Text(
                      e.summary.isEmpty ? '${e.action} ${e.entity}' : e.summary,
                    ),
                    subtitle: Text(formatIsoDateTime(e.at)),
                    trailing: e.entityId == null
                        ? null
                        : const Icon(Icons.arrow_back_ios_new, size: 14),
                    onTap: e.entityId == null ? null : () => _open(context, e),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
