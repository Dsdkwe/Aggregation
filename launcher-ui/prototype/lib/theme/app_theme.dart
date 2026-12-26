import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import 'glass_tokens.dart';

/// Builds the prototype theme. Theme construction is a pure function of
/// (brightness, accent, glass quality) — no business state is involved.
ThemeData buildAggregationTheme({
  required Brightness brightness,
  required Color accent,
  required GlassQuality quality,
}) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B0F14) : const Color(0xFFEFF3F8),
    extensions: <ThemeExtension<dynamic>>[
      GlassTokens.forQuality(
        brightness: brightness,
        accent: accent,
        quality: quality,
      ),
    ],
  );
}