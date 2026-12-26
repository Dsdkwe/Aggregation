import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';

/// Design tokens for the glass layer, carried by [ThemeData.extensions].
///
/// Presentation only: switching a theme must never change business behaviour.
@immutable
class GlassTokens extends ThemeExtension<GlassTokens> {
  const GlassTokens({
    required this.quality,
    required this.blurSigma,
    required this.refractPx,
    required this.dispersion,
    required this.rimColor,
    required this.panelRadius,
    required this.panelFill,
    required this.borderColor,
    required this.animationDuration,
  });

  final GlassQuality quality;
  final double blurSigma;
  final double refractPx;
  final double dispersion;
  final Color rimColor;
  final double panelRadius;
  final Color panelFill;
  final Color borderColor;
  final Duration animationDuration;

  static GlassTokens of(BuildContext context) {
    final tokens = Theme.of(context).extension<GlassTokens>();
    return tokens ?? fallback;
  }

  /// Used when a widget is rendered outside the app theme (e.g. in tests).
  static const GlassTokens fallback = GlassTokens(
    quality: GlassQuality.balanced,
    blurSigma: 14,
    refractPx: 9,
    dispersion: 0.2,
    rimColor: Color(0x38FFFFFF),
    panelRadius: 24,
    panelFill: Color(0x1AFFFFFF),
    borderColor: Color(0x40FFFFFF),
    animationDuration: Duration(milliseconds: 220),
  );

  factory GlassTokens.forQuality({
    required Brightness brightness,
    required Color accent,
    required GlassQuality quality,
  }) {
    final dark = brightness == Brightness.dark;

    // 2026-12-26 第五轮：发起人反馈「玻璃不够透亮」，把非 off 档的模糊半径与填充
    // 不透明度整体下调一档，提升透过感；边缘高光（rim / border）相应提高，避免看起来
    // 像一块灰板。**以上取值未经真机验证**，最终值以真机测试报告回填后再定。
    final double blurSigma = switch (quality) {
      GlassQuality.full => 18,
      GlassQuality.balanced => 12,
      GlassQuality.lite => 6,
      GlassQuality.off => 0,
    };
    final double refractPx = switch (quality) {
      GlassQuality.full => 14,
      GlassQuality.balanced => 0,
      GlassQuality.lite => 0,
      GlassQuality.off => 0,
    };
    final double dispersion = switch (quality) {
      GlassQuality.full => 0.35,
      GlassQuality.balanced => 0,
      GlassQuality.lite => 0,
      GlassQuality.off => 0,
    };
    final double rimAlpha = switch (quality) {
      GlassQuality.full => 0.42,
      GlassQuality.balanced => 0.28,
      GlassQuality.lite => 0.16,
      GlassQuality.off => 0,
    };
    final base = dark ? const Color(0xFF101418) : const Color(0xFFFFFFFF);
    final fillAlpha = dark
        ? (quality == GlassQuality.off ? 0.72 : 0.24)
        : (quality == GlassQuality.off ? 0.86 : 0.34);
    final fill = Color.alphaBlend(
      accent.withValues(alpha: dark ? 0.10 : 0.06),
      base.withValues(alpha: fillAlpha),
    );

    return GlassTokens(
      quality: quality,
      blurSigma: blurSigma,
      refractPx: refractPx,
      dispersion: dispersion,
      rimColor: (dark ? Colors.white : Colors.white).withValues(alpha: rimAlpha),
      panelRadius: 24,
      panelFill: fill,
      borderColor: (dark ? Colors.white : Colors.white)
          .withValues(alpha: quality == GlassQuality.off ? 0.16 : 0.34),
      animationDuration: const Duration(milliseconds: 220),
    );
  }

  @override
  GlassTokens copyWith({
    GlassQuality? quality,
    double? blurSigma,
    double? refractPx,
    double? dispersion,
    Color? rimColor,
    double? panelRadius,
    Color? panelFill,
    Color? borderColor,
    Duration? animationDuration,
  }) {
    return GlassTokens(
      quality: quality ?? this.quality,
      blurSigma: blurSigma ?? this.blurSigma,
      refractPx: refractPx ?? this.refractPx,
      dispersion: dispersion ?? this.dispersion,
      rimColor: rimColor ?? this.rimColor,
      panelRadius: panelRadius ?? this.panelRadius,
      panelFill: panelFill ?? this.panelFill,
      borderColor: borderColor ?? this.borderColor,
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
      blurSigma: blurSigma + (other.blurSigma - blurSigma) * t,
      refractPx: refractPx + (other.refractPx - refractPx) * t,
      dispersion: dispersion + (other.dispersion - dispersion) * t,
      rimColor: Color.lerp(rimColor, other.rimColor, t) ?? rimColor,
      panelRadius: panelRadius + (other.panelRadius - panelRadius) * t,
      panelFill: Color.lerp(panelFill, other.panelFill, t) ?? panelFill,
      borderColor: Color.lerp(borderColor, other.borderColor, t) ?? borderColor,
      animationDuration: t < 0.5 ? animationDuration : other.animationDuration,
    );
  }
}
