import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../models/device_model.dart';
import '../models/import_models.dart';
import '../models/network_model.dart';
import '../services/db_helper.dart';
import '../services/device_excel_service.dart';
import '../services/export_service.dart';
import '../services/distribution_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'device_details_screen.dart';
import 'device_form_screen.dart';
import 'import_preview_screen.dart';

enum _ExportChoice {
  allCsv,
  allPdf,
  allExcel,
  shownCsv,
  shownPdf,
  shownExcel,
  selectedCsv,
  selectedPdf,
  selectedExcel,
}

class DevicesScreen extends StatefulWidget {
  final int? networkId;
  const DevicesScreen({super.key, this.networkId});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<Device> _devices = [];
  List<Network> _networks = [];
  List<Map<String, Object?>> _sites = [];
  int _networkId = 1;
  int? _siteFilter;
  DeviceStatus? _statusFilter;
  String _query = '';
  final Set<int> _selectedIds = {};
  bool _loading = true;
  bool _exporting = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _networkId = widget.networkId ?? 1;
    _load();
  }

  Future<void> _load() async {
    final networks = await DbHelper.instance.getNetworks();
    if (networks.isNotEmpty &&
        !networks.any((network) => network.id == _networkId)) {
      _networkId = networks.first.id!;
    }
    final devices = await DbHelper.instance.getAll(networkId: _networkId);
    final sites = await DistributionService.instance.getPoints(_networkId);
    if (!mounted) return;
    setState(() {
      _networks = networks;
      _devices = devices;
      _sites = sites;
      if (!_sites.any((site) => (site['id'] as num).toInt() == _siteFilter)) _siteFilter = null;
      _loading = false;
    });
  }

  List<Device> get _filtered {
    final query = _query.trim().toLowerCase();
    return _devices.where((device) {
      if (_statusFilter != null && device.status != _statusFilter) return false;
      if (_siteFilter != null && device.siteId != _siteFilter) return false;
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
    final isAll = choice == _ExportChoice.allCsv ||
        choice == _ExportChoice.allPdf ||
        choice == _ExportChoice.allExcel;
    final isSelected = choice == _ExportChoice.selectedCsv ||
        choice == _ExportChoice.selectedPdf ||
        choice == _ExportChoice.selectedExcel;
    final isPdf = choice == _ExportChoice.allPdf ||
        choice == _ExportChoice.shownPdf ||
        choice == _ExportChoice.selectedPdf;
    final isExcel = choice == _ExportChoice.allExcel ||
        choice == _ExportChoice.shownExcel ||
        choice == _ExportChoice.selectedExcel;
    final data = isAll
        ? _devices
        : isSelected
            ? _devices
                .where((device) =>
                    device.id != null && _selectedIds.contains(device.id))
                .toList()
            : _filtered;
    if (data.isEmpty) {
      showSnack(context, 'لا توجد سجلات لتصديرها', error: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      if (isPdf) {
        await ExportService.exportPdf(data);
      } else if (isExcel) {
        await ExportService.exportExcel(data);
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

  Future<void> _importExcel() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (files.isEmpty) return;
      setState(() => _importing = true);
      final bytes = await files.single.readAsBytes();
      final parsed = DeviceExcelService.readBytes(bytes);
      if (!mounted) return;
      final summary = await Navigator.of(context).push<ImportSummary>(
        MaterialPageRoute(
            builder: (_) => ImportPreviewScreen(
                result: parsed, networkId: _networkId)),
      );
      if (summary == null) return;
      await _load();
      if (!mounted) return;
      showSnack(
        context,
        'تم استيراد ${summary.inserted} جهاز، وتحديث ${summary.updated}، وتجاوز ${summary.skipped}',
      );
    } catch (error) {
      if (mounted) {
        showSnack(context, 'تعذر استيراد ملف Excel: ${friendlyError(error)}',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openDetails(Device device) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DeviceDetailsScreen(device: device)),
    );
    await _load();
  }

  Future<void> _add() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) => DeviceFormScreen(networkId: _networkId)),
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
          if (_importing)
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
            IconButton(
              tooltip: 'استيراد أجهزة من Excel',
              onPressed: _exporting ? null : _importExcel,
              icon: const Icon(Icons.file_open),
            ),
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
              onSelected: _export,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: _ExportChoice.allCsv,
                  child: Text('كل أجهزة الشبكة المحددة — CSV'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.allExcel,
                  child: Text('كل أجهزة الشبكة المحددة — Excel XLSX'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.allPdf,
                  child: Text('كل أجهزة الشبكة المحددة — PDF للطباعة'),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: _ExportChoice.shownCsv,
                  child: Text('نتائج البحث الحالية — CSV'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.shownExcel,
                  child: Text('نتائج البحث الحالية — Excel XLSX'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.shownPdf,
                  child: Text('نتائج البحث الحالية — PDF'),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: _ExportChoice.selectedExcel,
                  child: Text('الأجهزة المحددة — Excel XLSX'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.selectedCsv,
                  child: Text('الأجهزة المحددة — CSV'),
                ),
                PopupMenuItem(
                  value: _ExportChoice.selectedPdf,
                  child: Text('الأجهزة المحددة — PDF'),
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
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: DropdownButtonFormField<int>(
                      initialValue:
                          _networks.any((network) => network.id == _networkId)
                              ? _networkId
                              : null,
                      decoration: fieldDecoration('عرض أجهزة الشبكة',
                          icon: Icons.wifi_tethering),
                      dropdownColor: AppColors.card,
                      items: _networks
                          .map((network) => DropdownMenuItem(
                                value: network.id!,
                                child: Text(network.name),
                              ))
                          .toList(),
                      onChanged: (value) async {
                        if (value == null) return;
                        setState(() {
                          _networkId = value;
                          _selectedIds.clear();
                          _siteFilter = null;
                          _loading = true;
                        });
                        await _load();
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: DropdownButtonFormField<int?>(
                      initialValue: _siteFilter,
                      decoration: fieldDecoration('تصفية حسب نقطة البث / الموقع', icon: Icons.place_outlined),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('كل المواقع')),
                        ..._sites.map((site) => DropdownMenuItem<int?>(value: (site['id'] as num).toInt(), child: Text('${site['name']}'))),
                      ],
                      onChanged: (value) => setState(() => _siteFilter = value),
                    ),
                  ),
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
                                mainAxisExtent: 300,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) => _DeviceCard(
                                device: items[index],
                                selected: items[index].id != null &&
                                    _selectedIds.contains(items[index].id),
                                onSelectionChanged: (selected) {
                                  final id = items[index].id;
                                  if (id == null) return;
                                  setState(() {
                                    if (selected) {
                                      _selectedIds.add(id);
                                    } else {
                                      _selectedIds.remove(id);
                                    }
                                  });
                                },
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
  final bool selected;
  final ValueChanged<bool> onSelectionChanged;

  const _DeviceCard({
    required this.device,
    required this.onTap,
    required this.selected,
    required this.onSelectionChanged,
  });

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
                  Checkbox(
                    value: selected,
                    onChanged: (value) => onSelectionChanged(value ?? false),
                    visualDensity: VisualDensity.compact,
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
              _row(
                Icons.devices,
                'MAC: ${device.macAddress.isEmpty ? '-' : device.macAddress}',
                ltr: true,
              ),
              _row(Icons.wifi_tethering,
                  'نوع البث: ${device.broadcastType.label}'),
              _row(
                Icons.account_tree,
                'VLAN: ${device.vlanId.isEmpty ? '-' : device.vlanId}',
                ltr: true,
              ),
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
