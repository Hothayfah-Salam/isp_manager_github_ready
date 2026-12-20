import 'package:flutter/material.dart';

import '../models/network_model.dart';
import '../services/audit_service.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class AuditLogScreen extends StatefulWidget {
  final int? networkId;
  const AuditLogScreen({super.key, this.networkId});
  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  static const _pageSize = 60;
  List<Network> _networks = [];
  int _networkId = 1;
  String? _entity;
  final List<AuditEntry> _entries = [];
  bool _loading = true;
  bool _more = true;

  @override
  void initState() {
    super.initState();
    _networkId = widget.networkId ?? 1;
    _init();
  }

  Future<void> _init() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty && !networks.any((n) => n.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    _networks = networks;
    await _reset();
  }

  Future<void> _reset() async {
    _entries.clear();
    _more = true;
    await _loadMore();
  }

  Future<void> _loadMore() async {
    setState(() => _loading = true);
    final page = await DbHelper.instance.getAuditLog(
        networkId: _networkId,
        entity: _entity,
        limit: _pageSize,
        offset: _entries.length);
    if (!mounted) return;
    setState(() {
      _entries.addAll(page);
      _more = page.length == _pageSize;
      _loading = false;
    });
  }

  IconData _icon(String action) => switch (action) {
        'create' => Icons.add_circle_outline,
        'delete' => Icons.delete_outline,
        'status' => Icons.swap_horiz,
        'import' => Icons.file_download_outlined,
        'restore' => Icons.restore,
        _ => Icons.edit_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل التغييرات')),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              if (_networks.length > 1)
                Expanded(
                    child: DropdownButtonFormField<int>(
                        initialValue: _networkId,
                        decoration: fieldDecoration('الشبكة'),
                        items: [
                          for (final n in _networks)
                            DropdownMenuItem(value: n.id!, child: Text(n.name))
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          _networkId = v;
                          _reset();
                        })),
              if (_networks.length > 1) const SizedBox(width: 8),
              Expanded(
                  child: DropdownButtonFormField<String?>(
                      initialValue: _entity,
                      decoration: fieldDecoration('النوع'),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('الكل')),
                        for (final e in AuditService.entityLabels.entries)
                          DropdownMenuItem<String?>(
                              value: e.key, child: Text(e.value))
                      ],
                      onChanged: (v) {
                        _entity = v;
                        _reset();
                      })),
            ])),
        Expanded(
            child: _entries.isEmpty && !_loading
                ? const Center(
                    child: Text('لا توجد سجلات.',
                        style: TextStyle(color: AppColors.muted)))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: _entries.length + 1,
                    itemBuilder: (context, i) {
                      if (i == _entries.length) {
                        if (_loading) {
                          return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator()));
                        }
                        return _more
                            ? TextButton(
                                onPressed: _loadMore,
                                child: const Text('تحميل المزيد'))
                            : const SizedBox.shrink();
                      }
                      final e = _entries[i];
                      return AppCard(
                          child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(_icon(e.action), color: AppColors.cyan),
                              title: Text(e.summary),
                              subtitle: Text(
                                  '${AuditService.actionLabels[e.action] ?? e.action} · ${AuditService.entityLabels[e.entity] ?? e.entity} · ${e.at.toString().split('.').first}')));
                    })),
      ]),
    );
  }
}
