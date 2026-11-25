import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

import '../core/config/app_config.dart';
import '../core/models/telemetry.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import '../shared/widgets/status_widgets.dart';

/// Tampilan Denah 3D adaptif untuk Web Dashboard dengan warna chip & status node real-time.
class WebFloorplanView extends StatelessWidget {
  const WebFloorplanView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.live;
    final theme = Theme.of(context);
    final nodes = state.nodes;
    final node1Online = nodes.isNotEmpty ? nodes[0].online : false;
    final node2Online = nodes.length > 1 ? nodes[1].online : false;

    final smokeLevel = TelemetrySnapshot.classify(
      smoke: live.smokePpm.toDouble(),
      air: 0,
      temp: 0,
    );
    final airLevel = TelemetrySnapshot.classify(
      smoke: 0,
      air: live.airAqi.toDouble(),
      temp: 0,
    );
    final tempLevel = live.temperature >= AppConfig.tempDanger
        ? HazardLevel.danger
        : (live.temperature >= AppConfig.tempWarning
            ? HazardLevel.warning
            : HazardLevel.safe);

    return Scaffold(
      appBar: const AeroGuardAppBar(title: 'Denah 3D Ruangan'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 960;
                final modelCard = _buildModelCard(
                  context,
                  theme,
                  node1Online: node1Online,
                  node2Online: node2Online,
                  fanOn: state.fanOn,
                );
                final infoPanel = _buildInfoPanel(
                  context,
                  theme,
                  live: live,
                  smokeLevel: smokeLevel,
                  airLevel: airLevel,
                  tempLevel: tempLevel,
                  fanOn: state.fanOn,
                  sirenOn: state.sirenOn,
                  nodes: nodes,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: modelCard),
                      const SizedBox(width: 20),
                      Expanded(flex: 5, child: infoPanel),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    modelCard,
                    const SizedBox(height: 16),
                    infoPanel,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModelCard(
    BuildContext context,
    ThemeData theme, {
    required bool node1Online,
    required bool node2Online,
    required bool fanOn,
  }) {
    final safety = context.safety;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Visualisasi 3D Ruang Utama',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  'Seret untuk memutar • Scroll untuk zoom',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 460,
                width: double.infinity,
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                child: Stack(
                  children: [
                    const ModelViewer(
                      src: 'assets/models/room_model.glb',
                      alt: 'Denah Ruangan 3D AeroGuard',
                      ar: false,
                      autoRotate: false,
                      cameraControls: true,
                      shadowIntensity: 1.0,
                      backgroundColor: Colors.transparent,
                    ),
                    Positioned(
                      top: 14,
                      left: 14,
                      child: _OverlayNodeBadge(
                        icon: Icons.sensors,
                        label: 'Node 1 Sensor (${node1Online ? "Online" : "Offline"})',
                        color: node1Online ? const Color(0xFF1B6EF3) : safety.danger,
                      ),
                    ),
                    Positioned(
                      bottom: 14,
                      right: 14,
                      child: _OverlayNodeBadge(
                        icon: fanOn ? Icons.air : Icons.mode_fan_off,
                        label:
                            'Node 2 Aktuator (${node2Online ? "Online" : "Offline"} • Kipas ${fanOn ? "ON" : "OFF"})',
                        color: node2Online ? const Color(0xFF15803D) : safety.danger,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoPanel(
    BuildContext context,
    ThemeData theme, {
    required TelemetrySnapshot live,
    required HazardLevel smokeLevel,
    required HazardLevel airLevel,
    required HazardLevel tempLevel,
    required bool fanOn,
    required bool sirenOn,
    required List<dynamic> nodes,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pembacaan Live Ruangan',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      label: 'Asap: ${live.smokePpm} PPM',
                      level: smokeLevel,
                    ),
                    StatusPill(
                      label: 'Udara: ${live.airAqi} AQI',
                      level: airLevel,
                    ),
                    StatusPill(
                      label: 'Suhu: ${live.temperature.toStringAsFixed(1)} °C',
                      level: tempLevel,
                    ),
                    StatusPill(
                      label: 'Kelembapan: ${live.humidity.round()} %',
                      level: HazardLevel.safe,
                    ),
                  ],
                ),
                const Divider(height: 24),
                Text(
                  'Status Aktuator',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _MiniInfoTile(
                        icon: Icons.air,
                        label: 'Exhaust Fan',
                        value: fanOn ? 'ON' : 'OFF',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniInfoTile(
                        icon: Icons.campaign_outlined,
                        label: 'Sirine',
                        value: sirenOn ? 'BUNYI' : 'SIAGA',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status Perangkat',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                for (final node in nodes) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(node.name as String, style: theme.textTheme.titleSmall),
                            Text(
                              node.pins as String,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(
                        label: node.signalLabel as String,
                        level: (node.online as bool) ? HazardLevel.safe : HazardLevel.danger,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OverlayNodeBadge extends StatelessWidget {
  const _OverlayNodeBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 15),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniInfoTile extends StatelessWidget {
  const _MiniInfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
