import 'package:flutter/material.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../services/mikrotik_service.dart';
import '../services/settings_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_details_screen.dart';

enum _Filter { all, active, idle }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<Device> _devices = [];
  AppSettings _settings = AppSettings.defaults();
  _Filter _filter = _Filter.all;
  String _query = '';
  bool _loading = true;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await SettingsService.load();
    final devices = await DbHelper.instance.getAll();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _devices = devices;
      _loading = false;
    });
  }

  List<Device> get _filtered {
    final q = _query.trim().toLowerCase();
    final idleDays = _settings.idleDays;
    final list = _devices.where((d) {
      final idle = d.isIdle(idleDays);
      if (_filter == _Filter.active && idle) return false;
      if (_filter == _Filter.idle && !idle) return false;
      if (q.isEmpty) return true;
      return d.ssid.toLowerCase().contains(q) ||
          d.username.toLowerCase().contains(q) ||
          d.clientPhone.toLowerCase().contains(q) ||
          d.location.toLowerCase().contains(q) ||
          d.ipAddress.toLowerCase().contains(q);
    }).toList();
    if (_filter == _Filter.idle) {
      list.sort((a, b) => b.daysSinceActive.compareTo(a.daysSinceActive));
    }
    return list;
  }

  Future<void> _sync() async {
    if (_devices.isEmpty) {
      showSnack(context, 'لا توجد أجهزة لمزامنتها. أضف جهازاً أولاً.',
          error: true);
      return;
    }
    setState(() => _syncing = true);
    try {
      final settings = await SettingsService.load();
      final service = MikrotikService(
        settings.router,
        minActivityBytes: settings.minActivityKb * 1024,
      );
      final summary = await service.syncDevices(_devices);
      await _load();
      if (!mounted) return;
      var msg =
          'تمت المزامنة: ${summary.activeNow} جهاز عليه استهلاك جديد، ${summary.unchanged} بدون استهلاك جديد.';
      if (summary.notFound.isNotEmpty) {
        msg +=
            '\n${summary.notFound.length} جهاز غير موجود في Simple Queues: ${summary.notFound.take(5).join('، ')}${summary.notFound.length > 5 ? '…' : ''}';
      }
      showSnack(context, msg);
    } on MikrotikException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message, error: true);
    } catch (e) {
      if (!mounted) return;
      showSnack(context, 'حدث خطأ غير متوقع: $e', error: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openDetails(Device d) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DeviceDetailsScreen(device: d)),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 700;
    final items = _filtered;
    final idleCount =
        _devices.where((d) => d.isIdle(_settings.idleDays)).length;

    final Widget syncAction = _syncing
        ? const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        : (wide
            ? TextButton.icon(
                onPressed: _sync,
                icon: const Icon(Icons.sync),
                label: const Text('تحديث الاستهلاك من الميكروتك'),
              )
            : IconButton(
                tooltip: 'تحديث الاستهلاك من الميكروتك',
                icon: const Icon(Icons.sync),
                onPressed: _sync,
              ));

    return Scaffold(
      appBar: AppBar(
        title: const Text('عرض الأجهزة'),
        actions: [syncAction, const SizedBox(width: 8)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Centered(
              maxWidth: 1400,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: fieldDecoration(
                        'بحث بالاسم أو المستخدم أو الهاتف أو الموقع أو IP',
                        icon: Icons.search,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _chip('الكل (${_devices.length})', _Filter.all),
                          _chip('نشط (${_devices.length - idleCount})',
                              _Filter.active),
                          _chip(
                              'خامل - اسحب المودم ($idleCount)', _Filter.idle),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(
                            child: Text('لا توجد أجهزة مطابقة',
                                style: TextStyle(color: AppColors.muted)),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: GridView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 460,
                                mainAxisExtent: 200,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, i) => _DeviceCard(
                                device: items[i],
                                idleDays: _settings.idleDays,
                                onTap: () => _openDetails(items[i]),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _chip(String label, _Filter f) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == f,
      onSelected: (_) => setState(() => _filter = f),
      selectedColor: AppColors.blue.withValues(alpha: 0.35),
      backgroundColor: AppColors.card,
      side: const BorderSide(color: AppColors.border),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final Device device;
  final int idleDays;
  final VoidCallback onTap;

  const _DeviceCard({
    required this.device,
    required this.idleDays,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = statusColor(device, idleDays);
    final idle = device.isIdle(idleDays);

    return Material(
      color: AppColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: idle ? color.withValues(alpha: 0.8) : AppColors.border,
          width: idle ? 1.6 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(deviceIcon(device.deviceType), color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      device.ssid,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _row(Icons.phone, device.clientPhone, ltr: true),
              _row(Icons.lan, device.ipAddress, ltr: true),
              _row(Icons.schedule, lastActivityText(device)),
              const Spacer(),
              StatusBadge(text: statusText(device, idleDays), color: color),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text, {bool ltr = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              textDirection: ltr ? TextDirection.ltr : null,
              textAlign: TextAlign.start,
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
