import 'dart:ui';

import 'package:flutter/material.dart';

/// Spatial rhythm, radii, touch targets, and adaptive layout tokens.
@immutable
class AppSpacingExtension extends ThemeExtension<AppSpacingExtension> {
  const AppSpacingExtension({
    this.xxs = 4,
    this.xs = 8,
    this.sm = 12,
    this.md = 16,
    this.lg = 24,
    this.xl = 32,
    this.xxl = 48,
    this.rSm = 8,
    this.rMd = 12,
    this.rLg = 18,
    this.rPill = 999,
    this.minTouchTarget = 48,
    this.desktopRailWidth = 252,
    this.desktopCompactRailWidth = 72,
    this.desktopChatDrawerWidth = 328,
    this.inspectorWidth = 344,
    this.chatMaxWidth = 860,
    this.pipSubtitleSafeBottom = 92,
  });

  final double xxs;
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;

  final double rSm;
  final double rMd;
  final double rLg;
  final double rPill;

  final double minTouchTarget;
  final double desktopRailWidth;
  final double desktopCompactRailWidth;
  final double desktopChatDrawerWidth;
  final double inspectorWidth;
  final double chatMaxWidth;
  final double pipSubtitleSafeBottom;

  static const AppSpacingExtension standard = AppSpacingExtension();

  BorderRadius get radiusSm => BorderRadius.circular(rSm);
  BorderRadius get radiusMd => BorderRadius.circular(rMd);
  BorderRadius get radiusLg => BorderRadius.circular(rLg);
  BorderRadius get radiusPill => BorderRadius.circular(rPill);

  @override
  AppSpacingExtension copyWith({
    double? xxs,
    double? xs,
    double? sm,
    double? md,
    double? lg,
    double? xl,
    double? xxl,
    double? rSm,
    double? rMd,
    double? rLg,
    double? rPill,
    double? minTouchTarget,
    double? desktopRailWidth,
    double? desktopCompactRailWidth,
    double? desktopChatDrawerWidth,
    double? inspectorWidth,
    double? chatMaxWidth,
    double? pipSubtitleSafeBottom,
  }) {
    return AppSpacingExtension(
      xxs: xxs ?? this.xxs,
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      xxl: xxl ?? this.xxl,
      rSm: rSm ?? this.rSm,
      rMd: rMd ?? this.rMd,
      rLg: rLg ?? this.rLg,
      rPill: rPill ?? this.rPill,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
      desktopRailWidth: desktopRailWidth ?? this.desktopRailWidth,
      desktopCompactRailWidth:
          desktopCompactRailWidth ?? this.desktopCompactRailWidth,
      desktopChatDrawerWidth:
          desktopChatDrawerWidth ?? this.desktopChatDrawerWidth,
      inspectorWidth: inspectorWidth ?? this.inspectorWidth,
      chatMaxWidth: chatMaxWidth ?? this.chatMaxWidth,
      pipSubtitleSafeBottom:
          pipSubtitleSafeBottom ?? this.pipSubtitleSafeBottom,
    );
  }

  @override
  AppSpacingExtension lerp(
    ThemeExtension<AppSpacingExtension>? other,
    double t,
  ) {
    if (other is! AppSpacingExtension) return this;
    return AppSpacingExtension(
      xxs: lerpDouble(xxs, other.xxs, t)!,
      xs: lerpDouble(xs, other.xs, t)!,
      sm: lerpDouble(sm, other.sm, t)!,
      md: lerpDouble(md, other.md, t)!,
      lg: lerpDouble(lg, other.lg, t)!,
      xl: lerpDouble(xl, other.xl, t)!,
      xxl: lerpDouble(xxl, other.xxl, t)!,
      rSm: lerpDouble(rSm, other.rSm, t)!,
      rMd: lerpDouble(rMd, other.rMd, t)!,
      rLg: lerpDouble(rLg, other.rLg, t)!,
      rPill: lerpDouble(rPill, other.rPill, t)!,
      minTouchTarget: lerpDouble(minTouchTarget, other.minTouchTarget, t)!,
      desktopRailWidth: lerpDouble(
        desktopRailWidth,
        other.desktopRailWidth,
        t,
      )!,
      desktopCompactRailWidth: lerpDouble(
        desktopCompactRailWidth,
        other.desktopCompactRailWidth,
        t,
      )!,
      desktopChatDrawerWidth: lerpDouble(
        desktopChatDrawerWidth,
        other.desktopChatDrawerWidth,
        t,
      )!,
      inspectorWidth: lerpDouble(inspectorWidth, other.inspectorWidth, t)!,
      chatMaxWidth: lerpDouble(chatMaxWidth, other.chatMaxWidth, t)!,
      pipSubtitleSafeBottom: lerpDouble(
        pipSubtitleSafeBottom,
        other.pipSubtitleSafeBottom,
        t,
      )!,
    );
  }
}
