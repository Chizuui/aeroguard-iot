import 'package:aeroguard_mobile/core/models/telemetry.dart';
import 'package:aeroguard_mobile/shared/widgets/history_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TelemetryPoint at(int minute, double smoke) => TelemetryPoint(
        time: DateTime(2026, 12, 7).add(Duration(minutes: minute)),
        smoke: smoke,
        temperature: 30,
      );

  test('sumbu X mengikuti waktu dan jeda panjang diputus', () {
    // Tiga titik rapat (tiap 10 menit), jeda 3 hari, lalu dua titik rapat.
    final points = [at(0, 1), at(10, 2), at(20, 3), at(4340, 4), at(4350, 5)];
    final spots = historySpots(points, (p) => p.smoke);

    expect(spots.length, 6); // 5 titik + 1 pemutus
    expect(spots[3].isNull(), isTrue);
    expect(spots[1].x, 10);
    expect(spots.last.x, 4350);
  });

  test('data rapat tanpa jeda tidak diputus', () {
    final points = [for (var i = 0; i < 10; i++) at(i * 2, i.toDouble())];
    expect(historySpots(points, (p) => p.smoke).any((s) => s.isNull()), isFalse);
  });
}
