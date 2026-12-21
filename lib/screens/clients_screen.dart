import 'package:flutter/material.dart';

import '../models/client_model.dart';
import '../services/clients_service.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

/// Add / edit dialog shared by the clients list and the device form.
/// Returns the saved client, or null when cancelled.
Future<Client?> showClientDialog(BuildContext context,
    {required int networkId, Client? client, int? pointId}) async {
  final points = await DistributionService.instance.getPoints(networkId);
  if (!context.mounted) return null;
  final name = TextEditingController(text: client?.fullName ?? '');
  final phone = TextEditingController(text: client?.phone ?? '');
  final port = TextEditingController(text: client?.switchPort ?? '');
  final notes = TextEditingController(text: client?.notes ?? '');
  String connection = client?.connectionType ?? 'wireless';
  int? selectedPoint = client?.pointId ?? pointId;
  String? error;
  final saved = await showDialog<Client>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
                title: Text(client == null ? 'إضافة عميل' : 'تعديل العميل'),
                content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: name,
                          autofocus: true,
                          decoration: fieldDecoration('اسم العميل',
                              icon: Icons.person_outline)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration: fieldDecoration('رقم الجوال',
                              icon: Icons.phone_outlined)),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int?>(
                          initialValue:
                              points.any((p) => p['id'] == selectedPoint)
                                  ? selectedPoint
                                  : null,
                          isExpanded: true,
                          decoration: fieldDecoration('نقطة البث'),
                          items: [
                            const DropdownMenuItem<int?>(
                                value: null, child: Text('غير محددة')),
                            for (final p in points)
                              DropdownMenuItem<int?>(
                                  value: p['id'] as int,
                                  child: Text(
                                      '${p['pointNumber'] == '' ? '' : '${p['pointNumber']} — '}${p['name']}',
                                      overflow: TextOverflow.ellipsis))
                          ],
                          onChanged: (v) => refresh(() => selectedPoint = v)),
                      const SizedBox(height: 10),
                      SegmentedButton<String>(
                        segments: [
                          for (final e in Client.connectionLabels.entries)
                            ButtonSegment(value: e.key, label: Text(e.value))
                        ],
                        selected: {connection},
                        onSelectionChanged: (v) =>
                            refresh(() => connection = v.first),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                          controller: port,
                          decoration: fieldDecoration('رقم المنفذ في السويتش',
                              icon: Icons.settings_ethernet)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          maxLines: 2,
                          decoration: fieldDecoration('ملاحظات')),
                      if (error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(error!,
                                style: const TextStyle(color: AppColors.red))),
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () async {
                        final candidate = Client(
                            id: client?.id,
                            networkId: networkId,
                            pointId: selectedPoint,
                            fullName: name.text,
                            phone: phone.text,
                            connectionType: connection,
                            switchPort: port.text,
                            notes: notes.text);
                        try {
                          final id =
                              await ClientsService.instance.saveClient(candidate);
                          final stored =
                              await ClientsService.instance.getById(id);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, stored);
                          }
                        } catch (e) {
                          refresh(() => error = friendlyError(e));
                        }
                      },
                      child: const Text('حفظ'))
                ],
              )));
  name.dispose();
  phone.dispose();
  port.dispose();
  notes.dispose();
  return saved;
}

class ClientsScreen extends StatefulWidget {
  final int networkId;
  const ClientsScreen({super.key, required this.networkId});
  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  List<Client> _clients = [];
  Map<int, String> _pointLabels = {};
  final _search = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final clients = await ClientsService.instance
        .getClients(widget.networkId, query: _search.text);
    final points = await DistributionService.instance.getPoints(widget.networkId);
    if (!mounted) return;
    setState(() {
      _clients = clients;
      _pointLabels = {
        for (final p in points)
          p['id'] as int:
              '${p['pointNumber'] == '' ? '' : '${p['pointNumber']} — '}${p['name']}'
      };
      _loading = false;
    });
  }

  Future<void> _delete(Client client) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('حذف العميل؟'),
                content: const Text(
                    'تُفصل أجهزته عنه ولا تُحذف الأجهزة نفسها.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('حذف'))
                ]));
    if (yes != true) return;
    await ClientsService.instance.deleteClient(client.id!, widget.networkId);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('العملاء')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            final saved =
                await showClientDialog(context, networkId: widget.networkId);
            if (saved != null) await _load();
          },
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('إضافة عميل')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                      controller: _search,
                      onChanged: (_) => _load(),
                      decoration: fieldDecoration('بحث بالاسم أو الجوال أو المنفذ',
                          icon: Icons.search))),
              Expanded(
                  child: _clients.isEmpty
                      ? const Center(
                          child: Text('لا يوجد عملاء.',
                              style: TextStyle(color: AppColors.muted)))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                          itemCount: _clients.length,
                          itemBuilder: (context, i) {
                            final c = _clients[i];
                            return AppCard(
                                padding: EdgeInsets.zero,
                                child: ListTile(
                                  onTap: () async {
                                    final saved = await showClientDialog(context,
                                        networkId: widget.networkId, client: c);
                                    if (saved != null) await _load();
                                  },
                                  leading: const CircleAvatar(
                                      child: Icon(Icons.person_outline)),
                                  title: Text(c.fullName),
                                  subtitle: Text([
                                    if (c.phone.isNotEmpty) c.phone,
                                    c.connectionLabel,
                                    if (c.switchPort.isNotEmpty)
                                      'منفذ ${c.switchPort}',
                                    if (c.pointId != null)
                                      _pointLabels[c.pointId] ?? '',
                                  ].where((e) => e.isNotEmpty).join(' · ')),
                                  trailing: IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: AppColors.red),
                                      onPressed: () => _delete(c)),
                                ));
                          })),
            ]),
    );
  }
}
