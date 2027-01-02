import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 10 curated IG-grade color filter presets implemented via GPU-accelerated
/// 4x5 [ColorFilter.matrix] transforms (zero per-frame CPU pixel loops).
enum PhotoFilterPreset {
  asli('Asli'),
  senja('Senja'),
  kodak('Kodak'),
  pastel('Pastel'),
  vintage('Vintage'),
  midnight('Midnight'),
  noir('Noir'),
  rosy('Rosy'),
  cinema('Cinema'),
  crisp('Crisp');

  const PhotoFilterPreset(this.label);
  final String label;

  List<double> get matrix => switch (this) {
        PhotoFilterPreset.asli => kIdentityColorMatrix,
        PhotoFilterPreset.senja => const <double>[
            1.16, 0.06, 0.00, 0, 10,
            0.04, 1.02, 0.00, 0, 2,
            0.00, 0.00, 0.84, 0, -8,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.kodak => const <double>[
            1.12, 0.04, -0.02, 0, 6,
            0.02, 1.06, 0.02, 0, 4,
            -0.02, 0.04, 0.90, 0, 8,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.pastel => const <double>[
            0.94, 0.08, 0.06, 0, 18,
            0.05, 0.95, 0.08, 0, 16,
            0.06, 0.06, 1.00, 0, 18,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.vintage => const <double>[
            0.92, 0.24, 0.08, 0, 8,
            0.12, 0.86, 0.06, 0, 4,
            0.06, 0.14, 0.68, 0, 6,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.midnight => const <double>[
            0.84, 0.00, 0.08, 0, -10,
            0.02, 0.90, 0.12, 0, -6,
            0.08, 0.10, 1.18, 0, 8,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.noir => const <double>[
            0.34, 0.66, 0.12, 0, -12,
            0.34, 0.66, 0.12, 0, -12,
            0.34, 0.66, 0.12, 0, -12,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.rosy => const <double>[
            1.14, 0.06, 0.06, 0, 8,
            0.04, 0.94, 0.04, 0, 2,
            0.06, 0.02, 1.02, 0, 6,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.cinema => const <double>[
            1.14, -0.02, -0.06, 0, -4,
            0.02, 1.02, 0.04, 0, -2,
            -0.04, 0.08, 1.12, 0, 2,
            0, 0, 0, 1, 0,
          ],
        PhotoFilterPreset.crisp => const <double>[
            1.16, 0.00, 0.00, 0, -10,
            0.00, 1.16, 0.00, 0, -10,
            0.00, 0.00, 1.18, 0, -8,
            0, 0, 0, 1, 0,
          ],
      };
}

const List<double> kIdentityColorMatrix = <double>[
  1, 0, 0, 0, 0,
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
];

/// Light adjustment values (`-1.0..1.0`, `0.0` = neutral).
@immutable
class PhotoLightAdjustments {
  const PhotoLightAdjustments({
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.saturation = 0.0,
    this.warmth = 0.0,
  });

  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;

  bool get isNeutral =>
      brightness.abs() < 0.001 &&
      contrast.abs() < 0.001 &&
      saturation.abs() < 0.001 &&
      warmth.abs() < 0.001;

  PhotoLightAdjustments copyWith({
    double? brightness,
    double? contrast,
    double? saturation,
    double? warmth,
  }) {
    return PhotoLightAdjustments(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      warmth: warmth ?? this.warmth,
    );
  }
}

/// Composes a filter preset (weighted by [intensity] `0..1`) with
/// Brightness, Contrast, Saturation, and Warmth into one 4x5 [ColorFilter] matrix.
List<double> buildCombinedColorMatrix({
  required PhotoFilterPreset preset,
  required double intensity,
  required PhotoLightAdjustments adjust,
}) {
  var m = _lerpMatrix(kIdentityColorMatrix, preset.matrix, intensity.clamp(0.0, 1.0));

  if (adjust.brightness.abs() > 0.001) {
    final b = adjust.brightness * 70.0;
    m = _multiplyColorMatrices(<double>[
      1, 0, 0, 0, b,
      0, 1, 0, 0, b,
      0, 0, 1, 0, b,
      0, 0, 0, 1, 0,
    ], m);
  }

  if (adjust.contrast.abs() > 0.001) {
    final c = (1.0 + adjust.contrast * 0.65).clamp(0.4, 1.8);
    final t = 128.0 * (1.0 - c);
    m = _multiplyColorMatrices(<double>[
      c, 0, 0, 0, t,
      0, c, 0, 0, t,
      0, 0, c, 0, t,
      0, 0, 0, 1, 0,
    ], m);
  }

  if (adjust.saturation.abs() > 0.001) {
    final s = (1.0 + adjust.saturation).clamp(0.0, 2.2);
    const rw = 0.2126;
    const gw = 0.7152;
    const bw = 0.0722;
    final inv = 1.0 - s;
    m = _multiplyColorMatrices(<double>[
      rw * inv + s, gw * inv, bw * inv, 0, 0,
      rw * inv, gw * inv + s, bw * inv, 0, 0,
      rw * inv, gw * inv, bw * inv + s, 0, 0,
      0, 0, 0, 1, 0,
    ], m);
  }

  if (adjust.warmth.abs() > 0.001) {
    final w = adjust.warmth;
    m = _multiplyColorMatrices(<double>[
      1.0 + w * 0.14, 0, 0, 0, w * 14.0,
      0, 1.0 + w * 0.03, 0, 0, w * 3.0,
      0, 0, 1.0 - w * 0.14, 0, -w * 14.0,
      0, 0, 0, 1, 0,
    ], m);
  }

  return m;
}

List<double> _lerpMatrix(List<double> a, List<double> b, double t) {
  return List<double>.generate(20, (i) => a[i] + (b[i] - a[i]) * t);
}

List<double> _multiplyColorMatrices(List<double> a, List<double> b) {
  final out = List<double>.filled(20, 0.0);
  for (var row = 0; row < 4; row++) {
    for (var col = 0; col < 5; col++) {
      var sum = 0.0;
      for (var k = 0; k < 4; k++) {
        sum += a[row * 5 + k] * b[k * 5 + col];
      }
      if (col == 4) {
        sum += a[row * 5 + 4];
      }
      out[row * 5 + col] = sum;
    }
  }
  return out;
}

/// Custom heart-shaped clipper for the Photo-on-Photo IG Cutout Sticker.
class HeartStickerClipper extends CustomClipper<Path> {
  const HeartStickerClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();
    path.moveTo(w * 0.5, h * 0.88);
    path.cubicTo(w * 0.06, h * 0.62, w * 0.02, h * 0.24, w * 0.27, h * 0.14);
    path.cubicTo(w * 0.40, h * 0.09, w * 0.48, h * 0.20, w * 0.50, h * 0.28);
    path.cubicTo(w * 0.52, h * 0.20, w * 0.60, h * 0.09, w * 0.73, h * 0.14);
    path.cubicTo(w * 0.98, h * 0.24, w * 0.94, h * 0.62, w * 0.50, h * 0.88);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Normalizes an angle in radians to `[-pi, pi]`.
double normalizeRadians(double angle) {
  var a = angle % (2 * math.pi);
  if (a > math.pi) a -= 2 * math.pi;
  if (a < -math.pi) a += 2 * math.pi;
  return a;
}
