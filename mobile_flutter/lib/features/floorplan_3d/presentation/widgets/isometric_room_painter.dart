import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/models/telemetry.dart';

/// Lightweight 2.5D cutaway of the monitored room.
///
/// Why a CustomPainter instead of a 3D engine: the brief allows an isometric
/// view, the whole scene is a handful of primitives, and this keeps the app
/// free of a multi-megabyte renderer. Upgrade path is a real glTF viewer when
/// the floor plan needs free rotation.
class IsometricRoomPainter extends CustomPainter {
  IsometricRoomPainter({
    required this.showSmoke,
    required this.showHeat,
    required this.showAirflow,
    required this.level,
    required this.fanOn,
  });

  final bool showSmoke;
  final bool showHeat;
  final bool showAirflow;
  final HazardLevel level;
  final bool fanOn;

  // Room extents in plan units (0..1 later scaled to the canvas).
  static const double _w = 100;
  static const double _d = 78;
  static const double _h = 46;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 190, size.height / 150);
    final origin = Offset(size.width / 2, size.height * 0.42);

    Offset iso(double x, double y, double z) {
      final sx = (x - y) * 0.866;
      final sy = (x + y) * 0.5 - z;
      return Offset(origin.dx + sx * scale, origin.dy + sy * scale);
    }

    Path quad(List<Offset> pts) => Path()..addPolygon(pts, true);

    // Canvas geometry for the room corners.
    final backLeftBottom = iso(0, 0, 0);
    final backRightBottom = iso(_w, 0, 0);
    final frontRightBottom = iso(_w, _d, 0);
    final frontLeftBottom = iso(0, _d, 0);
    final backLeftTop = iso(0, 0, _h);
    final backRightTop = iso(_w, 0, _h);
    final frontRightTop = iso(_w, _d, _h);

    // ---- Floor slab -------------------------------------------------------
    canvas.drawPath(
      quad([backLeftBottom, backRightBottom, frontRightBottom, frontLeftBottom]),
      Paint()..color = const Color(0xFFEAF1FD),
    );
    // Slab thickness (side face).
    final slabDrop = 8 * scale;
    canvas.drawPath(
      quad([
        frontLeftBottom,
        frontRightBottom,
        frontRightBottom.translate(0, slabDrop),
        frontLeftBottom.translate(0, slabDrop),
      ]),
      Paint()..color = const Color(0xFFD7E3F8),
    );

    // ---- Back walls -------------------------------------------------------
    canvas.drawPath(
      quad([backLeftBottom, backRightBottom, backRightTop, backLeftTop]),
      Paint()..color = const Color(0xFFF3F6FC),
    );
    canvas.drawPath(
      quad([backRightBottom, frontRightBottom, frontRightTop, backRightTop]),
      Paint()..color = const Color(0xFFE6EDFA),
    );

    // ---- Window on the back wall -----------------------------------------
    _wallQuad(canvas, iso, quad, zMin: 16, zMax: 34, x0: 12, x1: 44,
        paint: Paint()..color = const Color(0xFFCFE0FB));
    _wallQuad(canvas, iso, quad, zMin: 16, zMax: 34, x0: 12, x1: 44,
        paint: Paint()
          ..color = const Color(0xFF9CC0F3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * scale,
        inset: 1.5);
    // Mullion.
    _wallQuad(canvas, iso, quad, zMin: 16, zMax: 34, x0: 27.4, x1: 28.6,
        paint: Paint()..color = const Color(0xFFEAF1FD));

    // ---- Kitchen counter (right side wall) -------------------------------
    _box(canvas, iso, quad, x0: 62, x1: 88, y0: 6, y1: 26, z0: 8, z1: 22,
        top: const Color(0xFFDCE7F8), left: const Color(0xFFCBD9F0), right: const Color(0xFFBFCFE9));
    // Hob plate.
    _box(canvas, iso, quad, x0: 68, x1: 80, y0: 10, y1: 20, z0: 22, z1: 23,
        top: const Color(0xFFAFC2DE), left: const Color(0xFF9FB3D0), right: const Color(0xFF93A7C4));

    // ---- Rug --------------------------------------------------------------
    canvas.drawPath(
      quad([iso(14, 30, 0.4), iso(58, 30, 0.4), iso(58, 62, 0.4), iso(14, 62, 0.4)]),
      Paint()..color = const Color(0xFFE3F1E3),
    );

    // ---- Sofa -------------------------------------------------------------
    _box(canvas, iso, quad, x0: 16, x1: 40, y0: 34, y1: 50, z0: 0, z1: 8,
        top: const Color(0xFFFFFFFF), left: const Color(0xFFF0F2F6), right: const Color(0xFFE4E7EE));
    _box(canvas, iso, quad, x0: 16, x1: 40, y0: 32, y1: 37, z0: 8, z1: 18,
        top: const Color(0xFFFFFFFF), left: const Color(0xFFF0F2F6), right: const Color(0xFFE4E7EE));

    // ---- Coffee table -----------------------------------------------------
    _box(canvas, iso, quad, x0: 46, x1: 60, y0: 40, y1: 50, z0: 6, z1: 8,
        top: const Color(0xFFFFFFFF), left: const Color(0xFFF0F2F6), right: const Color(0xFFE4E7EE));

    // ---- Overlays ---------------------------------------------------------
    if (showHeat) {
      final heat = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF7043).withValues(alpha: 0.42),
            const Color(0xFFFF7043).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: iso(74, 16, 24), radius: 46 * scale));
      canvas.drawCircle(iso(74, 16, 24), 46 * scale, heat);
    }

    if (showSmoke) {
      final center = Offset(
        (iso(50, 34, 26).dx),
        iso(50, 34, 26).dy - 6 * scale,
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(
          center.translate(0, -i * 9 * scale),
          (10 + i * 7) * scale,
          Paint()
            ..color = (level == HazardLevel.danger
                    ? const Color(0xFFB3261E)
                    : const Color(0xFF8E9AAB))
                .withValues(alpha: 0.20 - i * 0.05),
        );
      }
    }

    if (showAirflow && fanOn) {
      final start = iso(88, 16, 20);
      final path = Path()..moveTo(start.dx, start.dy);
      path.cubicTo(
        start.dx + 26 * scale,
        start.dy + 10 * scale,
        start.dx + 4 * scale,
        start.dy + 34 * scale,
        start.dx - 26 * scale,
        start.dy + 44 * scale,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF2E7D32).withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * scale
          ..strokeCap = StrokeCap.round,
      );
      _arrowHead(canvas, path, scale, const Color(0xFF2E7D32));
    }

    // ---- Device pins ------------------------------------------------------
    _pin(canvas, iso(50, 34, 30), scale, const Color(0xFF1B6EF3), label: '1');
    _pin(canvas, iso(86, 22, 26), scale, const Color(0xFF15803D), icon: Icons.air);
  }

  // A vertical quad on the back wall plane (y = 0).
  void _wallQuad(
    Canvas canvas,
    Offset Function(double, double, double) iso,
    Path Function(List<Offset>) quad, {
    required double zMin,
    required double zMax,
    required double x0,
    required double x1,
    required Paint paint,
    double inset = 0,
  }) {
    canvas.drawPath(
      quad([
        iso(x0 + inset, 0.6, zMin + inset),
        iso(x1 - inset, 0.6, zMin + inset),
        iso(x1 - inset, 0.6, zMax - inset),
        iso(x0 + inset, 0.6, zMax - inset),
      ]),
      paint,
    );
  }

  // Draws a rectangular box: top, then the two visible side faces.
  void _box(
    Canvas canvas,
    Offset Function(double, double, double) iso,
    Path Function(List<Offset>) quad, {
    required double x0,
    required double x1,
    required double y0,
    required double y1,
    required double z0,
    required double z1,
    required Color top,
    required Color left,
    required Color right,
  }) {
    // Right face (constant x = x1).
    canvas.drawPath(
      quad([iso(x1, y0, z1), iso(x1, y1, z1), iso(x1, y1, z0), iso(x1, y0, z0)]),
      Paint()..color = right,
    );
    // Left face (constant y = y1).
    canvas.drawPath(
      quad([iso(x0, y1, z1), iso(x1, y1, z1), iso(x1, y1, z0), iso(x0, y1, z0)]),
      Paint()..color = left,
    );
    // Top.
    canvas.drawPath(
      quad([iso(x0, y0, z1), iso(x1, y0, z1), iso(x1, y1, z1), iso(x0, y1, z1)]),
      Paint()..color = top,
    );
  }

  void _arrowHead(Canvas canvas, Path path, double scale, Color color) {
    final metric = path.computeMetrics().first;
    final tangent = metric.getTangentForOffset(metric.length);
    if (tangent == null) return;
    final p = tangent.position;
    final angle = tangent.angle;
    const spread = 0.5;
    final size = 7 * scale;
    final path2 = Path()
      ..moveTo(p.dx, p.dy)
      ..lineTo(p.dx - size * math.cos(angle - spread), p.dy - size * math.sin(angle - spread))
      ..lineTo(p.dx - size * math.cos(angle + spread), p.dy - size * math.sin(angle + spread))
      ..close();
    canvas.drawPath(path2, Paint()..color = color);
  }

  void _pin(Canvas canvas, Offset center, double scale, Color color, {String? label, IconData? icon}) {
    final r = 13 * scale;
    canvas.drawCircle(center, r, Paint()..color = Colors.white);
    canvas.drawCircle(center, r, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * scale);
    canvas.drawCircle(center, r * 0.72, Paint()..color = color.withValues(alpha: 0.92));

    if (label != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: Colors.white,
            fontSize: 11 * scale.clamp(0.8, 1.6),
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    } else if (icon != null) {
      final iconTp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: 13 * scale.clamp(0.8, 1.6),
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      iconTp.paint(canvas, center - Offset(iconTp.width / 2, iconTp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant IsometricRoomPainter old) =>
      old.showSmoke != showSmoke ||
      old.showHeat != showHeat ||
      old.showAirflow != showAirflow ||
      old.level != level ||
      old.fanOn != fanOn;
}
