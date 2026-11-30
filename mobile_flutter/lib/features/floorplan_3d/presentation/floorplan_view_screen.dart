import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/telemetry.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/aeroguard_app_bar.dart';
import '../../../shared/widgets/status_widgets.dart';

class FloorplanViewScreen extends StatelessWidget {
  const FloorplanViewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final live = state.live;
    final safety = context.safety;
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
      appBar: const AeroGuardAppBar(showBack: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusPill(label: 'Asap: ${live.smokePpm} PPM', level: smokeLevel),
                      StatusPill(label: 'Api: ${live.airAqi} %', level: airLevel),
                      StatusPill(
                        label: 'Suhu: ${live.temperature.toStringAsFixed(1)}°C',
                        level: tempLevel,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      height: 340,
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
                            child: _NodeBadge(
                              icon: Icons.sensors,
                              label: 'Node 1 (${node1Online ? "Online" : "Offline"})',
                              color: node1Online ? const Color(0xFF1B6EF3) : safety.danger,
                            ),
                          ),
                          Positioned(
                            bottom: 14,
                            right: 14,
                            child: _NodeBadge(
                              icon: state.fanOn ? Icons.air : Icons.mode_fan_off,
                              label:
                                  'Node 2 (${node2Online ? "Online" : "Offline"} • Kipas ${state.fanOn ? "ON" : "OFF"})',
                              color: node2Online ? const Color(0xFF15803D) : safety.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _NodeLegend(
                    color: node1Online ? const Color(0xFF1B6EF3) : safety.danger,
                    text: 'Node 1: ESP32-SENS-01 (MQ-2, Flame Sensor IR, DHT22)',
                  ),
                  const SizedBox(height: 8),
                  _NodeLegend(
                    color: node2Online ? const Color(0xFF15803D) : safety.danger,
                    text: 'Node 2: ESP32-ACT-01 (Relay Kipas GPIO 14, Buzzer GPIO 27)',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.air, size: 24, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Ventilasi Siaga', style: theme.textTheme.titleSmall),
                        Text(
                          state.isAdmin
                              ? (state.fanOn ? 'Aktif • exhaust menyala' : 'Otomatis saat Bahaya')
                              : 'Hanya Admin yang dapat mengendalikan',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.fanOn,
                    onChanged: state.isAdmin
                        ? (value) async {
                            final message = await state.setFan(value);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NodeBadge extends StatelessWidget {
  const _NodeBadge({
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
        color: color.withValues(alpha: 0.9),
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
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

class _NodeLegend extends StatelessWidget {
  const _NodeLegend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}
