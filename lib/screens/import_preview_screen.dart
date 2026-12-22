import 'package:flutter/material.dart';

import '../models/import_models.dart';
import '../services/db_helper.dart';
import '../services/device_excel_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

/// Shows what an Excel import will do before anything is saved: valid rows,
/// duplicates already in the network, and every rejected row with its reason.
class ImportPreviewScreen extends StatefulWidget {
  final DeviceImportResult result;
  final int networkId;
  const ImportPreviewScreen(
      {super.key, required this.result, required this.networkId});
  @override
  State<ImportPreviewScreen> createState() => _ImportPreviewScreenState();
}

class _ImportPreviewScreenState extends State<ImportPreviewScreen> {
  ImportDuplicateMode _mode = ImportDuplicateMode.skip;
  final Set<int> _duplicateRows = {};
  bool _checking = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _checkDuplicates();
  }

  Future<void> _checkDuplicates() async {
    for (final row in widget.result.rows.where((r) => r.isValid)) {
      final d = row.device!;
      final reason = await DbHelper.instance.checkDuplicate(
          networkId: widget.networkId, ip: d.ipAddress, mac: d.macAddress);
      if (reason != null) _duplicateRows.add(row.rowNumber);
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    try {
      final summary = await DbHelper.instance.importDevices(
          widget.result.candidates,
          networkId: widget.networkId,
          mode: _mode);
      if (mounted) Navigator.of(context).pop(summary);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'تعذر الاستيراد: ${friendlyError(e)}', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.result.rows;
    final valid = rows.where((r) => r.isValid).toList();
    final rejected = widget.result.rejected;
    final warned = rows.where((r) => r.warnings.isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('معاينة الاستيراد')),
      body: _checking
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('صفوف صالحة: ${valid.length}'),
                    Text('مكررة (IP أو MAC موجود): ${_duplicateRows.length}'),
                    Text('مرفوضة: ${rejected.length}'),
                    const SizedBox(height: 10),
                    const Text('عند وجود جهاز مكرر:'),
                    const SizedBox(height: 6),
                    SegmentedButton<ImportDuplicateMode>(
                      segments: const [
                        ButtonSegment(
                            value: ImportDuplicateMode.skip,
                            label: Text('تخطّي')),
                        ButtonSegment(
                            value: ImportDuplicateMode.update,
                            label: Text('تحديث الموجود')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (v) => setState(() => _mode = v.first),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                        'التحديث يستبدل الحقول غير الفارغة فقط ويحتفظ بكلمة مرور الجهاز.',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ])),
              const SizedBox(height: 12),
              if (rejected.isNotEmpty) ...[
                const Text('الصفوف المرفوضة',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                for (final row in rejected)
                  AppCard(
                      borderColor: AppColors.red.withValues(alpha: 0.5),
                      child: Text(
                          'الصف ${row.rowNumber}: ${row.errors.join('، ')}')),
              ],
              if (warned.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('تنبيهات',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                for (final row in warned)
                  AppCard(
                      borderColor: AppColors.orange.withValues(alpha: 0.5),
                      child: Text(
                          'الصف ${row.rowNumber}: ${row.warnings.join('، ')}')),
              ],
              const SizedBox(height: 16),
              SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                      onPressed: valid.isEmpty || _saving ? null : _confirm,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download_done),
                      label: Text('استيراد ${valid.length} صفًا'))),
            ]),
    );
  }
}
