import 'package:flutter/material.dart';

import '../../core/models/telemetry.dart';
import '../../core/network/api_client.dart';
import 'status_widgets.dart';

/// Judul yang bisa dibaca orang untuk kode kejadian dari server.
String incidentTitle(String raw) => switch (raw) {
      'SMOKE_DANGER' => 'Asap Pekat Terdeteksi',
      'SMOKE_WARNING' => 'Fluktuasi Asap Terdeteksi',
      'RATE_OF_RISE' => 'Lonjakan Suhu Cepat',
      _ => raw.replaceAll('_', ' '),
    };

/// Rincian satu insiden (Android dan web). Hanya menampilkan yang benar-benar
/// dicatat server (tabel incident_events); nilai sensor per insiden tidak disimpan.
Future<void> showIncidentDetail(BuildContext context, IncidentLog incident) {
  final t = incident.time;
  final seconds = t.second.toString().padLeft(2, '0');
  final rows = <(IconData, String, String)>[
    (Icons.schedule, 'Waktu', '${prettyDateTime(t)}:$seconds'),
    (Icons.flag_outlined, 'Tingkat', incident.severity.label),
    (Icons.notes, 'Keterangan', incident.detail.isEmpty ? 'Tercatat otomatis' : incident.detail),
    (Icons.mode_fan_off_outlined, 'Exhaust fan', incident.fanTriggered ? 'Dipicu' : 'Tidak dipicu'),
    (Icons.campaign_outlined, 'Sirine', incident.sirenTriggered ? 'Dipicu' : 'Tidak dipicu'),
  ];
  return showModalBottomSheet<void>(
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
            incidentTitle(incident.title),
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
