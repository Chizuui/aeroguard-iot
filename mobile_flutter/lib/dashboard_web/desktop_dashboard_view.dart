import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/models/telemetry.dart';
import '../core/network/api_client.dart';
import '../core/state/app_scope.dart';
import '../core/state/app_state.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import '../shared/widgets/gauge_radial_indicator.dart';
import '../shared/widgets/status_widgets.dart';
import 'web_sos_overlay.dart';

/// Dashboard Monitoring Web (1:1 fitur & tema mobile dengan layout adaptif desktop).
class DesktopDashboardView extends StatelessWidget {
  const DesktopDashboardView({
    super.key,
    required this.browserNotifEnabled,
    required this.soundEnabled,
    required this.onToggleBrowserNotif,
    required this.onToggleSound,
  });

  final bool browserNotifEnabled;
  final bool soundEnabled;
  final VoidCallback onToggleBrowserNotif;
  final VoidCallback onToggleSound;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.live;
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 1024;

    return Scaffold(
      appBar: AeroGuardAppBar(
        actions: [
          // Mode demo hanya untuk admin sungguhan.
          if (state.userRole == 'admin') _ModeQuickChip(state: state),
          const SizedBox(width: 4),
          IconButton(
            tooltip: browserNotifEnabled ? 'Notifikasi Browser Aktif' : 'Aktifkan Notifikasi Browser',
            onPressed: onToggleBrowserNotif,
            icon: Icon(
              browserNotifEnabled ? Icons.notifications_active : Icons.notifications_none,
              color: browserNotifEnabled ? theme.colorScheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: soundEnabled ? 'Suara Alarm Aktif' : 'Suara Alarm Mati',
            onPressed: onToggleSound,
            icon: Icon(
              soundEnabled ? Icons.volume_up_outlined : Icons.volume_off_outlined,
              color: soundEnabled ? theme.colorScheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: state.darkMode ? 'Mode Terang' : 'Mode Gelap',
            onPressed: () => state.setDarkMode(!state.darkMode),
            icon: Icon(
              state.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Periksa koneksi server & reconnect MQTT',
            onPressed: () async {
              final ok = await state.checkServer();
              if (!state.settings.demoMode && !state.isLive) {
                await state.connectMqtt();
              }
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok ? 'Server API online.' : 'Server API tidak merespons.',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StaleDataBanner(stale: !state.settings.demoMode && live.isStale),
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: _LeftSensorColumn(state: state)),
                      const SizedBox(width: 20),
                      Expanded(flex: 5, child: _RightControlColumn(state: state)),
                    ],
                  )
                else ...[
                  _LeftSensorColumn(state: state),
                  const SizedBox(height: 16),
                  _RightControlColumn(state: state),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeQuickChip extends StatelessWidget {
  const _ModeQuickChip({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final isDemo = state.settings.demoMode;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: ActionChip(
        avatar: Icon(
          isDemo ? Icons.science_outlined : Icons.sensors,
          size: 16,
        ),
        label: Text(isDemo ? 'Beralih ke Live' : 'Mode Live'),
        onPressed: () async {
          await state.saveSettings(state.settings.copyWith(demoMode: !isDemo));
        },
      ),
    );
  }
}

class _LeftSensorColumn extends StatelessWidget {
  const _LeftSensorColumn({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final live = state.live;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SafetyOverviewCard(state: state),
        const SizedBox(height: 16),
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
            const SizedBox(width: 14),
            Expanded(
              child: _SensorCard(
                icon: Icons.local_fire_department,
                model: 'FLAME',
                label: 'SENSOR API IR',
                value: live.airAqi.toDouble(),
                max: AppConfig.airGaugeMax,
                unit: '%',
                color: AeroGuardTheme.flameSeries,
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
        const SizedBox(height: 14),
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
            const SizedBox(width: 14),
            Expanded(
              child: _ClimateCard(
                icon: Icons.water_drop_outlined,
                model: 'RH',
                label: 'KELEMBAPAN',
                value: '${live.humidity.round()} %',
                level: (live.humidity < AppConfig.humidityLow ||
                        live.humidity > AppConfig.humidityHigh)
                    ? HazardLevel.warning
                    : HazardLevel.safe,
                ratio: (live.humidity / 100).clamp(0.0, 1.0),
                note: (live.humidity < AppConfig.humidityLow ||
                        live.humidity > AppConfig.humidityHigh)
                    ? 'Di luar rentang'
                    : 'Optimal',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _LiveTrendCard(points: state.sessionHistory),
      ],
    );
  }
}

class _RightControlColumn extends StatelessWidget {
  const _RightControlColumn({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final safety = context.safety;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Kontrol Aktuator'),
        _FanCard(state: state),
        const SizedBox(height: 10),
        _SirenCard(state: state),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
            side: BorderSide(color: safety.danger.withValues(alpha: 0.5)),
            foregroundColor: safety.danger,
          ),
          onPressed: () => showWebSosDialog(context),
          icon: const Icon(Icons.warning_amber_rounded, size: 20),
          label: const Text('Buka Layar Peringatan SOS'),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Perangkat Terdaftar'),
        for (final node in state.nodes) ...[
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: node.online ? safety.safeContainer : safety.dangerContainer,
                child: Icon(
                  Icons.memory,
                  size: 20,
                  color: node.online ? safety.safe : safety.danger,
                ),
              ),
              title: Text(node.name, style: theme.textTheme.titleSmall),
              subtitle: Text(
                '${node.role} • ${node.pins}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: StatusPill(
                label: node.online ? 'Online' : 'Offline',
                level: node.online ? HazardLevel.safe : HazardLevel.danger,
                compact: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _LiveTrendCard extends StatelessWidget {
  const _LiveTrendCard({required this.points});

  final List<TelemetryPoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recent = points.length > 40 ? points.sublist(points.length - 40) : points;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Tren Live Sesi Ini',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '${recent.length} sampel',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 220,
              child: recent.length < 2
                  ? Center(
                      child: Text(
                        'Menunggu minimal 2 paket telemetri untuk menampilkan grafik…',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : LineChart(
                      LineChartData(
                        minY: 0,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (v) => FlLine(
                            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
                            strokeWidth: 1,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 40,
                              getTitlesWidget: (v, _) => Text(
                                v.round().toString(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              interval: (recent.length / 4).clamp(1, 20).toDouble(),
                              getTitlesWidget: (v, _) {
                                final idx = v.round();
                                if (idx < 0 || idx >= recent.length) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    prettyTime(recent[idx].time),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineTouchData: LineTouchData(
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (spots) {
                              return spots.map((s) {
                                final isSmoke = s.barIndex == 0;
                                return LineTooltipItem(
                                  isSmoke
                                      ? 'Asap: ${s.y.round()} PPM'
                                      : 'Suhu: ${s.y.toStringAsFixed(1)} °C',
                                  TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                );
                              }).toList();
                            },
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < recent.length; i++)
                                FlSpot(i.toDouble(), recent[i].smoke),
                            ],
                            isCurved: true,
                            color: theme.colorScheme.primary,
                            barWidth: 2.5,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              color: theme.colorScheme.primary.withValues(alpha: 0.12),
                            ),
                          ),
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < recent.length; i++)
                                FlSpot(i.toDouble(), recent[i].temperature),
                            ],
                            isCurved: true,
                            color: AeroGuardTheme.tempSeries,
                            barWidth: 2,
                            dotData: const FlDotData(show: false),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _LegendDot(color: theme.colorScheme.primary, label: 'Asap (PPM)'),
                const SizedBox(width: 16),
                const _LegendDot(color: AeroGuardTheme.tempSeries, label: 'Suhu (°C)'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

String _smokeLabel(double smoke) {
  if (smoke >= AppConfig.smokeDanger) return 'Bahaya (≥${AppConfig.smokeDanger.round()} PPM)';
  if (smoke >= AppConfig.smokeWarning) return 'Waspada (≥${AppConfig.smokeWarning.round()} PPM)';
  return 'Normal (<${AppConfig.smokeWarning.round()} PPM)';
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

    final updatedText = live.receivedAt != null ? prettyDateTime(live.receivedAt!) : 'Belum ada data';

    return AnimatedContainer(
      duration: AeroGuardTheme.expressiveDuration,
      curve: AeroGuardTheme.expressiveCurve,
      padding: const EdgeInsets.all(22),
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
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(
                    level == HazardLevel.safe ? 14 : 999,
                  ),
                ),
                child: Icon(icon, size: 26, color: color),
              ),
              const Spacer(),
              Text(
                state.settings.demoMode ? 'Mode Demo • $updatedText' : 'Update: $updatedText',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.headlineSmall?.copyWith(color: color)),
          const SizedBox(height: 6),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(color: color.withValues(alpha: 0.85)),
          ),
          if (state.settings.demoMode) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.science_outlined, size: 14, color: color.withValues(alpha: 0.85)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Data disimulasikan lokal (klik "Beralih ke Live" di kanan atas untuk MQTT nyata).',
                    style: theme.textTheme.labelSmall?.copyWith(color: color.withValues(alpha: 0.9)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              _MiniStat(label: 'Asap', value: '${live.smokePpm} PPM', color: color),
              _MiniStat(label: 'Api IR', value: '${live.airAqi} %', color: color),
              _MiniStat(label: 'Suhu', value: '${live.temperature.toStringAsFixed(1)} °C', color: color),
              _MiniStat(label: 'Kelembapan', value: '${live.humidity.round()} %', color: color),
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label ', style: theme.textTheme.labelSmall?.copyWith(color: color.withValues(alpha: 0.85))),
        Text(
          value,
          style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      ],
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
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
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
            const SizedBox(height: 8),
            Center(
              child: GaugeRadialIndicator(
                value: value,
                max: max,
                label: label,
                unit: unit,
                color: color,
                warningThreshold: warningThreshold,
                dangerThreshold: dangerThreshold,
                size: 164,
              ),
            ),
            const SizedBox(height: 8),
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
        padding: const EdgeInsets.all(16),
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
            const SizedBox(height: 12),
            Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            LevelBar(ratio: ratio, color: color),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
    final canControl = widget.state.isAdmin;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: AnimatedContainer(
        duration: AeroGuardTheme.expressiveDuration,
        curve: AeroGuardTheme.expressiveCurve,
        color: on
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.32)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: AeroGuardTheme.expressiveDuration,
              curve: AeroGuardTheme.expressiveCurve,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: on
                    ? theme.colorScheme.primary.withValues(alpha: 0.14)
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(on ? 999 : 12),
              ),
              child: Icon(
                on ? Icons.air : Icons.mode_fan_off_outlined,
                size: 22,
                color: on ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Exhaust Fan (Relay)', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    canControl
                        ? (on ? 'Aktif — manual override' : 'Otomatis aktif saat Bahaya')
                        : 'Hanya Admin yang dapat mengendalikan',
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
              Switch(
                value: on,
                onChanged: canControl ? _toggle : null,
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
    final canControl = widget.state.isAdmin;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                    canControl
                        ? (widget.state.sirenOn ? 'Berbunyi sekarang' : 'Siaga otomatis')
                        : 'Hanya Admin yang dapat menguji',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: (!canControl || busy) ? null : _test,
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
