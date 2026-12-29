import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../services/ready_device_service.dart';
import '../../services/report_service.dart';
import '../../widgets/pdf_export.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'ready_devices_screen.dart';

/// «المخزون الجاهز» hub: opens the two sub-screens — programmed ready
/// broadcast devices, and the ready units installed so far.
class ReadyStockScreen extends StatefulWidget {
  final int networkId;
  const ReadyStockScreen({super.key, required this.networkId});

  @override
  State<ReadyStockScreen> createState() => _ReadyStockScreenState();
}

class _ReadyStockScreenState extends State<ReadyStockScreen> {
  int? _readyCount;

  @override
  void initState() {
    super.initState();
    AppEvents.changed.addListener(_refresh);
    _load();
  }

  @override
  void dispose() {
    AppEvents.changed.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final count = await _count();
    if (mounted) setState(() => _readyCount = count);
  }

  Future<int> _count() async {
    final rows = await ReadyDeviceService.instance.list(
      widget.networkId,
      readyOnly: true,
    );
    return rows.length;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون الجاهز'),
        actions: [
          PdfExportButton(
            tooltip: 'تصدير المخزون الجاهز PDF',
            loader: () async => [
              await ReportService.instance.readyDevices(widget.networkId),
            ],
          ),
        ],
      ),
      body: Centered(
        maxWidth: 900,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            ResponsiveGrid(
              children: [
                SectionCard(
                  icon: Icons.tune,
                  title: 'الأجهزة المبرمجة الجاهزة',
                  subtitle: 'أجهزة بث مبرمجة بانتظار التركيب في النقاط',
                  color: AppColors.cyan,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReadyDevicesScreen(
                        networkId: widget.networkId,
                        readyOnly: true,
                      ),
                    ),
                  ),
                ),
                SectionCard(
                  icon: Icons.check_circle_outline,
                  title: 'الأجهزة الجاهزة المركّبة',
                  subtitle: 'الأجهزة المبرمجة التي رُكّبت فعليًا في النقاط',
                  color: AppColors.green,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReadyDevicesScreen(
                        networkId: widget.networkId,
                        readyOnly: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Text(
                'وحدات جاهزة بالمخزون الآن: ${_readyCount ?? '…'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
