import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
          children: [
            StaleDataBanner(stale: !state.settings.demoMode && live.isStale),
            _SafetyOverviewCard(state: state),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: safety.dangerContainer,
                foregroundColor: safety.danger,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AlertSosScreen()),
              ),
              icon: const Icon(Icons.sos_rounded, size: 22),
              label: const Text('Layar Darurat: Telepon Damkar & Evakuasi'),
            ),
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
                    icon: Icons.local_fire_department,
                    model: 'FLAME',
                    label: 'SENSOR API IR',
                    value: live.airAqi.toDouble(),
                    max: AppConfig.airGaugeMax,
                    unit: '%',
                    color: const Color(0xFFE65100),
                    warningThreshold: AppConfig.airWarning,
                    dangerThreshold: AppConfig.airDanger,
                    statusLabel: _flameLabel(live.airAqi.toDouble()),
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
            const SectionHeader(title: 'Tren Asap Sesi Ini'),
            _SessionTrendCard(state: state),
            const SectionHeader(title: 'Status Perangkat'),
            _DeviceStatusCard(state: state),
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

String _flameLabel(double flamePct) {
  if (flamePct >= AppConfig.airDanger) return 'API TERDETEKSI!';
  if (flamePct >= AppConfig.airWarning) return 'Cahaya IR Terdeteksi';
  return 'Aman (Tidak Ada Api)';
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

    return AnimatedContainer(
      duration: AeroGuardTheme.expressiveDuration,
      curve: AeroGuardTheme.expressiveCurve,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.hazardContainer(level),
        borderRadius: AeroGuardTheme.heroRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: AeroGuardTheme.expressiveDuration,
                curve: AeroGuardTheme.expressiveCurve,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(
                    level == HazardLevel.safe ? 14 : 999,
                  ),
                ),
                child: Icon(icon, size: 24, color: color),
              ),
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

/// Grafik asap dari paket MQTT sejak aplikasi dibuka (maks. ±8 menit).
class _SessionTrendCard extends StatelessWidget {
  const _SessionTrendCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;
    final all = state.settings.demoMode ? state.demoHistory : state.sessionHistory;
    final points = all.length > 90 ? all.sublist(all.length - 90) : all;

    if (points.length < 2) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(Icons.show_chart, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Menunggu data sensor… grafik muncul setelah beberapa paket diterima.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final values = points.map((p) => p.smoke).toList();
    final peak = values.reduce(max);
    final avg = values.reduce((a, b) => a + b) / values.length;
    final top = max(AppConfig.smokeDanger * 1.2, peak * 1.1);
    final line = theme.colorScheme.primary;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _TrendStat(label: 'Sekarang', value: '${values.last.round()} PPM'),
                _TrendStat(label: 'Puncak', value: '${peak.round()} PPM'),
                _TrendStat(label: 'Rata-rata', value: '${avg.round()} PPM'),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 120,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: top,
                  minX: 0,
                  maxX: (points.length - 1).toDouble(),
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(show: false),
                  lineTouchData: const LineTouchData(enabled: false),
                  extraLinesData: ExtraLinesData(horizontalLines: [
                    HorizontalLine(
                      y: AppConfig.smokeWarning,
                      color: safety.warning.withValues(alpha: 0.6),
                      strokeWidth: 1,
                      dashArray: [5, 4],
                    ),
                    HorizontalLine(
                      y: AppConfig.smokeDanger,
                      color: safety.danger.withValues(alpha: 0.6),
                      strokeWidth: 1,
                      dashArray: [5, 4],
                    ),
                  ]),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i]),
                      ],
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: line,
                      barWidth: 2.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [line.withValues(alpha: 0.28), line.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ],
                ),
                duration: Duration.zero,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Garis putus-putus: ambang waspada (${AppConfig.smokeWarning.round()}) dan bahaya (${AppConfig.smokeDanger.round()}).',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendStat extends StatelessWidget {
  const _TrendStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Ringkasan node dan aktuator (baca saja; kendali ada di tab Perangkat).
class _DeviceStatusCard extends StatelessWidget {
  const _DeviceStatusCard({required this.state});
  final AppState state;

  String _ago(DateTime? at) {
    if (at == null) return 'belum ada data';
    final d = DateTime.now().difference(at);
    if (d.inSeconds < 60) return '${d.inSeconds} dtk lalu';
    if (d.inMinutes < 60) return '${d.inMinutes} mnt lalu';
    return '${d.inHours} jam lalu';
  }

  @override
  Widget build(BuildContext context) {
    final nodes = state.nodes;
    final demo = state.settings.demoMode;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          children: [
            _StatusRow(
              icon: Icons.sensors,
              title: 'Node 1 • Sensor',
              detail: demo ? 'simulasi' : _ago(state.mqtt.node1LastSeen),
              ok: nodes[0].online,
              okLabel: 'Online',
              badLabel: 'Offline',
            ),
            const Divider(height: 1),
            _StatusRow(
              icon: Icons.developer_board,
              title: 'Node 2 • Aktuator',
              detail: demo ? 'simulasi' : _ago(state.mqtt.node2LastSeen),
              ok: nodes[1].online,
              okLabel: 'Online',
              badLabel: 'Offline',
            ),
            const Divider(height: 1),
            _StatusRow(
              icon: Icons.air,
              title: 'Exhaust Fan',
              detail: 'Otomatis saat Bahaya',
              ok: state.fanOn,
              okLabel: 'ON',
              badLabel: 'OFF',
              neutralWhenOff: true,
            ),
            const Divider(height: 1),
            _StatusRow(
              icon: Icons.campaign_outlined,
              title: 'Sirine',
              detail: 'Otomatis saat Bahaya',
              ok: state.sirenOn,
              okLabel: 'BUNYI',
              badLabel: 'SIAGA',
              neutralWhenOff: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.ok,
    required this.okLabel,
    required this.badLabel,
    this.neutralWhenOff = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool ok;
  final String okLabel;
  final String badLabel;

  /// Aktuator yang mati itu normal, jadi tidak diwarnai merah.
  final bool neutralWhenOff;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;
    final color = ok
        ? safety.safe
        : (neutralWhenOff ? theme.colorScheme.onSurfaceVariant : safety.danger);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(
                  detail,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
          Text(
            ok ? okLabel : badLabel,
            style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
