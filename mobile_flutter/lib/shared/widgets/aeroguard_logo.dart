import 'package:flutter/material.dart';

/// Logo AeroGuard (perisai + api) yang digambar langsung, tanpa file gambar.
///
/// Warna latar dan perisai diambil dari [ColorScheme], jadi logo otomatis
/// mengikuti tema terang/gelap (dan warna dinamis bila kelak dipakai).
/// Geometri sama dengan `tool/generate_icons.py` dan ikon launcher Android.
class AeroGuardLogo extends StatelessWidget {
  const AeroGuardLogo({super.key, this.size = 48});

  final double size;

  /// Warna api tetap oranye: maknanya "api", bukan aksen tema.
  static const flameColor = Color(0xFFFF8A00);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Logo AeroGuard',
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(background: scheme.primary, shield: scheme.onPrimary),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.background, required this.shield});

  final Color background;
  final Color shield;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(5.5 * s)),
      Paint()..color = background,
    );

    // Gambar di 74% kanvas, di tengah (sama seperti ikon web).
    const k = 0.74;
    canvas.translate(size.width * (1 - k) / 2, size.height * (1 - k) / 2);
    canvas.scale(s * k);

    final shieldPath = Path()
      ..moveTo(12, 2)
      ..lineTo(20, 5)
      ..lineTo(20, 11)
      ..cubicTo(20, 16.5, 16.6, 20.7, 12, 22)
      ..cubicTo(7.4, 20.7, 4, 16.5, 4, 11)
      ..lineTo(4, 5)
      ..close();
    final flamePath = Path()
      ..moveTo(12, 7.5)
      ..cubicTo(12.6, 9.6, 15.5, 11, 15.5, 14)
      ..cubicTo(15.5, 16.2, 13.9, 17.8, 12, 17.8)
      ..cubicTo(10.1, 17.8, 8.5, 16.2, 8.5, 14.2)
      ..cubicTo(8.5, 12.6, 9.4, 11.6, 10.3, 10.9)
      ..cubicTo(10.3, 12.1, 10.8, 12.9, 11.6, 13.2)
      ..cubicTo(11.2, 11.3, 11.4, 9.2, 12, 7.5)
      ..close();

    canvas.drawPath(shieldPath, Paint()..color = shield);
    canvas.drawPath(flamePath, Paint()..color = AeroGuardLogo.flameColor);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.background != background || old.shield != shield;
}
