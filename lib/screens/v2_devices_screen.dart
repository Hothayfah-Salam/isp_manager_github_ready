import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/v2_models.dart';

class V2DevicesScreen extends StatefulWidget {
  final V2Network activeNetwork;
  final List<V2Device> devices;
  final VoidCallback onSwitchNetwork;
  final Future<void> Function(V2Device device) onSaveDevice;

  const V2DevicesScreen({
    super.key,
    required this.activeNetwork,
    required this.devices,
    required this.onSwitchNetwork,
    required this.onSaveDevice,
  });

  @override
  State<V2DevicesScreen> createState() => _V2DevicesScreenState();
}

class _V2DevicesScreenState extends State<V2DevicesScreen> {
  String _query = '';
  String _statusFilter = 'all';
  Timer? _clipboardTimer;

  @override
  void dispose() {
    _clipboardTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyMacSecurely(String mac) async {
    final normalized = V2Device.normalizeMac(mac);
    await Clipboard.setData(ClipboardData(text: normalized));
    _clipboardTimer?.cancel();
    _clipboardTimer = Timer(const Duration(seconds: 30), () async {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == normalized) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ الماك (سيُمسح تلقائيًا بعد 30 ثانية)')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.devices.where((d) {
      if (_statusFilter != 'all' && d.status != _statusFilter) return false;
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return d.macAddress.toLowerCase().contains(q) ||
          d.deviceType.toLowerCase().contains(q) ||
          (d.vlanId?.toString().contains(q) ?? false) ||
          (d.ipAddress?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('أجهزة البث')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('إضافة جهاز'),
      ),
      body: Column(
        children: [
          Container(
            color: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.hub, color: Colors.white70, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'الشبكة: ${widget.activeNetwork.name}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                TextButton(onPressed: widget.onSwitchNetwork, child: const Text('تبديل')),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'بحث بالماك، الفيلان، IP، أو النوع...',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: Text('الكل (${widget.devices.length})'),
                selected: _statusFilter == 'all',
                onSelected: (_) => setState(() => _statusFilter = 'all'),
              ),
              ChoiceChip(
                label: const Text('يعمل'),
                selected: _statusFilter == 'active',
                onSelected: (_) => setState(() => _statusFilter = 'active'),
              ),
              ChoiceChip(
                label: const Text('صيانة'),
                selected: _statusFilter == 'maintenance',
                onSelected: (_) => setState(() => _statusFilter = 'maintenance'),
              ),
              ChoiceChip(
                label: const Text('متوقف'),
                selected: _statusFilter == 'stopped',
                onSelected: (_) => setState(() => _statusFilter = 'stopped'),
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (ctx, i) {
                final d = list[i];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: ListTile(
                    title: Text('${d.deviceType} • ${d.macAddress}'),
                    subtitle: Text(
                      'VLAN: ${d.vlanId ?? '-'} | IP: ${d.ipAddress ?? '-'} | الحالة: ${d.status}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy),
                      onPressed: () => _copyMacSecurely(d.macAddress),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddDialog() async {
    final typeCtrl = TextEditingController(text: 'NanoStation 5AC Gen2');
    final macCtrl = TextEditingController();
    final vlanCtrl = TextEditingController(text: '120');
    final ipCtrl = TextEditingController();
    var status = 'active';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة جهاز بث جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: typeCtrl, decoration: const InputDecoration(labelText: 'نوع وموديل الجهاز *')),
                TextField(controller: macCtrl, decoration: const InputDecoration(labelText: 'MAC Address *')),
                TextField(
                  controller: vlanCtrl,
                  decoration: const InputDecoration(labelText: 'VLAN ID (1-4094) *'),
                  keyboardType: TextInputType.number,
                ),
                TextField(controller: ipCtrl, decoration: const InputDecoration(labelText: 'عنوان IP (اختياري)')),
                DropdownButton<String>(
                  value: status,
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('يعمل (نشط)')),
                    DropdownMenuItem(value: 'maintenance', child: Text('تحت الصيانة')),
                    DropdownMenuItem(value: 'stopped', child: Text('متوقف')),
                  ],
                  onChanged: (v) => setDialogState(() => status = v ?? 'active'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final vlan = int.tryParse(vlanCtrl.text.trim());
    if (!V2Device.isValidVlan(vlan)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رقم الفيلان يجب أن يكون بين 1 و 4094')),
      );
      return;
    }
    await widget.onSaveDevice(
      V2Device(
        networkId: widget.activeNetwork.id ?? 0,
        deviceType: typeCtrl.text.trim(),
        macAddress: V2Device.normalizeMac(macCtrl.text),
        vlanId: vlan,
        ipAddress: ipCtrl.text.trim().isEmpty ? null : ipCtrl.text.trim(),
        status: status,
      ),
    );
  }
}