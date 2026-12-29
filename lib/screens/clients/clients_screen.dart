import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../services/client_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'client_details_screen.dart';
import 'client_form_screen.dart';

class ClientsScreen extends StatefulWidget {
  final int networkId;
  const ClientsScreen({super.key, required this.networkId});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير العملاء PDF',
            loader: () async {
              if (_search.text.trim().isEmpty) {
                return [await ReportService.instance.clients(widget.networkId)];
              }
              final rows = await ClientService.instance.list(
                widget.networkId,
                search: _search.text,
              );
              return [
                ReportTable(
                  title: 'العملاء',
                  subtitle:
                      '${rows.length} عميل — بحث: «${_search.text.trim()}»',
                  columns: const [
                    'الاسم',
                    'الهاتف',
                    'الهاتف البديل',
                    'المنطقة',
                    'العنوان',
                    'نوع الربط',
                    'عدد الأجهزة',
                  ],
                  rows: rows
                      .map(
                        (c) => [
                          c.client.fullName,
                          c.client.phone,
                          c.client.altPhone,
                          c.areaName,
                          c.client.address,
                          c.client.connectionType.label,
                          '${c.deviceCount}',
                        ],
                      )
                      .toList(),
                ),
              ];
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: TextField(
              controller: _search,
              decoration: fieldDecoration(
                'ابحث بالاسم أو الهاتف أو العنوان',
                icon: Icons.search,
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ClientFormScreen(networkId: widget.networkId),
          ),
        ),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('إضافة عميل'),
      ),
      body: FutureBuilder<List<ClientSummary>>(
        future: ClientService.instance.list(
          widget.networkId,
          search: _search.text,
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Loading();
          }
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل العملاء',
              subtitle: friendlyError(snapshot.error!),
            );
          }
          final clients = snapshot.data ?? const <ClientSummary>[];
          if (clients.isEmpty) {
            return const EmptyState(
              icon: Icons.people_outline,
              title: 'لا يوجد عملاء',
              subtitle: 'سجّل العملاء ثم أضف لكل عميل جهازًا منزليًا أو أكثر.',
            );
          }
          return Centered(
            maxWidth: 1000,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
              itemCount: clients.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final c = clients[index];
                return AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ClientDetailsScreen(clientId: c.client.id!),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.green.withValues(
                          alpha: 0.15,
                        ),
                        child: Text(
                          c.client.fullName.isEmpty
                              ? '?'
                              : c.client.fullName.characters.first,
                          style: const TextStyle(color: AppColors.green),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.client.fullName,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              [
                                if (c.client.phone.isNotEmpty) c.client.phone,
                                if (c.areaName.isNotEmpty) c.areaName,
                                if (c.client.address.isNotEmpty)
                                  c.client.address,
                              ].join(' • '),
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
                      StatusBadge(
                        text: '${c.deviceCount} جهاز',
                        color: c.deviceCount > 0
                            ? AppColors.blue
                            : AppColors.orange,
                        icon: Icons.router_outlined,
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
