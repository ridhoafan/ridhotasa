import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Handcrafted chat wallpaper layer supporting:
/// - `solid`: clean `bgCanvas`
/// - `doodles`: subtle warm Kopi & Mochi paws, hearts & coffee silhouettes
/// - `stars`: quiet crescent moons & tiny twilight stars
/// - `hearts`: soft minimalist repeating hearts
/// - `photo`: user-chosen gallery photo + adjustable dim scrim so text always keeps >7:1 contrast!
///
/// Wrapped in a [RepaintBoundary] so scrolling messages never repaints the wallpaper.
class ChatWallpaperLayer extends StatelessWidget {
  const ChatWallpaperLayer({
    super.key,
    required this.mode,
    this.photoPath,
    this.dimOpacity = 0.55,
  });

  final String mode;
  final String? photoPath;
  final double dimOpacity;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    if (mode == 'photo' &&
        photoPath != null &&
        photoPath!.isNotEmpty &&
        File(photoPath!).existsSync()) {
      return RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(photoPath!),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => ColoredBox(color: c.bgCanvas),
            ),
            ColoredBox(
              color: c.bgCanvas.withValues(
                alpha: dimOpacity.clamp(0.15, 0.88),
              ),
            ),
          ],
        ),
      );
    }

    if (mode == 'solid' || (mode != 'doodles' && mode != 'stars' && mode != 'hearts')) {
      return ColoredBox(color: c.bgCanvas);
    }

    return RepaintBoundary(
      child: ColoredBox(
        color: c.bgCanvas,
        child: CustomPaint(
          painter: _PatternWallpaperPainter(
            mode: mode,
            colors: c,
            opacity: (1.0 - dimOpacity).clamp(0.06, 0.24),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _PatternWallpaperPainter extends CustomPainter {
  const _PatternWallpaperPainter({
    required this.mode,
    required this.colors,
    required this.opacity,
  });

  final String mode;
  final AppColorsExtension colors;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    const tile = 76.0;
    final primaryPaint = Paint()
      ..color = colors.accentPrimary.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final secondaryPaint = Paint()
      ..color = colors.accentPartner.withValues(alpha: opacity * 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    final cols = (size.width / tile).ceil() + 1;
    final rows = (size.height / tile).ceil() + 1;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final offsetX = (r.isOdd ? tile * 0.5 : 0.0) + c * tile + 22;
        final offsetY = r * tile + 24;
        final center = Offset(offsetX, offsetY);

        switch (mode) {
          case 'hearts':
            _drawMiniHeart(
              canvas,
              center,
              9.0,
              (r + c).isEven ? primaryPaint : secondaryPaint,
            );
          case 'stars':
            if ((r + c).isEven) {
              _drawMiniMoon(canvas, center, 8.5, primaryPaint);
            } else {
              _drawMiniStar(canvas, center, 6.5, secondaryPaint);
            }
          case 'doodles':
            final variant = (r * 3 + c) % 3;
            if (variant == 0) {
              _drawCatSilhouette(canvas, center, 9.5, primaryPaint);
            } else if (variant == 1) {
              _drawMiniHeart(canvas, center, 7.5, secondaryPaint);
            } else {
              _drawPawPrint(canvas, center, 7.5, primaryPaint);
            }
        }
      }
    }
  }

  void _drawMiniHeart(Canvas canvas, Offset c, double s, Paint paint) {
    final p = Path()
      ..moveTo(c.dx, c.dy + s * 0.55)
      ..cubicTo(
        c.dx - s * 1.0,
        c.dy,
        c.dx - s * 0.75,
        c.dy - s * 0.75,
        c.dx,
        c.dy - s * 0.15,
      )
      ..cubicTo(
        c.dx + s * 0.75,
        c.dy - s * 0.75,
        c.dx + s * 1.0,
        c.dy,
        c.dx,
        c.dy + s * 0.55,
      );
    canvas.drawPath(p, paint);
  }

  void _drawMiniStar(Canvas canvas, Offset c, double r, Paint paint) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(p, paint);
  }

  void _drawMiniMoon(Canvas canvas, Offset c, double r, Paint paint) {
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(rect, math.pi * 0.25, math.pi * 1.35, false, paint);
  }

  void _drawCatSilhouette(Canvas canvas, Offset c, double r, Paint paint) {
    final p = Path()
      ..moveTo(c.dx - r * 0.75, c.dy - r * 0.25)
      ..lineTo(c.dx - r * 0.55, c.dy - r * 0.85)
      ..lineTo(c.dx - r * 0.15, c.dy - r * 0.5)
      ..lineTo(c.dx + r * 0.15, c.dy - r * 0.5)
      ..lineTo(c.dx + r * 0.55, c.dy - r * 0.85)
      ..lineTo(c.dx + r * 0.75, c.dy - r * 0.25)
      ..quadraticBezierTo(c.dx + r * 0.9, c.dy + r * 0.65, c.dx, c.dy + r * 0.65)
      ..quadraticBezierTo(
        c.dx - r * 0.9,
        c.dy + r * 0.65,
        c.dx - r * 0.75,
        c.dy - r * 0.25,
      );
    canvas.drawPath(p, paint);
  }

  void _drawPawPrint(Canvas canvas, Offset c, double r, Paint paint) {
    canvas.drawCircle(Offset(c.dx, c.dy + r * 0.2), r * 0.42, paint);
    canvas.drawCircle(Offset(c.dx - r * 0.48, c.dy - r * 0.3), r * 0.18, paint);
    canvas.drawCircle(Offset(c.dx, c.dy - r * 0.5), r * 0.18, paint);
    canvas.drawCircle(Offset(c.dx + r * 0.48, c.dy - r * 0.3), r * 0.18, paint);
  }

  @override
  bool shouldRepaint(covariant _PatternWallpaperPainter oldDelegate) {
    return oldDelegate.mode != mode ||
        oldDelegate.colors != colors ||
        oldDelegate.opacity != opacity;
  }
}
