import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/telemetry.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/aeroguard_app_bar.dart';
import '../../../shared/widgets/gauge_radial_indicator.dart';
import '../../../shared/widgets/status_widgets.dart';
import '../../alert/presentation/alert_sos_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.live;
    final safety = context.safety;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const AeroGuardAppBar(),
      body: RefreshIndicator(
        onRefresh: () async => state.checkServer(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            StaleDataBanner(stale: !state.settings.demoMode && live.isStale),
            _SafetyOverviewCard(state: state),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SensorCard(
                    icon: Icons.air,
                    model: 'MQ-2',
                    label: 'ASAP & LPG',
                    value: live.smokePpm.toDouble(),
                    max: AppConfig.smokeGaugeMax,
                    unit: 'PPM',
                    color: theme.colorScheme.primary,
                    warningThreshold: AppConfig.smokeWarning,
                    dangerThreshold: AppConfig.smokeDanger,
                    statusLabel: _smokeLabel(live.smokePpm.toDouble()),
                    statusLevel: TelemetrySnapshot.classify(
                      smoke: live.smokePpm.toDouble(),
                      air: 0,
                      temp: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _SensorCard(
                    icon: Icons.cloud_outlined,
                    model: 'MQ-135',
                    label: 'KUALITAS UDARA',
                    value: live.airAqi.toDouble(),
                    max: AppConfig.airGaugeMax,
                    unit: 'AQI',
                    color: const Color(0xFF2E7D32),
                    warningThreshold: AppConfig.airWarning,
                    dangerThreshold: AppConfig.airDanger,
                    statusLabel: _airLabel(live.airAqi.toDouble()),
                    statusLevel: TelemetrySnapshot.classify(
                      smoke: 0,
                      air: live.airAqi.toDouble(),
                      temp: 0,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ClimateCard(
                    icon: Icons.thermostat,
                    model: 'DHT22',
                    label: 'SUHU',
                    value: '${live.temperature.toStringAsFixed(1)} °C',
                    level: live.temperature >= AppConfig.tempDanger
                        ? HazardLevel.danger
                        : (live.temperature >= AppConfig.tempWarning
                            ? HazardLevel.warning
                            : HazardLevel.safe),
                    ratio: (live.temperature / 60).clamp(0.0, 1.0),
                    note: live.temperature >= AppConfig.tempWarning ? 'Meningkat' : 'Stabil',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ClimateCard(
                    icon: Icons.water_drop_outlined,
                    model: 'RH',
                    label: 'KELEMBAPAN',
                    value: '${live.humidity.round()} %',
                    level: (live.humidity < AppConfig.humidityLow || live.humidity > AppConfig.humidityHigh)
                        ? HazardLevel.warning
                        : HazardLevel.safe,
                    ratio: (live.humidity / 100).clamp(0.0, 1.0),
                    note: (live.humidity < AppConfig.humidityLow || live.humidity > AppConfig.humidityHigh)
                        ? 'Di luar rentang'
                        : 'Optimal',
                  ),
                ),
              ],
            ),
            const SectionHeader(title: 'Kontrol Aktuator'),
            _FanCard(state: state),
            const SizedBox(height: 10),
            _PumpCard(state: state),
            const SizedBox(height: 10),
            _SirenCard(state: state),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: safety.danger.withValues(alpha: 0.5)),
                foregroundColor: safety.danger,
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AlertSosScreen()),
              ),
              icon: const Icon(Icons.warning_amber_rounded, size: 20),
              label: const Text('Buka Layar Peringatan SOS'),
            ),
          ],
        ),
      ),
    );
  }
}

String _smokeLabel(double smoke) {
  if (smoke >= AppConfig.smokeDanger) return 'Bahaya (≥300 PPM)';
  if (smoke >= AppConfig.smokeWarning) return 'Waspada (≥200 PPM)';
  return 'Normal (<300 PPM)';
}

String _airLabel(double air) {
  if (air >= AppConfig.airDanger) return 'Tercemar (>200 AQI)';
  if (air >= AppConfig.airWarning) return 'Perlu Ventilasi';
  return 'Udara Bersih';
}

class _SafetyOverviewCard extends StatelessWidget {
  const _SafetyOverviewCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final level = state.level;
    final color = context.hazardColor(level);
    final theme = Theme.of(context);
    final live = state.live;

