import 'package:flutter/material.dart';

import '../../models/device_model.dart';
import '../../services/distribution_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/helpers.dart';

class SwitchBroadcastLinksScreen extends StatefulWidget {
  final Map<String, Object?> switchAsset;
  final int pointId;
  final int networkId;
  const SwitchBroadcastLinksScreen(
      {super.key,
      required this.switchAsset,
      required this.pointId,
      required this.networkId});
  @override
  State<SwitchBroadcastLinksScreen> createState() =>
      _SwitchBroadcastLinksScreenState();
}

class _SwitchBroadcastLinksScreenState
    extends State<SwitchBroadcastLinksScreen> {
  List<Map<String, Object?>> _links = [];
  List<Device> _devices = [];
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final links = await DistributionService.instance
        .getBroadcastLinks(widget.switchAsset['id'] as int);
    final devices =
        await DistributionService.instance.getNetworkDevices(widget.networkId);
    if (!mounted) return;
    setState(() {
      _links = links;
      _devices = devices;
      _loading = false;
    });
  }

  Future<void> _add() async {
    if (_devices.isEmpty) {
      showSnack(context, 'لا توجد أجهزة مسجلة لهذه الشبكة.');
      return;
    }
    int? selected = _devices.first.id;
    final notes = TextEditingController();
    final saved = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: const Text('ربط جهاز بث بالسويتش'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<int>(
                          initialValue: selected,
                          isExpanded: true,
                          decoration: fieldDecoration('جهاز البث'),
                          items: _devices
                              .map((d) => DropdownMenuItem(
                                  value: d.id,
                                  child: Text(
                                      '${d.customerName} · ${d.ipAddress} · ${d.location}',
                                      overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) => refresh(() => selected = v)),
                      const SizedBox(height: 10),
                      TextField(
                          controller: notes,
                          decoration: fieldDecoration('ملاحظات عن مسار الربط'))
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('ربط'))
                    ])));
    if (saved == true && selected != null) {
      try {
        await DistributionService.instance.addBroadcastLink(
            networkId: widget.networkId,
            pointId: widget.pointId,
            switchId: widget.switchAsset['id'] as int,
            deviceId: selected!,
            notes: notes.text);
        await _load();
      } catch (e) {
        if (mounted) showSnack(context, '$e', error: true);
      }
    }
    notes.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text('أجهزة البث المرتبطة بـ ${widget.switchAsset['name']}')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add_link),
          label: const Text('ربط جهاز')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const AppCard(
                  child:
                      Text('توضح هذه الروابط أجهزة البث التي يغذيها السويتش.')),
              const SizedBox(height: 12),
              if (_links.isEmpty)
                const AppCard(
                    child: Text('لا توجد أجهزة بث مرتبطة بهذا السويتش.')),
              for (final link in _links) ...[
                () {
                  final device = _devices
                      .where((d) => d.id == link['deviceId'])
                      .firstOrNull;
                  return AppCard(
                      child: ListTile(
                          leading: const Icon(Icons.wifi_tethering,
                              color: AppColors.cyan),
                          title: Text(device == null
                              ? 'جهاز محذوف أو غير متاح'
                              : '${device.customerName} · ${device.ipAddress}'),
                          subtitle: Text(
                              '${device?.location ?? ''}${'${link['notes']}'.isEmpty ? '' : ' · ${link['notes']}'}'),
                          trailing: IconButton(
                              onPressed: () async {
                                await DistributionService.instance
                                    .deleteBroadcastLink(
                                        link['id'] as int, widget.networkId);
                                await _load();
                              },
                              icon: const Icon(Icons.link_off,
                                  color: AppColors.orange))));
                }(),
                const SizedBox(height: 8)
              ]
            ]));
}
