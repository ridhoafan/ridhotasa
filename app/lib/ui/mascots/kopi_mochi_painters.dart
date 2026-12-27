import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

enum MascotCharacter { kopi, mochi }

enum MascotMood {
  online,
  busy,
  nobar,
  sleep,
  offline,
  kangen,
  locket,
  reconnecting,
  gift,
}

enum EmptyMascotKind { chat, watchlist, memories, checklist, locket, reconnect }

/// Draws a single handcrafted cute companion character (**Kopi** the caramel
/// bear-cat or **Mochi** the cream bunny-cat) using theme palette tokens only.
class SingleMascotPainter extends CustomPainter {
  const SingleMascotPainter({
    required this.character,
    required this.mood,
    required this.colors,
    this.bobPhase = 0.0,
  });

  final MascotCharacter character;
  final MascotMood mood;
  final AppColorsExtension colors;
  final double bobPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width, size.height);
    final cx = size.width / 2;
    final cy = size.height * 0.54 + math.sin(bobPhase * math.pi * 2) * unit * 0.018;
    _drawCharacter(
      canvas: canvas,
      center: Offset(cx, cy),
      radius: unit * 0.34,
      character: character,
      mood: mood,
      colors: colors,
      phase: bobPhase,
    );
  }

  @override
  bool shouldRepaint(covariant SingleMascotPainter oldDelegate) {
    return oldDelegate.character != character ||
        oldDelegate.mood != mood ||
        oldDelegate.colors != colors ||
        oldDelegate.bobPhase != bobPhase;
  }
}

/// Draws **Kopi & Mochi** nestled side-by-side with a softly pulsing heart.
class PairMascotPainter extends CustomPainter {
  const PairMascotPainter({
    required this.colors,
    this.sleeping = false,
    this.pulse = 0.0,
  });

