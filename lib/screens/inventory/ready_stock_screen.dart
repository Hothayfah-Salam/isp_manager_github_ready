import 'package:material_ui/material_ui.dart';

import '../../services/ready_device_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'ready_devices_screen.dart';

/// «المخزون الجاهز» hub: opens the two sub-screens — programmed ready
/// broadcast devices, and the ready units installed so far.
class ReadyStockScreen extends StatelessWidget {
  final int networkId;
  const ReadyStockScreen({super.key, required this.networkId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المخزون الجاهز')),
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
                        networkId: networkId,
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
                        networkId: networkId,
                        readyOnly: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            AppCard(
              child: FutureBuilder<int>(
                future: _readyCount(),
                builder: (context, snapshot) => Text(
                  'وحدات جاهزة بالمخزون الآن: ${snapshot.data ?? '…'}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<int> _readyCount() async {
    final rows = await ReadyDeviceService.instance.list(
      networkId,
      readyOnly: true,
    );
    return rows.length;
  }
}
