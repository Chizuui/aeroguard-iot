import 'package:flutter/material.dart';

import '../core/auth/auth_service.dart';
import '../core/config/app_config.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';

/// Halaman Login & Registrasi khusus Web Dashboard.
/// Memakai jalur autentikasi yang 100% sama dengan mobile (`AppState.login` / `AppState.register`)
/// tanpa memanggil `Navigator.pushReplacement` ke scaffold mobile.
class WebLoginView extends StatefulWidget {
  const WebLoginView({super.key});

  @override
  State<WebLoginView> createState() => _WebLoginViewState();
}

class _WebLoginViewState extends State<WebLoginView> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController(text: 'teknisi@aeroguard.id');
  final _passwordCtrl = TextEditingController();

  bool _isRegister = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  bool? _serverReachable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkServer());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkServer() async {
    final ok = await AppScope.read(context).checkServer();
    if (!mounted) return;
    setState(() => _serverReachable = ok);
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    final state = AppScope.read(context);
    try {
      if (_isRegister) {
        await state.register(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          name: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
        );
      } else {
        await state.login(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
      }
    } on AuthException catch (e) {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 880;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 980 : 460),
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _BrandOverviewPanel(
                            serverReachable: _serverReachable,
                            onRefreshServer: _checkServer,
                            darkMode: state.darkMode,
                            onToggleTheme: () => state.setDarkMode(!state.darkMode),
                          ),
                        ),
                        const SizedBox(width: 32),
                        Expanded(
                          flex: 5,
                          child: _buildFormCard(theme, state),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.shield, color: theme.colorScheme.primary, size: 28),
                                const SizedBox(width: 10),
                                Text(
                                  AppConfig.appName,
                                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            IconButton(
                              tooltip: state.darkMode ? 'Mode Terang' : 'Mode Gelap',
                              onPressed: () => state.setDarkMode(!state.darkMode),
                              icon: Icon(
                                state.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildFormCard(theme, state),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormCard(ThemeData theme, dynamic state) {
    final safety = context.safety;
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Masuk'), icon: Icon(Icons.login, size: 18)),
                  ButtonSegment(value: true, label: Text('Daftar'), icon: Icon(Icons.person_add_alt_1, size: 18)),
                ],
                selected: {_isRegister},
                onSelectionChanged: _busy
                    ? null
                    : (s) => setState(() {
                          _isRegister = s.first;
                          _error = null;
                        }),
              ),
              const SizedBox(height: 22),
              Text(
                _isRegister ? 'Buat Akun Baru' : 'Masuk ke Dashboard Web',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                _isRegister
                    ? 'Akun baru otomatis mendapat peran viewer sampai diubah oleh admin.'
                    : 'Gunakan akun AeroGuard yang sama dengan aplikasi mobile.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              if (_isRegister) ...[
                TextFormField(
                  controller: _nameCtrl,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _emailCtrl,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (v) {
                  final val = (v ?? '').trim();
                  if (val.isEmpty || !val.contains('@')) return 'Masukkan email yang valid';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _passwordCtrl,
                enabled: !_busy,
                obscureText: _obscure,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Kata Sandi',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) {
                  if ((v ?? '').length < 6) return 'Kata sandi minimal 6 karakter';
                  return null;
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: safety.dangerContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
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
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : Text(_isRegister ? 'Daftar & Masuk' : 'Masuk'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => AppScope.read(context).signInLocally(),
                icon: const Icon(Icons.science_outlined, size: 18),
                label: const Text('Masuk Mode Demo Lokal'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandOverviewPanel extends StatelessWidget {
  const _BrandOverviewPanel({
    required this.serverReachable,
    required this.onRefreshServer,
    required this.darkMode,
    required this.onToggleTheme,
  });

  final bool? serverReachable;
  final VoidCallback onRefreshServer;
  final bool darkMode;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    final statusColor = switch (serverReachable) {
      true => safety.safe,
      false => safety.danger,
      null => theme.colorScheme.onSurfaceVariant,
    };
    final statusLabel = switch (serverReachable) {
      true => 'Server API Online (${AppConfig.defaultRestUrl})',
      false => 'Server API Tidak Terjangkau',
      null => 'Memeriksa koneksi server…',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.shield, size: 32, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppConfig.appName,
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  AppConfig.roomLabel,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
            const Spacer(),
            IconButton.outlined(
              tooltip: darkMode ? 'Mode Terang' : 'Mode Gelap',
              onPressed: onToggleTheme,
              icon: Icon(darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          AppConfig.tagline,
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          'Pantau sensor asap MQ-2, sensor api Flame IR, suhu & kelembapan DHT22 secara real-time, kendalikan aktuator, dan kelola akses pengguna langsung dari browser.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: const [
            _FeatureChip(icon: Icons.air, label: 'MQ-2 Asap & LPG'),
            _FeatureChip(icon: Icons.local_fire_department, label: 'Flame Sensor IR'),
            _FeatureChip(icon: Icons.thermostat, label: 'DHT22 Suhu & RH'),
            _FeatureChip(icon: Icons.notifications_active_outlined, label: 'Alert SOS & Audio'),
          ],
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(Icons.circle, size: 10, color: statusColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  statusLabel,
                  style: theme.textTheme.labelMedium?.copyWith(color: statusColor),
                ),
              ),
              IconButton(
                tooltip: 'Cek ulang server',
                onPressed: onRefreshServer,
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}
