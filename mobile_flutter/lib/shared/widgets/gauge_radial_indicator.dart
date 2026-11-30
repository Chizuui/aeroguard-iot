import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Semi-radial arc gauge used for MQ-2 (smoke) and the Flame Sensor (fire intensity).
///
/// The arc sweeps 180° left→right; the value is drawn under it so the widget
/// keeps a compact footprint inside a sensor card.
class GaugeRadialIndicator extends StatelessWidget {
  const GaugeRadialIndicator({
    super.key,
    required this.value,
    required this.max,
    required this.label,
    required this.unit,
    required this.color,
    this.warningThreshold,
    this.dangerThreshold,
    this.size = 128,
  });

  final double value;
  final double max;
  final String label;
  final String unit;
  final Color color;
  final double? warningThreshold;
  final double? dangerThreshold;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);

    return Semantics(
      label: '$label $value $unit',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size * 0.62,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: ratio),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (context, animatedRatio, _) {
                final animatedVal = (animatedRatio * max).round();
                return CustomPaint(
                  painter: _ArcGaugePainter(
                    ratio: animatedRatio,
                    color: color,
                    trackColor: theme.colorScheme.surfaceContainerHighest,
                    warningAt: warningThreshold == null ? null : (warningThreshold! / max).clamp(0.0, 1.0),
                    dangerAt: dangerThreshold == null ? null : (dangerThreshold! / max).clamp(0.0, 1.0),
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              animatedVal.toString(),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurface,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              unit,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ArcGaugePainter extends CustomPainter {
  _ArcGaugePainter({
    required this.ratio,
    required this.color,
    required this.trackColor,
    this.warningAt,
    this.dangerAt,
  });

  final double ratio;
  final Color color;
  final Color trackColor;
  final double? warningAt;
  final double? dangerAt;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height);
    final radius = math.min(size.width / 2, size.height) - 9;
    const stroke = 10.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    final active = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi, math.pi, false, track);
    if (ratio > 0) {
      canvas.drawArc(rect, math.pi, math.pi * ratio, false, active);
    }

    // Threshold ticks — a thin notch at warning and danger values.
    void tick(double at, Color tickColor) {
      final angle = math.pi + math.pi * at;
      final inner = Offset(
        center.dx + (radius - stroke) * math.cos(angle),
        center.dy + (radius - stroke) * math.sin(angle),
      );
      final outer = Offset(
        center.dx + (radius + stroke * 0.6) * math.cos(angle),
        center.dy + (radius + stroke * 0.6) * math.sin(angle),
      );
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = tickColor
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }

    final warn = warningAt;
    if (warn != null) tick(warn, trackColor.withValues(alpha: 0.9));
    final danger = dangerAt;
    if (danger != null) tick(danger, color.withValues(alpha: 0.5));
  }

  @override
  bool shouldRepaint(covariant _ArcGaugePainter old) =>
      old.ratio != ratio ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.warningAt != warningAt ||
      old.dangerAt != dangerAt;
}
