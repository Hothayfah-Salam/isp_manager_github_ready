import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل النشاط')),
      body: ValueListenableBuilder<int>(
        valueListenable: AppEvents.changed,
        builder: (context, _, _) => FutureBuilder<List<AuditEntry>>(
          future: Audit.recent(null),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Loading();
            final entries = snapshot.data ?? const <AuditEntry>[];
            if (entries.isEmpty) {
              return const EmptyState(icon: Icons.history, title: 'لا يوجد نشاط بعد');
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
                    leading: const Icon(Icons.history, size: 20, color: AppColors.muted),
                    title: Text(e.summary.isEmpty ? '${e.action} ${e.entity}' : e.summary),
                    subtitle: Text(formatIsoDateTime(e.at)),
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
