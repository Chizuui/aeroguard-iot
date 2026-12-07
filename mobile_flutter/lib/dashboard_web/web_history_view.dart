import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/models/telemetry.dart';
import '../core/network/api_client.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';
import '../shared/widgets/incident_detail.dart';
import '../shared/widgets/aeroguard_app_bar.dart';
import '../shared/widgets/status_widgets.dart';
import 'web_alert_helper.dart';

/// Halaman Riwayat Telemetri, Log Insiden, dan Export CSV untuk Web Dashboard.
/// Memakai endpoint yang sama dengan mobile (`history`, `summary`, `exportCsv`).
class WebHistoryView extends StatefulWidget {
  const WebHistoryView({super.key});

  @override
  State<WebHistoryView> createState() => _WebHistoryViewState();
}

class _WebHistoryViewState extends State<WebHistoryView> {
  static const _ranges = ['1h', '6h', '24h', '7d', '30d'];

  String _range = '24h';
  bool _loading = false;
  bool _exporting = false;
  String? _error;
  List<TelemetryPoint> _points = const [];
  HistorySummary _summary = HistorySummary.empty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    if (state.settings.demoMode) {
      setState(() {
        _loading = false;
        _error = null;
        _points = state.demoHistory;
        _summary = _buildDemoSummary(state.demoHistory);
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        state.api.history(range: _range, limit: 300),
        state.api.summary(range: _range),
      ]);
      if (!mounted) return;
      setState(() {
        _points = results[0] as List<TelemetryPoint>;
        _summary = results[1] as HistorySummary;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat riwayat: $e';
      });
    }
  }

  HistorySummary _buildDemoSummary(List<TelemetryPoint> pts) {
    if (pts.isEmpty) return HistorySummary.empty;
    var peakSmoke = 0.0;
    var sumSmoke = 0.0;
    var sumTemp = 0.0;
    for (final p in pts) {
      if (p.smoke > peakSmoke) peakSmoke = p.smoke;
      sumSmoke += p.smoke;
      sumTemp += p.temperature;
    }
    return HistorySummary(
      peakSmoke: peakSmoke,
      avgSmoke: sumSmoke / pts.length,
      avgTemperature: sumTemp / pts.length,
      sampleCount: pts.length,
      incidents: const [],
    );
  }

  Future<void> _exportCsv() async {
    final state = AppScope.read(context);
    if (state.settings.demoMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export CSV hanya tersedia pada mode Live server.')),
      );
      return;
    }
    setState(() => _exporting = true);
    try {
      final bytes = await state.api.exportCsv(range: _range);
      if (!mounted) return;
      if (bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tidak ada data CSV untuk diekspor.')),
        );
      } else {
        final dateStr = DateTime.now().toIso8601String().slice(0, 10);
        downloadCsvBytes(bytes, 'aeroguard_telemetry_${_range}_$dateStr.csv');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File CSV berhasil diunduh.')),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final safety = context.safety;
    final isDemo = state.settings.demoMode;
    final displayPoints = isDemo ? state.demoHistory : _points;
    final displaySummary = isDemo ? _buildDemoSummary(displayPoints) : _summary;

    return Scaffold(
      appBar: AeroGuardAppBar(
        title: 'Riwayat & Analitik',
        actions: [
          IconButton(
            tooltip: 'Muat ulang data',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<String>(
                      segments: [
                        for (final r in _ranges)
                          ButtonSegment(value: r, label: Text(r)),
                      ],
                      selected: {_range},
                      onSelectionChanged: (s) {
                        setState(() => _range = s.first);
                        _load();
                      },
                    ),
                    FilledButton.icon(
                      onPressed: _exporting ? null : _exportCsv,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Export CSV'),
                    ),
                  ],
                ),
                if (isDemo) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: safety.warningContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.science_outlined, size: 18, color: safety.warning),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Mode Demo aktif — grafik menampilkan data simulasi lokal. Beralih ke mode Live untuk melihat riwayat database.',
                            style: theme.textTheme.bodySmall?.copyWith(color: safety.warning),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: safety.dangerContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, size: 18, color: safety.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodySmall?.copyWith(color: safety.danger),
                          ),
                        ),
                        TextButton(onPressed: _load, child: const Text('Coba lagi')),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 720;
                    final cards = [
                      _KpiCard(
                        label: 'Puncak Asap',
                        value: '${displaySummary.peakSmoke.round()} PPM',
                        icon: Icons.trending_up,
                      ),
                      _KpiCard(
                        label: 'Rata-rata Asap',
                        value: '${displaySummary.avgSmoke.round()} PPM',
                        icon: Icons.air,
                      ),
                      _KpiCard(
                        label: 'Rata-rata Suhu',
                        value: '${displaySummary.avgTemperature.toStringAsFixed(1)} °C',
                        icon: Icons.thermostat,
                      ),
                      _KpiCard(
                        label: 'Total Sampel',
                        value: '${displaySummary.sampleCount}',
                        icon: Icons.dataset_outlined,
                      ),
                    ];
                    if (isNarrow) {
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final c in cards)
                            SizedBox(width: (constraints.maxWidth - 12) / 2, child: c),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        for (var i = 0; i < cards.length; i++) ...[
                          Expanded(child: cards[i]),
                          if (i < cards.length - 1) const SizedBox(width: 12),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Grafik Telemetri ($_range)',
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const Spacer(),
                            if (_loading)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 280,
                          child: displayPoints.length < 2
                              ? Center(
                                  child: Text(
                                    _loading
                                        ? 'Memuat data riwayat…'
                                        : 'Belum cukup data untuk menampilkan grafik.',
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
                                          reservedSize: 42,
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
                                          interval: (displayPoints.length / 5).clamp(1, 50).toDouble(),
                                          getTitlesWidget: (v, _) {
                                            final idx = v.round();
                                            if (idx < 0 || idx >= displayPoints.length) {
                                              return const SizedBox.shrink();
                                            }
                                            return Padding(
                                              padding: const EdgeInsets.only(top: 6),
                                              child: Text(
                                                axisTimeLabel(
                                                  displayPoints[idx].time,
                                                  displayPoints.last.time
                                                      .difference(displayPoints.first.time),
                                                ),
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
                                              const TextStyle(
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
                                          for (var i = 0; i < displayPoints.length; i++)
                                            FlSpot(i.toDouble(), displayPoints[i].smoke),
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
                                          for (var i = 0; i < displayPoints.length; i++)
                                            FlSpot(i.toDouble(), displayPoints[i].temperature),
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
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 900;
                    final incidentsCard = _IncidentsCard(incidents: displaySummary.incidents);
                    final samplesCard = _RecentSamplesCard(points: displayPoints);
                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: incidentsCard),
                          const SizedBox(width: 16),
                          Expanded(flex: 7, child: samplesCard),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        incidentsCard,
                        const SizedBox(height: 16),
                        samplesCard,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on String {
  String slice(int start, int end) => substring(start, end.clamp(start, length));
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}

class _IncidentsCard extends StatelessWidget {
  const _IncidentsCard({required this.incidents});
  final List<IncidentLog> incidents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Log Insiden (${incidents.length})',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (incidents.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Tidak ada insiden WASPADA/BAHAYA pada rentang waktu ini.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              SizedBox(
                height: 280,
                child: ListView.separated(
                  itemCount: incidents.length,
                  separatorBuilder: (_, _) => const Divider(height: 16),
                  itemBuilder: (context, i) {
                    final inc = incidents[i];
                    return InkWell(
                      onTap: () => showIncidentDetail(context, inc),
                      child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StatusPill(label: inc.severity.label, level: inc.severity, compact: true),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(incidentTitle(inc.title), style: theme.textTheme.labelLarge),
                              if (inc.detail.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  inc.detail,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 2),
                              Text(
                                prettyDateTime(inc.time),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentSamplesCard extends StatelessWidget {
  const _RecentSamplesCard({required this.points});
  final List<TelemetryPoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = points.reversed.take(50).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sampel Telemetri Terbaru (${rows.length})',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Belum ada sampel telemetri.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              SizedBox(
                height: 280,
                child: SingleChildScrollView(
                  child: DataTable(
                    columnSpacing: 20,
                    columns: const [
                      DataColumn(label: Text('Waktu')),
                      DataColumn(label: Text('Asap (PPM)'), numeric: true),
                      DataColumn(label: Text('Suhu (°C)'), numeric: true),
                      DataColumn(label: Text('Status')),
                    ],
                    rows: [
                      for (final p in rows)
                        DataRow(
                          cells: [
                            DataCell(Text(prettyDateTime(p.time))),
                            DataCell(Text('${p.smoke.round()}')),
                            DataCell(Text(p.temperature.toStringAsFixed(1))),
                            DataCell(
                              StatusPill(
                                label: TelemetrySnapshot.classify(
                                  smoke: p.smoke,
                                  air: 0,
                                  temp: p.temperature,
                                ).label,
                                level: TelemetrySnapshot.classify(
                                  smoke: p.smoke,
                                  air: 0,
                                  temp: p.temperature,
                                ),
                                compact: true,
                              ),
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
    );
  }
}
