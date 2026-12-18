import 'package:flutter/material.dart';

import '../core/models/telemetry.dart';
import '../core/state/app_scope.dart';
import '../core/theme/aeroguard_theme.dart';

/// Banner peringatan permanen di bagian atas halaman saat status BAHAYA aktif.
class WebSosBanner extends StatelessWidget {
  const WebSosBanner({
    super.key,
    required this.onOpenDialog,
  });

  final VoidCallback onOpenDialog;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.level != HazardLevel.danger) return const SizedBox.shrink();

    final safety = context.safety;
    final live = state.live;

    return Material(
      color: safety.danger,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.local_fire_department, color: Colors.white, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'BAHAYA KEBAKARAN TERDETEKSI • ${live.readingsText}',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonal(
              onPressed: onOpenDialog,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: safety.danger,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              child: const Text('Panel Darurat'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dialog SOS real-time untuk peringatan BAHAYA di web dashboard.
Future<void> showWebSosDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _WebSosDialog(),
  );
}

class _WebSosDialog extends StatefulWidget {
  const _WebSosDialog();

  @override
  State<_WebSosDialog> createState() => _WebSosDialogState();
}

class _WebSosDialogState extends State<_WebSosDialog> {
  bool _fanBusy = false;
  HazardLevel? _lastLevel;

  Future<void> _toggleFan(bool target) async {
    setState(() => _fanBusy = true);
    final msg = await AppScope.read(context).setFan(target);
    if (!mounted) return;
    setState(() => _fanBusy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _testSiren() async {
    final msg = await AppScope.read(context).triggerSirenTest();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = state.live;
    final theme = Theme.of(context);
    final safety = context.safety;
    final isDanger = state.level == HazardLevel.danger;

    // Tutup sendiri saat status BERPINDAH ke AMAN. Dibuka manual saat sudah
    // aman (tombol "Buka Layar Peringatan SOS") tetap terbuka.
    final prev = _lastLevel;
    _lastLevel = state.level;
    if (prev != null && prev != HazardLevel.safe && state.level == HazardLevel.safe) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDanger ? safety.dangerContainer : safety.safeContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isDanger ? Icons.local_fire_department : Icons.shield_outlined,
                      color: isDanger ? safety.danger : safety.safe,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isDanger ? 'PERINGATAN DARURAT SOS' : 'Status Kembali Normal',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: isDanger ? safety.danger : safety.safe,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isDanger
                              ? 'Ambang bahaya terlampaui. Segera periksa ruangan.'
                              : 'Pembacaan sensor telah turun di bawah ambang bahaya.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: _SosMetric(label: 'Asap MQ-2', value: '${live.smokePpm} PPM')),
                        Expanded(child: _SosMetric(label: 'Sensor Api IR', value: '${live.airAqi} %')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: _SosMetric(label: 'Suhu DHT22', value: '${live.temperature.toStringAsFixed(1)} °C')),
                        Expanded(child: _SosMetric(label: 'Kelembapan', value: '${live.humidity.round()} %')),
                      ],
                    ),
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: _SosMetric(
                            label: 'Exhaust Fan',
                            value: state.fanOn ? 'ON' : 'OFF',
                          ),
                        ),
                        Expanded(
                          child: _SosMetric(
                            label: 'Sirine',
                            value: state.sirenOn ? 'BUNYI' : 'SIAGA',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (state.isAdmin) ...[
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _fanBusy ? null : () => _toggleFan(!state.fanOn),
                        icon: Icon(state.fanOn ? Icons.mode_fan_off : Icons.air),
                        label: Text(state.fanOn ? 'Matikan Kipas' : 'Nyalakan Kipas'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: state.sirenTesting ? null : _testSiren,
                        icon: const Icon(Icons.campaign_outlined),
                        label: Text(state.sirenTesting ? 'Menguji…' : 'Uji Sirine'),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hanya Admin yang dapat mengendalikan kipas atau sirine.',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      state.snooze();
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.snooze, size: 18),
                    label: const Text('Tunda 5 Menit'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Tutup'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SosMetric extends StatelessWidget {
  const _SosMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
