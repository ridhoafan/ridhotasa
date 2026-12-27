import 'package:flutter/material.dart';

/// Warm lamp-lit sanctuary palette for `ridhotasa`.
/// Zero default Material 3 purple, zero cold Discord blurple.
@immutable
class AppColorsExtension extends ThemeExtension<AppColorsExtension> {
  const AppColorsExtension({
    required this.brightness,
    required this.bgCanvas,
    required this.bgRail,
    required this.bgSurface,
    required this.bgSurfaceHover,
    required this.borderHairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accentPrimary,
    required this.accentOnPrimary,
    required this.accentSoft,
    required this.accentPartner,
    required this.accentPartnerSoft,
    required this.statusOnline,
    required this.statusSleep,
    required this.statusWarn,
    required this.statusDanger,
    required this.videoScrim,
    required this.videoScrimLight,
    required this.mascotKopiFur,
    required this.mascotKopiShade,
    required this.mascotMochiFur,
    required this.mascotMochiShade,
    required this.mascotBlush,
    required this.mascotInk,
    required this.mascotStar,
  });

  final Brightness brightness;
  final Color bgCanvas;
  final Color bgRail;
  final Color bgSurface;
  final Color bgSurfaceHover;
  final Color borderHairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accentPrimary;
  final Color accentOnPrimary;
  final Color accentSoft;
  final Color accentPartner;
  final Color accentPartnerSoft;
  final Color statusOnline;
  final Color statusSleep;
  final Color statusWarn;
  final Color statusDanger;
  final Color videoScrim;
  final Color videoScrimLight;
  final Color mascotKopiFur;
  final Color mascotKopiShade;
  final Color mascotMochiFur;
  final Color mascotMochiShade;
  final Color mascotBlush;
  final Color mascotInk;
  final Color mascotStar;

