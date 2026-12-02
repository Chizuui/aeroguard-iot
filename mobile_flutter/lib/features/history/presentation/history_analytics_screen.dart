import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/telemetry.dart';
import '../../../core/network/api_client.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/aeroguard_app_bar.dart';
import '../../../shared/widgets/status_widgets.dart';

enum HistoryRange {
  day('24 Jam', '24h'),
  week('7 Hari', '7d'),
  month('30 Hari', '30d');

  const HistoryRange(this.label, this.query);
  final String label;
  final String query;
}

class HistoryAnalyticsScreen extends StatefulWidget {
  const HistoryAnalyticsScreen({super.key});

  @override
  State<HistoryAnalyticsScreen> createState() => _HistoryAnalyticsScreenState();
}

class _HistoryAnalyticsScreenState extends State<HistoryAnalyticsScreen> {
  HistoryRange _range = HistoryRange.day;
  bool _loading = false;
  bool _exporting = false;
  String? _error;

  List<TelemetryPoint> _points = const [];
  HistorySummary _summary = HistorySummary.empty;
  bool _usingDemoData = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });

    if (state.settings.demoMode) {
      final demo = state.demoHistory;
      if (!mounted) return;
      setState(() {
        _loading = false;
        _usingDemoData = true;
        _points = List.of(demo);
        _summary = _demoSummary(demo);
      });
      return;
    }

    try {
      final results = await Future.wait([
        state.api.history(range: _range.query),
        state.api.summary(range: _range.query),
      ]);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _usingDemoData = false;
        _points = results[0] as List<TelemetryPoint>;
        _summary = results[1] as HistorySummary;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
        // Keep the session's live samples visible rather than showing an empty chart.
        _points = state.sessionHistory;
        _summary = _demoSummary(_points);
        _usingDemoData = true;
      });
    }
  }

  HistorySummary _demoSummary(List<TelemetryPoint> points) {
    if (points.isEmpty) return HistorySummary.empty;
    final smoke = points.map((p) => p.smoke).toList();
    final temps = points.map((p) => p.temperature).toList();
    return HistorySummary(
      peakSmoke: smoke.reduce((a, b) => a > b ? a : b),
      avgSmoke: smoke.reduce((a, b) => a + b) / smoke.length,
      avgTemperature: temps.reduce((a, b) => a + b) / temps.length,
      sampleCount: points.length,
      incidents: const [],
    );
  }

  Future<void> _export() async {
    final state = AppScope.read(context);
    setState(() => _exporting = true);

    try {
      if (state.settings.demoMode) {
        throw const ApiException(
          'Ekspor CSV memerlukan REST API server (matikan Mode Demo di tab Perangkat).',
        );
      }

      final bytes = await state.api.exportCsv(range: _range.query);
      if (bytes.isEmpty) {
        throw const ApiException('Server mengembalikan berkas kosong.');
      }
      final filename = 'aeroguard_telemetry_${_range.query}_${DateTime.now().millisecondsSinceEpoch}.csv';

      // Satu jalur untuk web & Android: share_plus menulis file sementara
      // sendiri (unduhan di browser, share sheet di perangkat).
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(Uint8List.fromList(bytes), mimeType: 'text/csv')],
          fileNameOverrides: [filename],
          text: 'Laporan Data Telemetri Kebakaran AeroGuard',
        ),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV diekspor (${bytes.length} byte, ${_summary.sampleCount} baris data).')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengekspor CSV: ${e.message}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengekspor CSV: $e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;
    final state = AppScope.of(context);

    return Scaffold(
      appBar: AeroGuardAppBar(
        actions: [
          IconButton(
            tooltip: 'Segarkan',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
          children: [
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final range in HistoryRange.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _RangeChip(
                              label: range.label,
                              selected: _range == range,
                              onTap: () {
                                setState(() => _range = range);
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _exporting ? null : _export,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 40),
                    side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: 0.4)),
                  ),
                  icon: _exporting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.file_download_outlined, size: 18, color: theme.colorScheme.primary),
                  label: Text(
                    'CSV',
                    style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: safety.warningContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined, size: 18, color: safety.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'REST API tidak tersedia: $_error. Menampilkan data sesi lokal.',
                        style: theme.textTheme.bodySmall?.copyWith(color: safety.warning),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            _ChartCard(
              points: _points,
              loading: _loading,
              range: _range,
              demo: _usingDemoData && state.settings.demoMode,
            ),
            const SizedBox(height: 14),
            _SummaryRow(summary: _summary),
            const SizedBox(height: 8),
            if (state.settings.demoMode)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, top: 8),
                child: Text(
                  'Data demo • bukan pembacaan sensor nyata',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            const SectionHeader(title: 'Aktivitas Terbaru'),
            if (_summary.incidents.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Icon(Icons.history_toggle_off, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _points.isEmpty
                              ? 'Belum ada riwayat pada rentang ini.'
                              : 'Tidak ada insiden tercatat pada rentang ini.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._summary.incidents.take(6).map((incident) => _IncidentTile(incident: incident)),
          ],
        ),
      ),
    );
  }
}

