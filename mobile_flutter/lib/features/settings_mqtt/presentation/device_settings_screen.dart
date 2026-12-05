import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/telemetry.dart';
import '../../../core/network/mqtt_service.dart';
import '../../../core/services/local_storage.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/aeroguard_app_bar.dart';
import '../../../shared/widgets/status_widgets.dart';
import 'actuator_controls.dart';

class DeviceSettingsScreen extends StatefulWidget {
  const DeviceSettingsScreen({super.key});

  @override
  State<DeviceSettingsScreen> createState() => _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends State<DeviceSettingsScreen> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _clientCtrl;
  late final TextEditingController _restCtrl;

  bool _demoMode = true;
  bool _testing = false;
  bool _saving = false;
  bool _calibrating = false;
  String? _testResult;
  bool _testOk = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final settings = AppScope.read(context).settings;
    _hostCtrl = TextEditingController(text: settings.mqttHost);
    _portCtrl = TextEditingController(text: '${settings.mqttPort}');
    _clientCtrl = TextEditingController(text: settings.clientId);
    _restCtrl = TextEditingController(text: settings.restUrl);
    _demoMode = settings.demoMode;
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _clientCtrl.dispose();
    _restCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final port = int.tryParse(_portCtrl.text.trim());
    final restUrl = _restCtrl.text.trim();