  final AppColorsExtension colors;
  final bool sleeping;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width * 0.58, size.height);
    final r = unit * 0.31;
    final baseY = size.height * 0.62;
    final breath = math.sin(pulse * math.pi * 2) * r * 0.04;

    // Soft cozy rug / pillow shadow underneath
    final rugPaint = Paint()
      ..color = sleeping
          ? colors.bgSurface
          : colors.accentSoft.withValues(alpha: 0.72);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, baseY + r * 0.78),
        width: r * 4.4,
        height: r * 0.85,
      ),
      rugPaint,
    );

    // Kopi on left
    _drawCharacter(
      canvas: canvas,
      center: Offset(size.width / 2 - r * 0.92, baseY + breath),
      radius: r,
      character: MascotCharacter.kopi,
      mood: sleeping ? MascotMood.sleep : MascotMood.online,
      colors: colors,
      phase: pulse,
    );

    // Mochi on right
    _drawCharacter(
      canvas: canvas,
      center: Offset(size.width / 2 + r * 0.92, baseY - breath * 0.7),
      radius: r * 0.96,
      character: MascotCharacter.mochi,
      mood: sleeping ? MascotMood.sleep : MascotMood.online,
      colors: colors,
      phase: pulse,
    );

    if (sleeping) {
      // Cozy shared blanket edge across bottom
      final blanketRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(size.width / 2, baseY + r * 0.56),
          width: r * 3.7,
          height: r * 0.78,
        ),
        Radius.circular(r * 0.42),
      );
      canvas.drawRRect(
        blanketRect,
        Paint()..color = colors.statusSleep.withValues(alpha: 0.34),
      );
      canvas.drawRRect(
        blanketRect,
        Paint()
          ..color = colors.borderHairline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );

      // Crescent moon top right + tiny star + floating zZz
      _drawCrescentMoon(
        canvas,
        Offset(size.width * 0.8, size.height * 0.2),
        r * 0.42,
        colors.statusSleep,
      );
      _drawSparkle(
        canvas,
        Offset(size.width * 0.22, size.height * 0.24),
        r * 0.16,
        colors.mascotStar,
      );
      _drawZzz(
        canvas,
        Offset(size.width * 0.52, size.height * 0.18 - breath * 1.4),
        r * 0.28,
        colors.statusSleep,
      );
    } else {
      // Floating warm terracotta heart between Kopi & Mochi
      final heartScale = 1.0 + math.sin(pulse * math.pi * 2) * 0.1;
      _drawHeart(
        canvas,
        Offset(size.width / 2, baseY - r * 1.18 - breath),
        r * 0.36 * heartScale,
        colors.accentPartner,
      );
      _drawSparkle(
        canvas,
        Offset(size.width / 2 - r * 1.7, baseY - r * 0.95),
        r * 0.16,
        colors.mascotStar,
      );
      _drawSparkle(
        canvas,
        Offset(size.width / 2 + r * 1.75, baseY - r * 0.85),
        r * 0.13,
        colors.accentPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(covariant PairMascotPainter oldDelegate) {
    return oldDelegate.colors != colors ||
        oldDelegate.sleeping != sleeping ||
        oldDelegate.pulse != pulse;
  }
}

/// Bespoke cute empty-state scenes for Chat, Watchlist, Memories, Checklist & Locket.
class EmptyScenePainter extends CustomPainter {
  const EmptyScenePainter({
    required this.kind,
    required this.colors,
    this.phase = 0.0,
  });

  final EmptyMascotKind kind;
  final AppColorsExtension colors;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width, size.height);
    final cx = size.width / 2;
    final cy = size.height * 0.58;
    final r = unit * 0.27;
    final floatY = math.sin(phase * math.pi * 2) * unit * 0.02;

    // Soft warm halo backdrop
    canvas.drawCircle(
      Offset(cx, cy - r * 0.08),
      r * 1.55,
      Paint()..color = colors.accentSoft.withValues(alpha: 0.45),
    );

    switch (kind) {
      case EmptyMascotKind.chat:
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx - r * 0.72, cy + r * 0.12),
          radius: r * 0.78,
          character: MascotCharacter.kopi,
          mood: MascotMood.online,
          colors: colors,
          phase: phase,
        );
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx + r * 0.72, cy + r * 0.12),
          radius: r * 0.76,
          character: MascotCharacter.mochi,
          mood: MascotMood.online,
          colors: colors,
          phase: phase,
        );
        _drawPaperPlane(
          canvas,
          Offset(cx, cy - r * 1.0 + floatY),
          r * 0.45,
          colors.accentPrimary,
          colors.mascotInk,
        );
      case EmptyMascotKind.watchlist:
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx, cy + r * 0.1),
          radius: r * 0.92,
          character: MascotCharacter.kopi,
          mood: MascotMood.nobar,
          colors: colors,
          phase: phase,
        );
        _drawSparkle(
          canvas,
          Offset(cx - r * 1.25, cy - r * 0.75 + floatY),
          r * 0.18,
          colors.mascotStar,
        );
        _drawSparkle(
          canvas,
          Offset(cx + r * 1.2, cy - r * 0.55 - floatY),
          r * 0.14,
          colors.accentPrimary,
        );
      case EmptyMascotKind.memories:
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx, cy + r * 0.1),
          radius: r * 0.92,
          character: MascotCharacter.mochi,
          mood: MascotMood.locket,
          colors: colors,
          phase: phase,
        );
        _drawHeart(
          canvas,
          Offset(cx + r * 1.05, cy - r * 0.72 + floatY),
          r * 0.26,
          colors.accentPartner,
        );
      case EmptyMascotKind.checklist:
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx, cy + r * 0.1),
          radius: r * 0.92,
          character: MascotCharacter.mochi,
          mood: MascotMood.busy,
          colors: colors,
          phase: phase,
        );
        _drawSparkle(
          canvas,
          Offset(cx + r * 1.15, cy - r * 0.7 + floatY),
          r * 0.18,
          colors.mascotStar,
        );
      case EmptyMascotKind.locket:
        // Polaroid frame with Mochi peeking happily inside
        final frameRect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy - r * 0.04 + floatY * 0.6),
            width: r * 2.1,
            height: r * 2.35,
          ),
          Radius.circular(r * 0.22),
        );
        canvas.drawRRect(frameRect, Paint()..color = colors.bgSurface);
        canvas.drawRRect(
          frameRect,
          Paint()
            ..color = colors.borderHairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        final innerRect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy - r * 0.24 + floatY * 0.6),
            width: r * 1.72,
            height: r * 1.5,
          ),
          Radius.circular(r * 0.14),
        );
        canvas.drawRRect(
          innerRect,
          Paint()..color = colors.accentSoft.withValues(alpha: 0.8),
        );
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx, cy - r * 0.08 + floatY * 0.6),
          radius: r * 0.62,
          character: MascotCharacter.mochi,
          mood: MascotMood.locket,
          colors: colors,
          phase: phase,
        );
        _drawHeart(
          canvas,
          Offset(cx + r * 0.95, cy - r * 1.05),
          r * 0.24,
          colors.accentPartner,
        );
      case EmptyMascotKind.reconnect:
        _drawCharacter(
          canvas: canvas,
          center: Offset(cx, cy + r * 0.14),
          radius: r * 0.9,
          character: MascotCharacter.kopi,
          mood: MascotMood.reconnecting,
          colors: colors,
          phase: phase,
        );
    }
  }

  @override
  bool shouldRepaint(covariant EmptyScenePainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.colors != colors ||
        oldDelegate.phase != phase;
  }
}

