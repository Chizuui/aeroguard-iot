import 'package:fl_chart/fl_chart.dart';

import '../../core/models/telemetry.dart';
import '../../core/network/api_client.dart';

/// Titik grafik riwayat dengan sumbu X = waktu (menit sejak titik pertama),
/// bukan nomor urut, supaya jeda 3 hari tidak tampil selebar jeda 2 jam.
///
/// Jeda yang jauh lebih lebar dari jarak titik biasa (device mati) diputus dengan
/// [FlSpot.nullSpot] agar garis tidak "menyambung" melewati periode tanpa data.
List<FlSpot> historySpots(
  List<TelemetryPoint> points,
  double Function(TelemetryPoint p) value,
) {
  if (points.isEmpty) return const [];
  final t0 = points.first.time;
  final steps = [
    for (var i = 1; i < points.length; i++)
      points[i].time.difference(points[i - 1].time).inSeconds,
  ]..sort();
  // Median jarak antar titik = lebar ember dari backend saat data rapat.
  final typical = steps.isEmpty ? 0 : steps[steps.length ~/ 2];

  final spots = <FlSpot>[];
  for (var i = 0; i < points.length; i++) {
    if (i > 0 && typical > 0) {
      final step = points[i].time.difference(points[i - 1].time).inSeconds;
      if (step > typical * 3) spots.add(FlSpot.nullSpot);
    }
    spots.add(FlSpot(points[i].time.difference(t0).inSeconds / 60, value(points[i])));
  }
  return spots;
}

/// Titik yang terpisah dari tetangganya tidak punya garis; tampilkan sebagai titik.
bool isIsolatedSpot(FlSpot spot, LineChartBarData bar) {
  final spots = bar.spots;
  final i = spots.indexOf(spot);
  bool empty(int j) => j < 0 || j >= spots.length || spots[j].isNull();
  return i >= 0 && empty(i - 1) && empty(i + 1);
}

/// Rentang sumbu X (menit) dan jarak label agar muncul sekitar 4-5 label.
({double maxX, double interval}) historyXAxis(List<TelemetryPoint> points) {
  final span = points.length < 2 ? 1.0 : points.last.time.difference(points.first.time).inSeconds / 60;
  final maxX = span <= 0 ? 1.0 : span;
  return (maxX: maxX, interval: maxX / 4);
}

/// Label waktu untuk nilai sumbu X (menit sejak titik pertama).
String historyXLabel(double minutes, List<TelemetryPoint> points) {
  final t0 = points.first.time;
  return axisTimeLabel(
    t0.add(Duration(seconds: (minutes * 60).round())),
    points.last.time.difference(t0),
  );
}
