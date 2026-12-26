import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/audit.dart';
import '../../core/backup_codec.dart';
import '../../services/backup_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String _status = '';
  String? _lastSafety;

  Future<String?> _askPassword({
    required String title,
    String description = '',
    bool confirm = true,
  }) async {
    final p1 = TextEditingController();
    final p2 = TextEditingController();
    final result = await showFormSheet<String>(
      context,
      (context) => FormSheet(
        title: title,
        saveLabel: 'متابعة',
        onSave: () {
          if (p1.text.length < 8) {
            showSnack(context, 'كلمة المرور قصيرة', error: true);
            return;
          }
          if (confirm && p1.text != p2.text) {
            showSnack(context, 'كلمتا المرور غير متطابقتين', error: true);
            return;
          }
          Navigator.pop(context, p1.text);
        },
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (description.isNotEmpty) ...[
              Text(description, style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: p1,
              obscureText: true,
              autofocus: true,
              textInputAction: confirm
                  ? TextInputAction.next
                  : TextInputAction.done,
              decoration: fieldDecoration(
                'كلمة المرور (8 أحرف على الأقل)',
                icon: Icons.key,
              ),
            ),
            if (confirm) ...[
              const SizedBox(height: 12),
              TextField(
                controller: p2,
                obscureText: true,
                textInputAction: TextInputAction.done,
                decoration: fieldDecoration(
                  'تأكيد كلمة المرور',
                  icon: Icons.key_outlined,
                ),
                onSubmitted: (_) => Navigator.pop(context, p1.text),
              ),
              const SizedBox(height: 6),
              const Text(
                'احفظ كلمة المرور في مكان آمن؛ لا يمكن استعادة النسخة بدونها.',
                style: TextStyle(color: AppColors.orange, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
    p1.dispose();
    p2.dispose();
    return result;
  }

  Future<void> _create() async {
    final password = await _askPassword(title: 'إنشاء نسخة احتياطية');
    if (password == null || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'جارٍ التشفير…';
    });
    try {
      final bytes = await BackupService.instance.createBackup(password);
      if (!mounted) return;
      final name = BackupService.suggestedFileName();
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تم إنشاء النسخة'),
          content: Text(
            'حجم النسخة: ${formatBytes(bytes.length)}\nالنسخة مشفرة بالكامل.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إغلاق'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'share'),
              child: const Text('مشاركة'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('حفظ ملف'),
            ),
          ],
        ),
      );
      if (choice == 'share') {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$name');
        await file.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/octet-stream')],
            text: 'نسخة احتياطية مشفرة — مكاري سوفت',
          ),
        );
      } else if (choice == 'save') {
        final path = await FilePicker.saveFile(
          dialogTitle: 'حفظ النسخة الاحتياطية',
          fileName: name,
          bytes: bytes,
        );
        if (path != null && mounted) showSnack(context, 'تم حفظ النسخة: $path');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    }
  }

  Future<Uint8List?> _pickFile() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return null;
    return file.readAsBytes();
  }

  Future<void> _restore({required bool legacy}) async {
    final bytes = await _pickFile();
    if (bytes == null || !mounted) return;
    BackupInfo info;
    try {
      info = BackupCodec.inspect(bytes);
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (info.legacy != legacy) {
      if (mounted) {
        showSnack(
          context,
          legacy
              ? 'هذه نسخة الإصدار الجديد؛ استخدم «استعادة نسخة».'
              : 'هذه نسخة قديمة 1.x؛ استخدم «استيراد نسخة قديمة».',
          error: true,
        );
      }
      return;
    }
    final password = await _askPassword(
      title: legacy ? 'استيراد نسخة قديمة' : 'استعادة نسخة احتياطية',
      description:
          '${legacy ? 'نسخة الإصدار السابق' : 'نسخة 2.0.0'} — تاريخ الإنشاء: ${formatIsoDateTime(info.createdAt)}\n'
          '${legacy ? 'ستُستبدل كل البيانات الحالية بالبيانات المستوردة.' : 'ستُستبدل كل البيانات الحالية ببيانات النسخة.'}',
      confirm: false,
    );
    if (password == null || !mounted) return;
    final ok = await confirmDialog(
      context,
      title: 'تأكيد الاستبدال',
      message:
          'يُنصح بأخذ نسخة احتياطية من البيانات الحالية. سينشئ التطبيق نسخة أمان تلقائيًا قبل الاستبدال.',
      confirmText: 'استبدال البيانات',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'جارٍ التحقق والاستعادة…';
    });
    try {
      final result = legacy
          ? await BackupService.instance.importLegacy(bytes, password)
          : await BackupService.instance.restore(bytes, password);
      AppEvents.notify();
      if (!mounted) return;
      _lastSafety = result.safetyBackupPath;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            result.legacy ? 'تم استيراد النسخة القديمة' : 'تمت الاستعادة',
          ),
          content: Text(
            [
              if (result.report != null) result.report!.summary,
              if (result.report != null && result.report!.warnings.isNotEmpty)
                'تنبيهات: ${result.report!.warnings.length}',
              '',
              'نسخة الأمان: ${result.safetyBackupPath}',
            ].join('\n'),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: Centered(
        maxWidth: 800,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_status, style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 16),
            ],
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.enhanced_encryption_outlined,
                        color: AppColors.green,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'نسخة مشفرة بالكامل',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يُشفَّر ملف قاعدة البيانات كاملًا (الأسماء، الهواتف، كلمات الأجهزة، الصور) بكلمة مرور. '
                    'لا يمكن قراءة الملف أو تعديله دون كلمة المرور.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _create,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('إنشاء نسخة الآن'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'الاستعادة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'يفحص التطبيق الملف وسلامة قاعدة البيانات قبل أي تغيير، وينشئ نسخة أمان تلقائيًا.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => _restore(legacy: false),
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('استعادة نسخة'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _restore(legacy: true),
                        icon: const Icon(Icons.history),
                        label: const Text('استيراد نسخة قديمة (1.x)'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_lastSafety != null && _lastSafety!.isNotEmpty) ...[
              const SizedBox(height: 12),
              AppCard(
                borderColor: AppColors.orange.withValues(alpha: 0.5),
                child: SelectableText(
                  'آخر نسخة أمان: $_lastSafety',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