void _drawCharacter({
  required Canvas canvas,
  required Offset center,
  required double radius,
  required MascotCharacter character,
  required MascotMood mood,
  required AppColorsExtension colors,
  required double phase,
}) {
  final isKopi = character == MascotCharacter.kopi;
  final furColor = isKopi ? colors.mascotKopiFur : colors.mascotMochiFur;
  final shadeColor = isKopi ? colors.mascotKopiShade : colors.mascotMochiShade;
  final strokeWidth = math.max(1.3, radius * 0.065);

  final strokePaint = Paint()
    ..color = colors.mascotInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  // 1. Ears
  if (isKopi) {
    // Round cozy bear-cat ears
    for (final side in <double>[-1, 1]) {
      final earCenter = Offset(
        center.dx + side * radius * 0.64,
        center.dy - radius * 0.72,
      );
      canvas.drawCircle(earCenter, radius * 0.3, Paint()..color = furColor);
      canvas.drawCircle(
        earCenter,
        radius * 0.15,
        Paint()..color = colors.mascotBlush.withValues(alpha: 0.55),
      );
      canvas.drawCircle(earCenter, radius * 0.3, strokePaint);
    }
  } else {
    // Cute soft tilted bunny-cat ears for Mochi
    for (final side in <double>[-1, 1]) {
      canvas.save();
      canvas.translate(
        center.dx + side * radius * 0.48,
        center.dy - radius * 0.84,
      );
      canvas.rotate(side * 0.22);
      final earRect = Rect.fromCenter(
        center: Offset.zero,
        width: radius * 0.42,
        height: radius * 0.86,
      );
      canvas.drawOval(earRect, Paint()..color = furColor);
      canvas.drawOval(
        earRect.deflate(radius * 0.1),
        Paint()..color = colors.mascotBlush.withValues(alpha: 0.48),
      );
      canvas.drawOval(earRect, strokePaint);
      canvas.restore();
    }
  }

  // 2. Plump cozy head/body silhouette (squircle-oval)
  final bodyRect = Rect.fromCenter(
    center: center,
    width: radius * 2.08,
    height: radius * 1.84,
  );
  canvas.drawOval(bodyRect, Paint()..color = furColor);

  // Subtle lower cheek shading for warm handmade depth
  canvas.save();
  canvas.clipPath(Path()..addOval(bodyRect));
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(center.dx, center.dy + radius * 0.82),
      width: radius * 2.2,
      height: radius * 0.75,
    ),
    Paint()..color = shadeColor.withValues(alpha: 0.32),
  );
  canvas.restore();

  // Outline
  canvas.drawOval(bodyRect, strokePaint);

  // 3. Cute little scarf (Kopi) or tiny heart hair-clip (Mochi)
  if (isKopi) {
    final scarfRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + radius * 0.72),
        width: radius * 1.48,
        height: radius * 0.34,
      ),
      Radius.circular(radius * 0.2),
    );
    canvas.drawRRect(scarfRect, Paint()..color = colors.accentPrimary);
    canvas.drawRRect(scarfRect, strokePaint);
  } else {
    _drawHeart(
      canvas,
      Offset(center.dx + radius * 0.52, center.dy - radius * 0.64),
      radius * 0.2,
      colors.accentPartner,
    );
  }

  // 4. Rosy terracotta cheeks
  final blushPaint = Paint()..color = colors.mascotBlush.withValues(alpha: 0.62);
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(center.dx - radius * 0.52, center.dy + radius * 0.16),
      width: radius * 0.34,
      height: radius * 0.2,
    ),
    blushPaint,
  );
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(center.dx + radius * 0.52, center.dy + radius * 0.16),
      width: radius * 0.34,
      height: radius * 0.2,
    ),
    blushPaint,
  );

  // 5. Eyes & Mouth by Mood
  final eyeY = center.dy - radius * 0.05;
  final eyeDx = radius * 0.38;
  final eyeFill = Paint()..color = colors.mascotInk;

  if (mood == MascotMood.sleep) {
    // Closed peaceful happy sleep arcs
    for (final side in <double>[-1, 1]) {
      final arcRect = Rect.fromCenter(
        center: Offset(center.dx + side * eyeDx, eyeY),
        width: radius * 0.28,
        height: radius * 0.18,
      );
      canvas.drawArc(arcRect, 0.15, math.pi - 0.3, false, strokePaint);
    }
    // Tiny soft sleeping 'o' mouth
    canvas.drawCircle(
      Offset(center.dx, center.dy + radius * 0.22),
      radius * 0.06,
      strokePaint,
    );
  } else if (mood == MascotMood.kangen || mood == MascotMood.gift) {
    // Joyful curved '^ ^' happy eyes
    for (final side in <double>[-1, 1]) {
      final arcRect = Rect.fromCenter(
        center: Offset(center.dx + side * eyeDx, eyeY + radius * 0.05),
        width: radius * 0.28,
        height: radius * 0.22,
      );
      canvas.drawArc(arcRect, math.pi + 0.2, math.pi - 0.4, false, strokePaint);
    }
    _drawCatSmile(canvas, center, radius, strokePaint);
  } else {
    // Expressive glossy dot eyes
    for (final side in <double>[-1, 1]) {
      final eyeCenter = Offset(center.dx + side * eyeDx, eyeY);
      canvas.drawCircle(eyeCenter, radius * 0.115, eyeFill);
      // Warm eye glint sparkle
      canvas.drawCircle(
        Offset(eyeCenter.dx - radius * 0.035, eyeCenter.dy - radius * 0.04),
        radius * 0.038,
        Paint()..color = colors.mascotMochiFur,
      );
      if (mood == MascotMood.nobar) {
        canvas.drawCircle(
          Offset(eyeCenter.dx + radius * 0.035, eyeCenter.dy + radius * 0.035),
          radius * 0.025,
          Paint()..color = colors.mascotStar,
        );
      }
    }
    _drawCatSmile(canvas, center, radius, strokePaint);
  }

  // 6. Mood Props
  switch (mood) {
    case MascotMood.busy:
      // Tiny cute round glasses
      for (final side in <double>[-1, 1]) {
        canvas.drawCircle(
          Offset(center.dx + side * eyeDx, eyeY),
          radius * 0.23,
          strokePaint,
        );
      }
      canvas.drawLine(
        Offset(center.dx - eyeDx + radius * 0.23, eyeY),
        Offset(center.dx + eyeDx - radius * 0.23, eyeY),
        strokePaint,
      );
    case MascotMood.nobar:
      // Cozy striped popcorn bucket held in front-right
      final bucketCenter = Offset(
        center.dx + radius * 0.62,
        center.dy + radius * 0.62,
      );
      final bucket = Path()
        ..moveTo(bucketCenter.dx - radius * 0.34, bucketCenter.dy - radius * 0.2)
        ..lineTo(bucketCenter.dx + radius * 0.34, bucketCenter.dy - radius * 0.2)
        ..lineTo(bucketCenter.dx + radius * 0.25, bucketCenter.dy + radius * 0.35)
        ..lineTo(bucketCenter.dx - radius * 0.25, bucketCenter.dy + radius * 0.35)
        ..close();
      canvas.drawPath(bucket, Paint()..color = colors.accentPartner);
      canvas.drawPath(bucket, strokePaint);
      // Little fluffy popcorn puffs
      for (final dx in <double>[-0.18, 0.0, 0.18]) {
        canvas.drawCircle(
          Offset(bucketCenter.dx + dx * radius, bucketCenter.dy - radius * 0.26),
          radius * 0.12,
          Paint()..color = colors.mascotStar,
        );
      }
    case MascotMood.locket:
      // Mini Polaroid camera badge at bottom right
      final camRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx + radius * 0.62, center.dy + radius * 0.6),
          width: radius * 0.72,
          height: radius * 0.54,
        ),
        Radius.circular(radius * 0.12),
      );
      canvas.drawRRect(camRect, Paint()..color = colors.accentPrimary);
      canvas.drawRRect(camRect, strokePaint);
      canvas.drawCircle(
        camRect.center,
        radius * 0.15,
        Paint()..color = colors.bgCanvas,
      );
      canvas.drawCircle(
        camRect.center,
        radius * 0.06,
        Paint()..color = colors.mascotStar,
      );
    case MascotMood.gift:
      // Warm amber gift box with terracotta ribbon
      final giftCenter = Offset(
        center.dx + radius * 0.66,
        center.dy + radius * 0.58,
      );
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: giftCenter,
          width: radius * 0.66,
          height: radius * 0.56,
        ),
        Radius.circular(radius * 0.1),
      );
      canvas.drawRRect(box, Paint()..color = colors.accentPrimary);
      canvas.drawRRect(box, strokePaint);
      canvas.drawLine(
        Offset(giftCenter.dx, box.top),
        Offset(giftCenter.dx, box.bottom),
        Paint()
          ..color = colors.accentPartner
          ..strokeWidth = strokeWidth * 1.5,
      );
      canvas.drawLine(
        Offset(box.left, giftCenter.dy),
        Offset(box.right, giftCenter.dy),
        Paint()
          ..color = colors.accentPartner
          ..strokeWidth = strokeWidth * 1.5,
      );
    case MascotMood.reconnecting:
      // Little calm cloud & wavy signal arc overhead
      final cloudY = center.dy - radius * 1.18 + math.sin(phase * math.pi * 2) * 2;
      canvas.drawCircle(
        Offset(center.dx - radius * 0.22, cloudY),
        radius * 0.2,
        Paint()..color = colors.statusWarn.withValues(alpha: 0.85),
      );
      canvas.drawCircle(
        Offset(center.dx + radius * 0.05, cloudY - radius * 0.08),
        radius * 0.24,
        Paint()..color = colors.statusWarn,
      );
      canvas.drawCircle(
        Offset(center.dx + radius * 0.3, cloudY),
        radius * 0.18,
        Paint()..color = colors.statusWarn.withValues(alpha: 0.85),
      );
    case MascotMood.sleep:
      _drawZzz(
        canvas,
        Offset(center.dx + radius * 0.82, center.dy - radius * 0.82),
        radius * 0.28,
        colors.statusSleep,
      );
    case MascotMood.online:
    case MascotMood.offline:
    case MascotMood.kangen:
      break;
  }
}

