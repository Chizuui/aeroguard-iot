import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../main_navigation_scaffold.dart';

/// Identitas dikelola Firebase Auth:
///  - email + kata sandi (sign in / daftar)
///  - Google Sign-In (popup di web, Credential Manager di Android)
///  - biometrik untuk buka cepat sesi yang sudah ada di perangkat
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController(text: 'teknisi@aeroguard.id');
  final _passwordCtrl = TextEditingController();

  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool? _serverReachable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkServer();
      _checkAutoBiometric();
    });
  }

  Future<void> _checkAutoBiometric() async {
    final state = AppScope.read(context);
    final enabled = await state.storage.isBiometricEnabled();
    if (enabled && mounted) {
      await _biometricSignIn();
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

  Future<void> _register() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final state = AppScope.read(context);
    await _run(() => state.register(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        ));
  }

  Future<void> _googleSignIn() async {
    final state = AppScope.read(context);
    await _run(state.loginWithGoogle);
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Isi email dulu untuk mengirim tautan pemulihan.');
      return;
    }
    try {
      await AppScope.read(context).auth.sendPasswordReset(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tautan pemulihan dikirim ke $email')),
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  /// Biometrik hanya membuka sesi di perangkat ini — bukan login baru.
  Future<void> _biometricSignIn() async {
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
        localizedReason: 'Pindai sidik jari untuk akses darurat AeroGuard',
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
          _error = 'Tidak ada sesi tersimpan di perangkat ini. Masuk dengan email terlebih dahulu.';
        });
      }
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Biometrik tidak tersedia di perangkat ini.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Biometrik gagal: $e';
      });
    }
  }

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
                    _buildBiometric(theme),
                    const SizedBox(height: 28),
                    Center(
                      child: Text(
                        'Autentikasi Firebase • Broker MQTT • REST API',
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
                  hintText: 'nama@aeroguard.id',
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
                  prefixIcon: const Icon(Icons.search),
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
                  final v = value ?? '';
                  if (v.isEmpty) return 'Kata sandi wajib diisi';
                  if (v.length < 6) return 'Minimal 6 karakter';
                  return null;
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
                onPressed: _busy ? null : _register,
                child: const Text('Daftar Akun Baru'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('atau', style: theme.textTheme.labelSmall),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _googleSignIn,
                icon: Text(
                  'G',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                label: const Text('Lanjutkan dengan Google'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBiometric(ThemeData theme) {
    return Column(
      children: [
        Semantics(
          button: true,
          label: 'Masuk dengan biometrik',
          child: InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: _busy ? null : _biometricSignIn,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
              child: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : Icon(
                      Icons.fingerprint,
                      size: 30,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Sentuh sensor sidik jari untuk akses darurat',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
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
      true => ('Node Server & Firebase Siaga', safety.safe, safety.safeContainer),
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
            color: const Color(0xFFFDEDD3),
            borderRadius: BorderRadius.circular(26),
          ),
          child: const Center(
            child: Icon(Icons.local_fire_department_outlined, size: 42, color: Color(0xFFE8710A)),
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
