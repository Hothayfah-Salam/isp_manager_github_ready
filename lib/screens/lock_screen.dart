import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_lock_service.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';

/// Wraps the whole app: locks after the chosen time in the background or
/// without touches, hides content in the app switcher, and shows [LockScreen].
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});
  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _ready = false;
  bool _enabled = false;
  bool _locked = false;
  bool _cover = false;
  int _timeoutMinutes = 1;
  DateTime? _backgroundAt;
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockService.changes.addListener(_reload);
    _reload(initial: true);
  }

  @override
  void dispose() {
    _idle?.cancel();
    AppLockService.changes.removeListener(_reload);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _reload({bool initial = false}) async {
    final enabled = await AppLockService.instance.isEnabled();
    final timeout = await AppLockService.instance.timeoutMinutes();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _timeoutMinutes = timeout;
      _ready = true;
      if (initial && enabled) _locked = true;
      if (!enabled) _locked = false;
    });
    _resetIdle();
  }

  void _lock() {
    if (!_enabled || _locked) return;
    DbHelper.clearCache();
    setState(() => _locked = true);
  }

  void _resetIdle() {
    _idle?.cancel();
    if (!_enabled || _locked) return;
    _idle = Timer(Duration(minutes: _timeoutMinutes < 1 ? 1 : _timeoutMinutes), _lock);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_enabled) return;
    switch (state) {
      case AppLifecycleState.inactive:
        setState(() => _cover = true);
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _backgroundAt ??= DateTime.now();
        setState(() => _cover = true);
        if (_timeoutMinutes == 0) _lock();
      case AppLifecycleState.resumed:
        final since = _backgroundAt;
        _backgroundAt = null;
        if (since != null &&
            DateTime.now().difference(since).inMinutes >= _timeoutMinutes) {
          _lock();
        }
        setState(() => _cover = false);
        _resetIdle();
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(color: AppColors.background);
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetIdle(),
      child: Stack(children: [
        Positioned.fill(
            child: ExcludeSemantics(
                excluding: _locked,
                child: IgnorePointer(ignoring: _locked, child: widget.child))),
        if (_locked)
          Positioned.fill(
              // TextField needs an Overlay, which sits below MaterialApp.builder.
              child: Overlay(initialEntries: [
            OverlayEntry(
                builder: (_) => LockScreen(onUnlocked: () {
                      setState(() => _locked = false);
                      _resetIdle();
                    }))
          ])),
        if (_cover && !_locked)
          const Positioned.fill(child: ColoredBox(color: AppColors.background)),
      ]),
    );
  }
}

class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const LockScreen({super.key, required this.onUnlocked});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pin = TextEditingController();
  String? _message;
  bool _busy = false;
  bool _bio = false;

  @override
  void initState() {
    super.initState();
    _initBiometric();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _initBiometric() async {
    final service = AppLockService.instance;
    final enabled =
        await service.biometricEnabled() && await service.biometricAvailable();
    if (!mounted) return;
    setState(() => _bio = enabled);
    if (enabled) _useBiometric();
  }

  Future<void> _useBiometric() async {
    if (await AppLockService.instance.authenticateBiometric()) {
      widget.onUnlocked();
    }
  }

  Future<void> _submit() async {
    if (_busy || _pin.text.isEmpty) return;
    setState(() => _busy = true);
    final outcome = await AppLockService.instance.verify(_pin.text);
    if (!mounted) return;
    _pin.clear();
    switch (outcome.result) {
      case UnlockResult.ok:
        widget.onUnlocked();
        return;
      case UnlockResult.wrong:
        _message = 'الرمز غير صحيح.';
      case UnlockResult.lockedOut:
        _message =
            'محاولات كثيرة. انتظر ${outcome.wait.inSeconds} ثانية ثم أعد المحاولة.';
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline, size: 56, color: AppColors.cyan),
              const SizedBox(height: 12),
              const Text('التطبيق مقفل',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 12,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: fieldDecoration('أدخل الرمز'),
                onSubmitted: (_) => _submit(),
              ),
              if (_message != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_message!,
                        style: const TextStyle(color: AppColors.red))),
              SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: const Text('فتح'))),
              if (_bio)
                TextButton.icon(
                    onPressed: _useBiometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('استخدام البصمة')),
            ]),
          ),
        ),
      ),
    );
  }
}
