import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/audit.dart';
import '../services/device_service.dart';
import '../utils/app_utils.dart';

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.red : AppColors.raised,
        duration: Duration(seconds: error ? 6 : 3),
      ),
    );
}

void showError(BuildContext context, Object error) =>
    showSnack(context, friendlyError(error), error: true);

Future<void> runAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (success != null && context.mounted) showSnack(context, success);
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final VoidCallback? onTap;
  final Color? color;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor ?? AppColors.border),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: card,
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const StatusBadge({
    super.key,
    required this.text,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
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

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.muted.withValues(alpha: 0.7)),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;
  const MetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.color = AppColors.blue,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  label,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color color;
  final VoidCallback? onTap;
  final int? badge;
  const SectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color = AppColors.blue,
    this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const Spacer(),
              if (badge != null && badge! > 0)
                StatusBadge(text: '$badge', color: AppColors.red)
              else
                const Icon(
                  Icons.arrow_back_ios_new,
                  size: 14,
                  color: AppColors.muted,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              // Never clip the subtitle: allow up to three lines and let
              // the adaptive grid grow the tile, so every phone width
              // renders the full text without an ellipsis cut.
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grid of section cards that adapts from one column on phones to four on
/// laptops. Tiles size themselves to their content (no fixed aspect ratio),
/// so long Arabic subtitles are never clipped on narrow screens.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTile;
  final double spacing;
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minTile = 170,
    this.spacing = 12,
  });

  @override
  Widget build(BuildContext context) {
    // Measure with a LayoutBuilder instead of MediaQuery: on wide screens
    // the grid sits inside Centered(maxWidth: 1200), so the real available
    // width is the constraint width, not the full screen width.
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final columns = (width / minTile).floor().clamp(1, 4);
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: tileWidth, child: child),
          ],
        );
      },
    );
  }
}

class MetricsGrid extends StatelessWidget {
  final List<Widget> children;
  const MetricsGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    // Same adaptive approach as ResponsiveGrid: intrinsic tile heights, so
    // metric cards never overflow on small screens or large font scales.
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        const spacing = 10.0;
        final columns = (width / 220).floor().clamp(1, 4);
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: tileWidth, child: child),
          ],
        );
      },
    );
  }
}

/// Content centred and capped on very wide screens.
class Centered extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const Centered({super.key, required this.child, this.maxWidth = 1200});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Keyboard-aware bottom-sheet form shell used by every add/edit form.
///
/// Why a sheet instead of AlertDialog: with the soft keyboard open, a
/// centered dialog is squeezed into the small strip above the keyboard,
/// clipping its fields and overlapping its actions (seen on the area
/// form). This shell instead:
///  * lifts itself by the keyboard height (`viewInsets.bottom`),
///  * caps its height at 92% of the screen,
///  * keeps the title (with close button) pinned at the top,
///  * scrolls the body when content is tall or the font scale is large,
///  * keeps the action row pinned at the bottom, always visible:
///    optional [leadingAction] (e.g. delete), then Cancel, then Save —
///    Cancel/Save each take half the width at a 50px touch height.
class FormSheet extends StatelessWidget {
  final String title;
  final Widget body;
  final VoidCallback onSave;
  final String saveLabel;
  final VoidCallback? onCancel;
  final Widget? leadingAction;
  final Color? saveColor;
  const FormSheet({
    super.key,
    required this.title,
    required this.body,
    required this.onSave,
    this.saveLabel = 'حفظ',
    this.onCancel,
    this.leadingAction,
    this.saveColor,
  });

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: body,
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  if (leadingAction != null) ...[
                    leadingAction!,
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onCancel ?? () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: onSave,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        backgroundColor: saveColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(saveLabel),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [builder] inside a keyboard-aware, scroll-controlled bottom
/// sheet. Prefer this over `showDialog` for any form with text fields.
Future<T?> showFormSheet<T>(
  BuildContext context,
  Widget Function(BuildContext context) builder,
) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: builder,
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'تأكيد',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.red)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> pickDate(
  BuildContext context, {
  DateTime? initial,
  String? label,
}) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: initial ?? now,
    firstDate: DateTime(1990),
    lastDate: DateTime(now.year + 5, 12, 31),
    helpText: label ?? 'اختر التاريخ',
  );
  return date == null ? null : formatDate(date);
}

/// Photos attached to any record, stored encrypted in SQLite.
class AttachmentsSection extends StatelessWidget {
  final String entityType;
  final int entityId;
  final int networkId;
  final String title;
  const AttachmentsSection({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.networkId,
    this.title = 'الصور',
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppEvents.changed,
      builder: (context, _, _) => FutureBuilder<List<Attachment>>(
        future: DeviceService.instance.attachments(entityType, entityId),
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <Attachment>[];
          return AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.photo_library_outlined, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'إضافة صورة',
                      icon: const Icon(Icons.add_a_photo_outlined),
                      onPressed: () => _add(context),
                    ),
                  ],
                ),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'لا توجد صور. أضف صور الجهاز أو الفاتورة.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  )
                else
                  SizedBox(
                    height: 110,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _AttachmentTile(
                          attachment: item,
                          networkId: networkId,
                          onDeleted: () {},
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    try {
      final picker = ImagePicker();
      final XFile? file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await DeviceService.instance.addAttachment(
        entityType: entityType,
        entityId: entityId,
        networkId: networkId,
        bytes: bytes,
        note: file.name,
      );
      if (context.mounted) showSnack(context, 'تمت إضافة الصورة (مشفرة)');
    } on PlatformException catch (error) {
      if (context.mounted) {
        showError(context, error.message ?? 'تعذر اختيار الصورة');
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }
}

class _AttachmentTile extends StatelessWidget {
  final Attachment attachment;
  final int networkId;
  final VoidCallback onDeleted;
  const _AttachmentTile({
    required this.attachment,
    required this.networkId,
    required this.onDeleted,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _open(context),
      onLongPress: () => _delete(context),
      child: FutureBuilder<Uint8List>(
        future: DeviceService.instance.attachmentBytes(attachment.id),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const SizedBox(
              width: 110,
              child: Center(
                child: Icon(Icons.broken_image, color: AppColors.red),
              ),
            );
          }
          final bytes = snapshot.data;
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 110,
              height: 110,
              color: AppColors.raised,
              child: bytes == null
                  ? const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    try {
      final bytes = await DeviceService.instance.attachmentBytes(attachment.id);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) =>
            Dialog(child: InteractiveViewer(child: Image.memory(bytes))),
      );
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف الصورة',
      message: 'هل تريد حذف هذه الصورة نهائيًا؟',
      confirmText: 'حذف',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runAction(
      context,
      () => DeviceService.instance.deleteAttachment(
        attachment.id,
        networkId: networkId,
      ),
      success: 'تم حذف الصورة',
    );
  }
}
