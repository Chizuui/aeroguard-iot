import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/aeroguard_app_bar.dart';
class FloorplanViewScreen extends StatefulWidget {
  const FloorplanViewScreen({super.key});

  @override
  State<FloorplanViewScreen> createState() => _FloorplanViewScreenState();
}

class _FloorplanViewScreenState extends State<FloorplanViewScreen> {
  String _roomFilter = 'Lantai 1';
  bool _showSmoke = true;
  bool _showHeat = false;
  bool _showAirflow = true;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final live = state.live;
    final safety = context.safety;

    return Scaffold(
      appBar: const AeroGuardAppBar(showBack: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final room in const ['Lantai 1', 'Semua Ruang', 'Dapur'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(room),
                      selected: _roomFilter == room,
                      showCheckmark: false,
                      avatar: _roomFilter == room
                          ? Icon(Icons.check, size: 16, color: theme.colorScheme.onPrimary)
                          : null,
                      selectedColor: theme.colorScheme.primary,
                      labelStyle: TextStyle(
                        color: _roomFilter == room
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                      side: BorderSide(
                        color: _roomFilter == room
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                      ),
                      onSelected: (_) => setState(() => _roomFilter = room),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _TelemetryChip(
                        label: 'Asap: ${live.smokePpm} PPM',
                        container: safety.safeContainer,
                        foreground: safety.safe,
                      ),
                      _TelemetryChip(
                        label: 'Suhu: ${live.temperature.toStringAsFixed(1)}°C',
                        container: safety.warningContainer,
                        foreground: safety.warning,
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
                          // Model 3D GLB interaktif (Bisa diputar 360°, di-pinch zoom, dan di-scale)
                          const ModelViewer(
                            src: 'assets/models/room_model.glb',
                            alt: 'Denah Ruangan 3D AeroGuard',
                            ar: false,
                            autoRotate: false,
                            cameraControls: true,
                            shadowIntensity: 1.0,
                            backgroundColor: Colors.transparent,
                          ),
                          // Penanda Node 1 (Sensor Hazard ESP32 - Plafon/Tengah Ruangan)
                          Positioned(
                            top: 18,
                            left: 18,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1B6EF3).withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: const [
                                  BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sensors, color: Colors.white, size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    'Node 1 (Sensor Gas/Asap)',
                                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Penanda Node 2 (Aktuator Kipas & DHT22 ESP32 - Dinding Ventilasi)
                          Positioned(
                            bottom: 18,
                            right: 18,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF15803D).withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: const [
                                  BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(state.fanOn ? Icons.air : Icons.mode_fan_off, color: Colors.white, size: 16),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Node 2 (Exhaust ${state.fanOn ? "ON" : "OFF"})',
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _NodeLegend(
                    color: Color(0xFF1B6EF3),
                    text: 'Node 1: ESP32 (MQ-2 Asap & MQ-135 Gas Plafon)',
                  ),
                  const SizedBox(height: 8),
                  const _NodeLegend(
                    color: Color(0xFF15803D),
                    text: 'Node 2: ESP32 (DHT22 Suhu & Relay Kipas Dinding)',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _LayerChip(
                  label: 'Partikel Asap',
                  selected: _showSmoke,
                  onTap: () => setState(() => _showSmoke = !_showSmoke),
                ),
                const SizedBox(width: 8),
                _LayerChip(
                  label: 'Suhu Heatmap',
                  selected: _showHeat,
                  onTap: () => setState(() => _showHeat = !_showHeat),
                ),
                const SizedBox(width: 8),
                _LayerChip(
                  label: 'Aliran Ventilasi',
                  selected: _showAirflow,
                  onTap: () => setState(() => _showAirflow = !_showAirflow),
                ),
              ],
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
                          state.fanOn ? 'Aktif • exhaust menyala' : 'Auto • 0.4 m/s',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.fanOn,
                    onChanged: (value) async {
                      final message = await state.setFan(value);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Pemantauan dua node dalam satu ruang. Semua sensor beroperasi normal.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _TelemetryChip extends StatelessWidget {
  const _TelemetryChip({
    required this.label,
    required this.container,
    required this.foreground,
  });

  final String label;
  final Color container;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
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
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      ],
    );
  }
}

class _LayerChip extends StatelessWidget {
  const _LayerChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilterChip(
      label: Text(label),
      selected: selected,
      showCheckmark: true,
      checkmarkColor: theme.colorScheme.onPrimary,
      selectedColor: theme.colorScheme.primary,
      labelStyle: TextStyle(
        color: selected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
      ),
      onSelected: (_) => onTap(),
    );
  }
}
