import '../config/app_config.dart';

/// Three-state hazard model shared by every screen.
enum HazardLevel {
  safe,
  warning,
  danger;

  String get label => switch (this) {
        HazardLevel.safe => 'AMAN',
        HazardLevel.warning => 'WASPADA',
        HazardLevel.danger => 'BAHAYA',
      };

  static HazardLevel fromStatus(String? status) {
    switch ((status ?? '').toUpperCase()) {
      case 'BAHAYA':
      case 'DANGER':
        return HazardLevel.danger;
      case 'WASPADA':
      case 'WARNING':
      case 'SENSOR_ERROR': // sensor Device 1 lepas/rusak: jangan tampil AMAN
        return HazardLevel.warning;
      default:
        return HazardLevel.safe;
    }
  }
}

/// One telemetry row, either from MQTT (live) or from the demo generator.
class TelemetrySnapshot {
  const TelemetrySnapshot({
    required this.smokePpm,
    required this.airAqi,
    required this.temperature,
    required this.humidity,
    required this.level,
    this.fanOn = false,
    this.pumpOn = false,
    this.sirenOn = false,
    this.receivedAt,
  });

  final int smokePpm;
  final int airAqi;
  final double temperature;
  final double humidity;
  final HazardLevel level;
  final bool fanOn;
  final bool pumpOn;
  final bool sirenOn;
  final DateTime? receivedAt;

  static const empty = TelemetrySnapshot(
    smokePpm: 0,
    airAqi: 0,
    temperature: 0,
    humidity: 0,
    level: HazardLevel.safe,
  );
  TelemetrySnapshot copyWith({
    int? smokePpm,
    int? airAqi,
    double? temperature,
    double? humidity,
    HazardLevel? level,
    bool? fanOn,
    bool? pumpOn,
    bool? sirenOn,
    DateTime? receivedAt,
  }) {
    return TelemetrySnapshot(
      smokePpm: smokePpm ?? this.smokePpm,
      airAqi: airAqi ?? this.airAqi,
      temperature: temperature ?? this.temperature,
      humidity: humidity ?? this.humidity,
      level: level ?? this.level,
      fanOn: fanOn ?? this.fanOn,
      pumpOn: pumpOn ?? this.pumpOn,
      sirenOn: sirenOn ?? this.sirenOn,
      receivedAt: receivedAt ?? this.receivedAt,
    );
  }

  /// Derives the hazard level from the raw readings so a stale/missing
  /// `status` field from firmware never leaves the UI showing green.
  static HazardLevel classify({required double smoke, required double air, required double temp}) {
    if (smoke >= AppConfig.smokeDanger || air >= AppConfig.airDanger || temp >= AppConfig.tempDanger) {
      return HazardLevel.danger;
    }
    if (smoke >= AppConfig.smokeWarning || air >= AppConfig.airWarning || temp >= AppConfig.tempWarning) {
      return HazardLevel.warning;
    }
    return HazardLevel.safe;
  }

  /// Suhu 0 berarti paket climate belum diterima (topiknya terpisah dari asap).
  String get temperatureText =>
      temperature > 0 ? '${temperature.toStringAsFixed(1)}°C' : 'belum ada data';

  /// Ringkasan angka apa adanya, dipakai notifikasi dan banner alarm.
  String get readingsText => 'Asap $smokePpm PPM • api $airAqi% • suhu $temperatureText';

  /// Hanya menyebut sensor yang benar-benar melewati ambang bahaya. Status
  /// BAHAYA bisa datang dari node sensor walau angka terakhir sudah turun,
  /// jadi teksnya tidak boleh mengarang "asap pekat" / "suhu tinggi".
  String get dangerCause {
    final causes = [
      if (airAqi >= AppConfig.airDanger) 'Api terdeteksi ($airAqi%)',
      if (smokePpm >= AppConfig.smokeDanger) 'Asap pekat ($smokePpm PPM)',
      if (temperature >= AppConfig.tempDanger) 'Suhu tinggi ($temperatureText)',
    ];
    return causes.isEmpty ? 'Node sensor melaporkan status BAHAYA' : causes.join(', ');
  }

  bool get isStale {
    final at = receivedAt;
    if (at == null) return true;
    return DateTime.now().difference(at) > const Duration(seconds: 15);
  }
}

/// A single point of the history chart.
class TelemetryPoint {
  const TelemetryPoint({
    required this.time,
    required this.smoke,
    required this.temperature,
  });

  final DateTime time;
  final double smoke;
  final double temperature;

  factory TelemetryPoint.fromJson(Map<String, dynamic> json) {
    return TelemetryPoint(
      time: DateTime.tryParse('${json['recorded_at'] ?? ''}')?.toLocal() ?? DateTime.now(),
      smoke: _toDouble(json['smoke_adc']),
      temperature: _toDouble(json['temperature']),
    );
  }

  static double _toDouble(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
}

class IncidentLog {
  const IncidentLog({
    required this.title,
    required this.detail,
    required this.time,
    required this.severity,
    this.fanTriggered = false,
    this.sirenTriggered = false,
  });

  final bool fanTriggered;
  final bool sirenTriggered;
  final String title;
  final String detail;
  final DateTime time;
  final HazardLevel severity;

  factory IncidentLog.fromJson(Map<String, dynamic> json) {
    final severity = (json['severity'] ?? '').toString().toUpperCase();
    return IncidentLog(
      title: (json['event_type'] ?? 'Peristiwa').toString(),
      detail: (json['description'] ?? '').toString(),
      time: DateTime.tryParse('${json['created_at'] ?? ''}')?.toLocal() ?? DateTime.now(),
      severity: HazardLevel.fromStatus(severity == 'CRITICAL' ? 'BAHAYA' : severity),
      // MySQL mengirim TINYINT sebagai 0/1.
      fanTriggered: json['fan_triggered'] == 1 || json['fan_triggered'] == true,
      sirenTriggered: json['siren_triggered'] == 1 || json['siren_triggered'] == true,
    );
  }
}
