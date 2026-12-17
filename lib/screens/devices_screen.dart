import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../services/export_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_details_screen.dart';
import 'device_form_screen.dart';

enum _ExportChoice { allExcel, importExcel, allCsv, allPdf, shownCsv, shownPdf }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<Device> _devices = [];
  DeviceStatus? _statusFilter;
  String _query = '';
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final devices = await DbHelper.instance.getAll();
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _loading = false;
    });
  }

  List<Device> get _filtered {
    final query = _query.trim().toLowerCase();
    return _devices.where((device) {
      if (_statusFilter != null && device.status != _statusFilter) return false;
      if (query.isEmpty) return true;
      return device.ipAddress.toLowerCase().contains(query) ||
          device.macAddress.toLowerCase().contains(query) ||
          device.vlanId.toLowerCase().contains(query) ||
          device.customerName.toLowerCase().contains(query) ||
          device.phone.toLowerCase().contains(query) ||
          device.location.toLowerCase().contains(query) ||
          device.model.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _export(_ExportChoice choice) async {
    final isAll = choice == _ExportChoice.allExcel || choice == _ExportChoice.allCsv || choice == _ExportChoice.allPdf;
    final isPdf = choice == _ExportChoice.allPdf || choice == _ExportChoice.shownPdf;
    final data = isAll ? _devices : _filtered;
    if (data.isEmpty) {
      showSnack(context, 'لا توجد سجلات لتصديرها', error: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      if (choice == _ExportChoice.allExcel) {
        await ExportService.exportExcel(data);
      } else if (isPdf) {
        await ExportService.exportPdf(data);
      } else {
        await ExportService.exportCsv(data);
      }
    } catch (error) {
      if (mounted) {
        showSnack(context, 'تعذر إنشاء ملف التصدير: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<List<String>> _parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    var value = StringBuffer();
    var quoted = false;
    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      if (char == '"') {
        if (quoted && i + 1 < input.length && input[i + 1] == '"') { value.write('"'); i++; }
        else { quoted = !quoted; }
      } else if (char == ',' && !quoted) { row.add(value.toString()); value = StringBuffer();
      } else if ((char == '\n' || char == '\r') && !quoted) {
        if (char == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
        row.add(value.toString()); value = StringBuffer();
        if (row.any((v) => v.isNotEmpty)) rows.add(row); row = <String>[];
      } else { value.write(char); }
    }
    if (value.isNotEmpty || row.isNotEmpty) { row.add(value.toString()); rows.add(row); }
    return rows;
  }

  Future<void> _importExcel() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv'], withData: true);
      if (result == null || result.files.single.bytes == null) return;
      var text = utf8.decode(result.files.single.bytes!, allowMalformed: true);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final rows = _parseCsv(text);
      if (rows.isEmpty) throw Exception('الملف فارغ');
      final headers = rows.first.map((v) => v.trim()).toList();
      String cell(List<String> row, String name) { final i = headers.indexOf(name); return i >= 0 && i < row.length ? row[i].trim() : ''; }
      var count = 0;
      for (final row in rows.skip(1)) {
        final customer = cell(row, 'اسم العميل'); if (customer.isEmpty) continue;
        final statusValue = cell(row, 'الحالة');
        final status = DeviceStatus.values.firstWhere((v) => statusText(v) == statusValue, orElse: () => DeviceStatus.monitoring);
        await DbHelper.instance.insert(Device(ipAddress:cell(row,'عنوان IP الجهاز'),vlanId:cell(row,'VLAN'),customerName:customer,phone:cell(row,'الهاتف'),location:cell(row,'الموقع / القطاع'),model:cell(row,'نوع / موديل الجهاز'),macAddress:cell(row,'عنوان MAC'),broadcastType:cell(row,'نوع البث') == 'شوارع' ? BroadcastType.streets : BroadcastType.home,installDate:cell(row,'تاريخ التسجيل').isEmpty ? formatDate(DateTime.now()) : cell(row,'تاريخ التسجيل'),status:status,notes:cell(row,'الملاحظات')));
        count++;
      }
      await _load(); if (mounted) showSnack(context, 'تم استيراد $count جهاز من ملف Excel/CSV');
    } catch (e) { if (mounted) showSnack(context, 'تعذر استيراد الملف: $e', error: true); }
  }

  Future<void> _openDetails(Device device) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DeviceDetailsScreen(device: device)),
    );
    await _load();
  }

  Future<void> _add() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const DeviceFormScreen()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل الأجهزة'),
        actions: [
          if (_exporting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            PopupMenuButton<_ExportChoice>(
              tooltip: 'تصدير السجلات',
              icon: const Icon(Icons.ios_share),
              onSelected: (choice) => choice == _ExportChoice.importExcel ? _importExcel() : _export(choice),
              itemBuilder: (context) => const [
                PopupMenuItem(value: _ExportChoice.importExcel, child: Text('استيراد أجهزة من Excel/CSV')),
                PopupMenuItem(value: _ExportChoice.allExcel, child: Text('تصدير كل الأجهزة — Excel/CSV')),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: _ExportChoice.allCsv,
                  child: Text('كل قاعدة البيانات — CSV / Excel'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.allPdf,
                  child: Text('كل قاعدة البيانات — PDF للطباعة'),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: _ExportChoice.shownCsv,
                  child: Text('نتائج البحث الحالية — CSV / Excel'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.shownPdf,
                  child: Text('نتائج البحث الحالية — PDF'),
                ),
              ],
            ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('إضافة جهاز'),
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
                      onChanged: (value) => setState(() => _query = value),
                      decoration: fieldDecoration(
                        'بحث بعنوان IP أو MAC أو VLAN أو اسم العميل أو الهاتف أو الموقع',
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
                          _chip('الكل (${_devices.length})', null),
                          for (final status in DeviceStatus.values)
                            _chip(
                              '${statusText(status)} (${_devices.where((d) => d.status == status).length})',
                              status,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: items.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 130),
                              Center(
                                child: Text(
                                  'لا توجد أجهزة مطابقة',
                                  style: TextStyle(color: AppColors.muted),
                                ),
                              ),
                            ],
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: GridView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 460,
                                mainAxisExtent: 246,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) => _DeviceCard(
                                device: items[index],
                                onTap: () => _openDetails(items[index]),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _chip(String label, DeviceStatus? status) {
    return ChoiceChip(
      label: Text(label),
      selected: _statusFilter == status,
      onSelected: (_) => setState(() => _statusFilter = status),
      selectedColor: status == null
          ? AppColors.blue.withValues(alpha: 0.35)
          : statusColor(status).withValues(alpha: 0.28),
      backgroundColor: AppColors.card,
      side: BorderSide(
        color: status == null ? AppColors.border : statusColor(status),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final Device device;
  final VoidCallback onTap;

  const _DeviceCard({required this.device, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = statusColor(device.status);
    return Material(
      color: AppColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color.withValues(alpha: 0.65)),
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
                  Icon(deviceIcon(device.model), color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      device.customerName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                  StatusBadge(text: statusText(device.status), color: color),
                ],
              ),
              const SizedBox(height: 10),
              _row(
                Icons.router,
                'IP: ${device.ipAddress.isEmpty ? '-' : device.ipAddress}',
                ltr: true,
              ),
              _row(Icons.account_tree, 'VLAN: ${device.vlanId.isEmpty ? '-' : device.vlanId}', ltr: true),
              _row(Icons.perm_device_information, 'MAC: ${device.macAddress.isEmpty ? '-' : device.macAddress}', ltr: true),
              _row(Icons.cell_tower, 'البث: ${broadcastTypeText(device.broadcastType)}'),
              _row(Icons.category, 'الموديل: ${device.model}'),
              _row(Icons.location_on, 'الموقع: ${device.location}'),
              _row(Icons.phone, 'الهاتف: ${device.phone}', ltr: true),
              const Spacer(),
              Text(
                'اضغط لعرض التفاصيل والتعديل',
                style: TextStyle(color: color, fontSize: 12),
              ),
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
              text.isEmpty ? '-' : text,
              maxLines: 1,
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