    if (_hostCtrl.text.trim().isEmpty) {
      setState(() => _formError = 'Broker host tidak boleh kosong');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _formError = 'Port harus berupa angka 1–65535');
      return;
    }
    if (!restUrl.startsWith('http://') && !restUrl.startsWith('https://')) {
      setState(() => _formError = 'REST API URL harus diawali http:// atau https://');
      return;
    }

    setState(() {
      _saving = true;
      _formError = null;
    });

    try {
      await AppScope.read(context).saveSettings(
        ConnectionSettings(
          mqttHost: _hostCtrl.text.trim(),
          mqttPort: port,
          clientId: _clientCtrl.text.trim(),
          restUrl: restUrl,
          demoMode: _demoMode,
        ),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Konfigurasi berhasil disimpan!'),
          backgroundColor: Color(0xFF15803D),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Gagal menyimpan: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    final port = int.tryParse(_portCtrl.text.trim());
    if (_hostCtrl.text.trim().isEmpty || port == null) {
      setState(() {
        _testResult = 'Lengkapi host dan port terlebih dahulu.';
        _testOk = false;
      });
      return;
    }

    setState(() {
      _testing = true;
      _testResult = null;
    });

    final state = AppScope.read(context);
    await state.testConnection(
      host: _hostCtrl.text.trim(),
      port: port,
      clientId: _clientCtrl.text.trim(),
    );

    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = state.mqttState == BrokerState.connected;
      _testResult = _testOk
          ? 'Berhasil terhubung ke broker ${_hostCtrl.text.trim()}:$port'
          : 'Gagal terhubung. Periksa host, port, dan firewall broker.';
    });
  }

  Future<void> _calibrate() async {
    setState(() => _calibrating = true);
    final message = await AppScope.read(context).triggerCalibrate();
    if (!mounted) return;
    setState(() => _calibrating = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final safety = context.safety;
    final canAdmin = state.isAdmin;

    return Scaffold(
      appBar: const AeroGuardAppBar(showBack: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          if (canAdmin)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'MQTT Broker & REST API',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      StatusPill(
                        label: state.connectionLabel,
                        level: state.isLive
                            ? HazardLevel.safe
                            : (state.mqttState == BrokerState.failed
                                ? HazardLevel.danger
                                : HazardLevel.warning),
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _hostCtrl,
                    enabled: canAdmin && !_demoMode,
                    decoration: const InputDecoration(
                      labelText: 'Broker Host',
                      hintText: 'broker.emqx.io atau 192.168.1.50',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _portCtrl,
                          enabled: canAdmin && !_demoMode,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Port',
                            hintText: '1883 / 8083',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _clientCtrl,
                          enabled: canAdmin && !_demoMode,
                          decoration: const InputDecoration(
                            labelText: 'Client ID',
                            hintText: 'opsional',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _restCtrl,
                    enabled: canAdmin && !_demoMode,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'REST API URL',
                      hintText: 'http://10.0.2.2:3000',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Mode Demo', style: theme.textTheme.titleSmall),
                    subtitle: Text(
                      _demoMode
                          ? 'Data disimulasikan lokal — tidak ada perangkat nyata.'
                          : 'Aplikasi akan mencoba terhubung ke broker sungguhan.',
                      style: theme.textTheme.bodySmall,
                    ),
                    value: _demoMode,
                    onChanged: canAdmin ? (value) => setState(() => _demoMode = value) : null,
                  ),
                  if (_formError != null) ...[
                    Text(
                      _formError!,
                      style: theme.textTheme.bodySmall?.copyWith(color: safety.danger),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (_testResult != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _testOk ? safety.safeContainer : safety.dangerContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _testResult!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _testOk ? safety.safe : safety.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: (!canAdmin || _testing || _demoMode) ? null : _test,
                        child: _testing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Uji Koneksi'),
                      ),
                      IconButton.outlined(
                        tooltip: 'Reset ke Domain Cloud (chizuui.com)',
                        icon: const Icon(Icons.restore, size: 18),
                        onPressed: !canAdmin
                            ? null
                            : () {
                                setState(() {
                                  _hostCtrl.text = AppConfig.defaultMqttHost;
                                  _portCtrl.text = '${AppConfig.defaultMqttPort}';
                                  _restCtrl.text = AppConfig.defaultRestUrl;
                                  _clientCtrl.clear();
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Form direset ke konfigurasi Cloudflare.')),
                                );
                              },
                      ),
                      FilledButton(
                        onPressed: (!canAdmin || _saving) ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Simpan Konfigurasi'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (!canAdmin) _ViewerConnectionCard(state: state),
          const SizedBox(height: 14),
          _NodeCard(
            node: state.nodes[0],
            action: !canAdmin
                ? null
                : FilledButton.tonal(
                    onPressed: _calibrating ? null : _calibrate,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF2C94C),
                      foregroundColor: const Color(0xFF4A3B00),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: _calibrating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Kalibrasi Ulang Baseline Sensor'),
                  ),
          ),
          const SizedBox(height: 12),
          _NodeCard(
            node: state.nodes[1],
            action: Column(
              children: [
                FanControlTile(state: state),
                const Divider(height: 12),
                SirenControlTile(state: state),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            canAdmin
                ? 'Konfigurasi disimpan di perangkat. Kata sandi tidak pernah disimpan — sesi REST memakai token di memori.'
                : 'Akun Viewer hanya dapat memantau. Konfigurasi, kalibrasi, dan kendali aktuator hanya untuk Admin.',
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Ringkasan koneksi baca-saja untuk akun Viewer (tanpa form dan tombol).
class _ViewerConnectionCard extends StatelessWidget {
  const _ViewerConnectionCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = state.settings;
    Widget row(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.visibility_outlined, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Status Koneksi',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                StatusPill(
                  label: state.connectionLabel,
                  level: state.isLive
                      ? HazardLevel.safe
                      : (state.mqttState == BrokerState.failed ? HazardLevel.danger : HazardLevel.warning),
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            row(Icons.hub_outlined, 'Broker', '${s.mqttHost}:${s.mqttPort}'),
            row(Icons.cloud_outlined, 'REST API', Uri.tryParse(s.restUrl)?.host ?? s.restUrl),
            row(Icons.badge_outlined, 'Peran', 'Viewer (pantau saja)'),
          ],
        ),
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({required this.node, this.action});

  final DeviceNode node;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    node.name,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: node.online ? safety.safe : safety.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      node.signalLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: node.online ? safety.safe : safety.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Pin: ${node.pins}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
