import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/telemetry.dart';
import '../../../core/state/app_scope.dart';
import '../../../core/theme/aeroguard_theme.dart';
import '../../../shared/widgets/status_widgets.dart';

/// Full emergency screen. Reached from the Dashboard SOS button and shown
/// automatically (as a bottom sheet) by the shell when the hazard becomes
/// BAHAYA.
class AlertSosScreen extends StatelessWidget {
  const AlertSosScreen({super.key, this.asBottomSheet = false});

  final bool asBottomSheet;

  static const _damkarNumber = '113';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.live;
    final theme = Theme.of(context);
    final safety = context.safety;

    final content = SafeArea(
      top: !asBottomSheet,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (asBottomSheet)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PriorityBanner(level: state.level),
                  const SizedBox(height: 14),
                  _EmergencyIdentity(level: state.level),
                  const SizedBox(height: 14),
                  _SummaryCard(live: live),
                  const SizedBox(height: 14),
                  const _EvacuationGuide(),
                  if (state.isSnoozed) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.volume_off_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Alarm disenyapkan sementara. Kondisi BAHAYA tetap aktif sampai nilai sensor normal.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                ],
              ),
            ),
          ),
          // Garis pemisah: tombol darurat menetap, isi di atasnya bisa digulir.
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: safety.danger,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                  ),
                  onPressed: () => _callDamkar(context),
                  icon: const Icon(Icons.call, size: 20),
                  label: const Text('TELEPON DAMKAR SEKARANG (113)'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: safety.danger,
                    side: BorderSide(color: safety.danger.withValues(alpha: 0.5)),
                    minimumSize: const Size.fromHeight(50),
                  ),
                  onPressed: () async {
                    await state.snooze();
                    if (!context.mounted) return;
                    if (asBottomSheet) Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Alarm disenyapkan 5 menit. Status bahaya tetap aktif.'),
                      ),
                    );
                  },
                  child: const Text('HENINGKAN ALARM (SNOOZE 5 MENIT)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (asBottomSheet) {
      return Material(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    return Scaffold(body: SafeArea(child: content));
  }

  /// Membuka aplikasi telepon dengan nomor damkar sudah terisi; panggilan
  /// dimulai pengguna sendiri (tanpa izin CALL_PHONE, tidak menelepon otomatis).
  Future<void> _callDamkar(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri(scheme: 'tel', path: _damkarNumber));
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Tidak bisa membuka aplikasi telepon. Hubungi $_damkarNumber secara manual.')),
      );
    }
  }
}

/// Instruksi evakuasi singkat, ditampilkan langsung di bawah status peringatan.
class _EvacuationGuide extends StatelessWidget {
  const _EvacuationGuide();

  static const _steps = [
    'Tetap tenang, segera menjauh dari sumber api dan asap.',
    'Jangan gunakan lift, turun lewat tangga darurat.',
    'Merunduk di bawah asap, tutup hidung dan mulut dengan kain basah.',
    'Sentuh gagang pintu dengan punggung tangan; jika panas, jangan dibuka.',
    'Matikan listrik dan gas bila aman. Jangan kembali mengambil barang.',
    'Kumpul di titik aman, pastikan semua orang keluar, lalu hubungi 113.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.health_and_safety_outlined, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Panduan Evakuasi',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _steps.length; i++) _GuideStep(number: '${i + 1}', text: _steps[i]),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 11,
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Text(
              number,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

class _PriorityBanner extends StatelessWidget {
  const _PriorityBanner({required this.level});

  final HazardLevel level;

  @override
  Widget build(BuildContext context) {
    final color = context.hazardColor(level);
    final label = level == HazardLevel.danger
        ? 'PERINGATAN PRIORITAS TINGGI • DARURAT'
        : 'PERINGATAN PRIORITAS • ${level.label}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.hazardContainer(level),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmergencyIdentity extends StatelessWidget {
  const _EmergencyIdentity({required this.level});

  final HazardLevel level;

  @override
  Widget build(BuildContext context) {
    final safety = context.safety;
    final theme = Theme.of(context);
    final danger = level == HazardLevel.danger;

    return Column(
      children: [
        Semantics(
          label: 'Ikon peringatan kebakaran',
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: danger ? safety.dangerContainer : safety.warningContainer,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: danger ? safety.danger : safety.warning,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.local_fire_department,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          danger ? 'PERINGATAN KEBAKARAN\nTERDETEKSI!' : 'PERINGATAN ${level.label.toUpperCase()}',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: context.hazardColor(level),
            fontWeight: FontWeight.w800,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'Zona: Dapur & Ruang Utama',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.live});

  final TelemetrySnapshot live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safety = context.safety;

    final facts = [
      'Asap Pekat (${live.smokePpm} PPM) & Suhu Tinggi (${live.temperature.toStringAsFixed(1)}°C) Terdeteksi',
      live.fanOn
          ? 'Exhaust Fan Diaktifkan Otomatis (100%)'
          : 'Exhaust Fan belum aktif — periksa relay Node 2',
      live.sirenOn ? 'Sirine Buzzer 105dB Sedang Berbunyi' : 'Sirine siaga, dengarkan instruksi',
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: safety.dangerContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final fact in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Icon(Icons.circle, size: 6, color: safety.danger),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      fact,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
