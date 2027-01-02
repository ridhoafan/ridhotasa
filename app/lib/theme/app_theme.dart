import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

export 'app_colors.dart';
export 'app_spacing.dart';
export 'app_typography.dart';

enum AppThemeMode {
  senja('Senja', 'Gelap hangat'),
  lampuMati('Lampu Mati', 'Hitam OLED buat tidur'),
  pagi('Pagi', 'Terang lembut');

  const AppThemeMode(this.label, this.description);
  final String label;
  final String description;
}

class ThemeController extends ValueNotifier<AppThemeMode> {
  ThemeController([
    super.initial = AppThemeMode.senja,
    AccentPalette initialAccent = AccentPalette.senjaApricot,
    double initialTextScale = 1.0,
  ])  : accent = ValueNotifier<AccentPalette>(initialAccent),
        textScale = ValueNotifier<double>(initialTextScale);

  final ValueNotifier<AccentPalette> accent;
  final ValueNotifier<double> textScale;

  AppThemeMode _previousBeforeSleep = AppThemeMode.senja;

  void setTheme(AppThemeMode mode) {
    if (mode != AppThemeMode.lampuMati) {
      _previousBeforeSleep = mode;
    }
    value = mode;
  }

  void setAccent(AccentPalette palette) {
    accent.value = palette;
  }

  void setTextScale(double scale) {
    textScale.value = scale.clamp(0.85, 1.25);
  }

  void enterSleepTheme() {
    if (value != AppThemeMode.lampuMati) {
      _previousBeforeSleep = value;
      value = AppThemeMode.lampuMati;
    }
  }

  void exitSleepTheme() {
    if (value == AppThemeMode.lampuMati) {
      value = _previousBeforeSleep;
    }
  }

  void cycleTheme() {
    final modes = AppThemeMode.values;
    final nextIndex = (modes.indexOf(value) + 1) % modes.length;
    setTheme(modes[nextIndex]);
  }

  @override
  void dispose() {
    accent.dispose();
    textScale.dispose();
    super.dispose();
  }
}

class AppTheme {
  const AppTheme._();

  static AppColorsExtension colorsFor(
    AppThemeMode mode, {
    AccentPalette accent = AccentPalette.senjaApricot,
  }) {
    final base = switch (mode) {
      AppThemeMode.senja => AppColorsExtension.senja,
      AppThemeMode.lampuMati => AppColorsExtension.lampuMati,
      AppThemeMode.pagi => AppColorsExtension.pagi,
    };
    return base.withAccentPalette(accent);
  }

  static ThemeData build(
    AppThemeMode mode, {
    AccentPalette accent = AccentPalette.senjaApricot,
  }) {
    final c = colorsFor(mode, accent: accent);
    final s = AppSpacingExtension.standard;
    final t = AppTypographyExtension.fromColors(c);

    final colorScheme = ColorScheme(
      brightness: c.brightness,
      primary: c.accentPrimary,
      onPrimary: c.accentOnPrimary,
      primaryContainer: c.accentSoft,
      onPrimaryContainer: c.textPrimary,
      secondary: c.accentPartner,
      onSecondary: c.accentOnPrimary,
      secondaryContainer: c.accentPartnerSoft,
      onSecondaryContainer: c.textPrimary,
      tertiary: c.statusSleep,
      onTertiary: c.accentOnPrimary,
      error: c.statusDanger,
      onError: c.accentOnPrimary,
      surface: c.bgCanvas,
      onSurface: c.textPrimary,
      surfaceContainerLowest: c.bgCanvas,
      surfaceContainerLow: c.bgRail,
      surfaceContainer: c.bgSurface,
      surfaceContainerHigh: c.bgSurfaceHover,
      surfaceContainerHighest: c.bgSurfaceHover,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderHairline,
      outlineVariant: c.borderHairline,
      shadow: Colors.black,
      scrim: c.videoScrim,
      inverseSurface: c.textPrimary,
      onInverseSurface: c.bgCanvas,
      inversePrimary: c.accentPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.bgCanvas,
      canvasColor: c.bgCanvas,
      dividerColor: c.borderHairline,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[c, s, t],
      textTheme: TextTheme(
        displayLarge: t.displayLg,
        displayMedium: t.displayMd,
        titleLarge: t.titleLg,
        titleMedium: t.titleMd,
        titleSmall: t.titleSm,
        bodyLarge: t.bodyMd,
        bodyMedium: t.bodyMd,
        bodySmall: t.bodySm,
        labelLarge: t.labelMd,
        labelMedium: t.labelSm,
        labelSmall: t.overline,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgCanvas,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: t.titleMd,
      ),
      dividerTheme: DividerThemeData(
        color: c.borderHairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accentPrimary,
          foregroundColor: c.accentOnPrimary,
          minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
          padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.sm),
          shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
          textStyle: t.labelMd,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
          padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.sm),
          side: BorderSide(color: c.borderHairline),
          shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
          textStyle: t.labelMd,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accentPrimary,
          minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
          padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
          shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
          textStyle: t.labelMd,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size(s.minTouchTarget, s.minTouchTarget),
          foregroundColor: c.textSecondary,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bgSurface,
        hintStyle: t.bodySm.copyWith(color: c.textMuted),
        contentPadding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.sm),
        border: OutlineInputBorder(
          borderRadius: s.radiusMd,
          borderSide: BorderSide(color: c.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: s.radiusMd,
          borderSide: BorderSide(color: c.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: s.radiusMd,
          borderSide: BorderSide(color: c.accentPrimary, width: 1.5),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.accentPrimary,
        inactiveTrackColor: c.borderHairline,
        thumbColor: c.accentPrimary,
        overlayColor: c.accentPrimary.withValues(alpha: 0.16),
        trackHeight: 6,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.accentOnPrimary;
          return c.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.accentPrimary;
          return c.bgSurfaceHover;
        }),
        trackOutlineColor: WidgetStateProperty.all(c.borderHairline),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(s.rLg)),
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: s.radiusLg,
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.bgSurface,
        contentTextStyle: t.bodySm.copyWith(color: c.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: s.radiusMd,
          side: BorderSide(color: c.borderHairline),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

extension RidhotasaThemeContext on BuildContext {
  AppColorsExtension get colors =>
      Theme.of(this).extension<AppColorsExtension>() ??
      AppColorsExtension.senja;

  AppSpacingExtension get space =>
      Theme.of(this).extension<AppSpacingExtension>() ??
      AppSpacingExtension.standard;

  AppTypographyExtension get text =>
      Theme.of(this).extension<AppTypographyExtension>() ??
      AppTypographyExtension.fromColors(colors);
}
