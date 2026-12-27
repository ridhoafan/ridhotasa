import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Typography roles for `ridhotasa`:
/// - Editorial warm serif for wordmark, greetings, sleep clock & memory dates
/// - Clean humanist sans for Indonesian UI & chat body
/// - Tabular monospace for call timers & hidden Tech Inspector
@immutable
class AppTypographyExtension extends ThemeExtension<AppTypographyExtension> {
  const AppTypographyExtension({
    required this.displayLg,
    required this.displayMd,
    required this.titleLg,
    required this.titleMd,
    required this.titleSm,
    required this.bodyMd,
    required this.bodySm,
    required this.labelMd,
    required this.labelSm,
    required this.overline,
    required this.monoLg,
    required this.monoMd,
    required this.monoSm,
  });

  final TextStyle displayLg;
  final TextStyle displayMd;
  final TextStyle titleLg;
  final TextStyle titleMd;
  final TextStyle titleSm;
  final TextStyle bodyMd;
  final TextStyle bodySm;
  final TextStyle labelMd;
  final TextStyle labelSm;
  final TextStyle overline;
  final TextStyle monoLg;
  final TextStyle monoMd;
  final TextStyle monoSm;

  static AppTypographyExtension fromColors(AppColorsExtension colors) {
    const editorialFallback = <String>['Georgia', 'Times New Roman', 'serif'];
    const uiFallback = <String>[
      'Segoe UI',
      'Roboto',
      'Noto Sans',
      'sans-serif',
    ];
    const monoFallback = <String>['Consolas', 'Roboto Mono', 'monospace'];

    return AppTypographyExtension(
      displayLg: TextStyle(
        fontFamily: 'Georgia',
        fontFamilyFallback: editorialFallback,
        fontSize: 28,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: -0.4,
        color: colors.textPrimary,
      ),
      displayMd: TextStyle(
        fontFamily: 'Georgia',
        fontFamilyFallback: editorialFallback,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: -0.25,
        color: colors.textPrimary,
      ),
      titleLg: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.2,
        color: colors.textPrimary,
      ),
      titleMd: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: colors.textPrimary,
      ),
      titleSm: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: colors.textPrimary,
      ),
      bodyMd: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 14.5,
        fontWeight: FontWeight.w400,
        height: 1.48,
        color: colors.textPrimary,
      ),
      bodySm: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: colors.textSecondary,
      ),
      labelMd: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: 0.1,
        color: colors.textPrimary,
      ),
      labelSm: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: 0.15,
        color: colors.textSecondary,
      ),
      overline: TextStyle(
        fontFamilyFallback: uiFallback,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.8,
        color: colors.textMuted,
      ),
      monoLg: TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: monoFallback,
        fontSize: 24,
        fontWeight: FontWeight.w500,
        height: 1.2,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: colors.textPrimary,
      ),
      monoMd: TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: monoFallback,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.35,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: colors.textPrimary,
      ),
      monoSm: TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: monoFallback,
        fontSize: 11.5,
        fontWeight: FontWeight.w400,
        height: 1.35,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: colors.textSecondary,
      ),
    );
  }

  @override
  AppTypographyExtension copyWith({
    TextStyle? displayLg,
    TextStyle? displayMd,
    TextStyle? titleLg,
    TextStyle? titleMd,
    TextStyle? titleSm,
    TextStyle? bodyMd,
    TextStyle? bodySm,
    TextStyle? labelMd,
    TextStyle? labelSm,
    TextStyle? overline,
    TextStyle? monoLg,
    TextStyle? monoMd,
    TextStyle? monoSm,
  }) {
    return AppTypographyExtension(
      displayLg: displayLg ?? this.displayLg,
      displayMd: displayMd ?? this.displayMd,
      titleLg: titleLg ?? this.titleLg,
      titleMd: titleMd ?? this.titleMd,
      titleSm: titleSm ?? this.titleSm,
      bodyMd: bodyMd ?? this.bodyMd,
      bodySm: bodySm ?? this.bodySm,
      labelMd: labelMd ?? this.labelMd,
      labelSm: labelSm ?? this.labelSm,
      overline: overline ?? this.overline,
      monoLg: monoLg ?? this.monoLg,
      monoMd: monoMd ?? this.monoMd,
      monoSm: monoSm ?? this.monoSm,
    );
  }

  @override
  AppTypographyExtension lerp(
    ThemeExtension<AppTypographyExtension>? other,
    double t,
  ) {
    if (other is! AppTypographyExtension) return this;
    return AppTypographyExtension(
      displayLg: TextStyle.lerp(displayLg, other.displayLg, t)!,
      displayMd: TextStyle.lerp(displayMd, other.displayMd, t)!,
      titleLg: TextStyle.lerp(titleLg, other.titleLg, t)!,
      titleMd: TextStyle.lerp(titleMd, other.titleMd, t)!,
      titleSm: TextStyle.lerp(titleSm, other.titleSm, t)!,
      bodyMd: TextStyle.lerp(bodyMd, other.bodyMd, t)!,
      bodySm: TextStyle.lerp(bodySm, other.bodySm, t)!,
      labelMd: TextStyle.lerp(labelMd, other.labelMd, t)!,
      labelSm: TextStyle.lerp(labelSm, other.labelSm, t)!,
      overline: TextStyle.lerp(overline, other.overline, t)!,
      monoLg: TextStyle.lerp(monoLg, other.monoLg, t)!,
      monoMd: TextStyle.lerp(monoMd, other.monoMd, t)!,
      monoSm: TextStyle.lerp(monoSm, other.monoSm, t)!,
    );
  }
}
