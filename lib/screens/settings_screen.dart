import 'package:flutter/material.dart' hide RouterConfig;

import '../services/mikrotik_service.dart';
import '../services/settings_service.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _idleDays = TextEditingController();
  final _minKb = TextEditingController();
  bool _obscure = true;
  bool _loading = true;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _user, _pass, _idleDays, _minKb]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final s = await SettingsService.load();
    if (!mounted) return;
    setState(() {
      _host.text = s.router.host;
      _port.text = s.router.port.toString();
      _user.text = s.router.username;
      _pass.text = s.router.password;
      _idleDays.text = s.idleDays.toString();
      _minKb.text = s.minActivityKb.toString();
      _loading = false;
    });
  }

  RouterConfig _currentRouter() => RouterConfig(
        host: _host.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 8728,
        username: _user.text.trim(),
        password: _pass.text,
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await SettingsService.save(AppSettings(
      router: _currentRouter(),
      idleDays: int.parse(_idleDays.text.trim()),
      minActivityKb: int.parse(_minKb.text.trim()),
    ));
    if (!mounted) return;
    showSnack(context, 'تم حفظ الإعدادات');
    Navigator.of(context).pop(true);
  }

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _testing = true);
    try {
      final identity = await MikrotikService(_currentRouter()).testConnection();
      if (!mounted) return;
      showSnack(context, 'تم الاتصال بنجاح بالراوتر: $identity');
    } on MikrotikException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message, error: true);
    } catch (e) {
      if (!mounted) return;
      showSnack(context, 'حدث خطأ غير متوقع: $e', error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  String? _number(String? v, String label, {int min = 0, int? max}) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null) return 'أدخل رقماً صحيحاً في $label';
    if (n < min || (max != null && n > max)) {
      return '$label يجب أن يكون بين $min و ${max ?? '∞'}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات الميكروتك')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Centered(
                maxWidth: 700,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SectionTitle(
                          'بيانات الاتصال بالراوتر (RouterOS API)'),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.blue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.blue.withValues(alpha: 0.4)),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.vpn_lock, color: AppColors.cyan),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'للاتصال من خارج الموقع، شغّل نفق WireGuard أولاً، ثم أدخل عنوان الراوتر الذي يمكن الوصول إليه عبر النفق. لا تفتح منفذ API 8728 على الإنترنت العام. زر المزامنة يحدّث البيانات عند تشغيل التطبيق فقط.',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _host,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDecoration(
                            'عنوان الراوتر داخل الشبكة أو WireGuard',
                            icon: Icons.router),
                        validator: (v) {
                          final host = (v ?? '').trim();
                          if (host.isEmpty) return 'أدخل عنوان الراوتر';
                          if (!isPrivateIpv4(host)) {
                            return 'استخدم عنوان IPv4 داخلياً أو عنوان الراوتر عبر WireGuard، لا عنواناً عاماً';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDecoration(
                            'منفذ API داخل النفق (عادةً 8728)',
                            icon: Icons.settings_ethernet),
                        validator: (v) =>
                            _number(v, 'المنفذ', min: 1, max: 65535),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _user,
                        textDirection: TextDirection.ltr,
                        decoration:
                            fieldDecoration('اسم المستخدم', icon: Icons.person),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'أدخل اسم المستخدم'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _pass,
                        obscureText: _obscure,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDecoration(
                          'كلمة المرور',
                          icon: Icons.lock,
                          suffix: IconButton(
                            icon: Icon(_obscure
                                ? Icons.visibility
                                : Icons.visibility_off),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'أدخل كلمة مرور لحساب API مخصص محدود الصلاحيات'
                            : null,
                      ),
                      const SizedBox(height: 24),
                      const _SectionTitle('معايير الخمول'),
                      TextFormField(
                        controller: _idleDays,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDecoration(
                          'عدد أيام الخمول قبل التنبيه',
                          icon: Icons.hourglass_bottom,
                        ),
                        validator: (v) =>
                            _number(v, 'عدد الأيام', min: 1, max: 365),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _minKb,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDecoration(
                          'أقل زيادة استهلاك تُعتبر نشاطاً (KB)',
                          icon: Icons.data_usage,
                          hint: '0 = أي زيادة',
                        ),
                        validator: (v) => _number(v, 'الحد الأدنى', min: 0),
                      ),
                      const SizedBox(height: 28),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _testing ? null : _test,
                              icon: _testing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.wifi_tethering),
                              label: const Text('اختبار الاتصال'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _save,
                              icon: const Icon(Icons.save),
                              label: const Text('حفظ'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: AppColors.cyan,
        ),
      ),
    );
  }
}
