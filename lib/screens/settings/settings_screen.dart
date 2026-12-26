import 'package:material_ui/material_ui.dart';

import '../../core/audit.dart';
import '../../core/db.dart';
import '../../services/app_lock_service.dart';
import '../../services/notification_service.dart';
import '../../services/settings_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';
import 'audit_screen.dart';
import 'backup_screen.dart';
import 'security_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _followUpDays = 7;
  bool _notifications = true;
  bool _lockEnabled = false;

  @override
  void initState() {
    super.initState();
    _load();
    AppLockService.changes.addListener(_load);
    SettingsService.instance.changes.addListener(_load);
  }

  @override
  void dispose() {
    AppLockService.changes.removeListener(_load);
    SettingsService.instance.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final days = await SettingsService.instance.followUpDays();
    final notifications = await SettingsService.instance.notificationsEnabled();
    final lock = await AppLockService.instance.isEnabled();
    if (mounted) {
      setState(() {
        _followUpDays = days;
        _notifications = notifications;
        _lockEnabled = lock;
      });
    }
  }

  Future<void> _wipe() async {
    final controller = TextEditingController();
    final ok = await showFormSheet<bool>(
      context,
      (context) => FormSheet(
        title: 'حذف جميع البيانات',
        saveLabel: 'حذف كل شيء',
        saveColor: AppColors.red,
        onSave: () => Navigator.pop(context, controller.text.trim() == 'حذف'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'سيتم حذف كل الشبكات والعملاء والأجهزة والنقاط والمشتريات وحركات المخزون نهائيًا. '
              'أنشئ نسخة احتياطية أولًا إن أردت الرجوع لاحقًا.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(hintText: 'اكتب: حذف'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (ok != true || !mounted) return;
    await runAction(context, () async {
      await MakariDb.instance.clearAllData();
      await SettingsService.instance.setActiveNetwork(null);
      await AppLockService.instance.disable();
      AppEvents.notify();
    }, success: 'تم حذف البيانات. يمكنك البدء بشبكة جديدة.');
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: Centered(
        maxWidth: 800,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _header('الأمان والبيانات'),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('النسخ الاحتياطي والاستعادة'),
              subtitle: const Text('نسخة مشفرة بالكامل بكلمة مرور'),
              trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
            ),
            ListTile(
              leading: Icon(_lockEnabled ? Icons.lock : Icons.lock_open),
              title: const Text('قفل التطبيق'),
              subtitle: Text(_lockEnabled ? 'مفعّل برمز سري' : 'غير مفعّل'),
              trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SecurityScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('سجل النشاط'),
              trailing: const Icon(Icons.arrow_back_ios_new, size: 14),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const AuditScreen())),
            ),
            const Divider(),
            _header('التنبيهات'),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: const Text('إشعارات على الهاتف'),
              subtitle: const Text(
                'تنبيه عند وجود مخزون منخفض أو جهاز يحتاج متابعة',
              ),
              value: _notifications,
              onChanged: (v) async {
                await SettingsService.instance.setNotificationsEnabled(v);
                if (v) await NotificationService.instance.requestPermission();
              },
            ),
            ListTile(
              leading: const Icon(Icons.build_outlined),
              title: const Text('تنبيه الجهاز المتوقف بعد'),
              subtitle: Text('$_followUpDays يوم'),
              trailing: DropdownButton<int>(
                value: _followUpDays,
                underline: const SizedBox(),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('يوم')),
                  DropdownMenuItem(value: 3, child: Text('3 أيام')),
                  DropdownMenuItem(value: 7, child: Text('7 أيام')),
                  DropdownMenuItem(value: 14, child: Text('14 يومًا')),
                  DropdownMenuItem(value: 30, child: Text('30 يومًا')),
                ],
                onChanged: (v) async {
                  if (v != null) {
                    await SettingsService.instance.setFollowUpDays(v);
                  }
                },
              ),
            ),
            const Divider(),
            _header('منطقة الخطر'),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: AppColors.red),
              title: const Text(
                'حذف جميع البيانات',
                style: TextStyle(color: AppColors.red),
              ),
              onTap: _wipe,
            ),
            const Divider(),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('مكاري سوفت لإدارة الشبكات'),
              subtitle: Text(
                'الإصدار 2.0.0 — يعمل دون إنترنت، وبياناتك على جهازك فقط',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.cyan,
        fontWeight: FontWeight.bold,
        fontSize: 13,
      ),
    ),
  );
}
