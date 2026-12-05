import 'package:flutter/material.dart';

import '../core/network/api_client.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import 'web_admin_api.dart';

/// Backup & restore database (admin). Backup otomatis dijalankan cron di
/// container backup-service; halaman ini menampilkan hasilnya, membuat backup
/// manual, dan me-restore dengan backup pengaman lebih dulu (di server).
class WebBackupView extends StatefulWidget {
  const WebBackupView({super.key, this.bottom});

  final PreferredSizeWidget? bottom;

  @override
  State<WebBackupView> createState() => _WebBackupViewState();
}

class _WebBackupViewState extends State<WebBackupView> {
  bool _loading = false;
  bool _working = false;
  String? _error;
  String _schedule = '';
  int _retentionDays = 7;
  List<Map<String, dynamic>> _backups = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<({String baseUrl, String token})> _auth() async {
    final state = AppScope.read(context);
    final session = await state.storage.loadSession();
    return (baseUrl: state.api.baseUrl, token: session?.token ?? '');
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final a = await _auth();
      final data = await fetchBackups(baseUrl: a.baseUrl, token: a.token);
      if (!mounted) return;
      setState(() {
        _schedule = '${data['schedule'] ?? ''}';
        _retentionDays = (data['retentionDays'] as num?)?.toInt() ?? 7;
        _backups = [
          for (final b in (data['backups'] as List? ?? const []))
            Map<String, dynamic>.from(b as Map),
        ];
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _run({String? restoreName}) async {
    setState(() => _working = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final a = await _auth();
      final res = await runBackupAction(
        baseUrl: a.baseUrl,
        token: a.token,
        restoreName: restoreName,
      );
      messenger.showSnackBar(SnackBar(
        content: Text(restoreName == null
            ? 'Backup dibuat: ${res['name']}'
            : 'Restore selesai. Kondisi sebelumnya disimpan sebagai ${res['safetyBackup']}'),
      ));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _working = false);
    }
    await _load();
  }

  Future<void> _confirmRestore(String name) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: ctx.safety.danger),
          title: const Text('Restore database?'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Seluruh database (akun pengguna, data sensor, insiden) diganti '
                  'dengan isi backup ini. Data yang masuk setelah backup dibuat akan '
                  'hilang dari database aktif.\n\n'
                  'Server otomatis membuat backup pengaman kondisi sekarang lebih '
                  'dulu, jadi langkah ini masih bisa dibatalkan dengan me-restore '
                  'file "prerestore" tersebut.',
                ),
                const SizedBox(height: 12),
                SelectableText(name, style: Theme.of(ctx).textTheme.labelLarge),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  onChanged: (_) => setLocal(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Ketik nama file di atas untuk konfirmasi',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ctx.safety.danger,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: ctrl.text.trim() == name ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Restore'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true) await _run(restoreName: name);
  }

  static String _size(num bytes) => bytes >= 1 << 20
      ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';

  static ({String label, IconData icon}) _kind(String? kind) => switch (kind) {
        'manual' => (label: 'Manual', icon: Icons.touch_app_outlined),
        'prerestore' => (label: 'Pengaman restore', icon: Icons.shield_outlined),
        _ => (label: 'Otomatis', icon: Icons.schedule),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = _loading || _working;

    return Scaffold(
      appBar: AeroGuardAppBar(
        title: 'Admin',
        bottom: widget.bottom,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: FilledButton.icon(
              onPressed: busy ? null : () => _run(),
              icon: const Icon(Icons.backup, size: 18),
              label: const Text('Backup Sekarang'),
            ),
          ),
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              if (_working) const LinearProgressIndicator(),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_repeat),
                  title: Text(_schedule.isEmpty ? 'Backup otomatis' : _schedule),
                  subtitle: Text(
                    'File disimpan $_retentionDays hari lalu dihapus otomatis. '
                    'Backup manual dan pengaman restore ikut aturan yang sama.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_error != null)
                Card(
                  color: context.safety.dangerContainer,
                  child: ListTile(
                    leading: Icon(Icons.error_outline, color: context.safety.danger),
                    title: Text(_error!),
                  ),
                ),
              if (_loading && _backups.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_backups.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('Belum ada file backup.')),
                )
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, b) in _backups.indexed) ...[
                        if (i > 0) const Divider(height: 1),
                        _BackupTile(
                          backup: b,
                          kind: _kind(b['kind'] as String?),
                          size: _size((b['size'] as num?) ?? 0),
                          onRestore: busy ? null : () => _confirmRestore('${b['name']}'),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'Waktu ditampilkan sesuai zona waktu perangkat ini.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupTile extends StatelessWidget {
  const _BackupTile({
    required this.backup,
    required this.kind,
    required this.size,
    required this.onRestore,
  });

  final Map<String, dynamic> backup;
  final ({String label, IconData icon}) kind;
  final String size;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse('${backup['created']}')?.toLocal();
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
        child: Icon(kind.icon, color: Theme.of(context).colorScheme.onSecondaryContainer),
      ),
      title: Text(created == null ? '${backup['name']}' : prettyDateTime(created)),
      subtitle: Text('${kind.label} · $size · ${backup['name']}'),
      trailing: OutlinedButton.icon(
        onPressed: onRestore,
        icon: const Icon(Icons.restore, size: 18),
        label: const Text('Restore'),
      ),
    );
  }
}
