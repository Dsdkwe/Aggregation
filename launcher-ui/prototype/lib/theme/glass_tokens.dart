import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import 'glass_role.dart';

/// Picks black or white for text sitting on [accent], by WCAG contrast.
///
/// (`ThemeData.estimateBrightnessForColor` is only a perception heuristic and
/// can pick a combination below 4.5:1 — e.g. white on `#3D7BFF` is 3.87:1.)
Color colorOnAccent(Color accent) {
  final double l = accent.computeLuminance();
  final double onWhite = 1.05 / (l + 0.05);
  final double onBlack = (l + 0.05) / 0.05;
  return onWhite >= onBlack ? Colors.white : Colors.black;
}

/// Radius / spacing scale of the v2 design system (C1: no more magic numbers).
@immutable
class GlassScale {
  const GlassScale._();

  static const double rXs = 10; // chips, small tags
  static const double rSm = 14; // non-pill buttons, inputs
  static const double rMd = 20; // card
  static const double rLg = 26; // panel
  static const double rXl = 32; // chrome: nav bar, floating pill
  static const double rFull = 999; // round buttons, switches

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;

  /// Page padding: landscape is only 360 dp tall, 16 dp wastes too much.
  static const double pagePadLandscape = 12;
  static const double pagePadPortrait = 16;

  static const double cardPad = 14;
  static const double cardGap = 12;
}

/// Design tokens for the glass layer, carried by [ThemeData.extensions].
///
/// A token set describes **one role at one quality tier**. The value stored in
/// `ThemeData.extensions` is the tier baseline ([GlassRole.chrome]); widgets
/// derive their own role via [forRole].
///
/// Presentation only: switching a theme must never change business behaviour.
@immutable
class GlassTokens extends ThemeExtension<GlassTokens> {
  const GlassTokens({
    required this.quality,
    required this.role,
    required this.brightness,
    required this.accent,
    required this.blurSigma,
    required this.refractPx,
    required this.dispersion,
    required this.rimColor,
    required this.panelRadius,
    required this.panelFill,
    required this.borderColor,
    required this.scrim,
    required this.innerShadow,
    required this.specular,
    required this.shadowColor,
    required this.shadowBlur,
    required this.shadowOffset,
    required this.animationDuration,
  });

  final GlassQuality quality;
  final GlassRole role;
  final Brightness brightness;
  final Color accent;

  /// Blur sigma (dp) for **this role**: chrome 20/14/8/0, panel 16/11.2/6.4/0,
  /// card / inner / solid 0.
  final double blurSigma;

  /// Tier baseline refraction displacement (Full = 9 dp, else 0). The role
  /// multiplier is applied inside `GlassEngine.refraction`.
  final double refractPx;

  /// Tier baseline chromatic dispersion (Full = 0.12, else 0). Role multiplier
  /// is applied inside `GlassEngine.refraction`.
  final double dispersion;

  /// Top highlight colour (also the shader's `uRimColor`).
  final Color rimColor;

  /// Corner radius = `role.radius` (rLg = 26 for panel).
  final double panelRadius;

  /// Fill colour (already includes the accent mix for chrome/panel).
  final Color panelFill;

  /// Side hairline: white on dark, **black on light** (v2 fixed a bug where
  /// light mode also used white, i.e. an invisible border).
  final Color borderColor;

  /// Scrim painted under the fill for card / inner (transparent elsewhere).
  final Color scrim;

  /// Bottom inner shadow of the glass slab.
  final Color innerShadow;

  /// 135° specular streak (transparent unless chrome/panel at Full/High).
  final Color specular;

  final Color shadowColor;
  final double shadowBlur;
  final Offset shadowOffset;

  final Duration animationDuration;

  static GlassTokens of(BuildContext context) {
    final tokens = Theme.of(context).extension<GlassTokens>();
    return tokens ?? fallback;
  }

  /// Used when a widget is rendered outside the app theme (e.g. in tests).
  static const GlassTokens fallback = GlassTokens(
    quality: GlassQuality.balanced,
    role: GlassRole.chrome,
    brightness: Brightness.dark,
    accent: Color(0xFF3D7BFF),
    blurSigma: 14,
    refractPx: 0,
    dispersion: 0,
    rimColor: Color(0x47FFFFFF),
    panelRadius: 26,
    panelFill: Color(0x57101418),
    borderColor: Color(0x38FFFFFF),
    scrim: Color(0x00000000),
    innerShadow: Color(0x0F000000),
    specular: Color(0x1AFFFFFF),
    shadowColor: Color(0x2E000000),
    shadowBlur: 18,
    shadowOffset: Offset(0, 6),
    animationDuration: Duration(milliseconds: 220),
  );

  /// Builds the tokens for one (quality tier × role × brightness × accent).
  factory GlassTokens.forQuality({
    required Brightness brightness,
    required Color accent,
    required GlassQuality quality,
    GlassRole role = GlassRole.chrome,
  }) =>
      GlassTokens.forRole(
        brightness: brightness,
        accent: accent,
        quality: quality,
        role: role,
      );

