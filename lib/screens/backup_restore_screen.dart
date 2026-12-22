import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../services/backup_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';
import 'wipe_data_dialog.dart';
import '../services/temp_files.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key});
  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  bool _working = false;

  Future<String?> _askPassword(
      {required bool confirm,
      String title = 'كلمة مرور النسخة الاحتياطية'}) async {
    final password = TextEditingController();
    final repeated = TextEditingController();
    final result = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(title),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: password,
                      obscureText: true,
                      decoration: fieldDecoration(
                          'كلمة المرور (8 أحرف على الأقل)',
                          icon: Icons.lock_outline)),
                  if (confirm) ...[
                    const SizedBox(height: 10),
                    TextField(
                        controller: repeated,
                        obscureText: true,
                        decoration: fieldDecoration('تأكيد كلمة المرور'))
                  ]
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () {
                        if (password.text.length < 8) {
                          showSnack(context, 'استخدم 8 أحرف على الأقل.',
                              error: true);
                          return;
                        }
                        if (confirm && password.text != repeated.text) {
                          showSnack(context, 'كلمتا المرور غير متطابقتين.',
                              error: true);
                          return;
                        }
                        Navigator.pop(c, password.text);
                      },
                      child: const Text('متابعة'))
                ]));
    password.dispose();
    repeated.dispose();
    return result;
  }

  Future<void> _createBackup() async {
    final password =
        await _askPassword(confirm: true, title: 'تأمين ملف النسخة');
    if (password == null) return;
    setState(() => _working = true);
    try {
      final bytes = await BackupService.instance.createBackup(password);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}makari_backup_$stamp.makari-backup');
      await file.writeAsBytes(bytes, flush: true);
      TempFiles.scheduleDelete(file);
    await SharePlus.instance.share(ShareParams(
          title: 'نسخة احتياطية مشفرة من مكاري سوفت',
          subject: 'احتفظ بالملف وكلمة المرور في مكان آمن.',
          files: [XFile(file.path, mimeType: 'application/octet-stream')]));
      if (mounted)
        showSnack(context,
            'اكتمل إنشاء النسخة. احفظ الملف وكلمة المرور منفصلين؛ لا يمكن استعادتها دون كلمة المرور.');
    } catch (e) {
      if (mounted) showSnack(context, 'تعذر إنشاء النسخة: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restoreBackup() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['makari-backup'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    late BackupPackage package;
    try {
      package = await BackupService.instance.validateBackup(bytes);
    } catch (e) {
      if (mounted) showSnack(context, 'لم تُستبدل البيانات: $e', error: true);
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تأكيد استعادة النسخة'),
        content: Text(
          'سيتم استبدال بيانات التطبيق الحالية بالنسخة '
          '${package.createdAt.isEmpty ? '' : 'المنشأة في ${package.createdAt}.'}\n\n'
          'سيحفظ التطبيق نسخة أمان محلية قبل الاستبدال. لا تتابع إلا إذا كنت متأكدًا من الملف وكلمة مروره.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('استبدال واستعادة')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final password =
        await _askPassword(confirm: false, title: 'أدخل كلمة مرور النسخة');
    if (password == null) return;
    setState(() => _working = true);
    try {
      final safetyPath =
          await BackupService.instance.restoreBackup(package, password);
      if (mounted)
        showSnack(context,
            'تمت الاستعادة. حُفظت نسخة أمان قبل الاستبدال في: $safetyPath');
    } catch (e) {
      if (mounted)
        showSnack(context,
            'فشلت الاستعادة ولم تُترك قاعدة البيانات مستبدلة جزئيًا: $e',
            error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي والاستعادة')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const AppCard(
            child: Text(
                'تُحفظ النسخة كملف مشفر يتضمن قاعدة البيانات ومفتاح فك تشفيرها ملفوفًا بكلمة مرور تختارها. يمكنك نقل الملف إلى جهاز آخر، لكن احتفظ بكلمة المرور؛ لا يستطيع التطبيق استعادتها عند فقدانها.')),
        const SizedBox(height: 14),
        AppCard(
            padding: EdgeInsets.zero,
            child: ListTile(
                onTap: _working ? null : _createBackup,
                contentPadding: const EdgeInsets.all(18),
                leading: const Icon(Icons.backup_outlined,
                    color: AppColors.cyan, size: 32),
                title: const Text('إنشاء نسخة احتياطية',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text(
                    'تصدير قاعدة البيانات مع حماية مفتاح التشفير بكلمة مرور'))),
        const SizedBox(height: 10),
        AppCard(
            padding: EdgeInsets.zero,
            child: ListTile(
                onTap: _working ? null : _restoreBackup,
                contentPadding: const EdgeInsets.all(18),
                leading: const Icon(Icons.restore,
                    color: AppColors.orange, size: 32),
                title: const Text('استعادة نسخة احتياطية',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text(
                    'يفحص الملف أولًا، وينشئ نسخة أمان قبل استبدال البيانات الحالية'))),
        const SizedBox(height: 10),
        AppCard(
            borderColor: AppColors.red.withValues(alpha: 0.6),
            padding: EdgeInsets.zero,
            child: ListTile(
                onTap: _working
                    ? null
                    : () async {
                        final deleted = await confirmWipeAllData(context);
                        if (deleted && mounted) {
                          Navigator.of(context).popUntil((r) => r.isFirst);
                        }
                      },
                contentPadding: const EdgeInsets.all(18),
                leading: const Icon(Icons.delete_forever,
                    color: AppColors.red, size: 32),
                title: const Text('حذف جميع البيانات',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text(
                    'يمسح كل الشبكات والسجلات نهائيًا بعد طلب تأكيد'))),
        if (_working)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())),
      ]));
}
