import 'package:aeroguard_mobile/core/models/telemetry.dart';
import 'package:aeroguard_mobile/shared/widgets/history_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TelemetryPoint at(int minute, double smoke) => TelemetryPoint(
    time: DateTime(2026, 12, 7).add(Duration(minutes: minute)),
    smoke: smoke,
    temperature: 30,
  );

  test('garis selalu menyambung, satu titik per ember', () {
    // Ada jeda 3 hari, tetapi grafik tetap satu garis tanpa celah.
    final spots = historySpots([at(0, 1), at(10, 2), at(4340, 3)], (p) => p.smoke);
    expect(spots.map((s) => s.x), [0, 1, 2]);
    expect(spots.any((s) => s.isNull()), isFalse);
  });

  test('label sumbu X: tanggal bila data lebih dari 1 hari', () {
    final points = [at(0, 1), at(4340, 3)];
    expect(historyXLabel(0, points), '7 Des');
    expect(historyXLabel(1, [at(0, 1), at(90, 2)]), '01:30');
  });

  test('sumbu Y memakai angka bulat dan tidak memotong puncak', () {
    final y = niceAxis(1582);
    expect(y.step, 500);
    expect(y.max, 2000);
    expect(niceAxis(551).max, greaterThanOrEqualTo(551));
  });
}
