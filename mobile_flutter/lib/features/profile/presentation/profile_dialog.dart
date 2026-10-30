import 'package:flutter/material.dart';

import 'package:local_auth/local_auth.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../auth/presentation/login_screen.dart';

class ProfileDialog extends StatefulWidget {
  const ProfileDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ProfileDialog(),
    );
  }

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  late final TextEditingController _nameCtrl;
  bool _biometricEnabled = false;
  bool _saving = false;
  bool _linking = false;
  String? _selectedAvatarUrl;
  // Preset avatar colors/icons or URLs
  static const List<String> _avatarPresets = [
    'preset:shield',
    'preset:person',
    'preset:engineering',
    'preset:fire',
    'preset:security',
  ];

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    _nameCtrl = TextEditingController(text: state.userName);
    _selectedAvatarUrl = state.userPhotoUrl;
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final state = AppScope.read(context);
    final enabled = await state.storage.isBiometricEnabled();
    if (mounted) {
      setState(() => _biometricEnabled = enabled);
    }
  }
  Future<void> _onBiometricToggle(bool enable) async {
    final state = AppScope.read(context);
    if (!enable) {
      setState(() => _biometricEnabled = false);
      await state.storage.setBiometricEnabled(false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Login sidik jari dinonaktifkan.')),
        );
      }
      return;
    }

    final auth = LocalAuthentication();
    try {
      final canCheck = await auth.canCheckBiometrics || await auth.isDeviceSupported();
      if (!canCheck) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perangkat tidak mendukung autentikasi sidik jari.')),
        );
        return;
      }

      final ok = await auth.authenticate(
        localizedReason: 'Pindai sidik jari untuk mengaktifkan login biometrik',
        biometricOnly: true,
      );

      if (!mounted) return;
      if (ok) {
        setState(() => _biometricEnabled = true);
        await state.storage.setBiometricEnabled(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Login sidik jari berhasil diaktifkan!')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Verifikasi sidik jari dibatalkan.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memverifikasi sidik jari: $e')),
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final newName = _nameCtrl.text.trim();
    if (newName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama lengkap tidak boleh kosong')),
      );
      return;
    }

    setState(() => _saving = true);
    final state = AppScope.read(context);
    try {
      await state.updateProfile(
        displayName: newName,
        photoUrl: _selectedAvatarUrl,
      );
      await state.storage.setBiometricEnabled(_biometricEnabled);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil berhasil diperbarui')),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui profil: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  Future<void> _linkGoogle() async {
    setState(() => _linking = true);
    final state = AppScope.read(context);
    try {
      await state.linkAccountWithGoogle();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Akun berhasil ditautkan dengan Google!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menautkan akun Google: $e')),
      );
    } finally {
      if (mounted) setState(() => _linking = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari Akun?'),
        content: const Text('Anda akan dikembalikan ke layar login.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final state = AppScope.read(context);
    await state.logout();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _buildAvatarIcon(String? url, {double size = 24}) {
    if (url == null || url.isEmpty || url == 'preset:person') {
      return Icon(Icons.person, size: size, color: Colors.white);
    }
    if (url == 'preset:shield') {
      return Icon(Icons.shield, size: size, color: Colors.white);
    }
    if (url == 'preset:engineering') {
      return Icon(Icons.engineering, size: size, color: Colors.white);
    }
    if (url == 'preset:fire') {
      return Icon(Icons.local_fire_department, size: size, color: Colors.white);
    }
    if (url == 'preset:security') {
      return Icon(Icons.security, size: size, color: Colors.white);
    }
    if (url.startsWith('http')) {
      return ClipOval(
        child: Image.network(
          url,
          width: size * 1.5,
          height: size * 1.5,
          errorBuilder: (context, error, stackTrace) => Icon(Icons.person, size: size, color: Colors.white),
        ),
      );
    }
    return Icon(Icons.person, size: size, color: Colors.white);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final safety = context.safety;
    final isAdmin = state.isAdmin;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        top: 12,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Profil Pengguna',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Header: Avatar & Info
            Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: theme.colorScheme.primary,
                  child: _buildAvatarIcon(_selectedAvatarUrl, size: 36),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.userName.isEmpty ? 'Teknisi AeroGuard' : state.userName,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.userEmail.isEmpty ? 'Offline / Mode Demo' : state.userEmail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: (isAdmin ? safety.safe : safety.warning).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isAdmin ? safety.safe : safety.warning,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          isAdmin ? 'Peran: Administrator' : 'Peran: Viewer',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: isAdmin ? safety.safe : safety.warning,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Pilih Ikon / Foto Avatar',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: _avatarPresets.map((preset) {
                final isSelected = (_selectedAvatarUrl ?? 'preset:person') == preset;
                return InkWell(
                  onTap: () => setState(() => _selectedAvatarUrl = preset),
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? theme.colorScheme.primary : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: _buildAvatarIcon(preset, size: 22),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nama Lengkap',
                hintText: 'Masukkan nama tampilan',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                title: Text(
                  'Aktifkan Login Sidik Jari (Fingerprint)',
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Buka aplikasi secara cepat dengan biometrik tanpa mengetik ulang sandi.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                value: _biometricEnabled,
                onChanged: _onBiometricToggle,
                secondary: const Icon(Icons.fingerprint),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                leading: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Text(
                    'G',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                title: Text(
                  state.isGoogleLinked ? 'Akun Google Tertaut' : 'Tautkan Akun Google',
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  state.isGoogleLinked
                      ? 'Akun Anda sudah terhubung dengan Google Sign-In.'
                      : 'Tautkan agar bisa login instan dengan Google.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: state.isGoogleLinked
                    ? const Icon(Icons.check_circle, color: Color(0xFF15803D))
                    : OutlinedButton(
                        onPressed: _linking ? null : _linkGoogle,
                        child: _linking
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Tautkan'),
                      ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _saveProfile,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check, size: 18),
              label: const Text('Simpan Perubahan'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(color: theme.colorScheme.error.withValues(alpha: 0.5)),
              ),
              onPressed: _logout,
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('Keluar dari Akun (Logout)'),
            ),
          ],
        ),
      ),
    );
  }
}
