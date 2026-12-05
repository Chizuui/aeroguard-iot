import 'package:flutter/material.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/aeroguard_theme.dart';

extension HazardColors on BuildContext {
  Color hazardColor(HazardLevel level) => switch (level) {
        HazardLevel.safe => safety.safe,
        HazardLevel.warning => safety.warning,
        HazardLevel.danger => safety.danger,
      };

  Color hazardContainer(HazardLevel level) => switch (level) {
        HazardLevel.safe => safety.safeContainer,
        HazardLevel.warning => safety.warningContainer,
        HazardLevel.danger => safety.dangerContainer,
      };
}

/// Filled pill used for status labels ("Normal", "Waspada", "Bahaya").
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.level,
    this.icon,
    this.compact = false,
  });

  final String label;
  final HazardLevel level;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = context.hazardColor(level);
    final textStyle = (compact
            ? Theme.of(context).textTheme.labelSmall
            : Theme.of(context).textTheme.labelMedium)
        ?.copyWith(color: color, fontWeight: FontWeight.w700);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: context.hazardContainer(level),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 12 : 14, color: color),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: compact ? 5 : 6,
              height: compact ? 5 : 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin progress bar with a coloured fill and optional threshold marker.
class LevelBar extends StatelessWidget {
  const LevelBar({
    super.key,
    required this.ratio,
    required this.color,
    this.height = 5,
  });

  final double ratio;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: ratio.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

/// Section heading with optional trailing action.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Banner shown when the newest reading is older than the staleness window.
class StaleDataBanner extends StatelessWidget {
  const StaleDataBanner({super.key, required this.stale});

  final bool stale;

  @override
  Widget build(BuildContext context) {
    if (!stale) return const SizedBox.shrink();
    final safety = context.safety;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: safety.warningContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off_rounded, size: 18, color: safety.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Data terakhir > 15 detik lalu. Nilai mungkin sudah kedaluwarsa.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: safety.warning),
            ),
          ),
        ],
      ),
    );
  }
}