  factory GlassTokens.forRole({
    required Brightness brightness,
    required Color accent,
    required GlassQuality quality,
    required GlassRole role,
  }) {
    final bool dark = brightness == Brightness.dark;

    // 0 = full, 1 = balanced, 2 = lite, 3 = off (per doc §3 tables).
    final int t = switch (quality) {
      GlassQuality.full => 0,
      GlassQuality.balanced => 1,
      GlassQuality.lite => 2,
      GlassQuality.off => 3,
    };

    double pick(List<double> v) => v[t];

    // §3.1 blur sigma: 20 / 14 / 8 / 0 baseline, × role multiplier.
    final double blurBase = pick(const <double>[20, 14, 8, 0]);
    final double blurSigma = blurBase * role.blurMultiplier;

    // §3.2 refraction / dispersion: Full only, kept as the tier baseline —
    // the role multiplier lives in GlassEngine.refraction().
    final double refractPx =
        quality == GlassQuality.full ? 9 : 0; // doc: 9 (was 14)
    final double dispersion = quality == GlassQuality.full ? 0.12 : 0;

    // §3.3 fill alpha (dark / light) per role & tier.
    final List<double> fillDark = switch (role) {
      GlassRole.chrome => const <double>[0.30, 0.34, 0.38, 0.78],
      GlassRole.panel => const <double>[0.38, 0.42, 0.46, 0.82],
      GlassRole.card => const <double>[0.50, 0.52, 0.54, 0.86],
      GlassRole.inner => const <double>[0.58, 0.58, 0.60, 0.88],
      GlassRole.solid => const <double>[0.92, 0.92, 0.92, 0.94],
    };
    final List<double> fillLight = switch (role) {
      GlassRole.chrome => const <double>[0.44, 0.48, 0.52, 0.90],
      GlassRole.panel => const <double>[0.54, 0.58, 0.62, 0.92],
      GlassRole.card => const <double>[0.66, 0.68, 0.70, 0.94],
      GlassRole.inner => const <double>[0.74, 0.74, 0.76, 0.96],
      GlassRole.solid => const <double>[0.97, 0.97, 0.97, 0.98],
    };
    final double fillAlpha = pick(dark ? fillDark : fillLight);

    // §3.3 accent mix: chrome 0.06, panel 0.03, card / inner 0 (neutral).
    final double accentMix = switch (role) {
      GlassRole.chrome => 0.06,
      GlassRole.panel => 0.03,
      GlassRole.card => 0.0,
      GlassRole.inner => 0.0,
      GlassRole.solid => 0.0,
    };

    final Color baseColor = dark ? const Color(0xFF101418) : Colors.white;
    final Color fill = accentMix == 0
        ? baseColor.withValues(alpha: fillAlpha)
        : Color.alphaBlend(
            accent.withValues(alpha: accentMix),
            baseColor.withValues(alpha: fillAlpha),
          );

    // §3.4 top highlight alpha.
    final double rimAlpha = switch (role) {
      GlassRole.chrome => pick(const <double>[0.34, 0.28, 0.20, 0.12]),
      GlassRole.panel => pick(const <double>[0.30, 0.24, 0.18, 0.10]),
      GlassRole.card => pick(const <double>[0.22, 0.20, 0.16, 0.08]),
      GlassRole.inner => 0.14,
      GlassRole.solid => 0.0,
    };

    // §3.4 side hairline alpha: white on dark, black on light.
    final double edgeAlpha = dark
        ? switch (role) {
            GlassRole.chrome => pick(const <double>[0.22, 0.18, 0.14, 0.10]),
            GlassRole.panel => pick(const <double>[0.20, 0.16, 0.12, 0.09]),
            GlassRole.card => pick(const <double>[0.16, 0.14, 0.11, 0.08]),
            GlassRole.inner => 0.10,
            GlassRole.solid => 0.0,
          }
        : switch (role) {
            GlassRole.chrome => pick(const <double>[0.08, 0.07, 0.06, 0.05]),
            GlassRole.panel => pick(const <double>[0.07, 0.06, 0.05, 0.04]),
            GlassRole.card => pick(const <double>[0.06, 0.05, 0.05, 0.04]),
            GlassRole.inner => 0.05,
            GlassRole.solid => 0.0,
          };

    // §4 contrast scrim: card 0.10, inner 0.16, nothing for chrome/panel.
    final double scrimAlpha = switch (role) {
      GlassRole.card => 0.10,
      GlassRole.inner => 0.16,
      _ => 0.0,
    };
    final Color scrim = (dark ? Colors.black : Colors.white)
        .withValues(alpha: scrimAlpha);

    // §3.5 layer ② bottom inner shadow.
    final Color innerShadow = role == GlassRole.solid
        ? const Color(0x00000000)
        : Colors.black.withValues(alpha: dark ? 0.06 : 0.04);

    // §3.5 layer ④ specular: chrome / panel at Full or High only.
    final bool hasSpecular = role.createsBackdrop &&
        (quality == GlassQuality.full || quality == GlassQuality.balanced);
    final Color specular =
        hasSpecular ? Colors.white.withValues(alpha: 0.10) : const Color(0x00000000);

    // §3.5 layer ③ outer shadow: chrome / panel only.
    final bool hasShadow = role.createsBackdrop;

    return GlassTokens(
      quality: quality,
      role: role,
      brightness: brightness,
      accent: accent,
      blurSigma: blurSigma,
      refractPx: refractPx,
      dispersion: dispersion,
      rimColor: Colors.white.withValues(alpha: rimAlpha),
      panelRadius: role.radius,
      panelFill: fill,
      borderColor: (dark ? Colors.white : Colors.black)
          .withValues(alpha: edgeAlpha),
      scrim: scrim,
      innerShadow: innerShadow,
      specular: specular,
      shadowColor: hasShadow
          ? Colors.black.withValues(alpha: dark ? 0.18 : 0.10)
          : const Color(0x00000000),
      shadowBlur: dark ? 18 : 12,
      shadowOffset: dark ? const Offset(0, 6) : const Offset(0, 4),
      animationDuration: const Duration(milliseconds: 220),
    );
  }

