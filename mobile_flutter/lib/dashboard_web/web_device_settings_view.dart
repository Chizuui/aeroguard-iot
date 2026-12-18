import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/models/telemetry.dart';
import '../core/network/mqtt_service.dart';
import '../core/services/local_storage.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import '../shared/widgets/status_widgets.dart';

/// Halaman Perangkat & Koneksi MQTT khusus Web Dashboard dengan RBAC admin/viewer
/// dan status Online/Offline Node 1 & Node 2 yang real-time.
class WebDeviceSettingsView extends StatefulWidget {
  const WebDeviceSettingsView({super.key});

  @override
  State<WebDeviceSettingsView> createState() => _WebDeviceSettingsViewState();
}

class _WebDeviceSettingsViewState extends State<WebDeviceSettingsView> {
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController();
  final _clientCtrl = TextEditingController();
  final _restCtrl = TextEditingController();

  bool _demoMode = false;
  bool _loaded = false;
  bool _calibrating = false;
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      final s = AppScope.of(context).settings;
      _hostCtrl.text = s.mqttHost;
      _portCtrl.text = '${s.mqttPort}';
      _clientCtrl.text = s.clientId;
      _restCtrl.text = s.restUrl;
      _demoMode = s.demoMode;
      _loaded = true;
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _clientCtrl.dispose();
    _restCtrl.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final port = int.tryParse(_portCtrl.text.trim()) ?? AppConfig.defaultMqttPort;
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
          ? 'Berhasil terhubung ke ${_hostCtrl.text.trim()}:$port'
          : 'Gagal terhubung. Periksa host, port, atau koneksi tunnel.';
    });
  }

  Future<void> _saveSettings() async {
    final port = int.tryParse(_portCtrl.text.trim());
    if (port == null || port <= 0 || port > 65535) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Port MQTT tidak valid (1–65535).')),
      );
      return;
    }
    final state = AppScope.read(context);
    await state.saveSettings(
      ConnectionSettings(
        mqttHost: _hostCtrl.text.trim(),
        mqttPort: port,
        clientId: _clientCtrl.text.trim(),
        restUrl: _restCtrl.text.trim(),
        demoMode: _demoMode,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Konfigurasi koneksi disimpan.')),
    );
  }

  Future<void> _calibrateNode1() async {
    setState(() => _calibrating = true);
    final msg = await AppScope.read(context).triggerCalibrate();
    if (!mounted) return;
    setState(() => _calibrating = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final safety = context.safety;
    final canAdmin = state.isAdmin;
    final nodes = state.nodes;
    final node1 = nodes[0];
    final node2 = nodes[1];

    return Scaffold(
      appBar: const AeroGuardAppBar(title: 'Perangkat & Koneksi'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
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
                        if (!canAdmin) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Mode baca saja: hanya Admin yang dapat mengubah konfigurasi broker atau mengendalikan perangkat.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextField(
                          controller: _hostCtrl,
                          enabled: canAdmin && !_demoMode,
                          decoration: const InputDecoration(labelText: 'Broker Host'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _portCtrl,
                                enabled: canAdmin && !_demoMode,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Port'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _clientCtrl,
                                enabled: canAdmin && !_demoMode,
                                decoration: const InputDecoration(labelText: 'Client ID'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _restCtrl,
                          enabled: canAdmin && !_demoMode,
                          decoration: const InputDecoration(labelText: 'REST API URL'),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('Mode Demo', style: theme.textTheme.titleSmall),
                          subtitle: Text(
                            _demoMode
                                ? 'Data disimulasikan lokal — bukan sensor nyata.'
                                : 'Terhubung ke broker MQTT produksi.',
                            style: theme.textTheme.bodySmall,
                          ),
                          value: _demoMode,
                          onChanged: canAdmin ? (v) => setState(() => _demoMode = v) : null,
                        ),
                        if (_testResult != null) ...[
                          const SizedBox(height: 8),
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
                        ],
                        if (canAdmin) ...[
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: _testing || _demoMode ? null : _testConnection,
                                icon: _testing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.network_check, size: 18),
                                label: const Text('Uji Koneksi'),
                              ),
                              const SizedBox(width: 12),
                              FilledButton.icon(
                                onPressed: _saveSettings,
                                icon: const Icon(Icons.save_outlined, size: 18),
                                label: const Text('Simpan Konfigurasi'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                node1.name,
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            StatusPill(
                              label: node1.signalLabel,
                              level: node1.online ? HazardLevel.safe : HazardLevel.danger,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Peran: ${node1.role} • Pin: ${node1.pins}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: (!canAdmin || _calibrating) ? null : _calibrateNode1,
                          icon: _calibrating
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.tune, size: 18),
                          label: const Text('Kalibrasi Ulang Baseline Sensor'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                node2.name,
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            StatusPill(
                              label: node2.signalLabel,
                              level: node2.online ? HazardLevel.safe : HazardLevel.danger,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Peran: ${node2.role} • Pin: ${node2.pins}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            OutlinedButton.icon(
                              onPressed: (!canAdmin || state.sirenTesting)
                                  ? null
                                  : () async {
                                      final msg = await state.triggerSirenTest();
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(SnackBar(content: Text(msg)));
                                    },
                              icon: const Icon(Icons.campaign_outlined, size: 18),
                              label: const Text('Tes Sirine (3 dtk)'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: !canAdmin
                                  ? null
                                  : () async {
                                      final msg = await state.setFan(!state.fanOn);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(SnackBar(content: Text(msg)));
                                    },
                              icon: Icon(state.fanOn ? Icons.mode_fan_off : Icons.air, size: 18),
                              label: Text(state.fanOn ? 'Matikan Exhaust Fan' : 'Nyalakan Exhaust Fan'),
                            ),
                          ],
                        ),
                      ],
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
}
