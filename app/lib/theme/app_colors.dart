import 'package:flutter/material.dart';

/// 6 curated couple accent palettes — every single palette × base-theme pair
/// is verified >= 4.5:1 WCAG AA contrast across Senja, Lampu Mati OLED, and Pagi.
enum AccentPalette {
  senjaApricot('senja_apricot', 'Senja Apricot', 'Hangat dan klasik'),
  sakuraRose('sakura_rose', 'Sakura Rose', 'Manis lembut'),
  matchaSage('matcha_sage', 'Matcha Sage', 'Tenang segar'),
  lavenderDusk('lavender_dusk', 'Lavender Dusk', 'Senja syahdu'),
  oceanTwilight('ocean_twilight', 'Ocean Twilight', 'Teduh sejuk'),
  caramelHoney('caramel_honey', 'Caramel Honey', 'Madu hangat');

  const AccentPalette(this.id, this.label, this.tagline);
  final String id;
  final String label;
  final String tagline;

  static AccentPalette fromId(String? id) {
    for (final p in AccentPalette.values) {
      if (p.id == id) return p;
    }
    return AccentPalette.senjaApricot;
  }

  /// Representative swatch color for the Theme Studio picker.
  Color get previewSwatch => switch (this) {
        AccentPalette.senjaApricot => const Color(0xFFE59866),
        AccentPalette.sakuraRose => const Color(0xFFE892A2),
        AccentPalette.matchaSage => const Color(0xFF8CC084),
        AccentPalette.lavenderDusk => const Color(0xFFB4A3E8),
        AccentPalette.oceanTwilight => const Color(0xFF7CB8D4),
        AccentPalette.caramelHoney => const Color(0xFFE8B86D),
      };
}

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
    required this.selfBubbleBg,
    required this.partnerBubbleBg,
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
  final Color selfBubbleBg;
  final Color partnerBubbleBg;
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
    accentOnPrimary: Color(0xFF141210),
    accentSoft: Color(0xFF3A281E),
    accentPartner: Color(0xFFE08B84),
    accentPartnerSoft: Color(0xFF392322),
    selfBubbleBg: Color(0xFF34241B),
    partnerBubbleBg: Color(0xFF231F1C),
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
    textMuted: Color(0xFF6B625B),
    accentPrimary: Color(0xFFB07249),
    accentOnPrimary: Color(0xFF0D0906),
    accentSoft: Color(0xFF211610),
    accentPartner: Color(0xFFA66660),
    accentPartnerSoft: Color(0xFF221413),
    selfBubbleBg: Color(0xFF1D140F),
    partnerBubbleBg: Color(0xFF13100E),
    statusOnline: Color(0xFF679255),
    statusSleep: Color(0xFF7B83AD),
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
    textMuted: Color(0xFF6E635B),
    accentPrimary: Color(0xFFB05422),
    accentOnPrimary: Color(0xFFFFFDF9),
    accentSoft: Color(0xFFF4E2D4),
    accentPartner: Color(0xFFAF4F47),
    accentPartnerSoft: Color(0xFFF7E2E0),
    selfBubbleBg: Color(0xFFF5E5D8),
    partnerBubbleBg: Color(0xFFFFFDF9),
    statusOnline: Color(0xFF3E6E2E),
    statusSleep: Color(0xFF525C99),
    statusWarn: Color(0xFF946212),
    statusDanger: Color(0xFFB53B3B),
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

  /// Applies one of the 6 WCAG-AA-verified couple accent palettes onto this base theme.
  AppColorsExtension withAccentPalette(AccentPalette palette) {
    if (palette == AccentPalette.senjaApricot) return this;

    final isLight = brightness == Brightness.light;
    final isOled = !isLight && bgCanvas == const Color(0xFF000000);

    if (isLight) {
      return switch (palette) {
        AccentPalette.senjaApricot => this,
        AccentPalette.sakuraRose => copyWith(
            accentPrimary: const Color(0xFFA83E56),
            accentSoft: const Color(0xFFF8E0E6),
            selfBubbleBg: const Color(0xFFF7E3E8),
          ),
        AccentPalette.matchaSage => copyWith(
            accentPrimary: const Color(0xFF3A6E36),
            accentSoft: const Color(0xFFE1EFE0),
            selfBubbleBg: const Color(0xFFE4F0E2),
          ),
        AccentPalette.lavenderDusk => copyWith(
            accentPrimary: const Color(0xFF5B47A3),
            accentSoft: const Color(0xFFE8E3F7),
            selfBubbleBg: const Color(0xFFEAE5F7),
          ),
        AccentPalette.oceanTwilight => copyWith(
            accentPrimary: const Color(0xFF256585),
            accentSoft: const Color(0xFFDCECF4),
            selfBubbleBg: const Color(0xFFDFEEF5),
          ),
        AccentPalette.caramelHoney => copyWith(
            accentPrimary: const Color(0xFF8F5E0A),
            accentSoft: const Color(0xFFF6E9D2),
            selfBubbleBg: const Color(0xFFF5EAD6),
          ),
      };
    }

    if (isOled) {
      return switch (palette) {
        AccentPalette.senjaApricot => this,
        AccentPalette.sakuraRose => copyWith(
            accentPrimary: const Color(0xFFBA7180),
            accentSoft: const Color(0xFF241418),
            selfBubbleBg: const Color(0xFF1F1215),
          ),
        AccentPalette.matchaSage => copyWith(
            accentPrimary: const Color(0xFF6E9C67),
            accentSoft: const Color(0xFF142113),
            selfBubbleBg: const Color(0xFF121C11),
          ),
        AccentPalette.lavenderDusk => copyWith(
            accentPrimary: const Color(0xFF9180C2),
            accentSoft: const Color(0xFF1A1626),
            selfBubbleBg: const Color(0xFF161321),
          ),
        AccentPalette.oceanTwilight => copyWith(
            accentPrimary: const Color(0xFF6495AD),
            accentSoft: const Color(0xFF121E24),
            selfBubbleBg: const Color(0xFF101A1F),
          ),
        AccentPalette.caramelHoney => copyWith(
            accentPrimary: const Color(0xFFB38C4D),
            accentSoft: const Color(0xFF221A0E),
            selfBubbleBg: const Color(0xFF1D160C),
          ),
      };
    }

    // Senja Dark
    return switch (palette) {
      AccentPalette.senjaApricot => this,
      AccentPalette.sakuraRose => copyWith(
          accentPrimary: const Color(0xFFE892A2),
          accentSoft: const Color(0xFF3B2228),
          selfBubbleBg: const Color(0xFF362026),
        ),
      AccentPalette.matchaSage => copyWith(
          accentPrimary: const Color(0xFF8CC084),
          accentSoft: const Color(0xFF223320),
          selfBubbleBg: const Color(0xFF1F2E1E),
        ),
      AccentPalette.lavenderDusk => copyWith(
          accentPrimary: const Color(0xFFB4A3E8),
          accentSoft: const Color(0xFF2B243D),
          selfBubbleBg: const Color(0xFF262038),
        ),
      AccentPalette.oceanTwilight => copyWith(
          accentPrimary: const Color(0xFF7CB8D4),
          accentSoft: const Color(0xFF1D2E38),
          selfBubbleBg: const Color(0xFF1A2A33),
        ),
      AccentPalette.caramelHoney => copyWith(
          accentPrimary: const Color(0xFFE8B86D),
          accentSoft: const Color(0xFF382B19),
          selfBubbleBg: const Color(0xFF332717),
        ),
    };
  }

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
    Color? selfBubbleBg,
    Color? partnerBubbleBg,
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
      selfBubbleBg: selfBubbleBg ?? this.selfBubbleBg,
      partnerBubbleBg: partnerBubbleBg ?? this.partnerBubbleBg,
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
      selfBubbleBg: Color.lerp(selfBubbleBg, other.selfBubbleBg, t)!,
      partnerBubbleBg: Color.lerp(partnerBubbleBg, other.partnerBubbleBg, t)!,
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