    final title = switch (level) {
      HazardLevel.safe => 'Kondisi Aman & Normal',
      HazardLevel.warning => 'Waspada — Perlu Perhatian',
      HazardLevel.danger => 'Bahaya Kebakaran Terdeteksi',
    };
    final description = switch (level) {
      HazardLevel.safe => 'Udara bersih, tidak terdeteksi kepulan asap atau lonjakan suhu.',
      HazardLevel.warning => 'Nilai sensor mendekati ambang. Periksa area dan ventilasi ruangan.',
      HazardLevel.danger => 'Ambang bahaya terlampaui. Exhaust fan & sirine diaktifkan otomatis.',
    };
    final icon = switch (level) {
      HazardLevel.safe => Icons.shield_outlined,
      HazardLevel.warning => Icons.warning_amber_rounded,
      HazardLevel.danger => Icons.local_fire_department,
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.hazardContainer(level),
        borderRadius: AeroGuardTheme.cardRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 26, color: color),
              const Spacer(),
              Text(
                state.settings.demoMode ? 'Mode Demo • 24 Jam' : 'Sistem Aktif',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(color: color),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color.withValues(alpha: 0.85),
            ),
          ),
          if (state.settings.demoMode) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.science_outlined, size: 14, color: color.withValues(alpha: 0.8)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Data disimulasikan lokal (bukan pembacaan sensor nyata).',
                    style: theme.textTheme.labelSmall?.copyWith(color: color.withValues(alpha: 0.9)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MiniStat(label: 'Asap', value: '${live.smokePpm} PPM', color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MiniStat(
                  label: 'Suhu',
                  value: '${live.temperature.toStringAsFixed(1)} °C',
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label ',
            style: theme.textTheme.labelSmall?.copyWith(color: color.withValues(alpha: 0.85)),
          ),
          Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorCard extends StatelessWidget {
  const _SensorCard({
    required this.icon,
    required this.model,
    required this.label,
    required this.value,
    required this.max,
    required this.unit,
    required this.color,
    required this.statusLabel,
    required this.statusLevel,
    this.warningThreshold,
    this.dangerThreshold,
  });

  final IconData icon;
  final String model;
  final String label;
  final double value;
  final double max;
  final String unit;
  final Color color;
  final String statusLabel;
  final HazardLevel statusLevel;
  final double? warningThreshold;
  final double? dangerThreshold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: color),
                const Spacer(),
                Text(
                  model,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: GaugeRadialIndicator(
                value: value,
                max: max,
                label: label,
                unit: unit,
                color: color,
                warningThreshold: warningThreshold,
                dangerThreshold: dangerThreshold,
                size: 148,
              ),
            ),
            const SizedBox(height: 6),
            StatusPill(label: statusLabel, level: statusLevel),
          ],
        ),
      ),
    );
  }
}

class _ClimateCard extends StatelessWidget {
  const _ClimateCard({
    required this.icon,
    required this.model,
    required this.label,
    required this.value,
    required this.level,
    required this.ratio,
    required this.note,
  });

  final IconData icon;
  final String model;
  final String label;
  final String value;
  final HazardLevel level;
  final double ratio;
  final String note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = context.hazardColor(level);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const Spacer(),
                Text(
                  model,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 10),
            LevelBar(ratio: ratio, color: color),
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.circle, size: 5, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    note,
                    style: theme.textTheme.labelSmall?.copyWith(color: color),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FanCard extends StatefulWidget {
  const _FanCard({required this.state});
  final AppState state;

  @override
  State<_FanCard> createState() => _FanCardState();
}

class _FanCardState extends State<_FanCard> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    setState(() => _busy = true);
    final message = await widget.state.setFan(value);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = widget.state.fanOn;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.mode_fan_off_outlined, size: 24, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Exhaust Fan (Relay)', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    on ? 'Aktif — manual override' : 'Otomatis aktif saat Bahaya',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            else
              Switch(value: on, onChanged: _toggle),
          ],
        ),
      ),
    );
  }
}
class _PumpCard extends StatelessWidget {
  const _PumpCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = state.pumpOn;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.water_drop, size: 24, color: on ? const Color(0xFF1B6EF3) : theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Pompa Pemadam (Relay)', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    on ? 'Aktif menyemprotkan air' : 'Siaga otomatis saat Bahaya',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: on ? const Color(0xFF1B6EF3).withValues(alpha: 0.15) : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? const Color(0xFF1B6EF3) : theme.colorScheme.outlineVariant),
              ),
              child: Text(
                on ? 'ON (MENYEMPROT)' : 'STANDBY',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: on ? const Color(0xFF1B6EF3) : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SirenCard extends StatefulWidget {
  const _SirenCard({required this.state});
  final AppState state;

  @override
  State<_SirenCard> createState() => _SirenCardState();
}

class _SirenCardState extends State<_SirenCard> {
  Future<void> _test() async {
    final message = await widget.state.triggerSirenTest();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = widget.state.sirenTesting;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.campaign_outlined, size: 24, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Sirine Alarm Buzzer', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    widget.state.sirenOn ? 'Berbunyi sekarang' : 'Siaga otomatis',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: busy ? null : _test,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                minimumSize: const Size(0, 40),
              ),
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Uji Sirine'),
            ),
          ],
        ),
      ),
    );
  }
}
