import 'package:flutter/material.dart';

import '../core/network/api_client.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import 'web_admin_api.dart';

/// Halaman Kelola User khusus role Admin (daftar, tambah, ubah role,
/// aktif/nonaktif, reset kata sandi, dan hapus user).
class WebAdminUsersView extends StatefulWidget {
  const WebAdminUsersView({super.key, this.bottom});

  /// TabBar tab Admin (Pengguna / Backup), ditaruh di bawah app bar.
  final PreferredSizeWidget? bottom;

  @override
  State<WebAdminUsersView> createState() => _WebAdminUsersViewState();
}

class _WebAdminUsersViewState extends State<WebAdminUsersView> {
  final _searchCtrl = TextEditingController();

  bool _loading = false;
  String? _error;
  String _roleFilter = 'all'; // all | admin | viewer
  List<Map<String, dynamic>> _users = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<String> _getToken() async {
    final session = await AppScope.read(context).storage.loadSession();
    return session?.token ?? '';
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    if (state.userRole != 'admin') return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await state.adminUsers();
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat daftar user: $e';
      });
    }
  }

  Future<void> _showCreateUserDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var role = 'viewer';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Tambah Pengguna Baru'),
          content: SizedBox(
            width: 380,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Lengkap',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (v) {
                      final val = (v ?? '').trim();
                      if (val.isEmpty || !val.contains('@')) return 'Email tidak valid';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Kata Sandi',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    validator: (v) => (v ?? '').length < 6 ? 'Minimal 6 karakter' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: role,
                    decoration: const InputDecoration(
                      labelText: 'Peran',
                      prefixIcon: Icon(Icons.admin_panel_settings_outlined),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'viewer', child: Text('Viewer (Hanya Pantau)')),
                      DropdownMenuItem(value: 'admin', child: Text('Admin (Kontrol Penuh)')),
                    ],
                    onChanged: (v) => setDialogState(() => role = v ?? 'viewer'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Buat Akun'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      nameCtrl.dispose();
      emailCtrl.dispose();
      passCtrl.dispose();
      return;
    }

    final name = nameCtrl.text;
    final email = emailCtrl.text;
    final password = passCtrl.text;
    nameCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();

    try {
      final token = await _getToken();
      if (!mounted) return;
      await createAdminUser(
        baseUrl: AppScope.read(context).api.baseUrl,
        token: token,
        email: email,
        password: password,
        name: name,
        role: role,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Akun $email ($role) berhasil dibuat.')),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _confirmToggleRole(Map<String, dynamic> user) async {
    final uid = '${user['uid'] ?? user['id'] ?? ''}';
    final email = '${user['email'] ?? ''}';
    final currentRole = '${user['role'] ?? 'viewer'}'.toLowerCase();
    final nextRole = currentRole == 'admin' ? 'viewer' : 'admin';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Peran Pengguna'),
        content: Text('Ubah peran akun "$email" dari $currentRole menjadi $nextRole?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await AppScope.read(context).setUserRole(uid, nextRole);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Peran $email diubah menjadi $nextRole.')),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleStatus(Map<String, dynamic> user) async {
    final uid = '${user['uid'] ?? user['id'] ?? ''}';
    final email = '${user['email'] ?? ''}';
    final currentlyDisabled = user['disabled'] == true || user['disabled'] == 1;
    final nextDisabled = !currentlyDisabled;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(nextDisabled ? 'Nonaktifkan Akun' : 'Aktifkan Akun'),
        content: Text(
          nextDisabled
              ? 'Akun "$email" tidak akan bisa login sampai diaktifkan kembali. Lanjutkan?'
              : 'Aktifkan kembali akun "$email"?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(nextDisabled ? 'Nonaktifkan' : 'Aktifkan'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      final token = await _getToken();
      if (!mounted) return;
      await setAdminUserStatus(
        baseUrl: AppScope.read(context).api.baseUrl,
        token: token,
        uid: uid,
        disabled: nextDisabled,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nextDisabled ? 'Akun $email dinonaktifkan.' : 'Akun $email diaktifkan.'),
        ),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _confirmDeleteUser(Map<String, dynamic> user) async {
    final uid = '${user['uid'] ?? user['id'] ?? ''}';
    final email = '${user['email'] ?? ''}';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Pengguna'),
        content: Text('Hapus permanen akun "$email"? Tindakan ini tidak bisa dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.safety.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      final token = await _getToken();
      if (!mounted) return;
      await deleteAdminUser(
        baseUrl: AppScope.read(context).api.baseUrl,
        token: token,
        uid: uid,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Akun $email berhasil dihapus.')),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showResetPasswordDialog(Map<String, dynamic> user) async {
    final uid = '${user['uid'] ?? user['id'] ?? ''}';
    final email = '${user['email'] ?? ''}';
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Kata Sandi'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Atur kata sandi baru untuk akun "$email":'),
              const SizedBox(height: 12),
              TextFormField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Kata Sandi Baru',
                  prefixIcon: Icon(Icons.lock_reset),
                ),
                validator: (v) {
                  if ((v ?? '').length < 6) return 'Minimal 6 karakter';
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      passCtrl.dispose();
      return;
    }

    final newPassword = passCtrl.text;
    passCtrl.dispose();

    try {
      final token = await _getToken();
      if (!mounted) return;
      if (token.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Token sesi tidak ditemukan. Silakan login ulang.')),
        );
        return;
      }
      await resetUserPassword(
        baseUrl: AppScope.read(context).api.baseUrl,
        token: token,
        uid: uid,
        newPassword: newPassword,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kata sandi $email berhasil direset.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  List<Map<String, dynamic>> get _filteredUsers {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _users.where((u) {
      final role = '${u['role'] ?? 'viewer'}'.toLowerCase();
      if (_roleFilter != 'all' && role != _roleFilter) return false;
      if (q.isEmpty) return true;
      final name = '${u['name'] ?? ''}'.toLowerCase();
      final email = '${u['email'] ?? ''}'.toLowerCase();
      return name.contains(q) || email.contains(q);
    }).toList();
  }

  String _formatDate(Object? raw) {
    if (raw == null) return '—';
    final dt = DateTime.tryParse('$raw')?.toLocal();
    if (dt == null) return '—';
    return prettyDateTime(dt);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final safety = context.safety;

    if (state.userRole != 'admin') {
      return Scaffold(
        appBar: const AeroGuardAppBar(title: 'Kelola User'),
        body: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 40, color: safety.danger),
                  const SizedBox(height: 12),
                  Text('Akses Khusus Admin', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  const Text('Akun Anda berstatus viewer dan tidak dapat mengelola pengguna.'),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final totalCount = _users.length;
    final adminCount = _users.where((u) => '${u['role']}'.toLowerCase() == 'admin').length;
    final viewerCount = totalCount - adminCount;
    final filtered = _filteredUsers;

    return Scaffold(
      appBar: AeroGuardAppBar(
        title: 'Admin',
        bottom: widget.bottom,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: FilledButton.icon(
              onPressed: _showCreateUserDialog,
              icon: const Icon(Icons.person_add_alt_1, size: 18),
              label: const Text('Tambah User'),
            ),
          ),
          IconButton(
            tooltip: 'Muat ulang daftar user',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: _StatBox(label: 'Total Akun', value: '$totalCount', icon: Icons.people_outline)),
                    const SizedBox(width: 12),
                    Expanded(child: _StatBox(label: 'Admin', value: '$adminCount', icon: Icons.admin_panel_settings_outlined)),
                    const SizedBox(width: 12),
                    Expanded(child: _StatBox(label: 'Viewer', value: '$viewerCount', icon: Icons.visibility_outlined)),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 300,
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              hintText: 'Cari nama atau email…',
                              prefixIcon: Icon(Icons.search),
                              isDense: true,
                            ),
                          ),
                        ),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'all', label: Text('Semua')),
                            ButtonSegment(value: 'admin', label: Text('Admin')),
                            ButtonSegment(value: 'viewer', label: Text('Viewer')),
                          ],
                          selected: {_roleFilter},
                          onSelectionChanged: (s) => setState(() => _roleFilter = s.first),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: safety.dangerContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, size: 18, color: safety.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: safety.danger)),
                        ),
                        TextButton(onPressed: _load, child: const Text('Coba lagi')),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _loading
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : filtered.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 32),
                                child: Center(
                                  child: Text(
                                    'Tidak ada pengguna yang cocok.',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              )
                            : SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  columnSpacing: 22,
                                  columns: const [
                                    DataColumn(label: Text('Nama')),
                                    DataColumn(label: Text('Email')),
                                    DataColumn(label: Text('Peran')),
                                    DataColumn(label: Text('Status')),
                                    DataColumn(label: Text('Login Terakhir')),
                                    DataColumn(label: Text('Aksi')),
                                  ],
                                  rows: [
                                    for (final u in filtered)
                                      _buildUserRow(context, u, state.userEmail),
                                  ],
                                ),
                              ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  DataRow _buildUserRow(BuildContext context, Map<String, dynamic> u, String selfEmail) {
    final theme = Theme.of(context);
    final safety = context.safety;
    final email = '${u['email'] ?? ''}';
    final name = '${u['name'] ?? ''}'.isEmpty ? email.split('@').first : '${u['name']}';
    final role = '${u['role'] ?? 'viewer'}'.toLowerCase();
    final disabled = u['disabled'] == true || u['disabled'] == 1;
    final isSelf = email.toLowerCase() == selfEmail.toLowerCase();
    final isAdmin = role == 'admin';

    return DataRow(
      cells: [
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              if (isSelf) ...[
                const SizedBox(width: 6),
                Chip(
                  label: const Text('Anda'),
                  visualDensity: VisualDensity.compact,
                  labelStyle: theme.textTheme.labelSmall,
                ),
              ],
            ],
          ),
        ),
        DataCell(Text(email)),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isAdmin
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              role.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: isAdmin ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: disabled ? safety.dangerContainer : safety.safeContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              disabled ? 'NONAKTIF' : 'AKTIF',
              style: theme.textTheme.labelSmall?.copyWith(
                color: disabled ? safety.danger : safety.safe,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        DataCell(Text(_formatDate(u['lastSignIn']))),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: isSelf ? null : () => _confirmToggleRole(u),
                icon: Icon(
                  isAdmin ? Icons.person_outline : Icons.admin_panel_settings_outlined,
                  size: 16,
                ),
                label: Text(isAdmin ? 'Jadikan Viewer' : 'Jadikan Admin'),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: () => _showResetPasswordDialog(u),
                icon: const Icon(Icons.lock_reset, size: 16),
                label: const Text('Reset Sandi'),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: disabled ? 'Aktifkan Akun' : 'Nonaktifkan Akun',
                onPressed: isSelf ? null : () => _toggleStatus(u),
                icon: Icon(
                  disabled ? Icons.check_circle_outline : Icons.block,
                  size: 18,
                  color: isSelf
                      ? null
                      : (disabled ? safety.safe : safety.warning),
                ),
              ),
              IconButton(
                tooltip: 'Hapus Akun',
                onPressed: isSelf ? null : () => _confirmDeleteUser(u),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: isSelf ? null : safety.danger,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(icon, size: 20, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
