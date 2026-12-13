import 'package:flutter/material.dart';

import '../models/device_model.dart';
import 'app_theme.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String formatDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

String formatDateTime(DateTime d) =>
    '${formatDate(d)}  ${_two(d.hour)}:${_two(d.minute)}';

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  final mb = bytes / (1024 * 1024);
  if (mb < 1) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}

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

Color statusColor(Device d, int idleDays) {
  final days = d.daysSinceActive;
  if (!d.isIdle(idleDays)) return AppColors.green;
  return days >= idleDays * 2 ? AppColors.red : AppColors.orange;
}

String statusText(Device d, int idleDays) =>
    d.isIdle(idleDays) ? 'خامل - يُنصح بسحب المودم' : 'نشط';

String lastActivityText(Device d) {
  final days = d.daysSinceActive;
  if (days == 0) return 'آخر استهلاك فعلي: اليوم';
  if (days == 1) return 'آخر استهلاك فعلي: منذ يوم';
  if (days == 2) return 'آخر استهلاك فعلي: منذ يومين';
  return 'آخر استهلاك فعلي: منذ $days يوم';
}

IconData deviceIcon(String type) {
  switch (type) {
    case 'راوتر':
      return Icons.router;
    case 'سويتش':
      return Icons.device_hub;
    case 'نقطة وصول':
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
