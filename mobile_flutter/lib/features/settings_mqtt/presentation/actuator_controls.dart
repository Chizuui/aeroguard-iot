import 'package:flutter/material.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/aeroguard_theme.dart';

/// Baris kendali exhaust fan. Admin mendapat sakelar; viewer hanya melihat status.
class FanControlTile extends StatefulWidget {
  const FanControlTile({super.key, required this.state});
  final AppState state;

  @override
  State<FanControlTile> createState() => _FanControlTileState();
}

class _FanControlTileState extends State<FanControlTile> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    setState(() => _busy = true);
    final message = await widget.state.setFan(value);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = widget.state.fanOn;
    final admin = widget.state.isAdmin;

    return _ActuatorRow(
      icon: on ? Icons.air : Icons.mode_fan_off_outlined,
      active: on,
      title: 'Exhaust Fan (Relay)',
      subtitle: on ? 'Menyala' : 'Mati • otomatis menyala saat Bahaya',
      trailing: !admin
          ? _StatusChip(on: on, onLabel: 'ON', offLabel: 'OFF')
          : _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
              : Switch(value: on, onChanged: _toggle),
      theme: theme,
    );
  }
}

/// Baris sirine. Admin bisa menguji; viewer hanya melihat status.
class SirenControlTile extends StatelessWidget {
  const SirenControlTile({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = state.sirenOn;
    final busy = state.sirenTesting;

    return _ActuatorRow(
      icon: on ? Icons.campaign : Icons.campaign_outlined,
      active: on,
      title: 'Sirine Alarm Buzzer',
      subtitle: on ? 'Berbunyi sekarang' : 'Siaga • otomatis berbunyi saat Bahaya',
      trailing: !state.isAdmin
          ? _StatusChip(on: on, onLabel: 'BUNYI', offLabel: 'SIAGA')
          : OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final message = await state.triggerSirenTest();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                    },
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
              child: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Uji Sirine'),
            ),
      theme: theme,
    );
  }
}

class _ActuatorRow extends StatelessWidget {
  const _ActuatorRow({
    required this.icon,
    required this.active,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.theme,
  });

  final IconData icon;
  final bool active;
  final String title;
  final String subtitle;
  final Widget trailing;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          AnimatedContainer(
            duration: AeroGuardTheme.expressiveDuration,
            curve: AeroGuardTheme.expressiveCurve,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: active ? scheme.primary.withValues(alpha: 0.14) : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(active ? 999 : 12),
            ),
            child: Icon(icon, size: 22, color: active ? scheme.primary : scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.on, required this.onLabel, required this.offLabel});
  final bool on;
  final String onLabel;
  final String offLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: on ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        on ? onLabel : offLabel,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
