import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/app_lock_service.dart';
import '../utils/app_utils.dart';

class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const LockScreen({super.key, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;
  bool _biometric = false;

  @override
  void initState() {
    super.initState();
    _loadBiometric();
  }

  Future<void> _loadBiometric() async {
    final lock = AppLockService.instance;
    final available = await lock.biometricAvailable();
    final enabled = await lock.biometricEnabled();
    if (!mounted) return;
    setState(() => _biometric = available && enabled);
    if (_biometric) _tryBiometric();
  }

  Future<void> _tryBiometric() async {
    final ok = await AppLockService.instance.authenticateBiometric();
    if (ok && mounted) widget.onUnlocked();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await AppLockService.instance.verify(_controller.text);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (outcome.result) {
      case UnlockResult.ok:
        _controller.clear();
        widget.onUnlocked();
      case UnlockResult.wrong:
        setState(() => _error = 'الرمز غير صحيح. المحاولات الخاطئة المتكررة تؤخر الفتح.');
        _controller.clear();
        _focus.requestFocus();
      case UnlockResult.lockedOut:
        setState(() =>
            _error = 'محاولات كثيرة خاطئة. انتظر ${outcome.wait.inSeconds} ثانية.');
        _controller.clear();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: AppColors.blue.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Icon(Icons.lan_outlined, size: 44, color: AppColors.cyan),
                ),
                const SizedBox(height: 18),
                const Text('مكاري سوفت لإدارة الشبكات',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                const Text('التطبيق مقفل', style: TextStyle(color: AppColors.muted)),
                const SizedBox(height: 24),
                TextField(
                  controller: _controller,
                  focusNode: _focus,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 12,
                  onSubmitted: (_) => _submit(),
                  decoration: fieldDecoration('الرمز السري', icon: Icons.lock_outline)
                      .copyWith(counterText: ''),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.red)),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: const Icon(Icons.lock_open),
                    label: const Text('فتح'),
                  ),
                ),
                if (_biometric) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _tryBiometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('استخدام البصمة'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps the application and shows [LockScreen] when a PIN is configured and
/// the app has been in the background longer than the configured timeout.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _locked = false;
  bool _initialised = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockService.changes.addListener(_refresh);
    _refresh();
  }

  Future<void> _refresh() async {
    final enabled = await AppLockService.instance.isEnabled();
    if (!mounted) return;
    setState(() {
      if (!_initialised) {
        _locked = enabled;
        _initialised = true;
      } else if (!enabled) {
        _locked = false;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt != null) {
        () async {
          if (!await AppLockService.instance.isEnabled()) return;
          final timeout = await AppLockService.instance.timeoutMinutes();
          if (DateTime.now().difference(pausedAt).inMinutes >= timeout) {
            if (mounted) setState(() => _locked = true);
          }
        }();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLockService.changes.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialised) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Stack(
      children: [
        Offstage(offstage: _locked, child: widget.child),
        if (_locked)
          LockScreen(onUnlocked: () => setState(() => _locked = false)),
      ],
    );
  }
}
