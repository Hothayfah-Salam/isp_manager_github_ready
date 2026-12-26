import 'package:material_ui/material_ui.dart';

import '../../services/app_lock_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/common.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  bool _enabled = false;
  int _timeout = 1;
  bool _biometric = false;
  bool _biometricAvailable = false;

  @override
  void initState() {
    super.initState();
    _load();
    AppLockService.changes.addListener(_load);
  }

  @override
  void dispose() {
    AppLockService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final lock = AppLockService.instance;
    final enabled = await lock.isEnabled();
    final timeout = await lock.timeoutMinutes();
    final bio = await lock.biometricEnabled();
    final available = await lock.biometricAvailable();
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _timeout = timeout;
        _biometric = bio;
        _biometricAvailable = available;
      });
    }
  }

  Future<void> _setPin({required bool change}) async {
    if (change) {
      final current = await _ask('أدخل الرمز الحالي', obscure: true);
      if (current == null) return;
      final outcome = await AppLockService.instance.verify(current);
      if (outcome.result != UnlockResult.ok) {
        if (mounted) showSnack(context, 'الرمز الحالي غير صحيح', error: true);
        return;
      }
    }
    final pin = await _ask('أدخل الرمز الجديد (4–12 رقمًا)');
    if (pin == null) return;
    if (!AppLockService.isValidPin(pin)) {
      if (mounted) {
        showSnack(context, 'الرمز يجب أن يكون من 4 إلى 12 رقمًا', error: true);
      }
      return;
    }
    final confirm = await _ask('تأكيد الرمز');
    if (confirm == null) return;
    if (confirm != pin) {
      if (mounted) showSnack(context, 'الرموز غير متطابقة', error: true);
      return;
    }
    await AppLockService.instance.setPin(pin);
    if (mounted) showSnack(context, 'تم حفظ الرمز السري');
  }

  Future<void> _disable() async {
    final current = await _ask('أدخل الرمز الحالي لإيقاف القفل', obscure: true);
    if (current == null) return;
    final outcome = await AppLockService.instance.verify(current);
    if (outcome.result != UnlockResult.ok) {
      if (mounted) showSnack(context, 'الرمز غير صحيح', error: true);
      return;
    }
    await AppLockService.instance.disable();
    if (mounted) showSnack(context, 'تم إيقاف القفل');
  }

  Future<String?> _ask(String title, {bool obscure = false}) async {
    final controller = TextEditingController();
    final result = await showFormSheet<String>(
      context,
      (context) => FormSheet(
        title: title,
        saveLabel: 'تأكيد',
        onSave: () => Navigator.pop(context, controller.text),
        body: TextField(
          controller: controller,
          autofocus: true,
          obscureText: obscure,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          maxLength: 12,
          decoration: const InputDecoration(counterText: ''),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قفل التطبيق')),
      body: Centered(
        maxWidth: 700,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.pin_outlined),
              title: const Text('قفل التطبيق برمز سري'),
              subtitle: const Text('يُطلب الرمز عند فتح التطبيق بعد تركه'),
              value: _enabled,
              onChanged: (v) async {
                if (v) {
                  await _setPin(change: false);
                } else {
                  await _disable();
                }
              },
            ),
            if (_enabled) ...[
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('تغيير الرمز'),
                onTap: () => _setPin(change: true),
              ),
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('القفل بعد تركه لمدة'),
                trailing: DropdownButton<int>(
                  value: _timeout,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('فورًا')),
                    DropdownMenuItem(value: 1, child: Text('دقيقة')),
                    DropdownMenuItem(value: 5, child: Text('5 دقائق')),
                    DropdownMenuItem(value: 15, child: Text('15 دقيقة')),
                  ],
                  onChanged: (v) async {
                    if (v != null) {
                      await AppLockService.instance.setTimeoutMinutes(v);
                    }
                  },
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('فتح بالبصمة'),
                subtitle: Text(
                  _biometricAvailable
                      ? 'مؤمن ببصمة الجهاز'
                      : 'غير متاح على هذا الجهاز',
                ),
                value: _biometric && _biometricAvailable,
                onChanged: _biometricAvailable
                    ? (v) => AppLockService.instance.setBiometricEnabled(v)
                    : null,
              ),
            ],
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'الرمز يُحفظ كبصمة مشفرة فقط، ولا يمكن استعادة الرمز. '
                'بعد 5 محاولات خاطئة يتأخر الفتح تلقائيًا.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
