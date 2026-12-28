import 'package:material_ui/material_ui.dart';

import '../../models/entities.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import '../devices/device_form_screen.dart';
import '../distribution/area_form_sheet.dart';
import '../distribution/point_form_sheet.dart';
import '../inventory/purchase_form_screen.dart';
import '../inventory/ready_devices_screen.dart';

/// The global "ماذا تريد أن تضيف؟" chooser. It is shown only from the
/// network dashboard (main interface); every section screen has its own
/// contextual add button for its own items.
Future<void> showAddChooser(
  BuildContext context, {
  required int networkId,
}) async {
  final options = <_AddOption>[
    _AddOption(
      label: 'إضافة جهاز بث',
      subtitle: 'اختر طبيعة البث: منزلي أو شوارع',
      icon: Icons.cell_tower,
      color: AppColors.cyan,
      open: (context) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DeviceFormScreen(
            networkId: networkId,
            kind: DeviceKind.broadcast,
          ),
        ),
      ),
    ),
    _AddOption(
      label: 'تجهيز جهاز جاهز',
      subtitle: 'وحدة مهيأة بالمخزون تُركّب لاحقًا في نقطة',
      icon: Icons.tune,
      color: AppColors.green,
      open: (context) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReadyDevicesScreen(networkId: networkId),
        ),
      ),
    ),
    _AddOption(
      label: 'إضافة نقطة',
      subtitle: 'برج أو عمود أو منزل يُركّب عليه التوزيع',
      icon: Icons.location_on_outlined,
      color: AppColors.orange,
      open: (context) => showPointForm(context, networkId: networkId),
    ),
    _AddOption(
      label: 'إضافة منطقة',
      subtitle: 'منطقة رئيسية أو فرعية',
      icon: Icons.map_outlined,
      color: AppColors.purple,
      open: (context) => showAreaForm(context, networkId: networkId),
    ),
    _AddOption(
      label: 'إضافة مشتريات',
      subtitle: 'بضاعة واردة تدخل المخزون تلقائيًا',
      icon: Icons.shopping_cart_checkout,
      color: AppColors.green,
      open: (context) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PurchaseFormScreen(networkId: networkId),
        ),
      ),
    ),
  ];

  final grid = _AddGrid(options: options);
  if (Breakpoints.isCompact(context)) {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'ماذا تريد أن تضيف؟',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              grid,
            ],
          ),
        ),
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'ماذا تريد أن تضيف؟',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                grid,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddOption {
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final void Function(BuildContext) open;
  const _AddOption({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.open,
  });
}

class _AddGrid extends StatelessWidget {
  final List<_AddOption> options;
  const _AddGrid({required this.options});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900 ? 3 : 2;
    final aspect = width >= 900 ? 1.6 : 1.15;
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: columns,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: aspect,
      children: [
        for (final option in options)
          AppCard(
            padding: const EdgeInsets.all(12),
            onTap: () {
              Navigator.of(context).pop();
              option.open(context);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: option.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(option.icon, color: option.color),
                ),
                const SizedBox(height: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      option.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