class _RangeChip extends StatelessWidget {
  const _RangeChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilterChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[
            Icon(Icons.check, size: 14, color: theme.colorScheme.onPrimary),
            const SizedBox(width: 4),
          ],
          Text(label),
        ],
      ),
      selected: selected,
      showCheckmark: false,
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

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.points,
    required this.loading,
    required this.range,
    required this.demo,
  });

  final List<TelemetryPoint> points;
  final bool loading;
  final HistoryRange range;
  final bool demo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    // Chart and summary read the same list, so numbers can never disagree.
    final smokeSpots = <FlSpot>[];
    final tempSpots = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      smokeSpots.add(FlSpot(i.toDouble(), points[i].smoke));
      tempSpots.add(FlSpot(i.toDouble(), points[i].temperature));
    }

    final maxSmoke = smokeSpots.isEmpty
        ? 300.0
        : (smokeSpots.map((s) => s.y).reduce((a, b) => a > b ? a : b) * 1.25).clamp(200.0, 1000.0);
    final maxTemp = tempSpots.isEmpty ? 40.0 : tempSpots.map((s) => s.y).reduce((a, b) => a > b ? a : b) + 2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tren Asap (PPM) & Suhu (°C)',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              demo ? 'Data sesi lokal • mode demo' : 'Data olahan REST API',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: const [
                _Legend(color: Color(0xFF1B6EF3), label: 'Asap (PPM)'),
                _Legend(color: Color(0xFFE8710A), label: 'Suhu (°C)'),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 190,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : (points.length < 2
                      ? Center(
                          child: Text(
                            'Belum cukup data untuk menggambar tren.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : LineChart(
                          LineChartData(
                            minX: 0,
                            maxX: (points.length - 1).toDouble(),
                            minY: 0,
                            maxY: maxSmoke > maxTemp ? maxSmoke : maxTemp,
                            clipData: const FlClipData.all(),
                            borderData: FlBorderData(show: false),
                            gridData: FlGridData(
                              show: true,
                              drawVerticalLine: false,
                              horizontalInterval: (maxSmoke > maxTemp ? maxSmoke : maxTemp) / 4,
                              getDrawingHorizontalLine: (_) => FlLine(
                                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
                                strokeWidth: 1,
                              ),
                            ),
                            extraLinesData: ExtraLinesData(
                              horizontalLines: [
                                HorizontalLine(
                                  y: AppConfig.smokeDanger,
                                  color: safety.danger.withValues(alpha: 0.7),
                                  strokeWidth: 1.4,
                                  dashArray: const [6, 4],
                                  label: HorizontalLineLabel(
                                    show: true,
                                    alignment: Alignment.bottomRight,
                                    padding: const EdgeInsets.only(right: 6, top: 4),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: safety.danger,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    labelResolver: (_) => 'Ambang Bahaya Asap (${AppConfig.smokeDanger.toInt()} PPM)',
                                  ),
                                ),
                              ],
                            ),
                            titlesData: FlTitlesData(
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              leftTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 36,
                                  interval: (maxSmoke > maxTemp ? maxSmoke : maxTemp) / 4,
                                  getTitlesWidget: (value, meta) => Text(
                                    value.toInt().toString(),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 26,
                                  interval: 1,
                                  getTitlesWidget: (value, meta) {
                                    final index = value.round();
                                    if (index < 0 || index >= points.length) {
                                      return const SizedBox.shrink();
                                    }
                                    // Only label ~4 evenly spaced points to avoid clutter.
                                    final step = (points.length / 4).ceil().clamp(1, points.length);
                                    if (index % step != 0 && index != points.length - 1) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        prettyTime(points[index].time),
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            lineTouchData: const LineTouchData(enabled: true),
                            lineBarsData: [
                              LineChartBarData(
                                spots: smokeSpots,
                                isCurved: true,
                                curveSmoothness: 0.25,
                                color: const Color(0xFF1B6EF3),
                                barWidth: 2.6,
                                isStrokeCapRound: true,
                                dotData: const FlDotData(show: false),
                                belowBarData: BarAreaData(
                                  show: true,
                                  color: const Color(0xFF1B6EF3).withValues(alpha: 0.10),
                                ),
                              ),
                              LineChartBarData(
                                spots: tempSpots,
                                isCurved: true,
                                curveSmoothness: 0.25,
                                color: const Color(0xFFE8710A),
                                barWidth: 2.2,
                                isStrokeCapRound: true,
                                dotData: const FlDotData(show: false),
                                belowBarData: BarAreaData(show: false),
                              ),
                            ],
                          ),
                        )),
            ),
            const SizedBox(height: 8),
            Text(
              'Satuan: asap dalam PPM, suhu dalam °C. Rentang ${range.label.toLowerCase()}.',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 3,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.summary});

  final HistorySummary summary;

  @override
  Widget build(BuildContext context) {
    final safety = context.safety;
    return Row(
      children: [
        Expanded(
          child: _SummaryTile(
            label: 'PUNCAK',
            value: '${summary.peakSmoke.round()} PPM',
            background: safety.dangerContainer.withValues(alpha: 0.6),
            foreground: safety.danger,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryTile(
            label: 'RATA-RATA',
            value: '${summary.avgSmoke.round()} PPM',
            background: safety.safeContainer,
            foreground: safety.safe,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryTile(
            label: 'SUHU AVG',
            value: '${summary.avgTemperature.toStringAsFixed(1)}°C',
            background: Theme.of(context).colorScheme.primaryContainer,
            foreground: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.label,
    required this.value,
    required this.background,
    required this.foreground,
  });

  final String label;
  final String value;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '$label:',
              style: theme.textTheme.labelSmall?.copyWith(
                color: foreground.withValues(alpha: 0.8),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IncidentTile extends StatelessWidget {
  const _IncidentTile({required this.incident});

  final IncidentLog incident;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = context.hazardColor(incident.severity);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showDetail(context),
        child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: context.hazardContainer(incident.severity),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                incident.severity == HazardLevel.danger
                    ? Icons.local_fire_department
                    : Icons.air,
                size: 20,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _humanTitle(incident.title),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${incident.detail.isEmpty ? 'Tercatat otomatis' : incident.detail} • ${prettyDateTime(incident.time)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
        ),
      ),
    );
  }

  /// Rincian satu insiden. Hanya menampilkan yang benar-benar dicatat server
  /// (tabel incident_events); nilai sensor per insiden tidak disimpan.
  void _showDetail(BuildContext context) {
    final t = incident.time;
    String two(int n) => n.toString().padLeft(2, '0');
    final rows = <(IconData, String, String)>[
      (Icons.schedule, 'Waktu', '${prettyDateTime(t)}:${two(t.second)}'),
      (Icons.flag_outlined, 'Tingkat', incident.severity.label),
      (Icons.notes, 'Keterangan', incident.detail.isEmpty ? 'Tercatat otomatis' : incident.detail),
      (Icons.mode_fan_off_outlined, 'Exhaust fan', incident.fanTriggered ? 'Dipicu' : 'Tidak dipicu'),
      (Icons.campaign_outlined, 'Sirine', incident.sirenTriggered ? 'Dipicu' : 'Tidak dipicu'),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _humanTitle(incident.title),
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    color: ctx.hazardColor(incident.severity),
                  ),
            ),
            const SizedBox(height: 8),
            for (final (icon, label, value) in rows)
              ListTile(leading: Icon(icon), title: Text(label), subtitle: Text(value)),
          ],
        ),
      ),
    );
  }

  String _humanTitle(String raw) {
    switch (raw) {
      case 'SMOKE_DANGER':
        return 'Asap Pekat Terdeteksi';
      case 'SMOKE_WARNING':
        return 'Fluktuasi Asap Terdeteksi';
      case 'RATE_OF_RISE':
        return 'Lonjakan Suhu Cepat';
      default:
        return raw.replaceAll('_', ' ');
    }
  }
}
