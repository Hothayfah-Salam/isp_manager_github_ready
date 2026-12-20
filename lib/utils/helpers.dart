import 'package:flutter/material.dart';

import '../models/device_model.dart';
import 'app_theme.dart';
export 'validators.dart' show friendlyError;

String _two(int number) => number.toString().padLeft(2, '0');

String formatDate(DateTime date) =>
    '${date.year}-${_two(date.month)}-${_two(date.day)}';

String formatDateTime(DateTime date) =>
    '${formatDate(date)}  ${_two(date.hour)}:${_two(date.minute)}';

String statusText(DeviceStatus status) {
  switch (status) {
    case DeviceStatus.active:
      return 'نشط / شغال';
    case DeviceStatus.maintenance:
      return 'تحت الصيانة';
    case DeviceStatus.monitoring:
      return 'تحت المراقبة';
    case DeviceStatus.stopped:
      return 'واقف / متوقف';
    case DeviceStatus.followUp:
      return 'محتاج متابعة وسحب';
    case DeviceStatus.damaged:
      return 'تالف';
  }
}

String statusDescription(DeviceStatus status) {
  switch (status) {
    case DeviceStatus.active:
      return 'يعمل حسب آخر متابعة ميدانية.';
    case DeviceStatus.maintenance:
      return 'الجهاز تحت الصيانة ولا يُعد متاحًا حاليًا.';
    case DeviceStatus.monitoring:
      return 'توقف أو حالته غير مؤكدة ويحتاج متابعة.';
    case DeviceStatus.stopped:
      return 'متوقف حسب الفحص اليدوي.';
    case DeviceStatus.followUp:
      return 'يحتاج التواصل مع العميل أو سحب الجهاز.';
    case DeviceStatus.damaged:
      return 'الجهاز تالف ويحتاج إصلاحاً أو استبدالاً.';
  }
}

Color statusColor(DeviceStatus status) {
  switch (status) {
    case DeviceStatus.active:
      return AppColors.green;
    case DeviceStatus.maintenance:
      return AppColors.orange;
    case DeviceStatus.monitoring:
      return AppColors.cyan;
    case DeviceStatus.stopped:
      return AppColors.orange;
    case DeviceStatus.followUp:
      return AppColors.red;
    case DeviceStatus.damaged:
      return const Color(0xFFA78BFA);
  }
}

Color statusColorForDevice(Device device) => statusColor(device.status);

void showSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.red : AppColors.border,
      duration: Duration(seconds: error ? 6 : 3),
    ));
}

IconData deviceIcon(String type) {
  switch (type.toLowerCase()) {
    case 'راوتر':
    case 'router':
      return Icons.router;
    case 'سويتش':
    case 'switch':
      return Icons.device_hub;
    case 'نقطة وصول':
    case 'access point':
      return Icons.wifi;
    case 'نانو/لاقط':
      return Icons.settings_input_antenna;
    default:
      return Icons.devices_other;
  }
}

/// Centers content and caps its width so wide laptop screens stay tidy.
class Centered extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const Centered({super.key, required this.child, this.maxWidth = 1000});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor ?? AppColors.border),
      ),
      child: child,
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String text;
  final Color color;
  const StatusBadge({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