void _drawCatSmile(
  Canvas canvas,
  Offset center,
  double radius,
  Paint strokePaint,
) {
  final y = center.dy + radius * 0.16;
  final path = Path()
    ..moveTo(center.dx - radius * 0.16, y)
    ..quadraticBezierTo(
      center.dx - radius * 0.08,
      y + radius * 0.12,
      center.dx,
      y + radius * 0.02,
    )
    ..quadraticBezierTo(
      center.dx + radius * 0.08,
      y + radius * 0.12,
      center.dx + radius * 0.16,
      y,
    );
  canvas.drawPath(path, strokePaint);
}

void _drawHeart(Canvas canvas, Offset center, double size, Color color) {
  final path = Path();
  final topY = center.dy - size * 0.25;
  path.moveTo(center.dx, center.dy + size * 0.6);
  path.cubicTo(
    center.dx - size * 1.1,
    center.dy + size * 0.05,
    center.dx - size * 0.85,
    topY - size * 0.6,
    center.dx,
    topY + size * 0.08,
  );
  path.cubicTo(
    center.dx + size * 0.85,
    topY - size * 0.6,
    center.dx + size * 1.1,
    center.dy + size * 0.05,
    center.dx,
    center.dy + size * 0.6,
  );
  canvas.drawPath(path, Paint()..color = color);
}

