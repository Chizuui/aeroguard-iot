import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:local_auth/local_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../main_navigation_scaffold.dart';
import 'register_screen.dart';

/// Identitas dikelola backend AeroGuard sendiri (JWT):
///  - email + kata sandi (masuk / daftar)
///  - satu jalur untuk Android dan web, tanpa Firebase
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool? _serverReachable;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = AppScope.read(context);
      if (state.sessionNotice != null) {
        setState(() => _error = state.sessionNotice);
        state.sessionNotice = null;
      }
      _checkServer();
      _checkAutoBiometric();
    });
  }

  Future<void> _checkAutoBiometric() async {
    if (kIsWeb) return;
    final state = AppScope.read(context);
    // Sidik jari hanya membuka sesi tersimpan: tanpa token (sudah keluar / sesi
    // habis) tombolnya tidak boleh muncul.
    final enabled = await state.storage.isBiometricEnabled() &&
        await state.storage.loadSession() != null;
    if (!mounted) return;
    setState(() => _biometricEnabled = enabled);
    if (enabled) {
      await _biometricSignIn();
    }
  }

  Future<void> _biometricSignIn() async {
    if (kIsWeb) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = LocalAuthentication();
    try {
      final supported = await auth.isDeviceSupported() && await auth.canCheckBiometrics;
      if (!supported) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = 'Perangkat ini belum memiliki biometrik terdaftar.';
        });
        return;
      }
      final ok = await auth.authenticate(
        localizedReason: 'Pindai sidik jari untuk masuk ke AeroGuard',
        biometricOnly: true,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _busy = false;
          _error = 'Biometrik tidak cocok. Coba lagi atau gunakan kata sandi.';
        });
        return;
      }
      final state = AppScope.read(context);
      final restored = await state.restoreSession(bypassBiometric: true);
      if (!mounted) return;
      if (restored) {
        _goToDashboard(greeting: state.userName);
      } else {
        setState(() {
          _busy = false;
          _error = 'Tidak ada sesi tersimpan. Masuk dengan email terlebih dahulu.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Biometrik gagal: $e';
      });
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkServer() async {
    final state = AppScope.read(context);
    final ok = await state.checkServer();
    if (!mounted) return;
    setState(() => _serverReachable = ok);
  }

  Future<void> _run(Future<String> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = await action();
      if (!mounted) return;
      _goToDashboard(greeting: name);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Terjadi kesalahan: $e';
      });
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final state = AppScope.read(context);
    await _run(() => state.login(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        ));
  }

  /// Pemulihan kata sandi dilakukan admin (tidak ada email otomatis).
  Future<void> _forgotPassword() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lupa kata sandi'),
        content: const Text(
          'Hubungi admin AeroGuard untuk mengatur ulang kata sandi akun ini. '
          'Admin dapat mereset dari dashboard pada menu Kelola user.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  /// Biometrik hanya membuka sesi di perangkat ini — bukan login baru.
  void _goToDashboard({String greeting = 'Teknisi'}) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => MainNavigationScaffold(greeting: greeting)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BrandHeader(
                      serverReachable: _serverReachable,
                      onRetry: _checkServer,
                    ),
                    const SizedBox(height: 28),
                    _buildForm(theme, safety),
                    const SizedBox(height: 20),
                    const SizedBox(height: 28),
                    if (!kIsWeb && _biometricEnabled) ...[
                      Center(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _biometricSignIn,
                          icon: const Icon(Icons.fingerprint),
                          label: const Text('Masuk dengan Sidik Jari'),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Center(
                      child: Text(
                        'Akun AeroGuard • Broker MQTT • REST API',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildForm(ThemeData theme, SafetyColors safety) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Email Pengguna',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return 'Email wajib diisi';
                  final ok = RegExp(r'^[\w.+-]+@[\w-]+\.[\w.-]+$').hasMatch(v);
                  return ok ? null : 'Format email tidak valid';
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscure,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Kata Sandi',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: _obscure ? 'Tampilkan' : 'Sembunyikan',
                        icon: Icon(
                          _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          size: 20,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                      if (_passwordCtrl.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Hapus',
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          onPressed: () => setState(_passwordCtrl.clear),
                        ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
                validator: (value) {
                  // Aturan kekuatan sandi hanya berlaku saat daftar (RegisterScreen).
                  return (value ?? '').isEmpty ? 'Kata sandi wajib diisi' : null;
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _forgotPassword,
                  child: const Text('Lupa Kata Sandi?'),
                ),
              ),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: safety.dangerContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline, size: 18, color: safety.danger),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(color: safety.danger),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Masuk ke Sistem'),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const RegisterScreen()),
                        ),
                child: const Text('Daftar Akun Baru'),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.serverReachable, required this.onRetry});

  final bool? serverReachable;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    final (label, color, container) = switch (serverReachable) {
      true => ('Node Server Siaga', safety.safe, safety.safeContainer),
      false => ('Node Server tidak terjangkau', safety.warning, safety.warningContainer),
      null => ('Memeriksa node server…', theme.colorScheme.onSurfaceVariant,
          theme.colorScheme.surfaceContainerHighest),
    };

    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: safety.warningContainer,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Center(
            child: Icon(Icons.local_fire_department_outlined, size: 42, color: safety.warning),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              AppConfig.appName,
              style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 8),
            Text(
              AppConfig.appVersion,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          AppConfig.tagline,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: serverReachable == false ? onRetry : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: container, borderRadius: BorderRadius.circular(20)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (serverReachable == false) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.refresh, size: 12, color: color),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
