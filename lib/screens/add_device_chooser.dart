import 'package:flutter/material.dart';

import '../utils/app_theme.dart';
import 'client_form_screen.dart';
import 'device_form_screen.dart';

/// The two ways to add a device: network equipment, or a client's device.
/// Returns true when something was saved.
Future<bool> showAddDeviceChooser(BuildContext context, int networkId) async {
  final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
              child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                  child: _Option(
                      icon: Icons.router_outlined,
                      label: 'إضافة جهاز للشبكة',
                      onTap: () => Navigator.pop(c, 'network'))),
              const SizedBox(width: 12),
              Expanded(
                  child: _Option(
                      icon: Icons.person_add_alt_1,
                      label: 'إضافة جهاز عميل',
                      onTap: () => Navigator.pop(c, 'client'))),
            ]),
          )));
  if (choice == null || !context.mounted) return false;
  final screen = choice == 'network'
      ? DeviceFormScreen(networkId: networkId)
      : ClientFormScreen(networkId: networkId);
  final result =
      await Navigator.of(context).push<Object?>(MaterialPageRoute(builder: (_) => screen));
  return result != null && result != false;
}

class _Option extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Option({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
          padding: const EdgeInsets.symmetric(vertical: 24),
          decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.cyan.withValues(alpha: 0.5))),
          child: Column(children: [
            Icon(icon, size: 40, color: AppColors.cyan),
            const SizedBox(height: 10),
            Text(label, textAlign: TextAlign.center),
          ])));
}
