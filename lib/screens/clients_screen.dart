import 'package:flutter/material.dart';

import '../models/client_model.dart';
import '../services/clients_service.dart';
import '../services/db_helper.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'client_form_screen.dart';

class ClientsScreen extends StatefulWidget {
  final int networkId;
  const ClientsScreen({super.key, required this.networkId});
  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  List<Client> _clients = [];
  Map<int, String> _areaLabels = {};
  Map<int, String> _deviceLabels = {};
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
    final areas = await DistributionService.instance.getAreas(widget.networkId);
    final devices = await DbHelper.instance.getAll(networkId: widget.networkId);
    final names = {for (final a in areas) a['id'] as int: '${a['name']}'};
    final labels = <int, String>{};
    for (final a in areas) {
      final parent = a['parentId'] as int?;
      labels[a['id'] as int] =
          parent == null ? '${a['name']}' : '${names[parent] ?? ''} / ${a['name']}';
    }
    if (!mounted) return;
    setState(() {
      _clients = clients;
      _areaLabels = labels;
      _deviceLabels = {
        for (final d in devices) d.id!: d.displayName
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
            final saved = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                    builder: (_) => ClientFormScreen(networkId: widget.networkId)));
            if (saved == true) await _load();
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
                                    final saved = await Navigator.of(context).push<bool>(
                                        MaterialPageRoute(
                                            builder: (_) => ClientFormScreen(
                                                networkId: widget.networkId,
                                                client: c)));
                                    if (saved == true) await _load();
                                  },
                                  leading: const CircleAvatar(
                                      child: Icon(Icons.person_outline)),
                                  title: Text(c.fullName),
                                  subtitle: Text([
                                    if (c.phone.isNotEmpty) c.phone,
                                    _areaLabels[c.areaId] ?? '',
                                    _deviceLabels[c.deviceId] ?? '',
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
