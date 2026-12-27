import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import 'glass_tokens.dart';

/// Builds the prototype theme. Theme construction is a pure function of
/// (brightness, accent, glass quality) — no business state is involved.
///
/// Design system v2 (C5 / C6 / C7):
///   * `DynamicSchemeVariant.fidelity` keeps secondary/tertiary on the seed hue
///     instead of rotating it by +60° — that rotation is where the purple came
///     from with a blue seed.
///   * secondary / tertiary / *Container are then **overridden** and derived
///     from `accent` only, so no M3 tonal palette can smuggle a hue in.
///   * chip / segmented / slider are explicitly bound to `accent`.
///   * onSurface (#EAF0F7 dark / #101418 light) and onSurfaceVariant
///     (#C9D1DB dark / #3A4048 light) are opaque so contrast is measurable
///     (see `test/glass_contrast_test.dart`).
ThemeData buildAggregationTheme({
  required Brightness brightness,
  required Color accent,
  required GlassQuality quality,
}) {
  final bool dark = brightness == Brightness.dark;

  final ColorScheme seeded = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );

  // Neutral surfaces are mixed from one base tone toward black/white, never
  // taken from the M3 neutral palette (it carries a faint purple offset when
  // the seed is blue).
  final Color surfaceBase =
      dark ? const Color(0xFF101418) : const Color(0xFFF7F9FC);
  final Color neutralEnd = dark ? Colors.black : Colors.white;
  Color tone(double t) => Color.lerp(surfaceBase, neutralEnd, t) ?? surfaceBase;

  const Color onSurfaceDark = Color(0xFFEAF0F7);
  const Color onSurfaceLight = Color(0xFF101418);
  final Color onSurface = dark ? onSurfaceDark : onSurfaceLight;
  // Opaque stand-ins for `onSurfaceVariant @0.86`: a translucent text colour
  // depends on whatever sits behind it, which a glass UI cannot guarantee.
  final Color onSurfaceVariant =
      dark ? const Color(0xFFC9D1DB) : const Color(0xFF3A4048);

  final ColorScheme scheme = seeded.copyWith(
    primary: accent,
    onPrimary: colorOnAccent(accent),
    secondary: accent,
    onSecondary: colorOnAccent(accent),
    secondaryContainer: accent.withValues(alpha: 0.18),
    onSecondaryContainer: accent,
    tertiary: accent,
    onTertiary: colorOnAccent(accent),
    tertiaryContainer: accent.withValues(alpha: 0.14),
    onTertiaryContainer: accent,
    onSurface: onSurface,
    onSurfaceVariant: onSurfaceVariant,
    surfaceContainerLowest: tone(dark ? 0.10 : 0.0),
    surfaceContainerLow: tone(dark ? 0.02 : 0.35),
    surfaceContainer: tone(dark ? 0.05 : 0.60),
    surfaceContainerHigh: tone(dark ? 0.08 : 0.80),
    surfaceContainerHighest: tone(dark ? 0.12 : 1.0),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B0F14) : const Color(0xFFEFF3F8),
    // C6: every control that used to eat `secondaryContainer` / `tertiary`
    // now reads `accent` directly.
    chipTheme: ChipThemeData(
      selectedColor: accent.withValues(alpha: 0.20),
      backgroundColor: tone(dark ? 0.06 : 0.55),
      labelStyle: TextStyle(color: onSurface, fontSize: 13),
      secondaryLabelStyle: TextStyle(
        color: accent,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(color: scheme.outlineVariant, width: 1),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(GlassScale.rXs)),
      ),
      showCheckmark: false,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? accent.withValues(alpha: 0.20)
              : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? accent
              : onSurfaceVariant,
        ),
        side: WidgetStatePropertyAll<BorderSide>(
          BorderSide(color: scheme.outlineVariant, width: 1),
        ),
        textStyle: const WidgetStatePropertyAll<TextStyle>(
          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      thumbColor: accent,
      inactiveTrackColor: accent.withValues(alpha: 0.22),
      overlayColor: accent.withValues(alpha: 0.14),
      trackHeight: 6,
    ),
    extensions: <ThemeExtension<dynamic>>[
      GlassTokens.forQuality(
        brightness: brightness,
        accent: accent,
        quality: quality,
      ),
    ],
  );
}