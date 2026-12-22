import 'package:flutter/material.dart';

import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

/// Asks for confirmation, then deletes every record. Returns true when the data
/// was deleted. The action cannot be undone, so the user must type a word.
Future<bool> confirmWipeAllData(BuildContext context, {String intro = ''}) async {
  final word = TextEditingController();
  final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
                title: const Row(children: [
                  Icon(Icons.warning_amber_rounded, color: AppColors.red),
                  SizedBox(width: 8),
                  Text('حذف جميع البيانات'),
                ]),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      '${intro.isEmpty ? '' : '$intro\n\n'}سيتم حذف كل الشبكات والأجهزة والعملاء والمناطق والنقاط والمشتريات والمخزون وسجل التغييرات. لا يمكن التراجع عن هذه العملية. إن أردت الاحتفاظ بنسخة فأنشئ نسخة احتياطية أولًا.'),
                  const SizedBox(height: 12),
                  TextField(
                      controller: word,
                      onChanged: (_) => refresh(() {}),
                      decoration: fieldDecoration('اكتب كلمة «حذف» للتأكيد')),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.red),
                      onPressed:
                          word.text.trim() == 'حذف' ? () => Navigator.pop(c, true) : null,
                      child: const Text('حذف نهائي')),
                ],
              )));
  word.dispose();
  if (confirmed != true) return false;
  try {
    await DbHelper.instance.wipeAllData();
    if (context.mounted) showSnack(context, 'تم حذف جميع البيانات.');
    return true;
  } catch (e) {
    if (context.mounted) {
      showSnack(context, 'تعذر الحذف: ${friendlyError(e)}', error: true);
    }
    return false;
  }
}
