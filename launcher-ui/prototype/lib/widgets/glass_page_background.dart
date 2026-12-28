import 'package:flutter/material.dart';

/// Decorative gradient so the glass has something to refract/blur.
///
/// C8: background noise reduction — softer blobs, lower accent mix, plus a
/// flattening layer between the gradient and the blobs (dark `black@0.25`,
/// light `white@0.35`).
///
/// ROUND3 stage 1: extracted from `home_shell.dart` (unchanged pixels) so the
/// new full-screen pages pushed on top of the shell reuse the same backdrop
/// instead of inventing a second visual language.
class GlassPageBackground extends StatelessWidget {
  const GlassPageBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? <Color>[
                  const Color(0xFF05070A),
                  Color.alphaBlend(
                    accent.withValues(alpha: 0.14),
                    const Color(0xFF0A1018),
                  ),
                  const Color(0xFF07131B),
                ]
              : <Color>[
                  const Color(0xFFF2F6FC),
                  Color.alphaBlend(
                    accent.withValues(alpha: 0.12),
                    const Color(0xFFE8EFF8),
                  ),
                  const Color(0xFFEFF5F1),
                ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(
            color: dark
                ? Colors.black.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.35),
          ),
          const CustomPaint(painter: _BlobPainter()),
        ],
      ),
    );
  }
}

/// A few soft blobs: they make refraction and blur visible without any asset.
class _BlobPainter extends CustomPainter {
  const _BlobPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void blob(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final w = size.width;
    final h = size.height;
    // C8: alpha 0x55/0x44/0x44 → 0x33/0x2A/0x2A, radius 0.22/0.18/0.26 →
    // 0.26/0.22/0.30 (larger and softer, so refraction has no dirty edges).
    blob(Offset(w * 0.18, h * 0.22), w * 0.26, const Color(0x333D7BFF));
    blob(Offset(w * 0.82, h * 0.30), w * 0.22, const Color(0x2A00D0A0));
    blob(Offset(w * 0.62, h * 0.86), w * 0.30, const Color(0x2AFF7A45));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
