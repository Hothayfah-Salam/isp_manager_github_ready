import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_lock_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});
  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final _service = AppLockService.instance;
  bool _loading = true;
  bool _enabled = false;
  bool _bio = false;
  bool _bioAvailable = false;
  int _timeout = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await _service.isEnabled();
    final bio = await _service.biometricEnabled();
    final available = await _service.biometricAvailable();
    final timeout = await _service.timeoutMinutes();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _bio = bio;
      _bioAvailable = available;
      _timeout = timeout;
      _loading = false;
    });
  }

  Future<String?> _askPin(String title, {bool confirm = false}) async {
    final pin = TextEditingController();
    final repeat = TextEditingController();
    String? error;
    final result = await showDialog<String>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: Text(title),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: pin,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          maxLength: 12,
                          decoration: fieldDecoration('الرمز (4 إلى 12 رقمًا)')),
                      if (confirm)
                        TextField(
                            controller: repeat,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            maxLength: 12,
                            decoration: fieldDecoration('أعد إدخال الرمز')),
                      if (error != null)
                        Text(error!,
                            style: const TextStyle(color: AppColors.red)),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () {
                            if (!AppLockService.isValidPin(pin.text)) {
                              refresh(() => error = 'أدخل 4 إلى 12 رقمًا.');
                            } else if (confirm && pin.text != repeat.text) {
                              refresh(() => error = 'الرمزان غير متطابقين.');
                            } else {
                              Navigator.pop(c, pin.text);
                            }
                          },
                          child: const Text('موافق'))
                    ])));
    pin.dispose();
    repeat.dispose();
    return result;
  }

  Future<bool> _verifyCurrent() async {
    final pin = await _askPin('أدخل الرمز الحالي');
    if (pin == null) return false;
    final outcome = await _service.verify(pin);
    if (outcome.result == UnlockResult.ok) return true;
    if (mounted) {
      showSnack(
          context,
          outcome.result == UnlockResult.lockedOut
              ? 'محاولات كثيرة، انتظر ${outcome.wait.inSeconds} ثانية.'
              : 'الرمز غير صحيح.',
          error: true);
    }
    return false;
  }

  Future<void> _enable() async {
    final pin = await _askPin('اختر رمز القفل', confirm: true);
    if (pin == null) return;
    await _service.setPin(pin);
    await _load();
    if (mounted) showSnack(context, 'تم تفعيل قفل التطبيق.');
  }

  Future<void> _change() async {
    if (!await _verifyCurrent()) return;
    final pin = await _askPin('الرمز الجديد', confirm: true);
    if (pin == null) return;
    await _service.setPin(pin);
    if (mounted) showSnack(context, 'تم تغيير الرمز.');
  }

  Future<void> _disable() async {
    if (!await _verifyCurrent()) return;
    await _service.disable();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأمان وقفل التطبيق')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('قفل التطبيق برمز'),
                        subtitle: const Text(
                            'يمنع فتح بيانات العملاء وكلمات مرور الأجهزة من دون الرمز.'),
                        value: _enabled,
                        onChanged: (v) => v ? _enable() : _disable()),
                    if (_enabled) ...[
                      const Divider(),
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.password),
                          title: const Text('تغيير الرمز'),
                          onTap: _change),
                      if (_bioAvailable)
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('فتح بالبصمة / الوجه'),
                            value: _bio,
                            onChanged: (v) async {
                              if (v && !await _service.authenticateBiometric()) {
                                return;
                              }
                              await _service.setBiometricEnabled(v);
                              await _load();
                            }),
                      DropdownButtonFormField<int>(
                          initialValue: _timeout,
                          decoration: fieldDecoration('القفل التلقائي'),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('فور مغادرة التطبيق')),
                            DropdownMenuItem(value: 1, child: Text('بعد دقيقة')),
                            DropdownMenuItem(value: 5, child: Text('بعد 5 دقائق')),
                            DropdownMenuItem(value: 15, child: Text('بعد 15 دقيقة')),
                          ],
                          onChanged: (v) async {
                            if (v == null) return;
                            await _service.setTimeoutMinutes(v);
                            await _load();
                          }),
                    ],
                  ])),
              const SizedBox(height: 12),
              const AppCard(
                  child: Text(
                      'ملاحظة: إن نسيت الرمز فلا توجد وسيلة لاسترجاعه داخل التطبيق، '
                      'فاحتفظ بنسخة احتياطية مشفرة بكلمة مرور تحفظها جيدًا.',
                      style: TextStyle(color: AppColors.muted))),
            ]),
    );
  }
}