  /// Default Cozy Dark — "Senja" (Warm Roasted Espresso & Apricot Lamp-Light)
  static const AppColorsExtension senja = AppColorsExtension(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF141210),
    bgRail: Color(0xFF1A1715),
    bgSurface: Color(0xFF221E1B),
    bgSurfaceHover: Color(0xFF2B2622),
    borderHairline: Color(0xFF332D28),
    textPrimary: Color(0xFFF4EFEA),
    textSecondary: Color(0xFFB8AEA5),
    textMuted: Color(0xFF948A81),
    accentPrimary: Color(0xFFE59866),
    accentOnPrimary: Color(0xFF1A120D),
    accentSoft: Color(0xFF3A281E),
    accentPartner: Color(0xFFE08B84),
    accentPartnerSoft: Color(0xFF392322),
    statusOnline: Color(0xFF7FB069),
    statusSleep: Color(0xFF9FA8DA),
    statusWarn: Color(0xFFE8B86D),
    statusDanger: Color(0xFFE07070),
    videoScrim: Color(0xD9141210),
    videoScrimLight: Color(0x88141210),
    mascotKopiFur: Color(0xFFC88D5E),
    mascotKopiShade: Color(0xFF9F6A40),
    mascotMochiFur: Color(0xFFF4EAE0),
    mascotMochiShade: Color(0xFFDCCBC0),
    mascotBlush: Color(0xFFE6918A),
    mascotInk: Color(0xFF2E231D),
    mascotStar: Color(0xFFF2C97D),
  );

  /// OLED Sleep-Call Mode — "Lampu Mati" (True #000000 + Dimmed 2 AM Eyes)
  static const AppColorsExtension lampuMati = AppColorsExtension(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF000000),
    bgRail: Color(0xFF080706),
    bgSurface: Color(0xFF110E0C),
    bgSurfaceHover: Color(0xFF191512),
    borderHairline: Color(0xFF1E1A17),
    textPrimary: Color(0xFFA59A90),
    textSecondary: Color(0xFF857B72),
    textMuted: Color(0xFF5A524B),
    accentPrimary: Color(0xFFB07249),
    accentOnPrimary: Color(0xFF0D0906),
    accentSoft: Color(0xFF211610),
    accentPartner: Color(0xFF995D58),
    accentPartnerSoft: Color(0xFF221413),
    statusOnline: Color(0xFF679255),
    statusSleep: Color(0xFF666D91),
    statusWarn: Color(0xFFA6824A),
    statusDanger: Color(0xFFBC6363),
    videoScrim: Color(0xE6000000),
    videoScrimLight: Color(0x99000000),
    mascotKopiFur: Color(0xFF7A5539),
    mascotKopiShade: Color(0xFF593B25),
    mascotMochiFur: Color(0xFF8C847C),
    mascotMochiShade: Color(0xFF6E665F),
    mascotBlush: Color(0xFF8C5651),
    mascotInk: Color(0xFF1C1612),
    mascotStar: Color(0xFF9E8452),
  );

  /// Optional Daytime Warm Light — "Pagi" (Warm Linen Paper & Burnt Sienna)
  static const AppColorsExtension pagi = AppColorsExtension(
    brightness: Brightness.light,
    bgCanvas: Color(0xFFF8F4EE),
    bgRail: Color(0xFFF1EBE2),
    bgSurface: Color(0xFFFFFDF9),
    bgSurfaceHover: Color(0xFFEBE3D7),
    borderHairline: Color(0xFFE3DBD0),
    textPrimary: Color(0xFF241E1A),
    textSecondary: Color(0xFF5E544D),
    textMuted: Color(0xFF786D65),
    accentPrimary: Color(0xFFB05422),
    accentOnPrimary: Color(0xFFFFFDF9),
    accentSoft: Color(0xFFF4E2D4),
    accentPartner: Color(0xFFBD5D55),
    accentPartnerSoft: Color(0xFFF7E2E0),
    statusOnline: Color(0xFF4E803B),
    statusSleep: Color(0xFF5B65A3),
    statusWarn: Color(0xFFB0781E),
    statusDanger: Color(0xFFBF4242),
    videoScrim: Color(0xD9141210),
    videoScrimLight: Color(0x88141210),
    mascotKopiFur: Color(0xFFB57848),
    mascotKopiShade: Color(0xFF8D5830),
    mascotMochiFur: Color(0xFFFFF7EE),
    mascotMochiShade: Color(0xFFE8D8C9),
    mascotBlush: Color(0xFFE0837B),
    mascotInk: Color(0xFF2E231D),
    mascotStar: Color(0xFFE0A948),
  );

  @override
  AppColorsExtension copyWith({
    Brightness? brightness,
    Color? bgCanvas,
    Color? bgRail,
    Color? bgSurface,
    Color? bgSurfaceHover,
    Color? borderHairline,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accentPrimary,
    Color? accentOnPrimary,
    Color? accentSoft,
    Color? accentPartner,
    Color? accentPartnerSoft,
    Color? statusOnline,
    Color? statusSleep,
    Color? statusWarn,
    Color? statusDanger,
    Color? videoScrim,
    Color? videoScrimLight,
    Color? mascotKopiFur,
    Color? mascotKopiShade,
    Color? mascotMochiFur,
    Color? mascotMochiShade,
    Color? mascotBlush,
    Color? mascotInk,
    Color? mascotStar,
  }) {
    return AppColorsExtension(
      brightness: brightness ?? this.brightness,
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgRail: bgRail ?? this.bgRail,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSurfaceHover: bgSurfaceHover ?? this.bgSurfaceHover,
      borderHairline: borderHairline ?? this.borderHairline,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentOnPrimary: accentOnPrimary ?? this.accentOnPrimary,
      accentSoft: accentSoft ?? this.accentSoft,
      accentPartner: accentPartner ?? this.accentPartner,
      accentPartnerSoft: accentPartnerSoft ?? this.accentPartnerSoft,
      statusOnline: statusOnline ?? this.statusOnline,
      statusSleep: statusSleep ?? this.statusSleep,
      statusWarn: statusWarn ?? this.statusWarn,
      statusDanger: statusDanger ?? this.statusDanger,
      videoScrim: videoScrim ?? this.videoScrim,
      videoScrimLight: videoScrimLight ?? this.videoScrimLight,
      mascotKopiFur: mascotKopiFur ?? this.mascotKopiFur,
      mascotKopiShade: mascotKopiShade ?? this.mascotKopiShade,
      mascotMochiFur: mascotMochiFur ?? this.mascotMochiFur,
      mascotMochiShade: mascotMochiShade ?? this.mascotMochiShade,
      mascotBlush: mascotBlush ?? this.mascotBlush,
      mascotInk: mascotInk ?? this.mascotInk,
      mascotStar: mascotStar ?? this.mascotStar,
    );
  }

  @override
  AppColorsExtension lerp(ThemeExtension<AppColorsExtension>? other, double t) {
    if (other is! AppColorsExtension) return this;
    return AppColorsExtension(
      brightness: t < 0.5 ? brightness : other.brightness,
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgRail: Color.lerp(bgRail, other.bgRail, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSurfaceHover: Color.lerp(bgSurfaceHover, other.bgSurfaceHover, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentOnPrimary: Color.lerp(accentOnPrimary, other.accentOnPrimary, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentPartner: Color.lerp(accentPartner, other.accentPartner, t)!,
      accentPartnerSoft: Color.lerp(
        accentPartnerSoft,
        other.accentPartnerSoft,
        t,
      )!,
      statusOnline: Color.lerp(statusOnline, other.statusOnline, t)!,
      statusSleep: Color.lerp(statusSleep, other.statusSleep, t)!,
      statusWarn: Color.lerp(statusWarn, other.statusWarn, t)!,
      statusDanger: Color.lerp(statusDanger, other.statusDanger, t)!,
      videoScrim: Color.lerp(videoScrim, other.videoScrim, t)!,
      videoScrimLight: Color.lerp(videoScrimLight, other.videoScrimLight, t)!,
      mascotKopiFur: Color.lerp(mascotKopiFur, other.mascotKopiFur, t)!,
      mascotKopiShade: Color.lerp(mascotKopiShade, other.mascotKopiShade, t)!,
      mascotMochiFur: Color.lerp(mascotMochiFur, other.mascotMochiFur, t)!,
      mascotMochiShade: Color.lerp(
        mascotMochiShade,
        other.mascotMochiShade,
        t,
      )!,
      mascotBlush: Color.lerp(mascotBlush, other.mascotBlush, t)!,
      mascotInk: Color.lerp(mascotInk, other.mascotInk, t)!,
      mascotStar: Color.lerp(mascotStar, other.mascotStar, t)!,
    );
  }
}