  /// The same tier, re-derived for another role.
  GlassTokens withRole(GlassRole other) => other == role
      ? this
      : GlassTokens.forRole(
          brightness: brightness,
          accent: accent,
          quality: quality,
          role: other,
        );

  /// Outer elevation shadows (empty for card / inner / solid).
  List<BoxShadow> get boxShadows => shadowColor.a == 0
      ? const <BoxShadow>[]
      : <BoxShadow>[
          BoxShadow(
            color: shadowColor,
            blurRadius: shadowBlur,
            offset: shadowOffset,
          ),
        ];

  @override
  GlassTokens copyWith({
    GlassQuality? quality,
    GlassRole? role,
    Brightness? brightness,
    Color? accent,
    double? blurSigma,
    double? refractPx,
    double? dispersion,
    Color? rimColor,
    double? panelRadius,
    Color? panelFill,
    Color? borderColor,
    Color? scrim,
    Color? innerShadow,
    Color? specular,
    Color? shadowColor,
    double? shadowBlur,
    Offset? shadowOffset,
    Duration? animationDuration,
  }) {
    return GlassTokens(
      quality: quality ?? this.quality,
      role: role ?? this.role,
      brightness: brightness ?? this.brightness,
      accent: accent ?? this.accent,
      blurSigma: blurSigma ?? this.blurSigma,
      refractPx: refractPx ?? this.refractPx,
      dispersion: dispersion ?? this.dispersion,
      rimColor: rimColor ?? this.rimColor,
      panelRadius: panelRadius ?? this.panelRadius,
      panelFill: panelFill ?? this.panelFill,
      borderColor: borderColor ?? this.borderColor,
      scrim: scrim ?? this.scrim,
      innerShadow: innerShadow ?? this.innerShadow,
      specular: specular ?? this.specular,
      shadowColor: shadowColor ?? this.shadowColor,
      shadowBlur: shadowBlur ?? this.shadowBlur,
      shadowOffset: shadowOffset ?? this.shadowOffset,
      animationDuration: animationDuration ?? this.animationDuration,
    );
  }

  @override
  GlassTokens lerp(ThemeExtension<GlassTokens>? other, double t) {
    if (other is! GlassTokens) {
      return this;
    }
    return GlassTokens(
      quality: t < 0.5 ? quality : other.quality,
      role: t < 0.5 ? role : other.role,
      brightness: t < 0.5 ? brightness : other.brightness,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      blurSigma: blurSigma + (other.blurSigma - blurSigma) * t,
      refractPx: refractPx + (other.refractPx - refractPx) * t,
      dispersion: dispersion + (other.dispersion - dispersion) * t,
      rimColor: Color.lerp(rimColor, other.rimColor, t) ?? rimColor,
      panelRadius: panelRadius + (other.panelRadius - panelRadius) * t,
      panelFill: Color.lerp(panelFill, other.panelFill, t) ?? panelFill,
      borderColor: Color.lerp(borderColor, other.borderColor, t) ?? borderColor,
      scrim: Color.lerp(scrim, other.scrim, t) ?? scrim,
      innerShadow: Color.lerp(innerShadow, other.innerShadow, t) ?? innerShadow,
      specular: Color.lerp(specular, other.specular, t) ?? specular,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t) ?? shadowColor,
      shadowBlur: shadowBlur + (other.shadowBlur - shadowBlur) * t,
      shadowOffset: Offset.lerp(shadowOffset, other.shadowOffset, t) ??
          shadowOffset,
      animationDuration: t < 0.5 ? animationDuration : other.animationDuration,
    );
  }
}