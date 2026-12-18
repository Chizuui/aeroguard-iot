import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';

import '../../core/models/telemetry.dart';
import '../../core/network/api_client.dart';

/// Titik grafik riwayat: satu titik per ember dari backend, berjarak rata dan
/// selalu menyambung (grafik garis biasa). Periode perangkat mati tidak digambar
/// sebagai celah; waktu tiap titik tetap terlihat di label dan tooltip.
List<FlSpot> historySpots(List<TelemetryPoint> points, double Function(TelemetryPoint p) value) => [
  for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), value(points[i])),
];

/// Batas sumbu X dan jarak label (sekitar 5 label).
({double maxX, double interval}) historyXAxis(List<TelemetryPoint> points) {
  final maxX = math.max(1, points.length - 1).toDouble();
  return (maxX: maxX, interval: math.max(1, (maxX / 4).ceil()).toDouble());
}

/// Label sumbu X: jam bila data dalam 1 hari, tanggal bila lebih.
String historyXLabel(double x, List<TelemetryPoint> points) {
  final i = x.round().clamp(0, points.length - 1);
  return axisTimeLabel(points[i].time, points.last.time.difference(points.first.time));
}

/// Sumbu Y dengan angka bulat (kelipatan 1, 2, 2.5, 5 x 10^n), sekitar 4 garis,
/// dan selalu di atas nilai tertinggi agar puncak tidak terpotong.
({double max, double step}) niceAxis(double maxValue) {
  final raw = math.max(maxValue, 1) / 4;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final step = [1, 2, 2.5, 5, 10].map((m) => m * mag).firstWhere((s) => s >= raw);
  return (max: (maxValue * 1.05 / step).ceil() * step, step: step);
}