void _drawSparkle(Canvas canvas, Offset center, double r, Color color) {
  final path = Path()
    ..moveTo(center.dx, center.dy - r)
    ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
    ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
    ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
    ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r)
    ..close();
  canvas.drawPath(path, Paint()..color = color);
}

void _drawCrescentMoon(Canvas canvas, Offset center, double r, Color color) {
  canvas.saveLayer(
    Rect.fromCircle(center: center, radius: r * 1.5),
    Paint(),
  );
  canvas.drawCircle(center, r, Paint()..color = color);
  canvas.drawCircle(
    Offset(center.dx + r * 0.42, center.dy - r * 0.2),
    r * 0.85,
    Paint()..blendMode = BlendMode.clear,
  );
  canvas.restore();
}

void _drawZzz(Canvas canvas, Offset origin, double size, Color color) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.4, size * 0.14)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void drawZ(Offset pos, double s) {
    final p = Path()
      ..moveTo(pos.dx, pos.dy)
      ..lineTo(pos.dx + s, pos.dy)
      ..lineTo(pos.dx, pos.dy + s)
      ..lineTo(pos.dx + s, pos.dy + s);
    canvas.drawPath(p, paint);
  }

  drawZ(origin, size * 0.68);
  drawZ(Offset(origin.dx + size * 0.72, origin.dy - size * 0.56), size * 0.46);
}

void _drawPaperPlane(
  Canvas canvas,
  Offset center,
  double r,
  Color fill,
  Color ink,
) {
  final path = Path()
    ..moveTo(center.dx - r, center.dy + r * 0.15)
    ..lineTo(center.dx + r, center.dy - r * 0.45)
    ..lineTo(center.dx + r * 0.15, center.dy + r * 0.65)
    ..lineTo(center.dx - r * 0.05, center.dy + r * 0.18)
    ..close();
  canvas.drawPath(path, Paint()..color = fill);
  canvas.drawPath(
    path,
    Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round,
  );
}
