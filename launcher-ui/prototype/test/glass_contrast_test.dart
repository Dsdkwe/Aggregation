import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'package:aggregation_ui_prototype/theme/glass_role.dart';
import 'package:aggregation_ui_prototype/theme/glass_tokens.dart';

/// WCAG 2.1 contrast ratio of two **opaque** colours.
double contrastRatio(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double hi = math.max(la, lb);
  final double lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Effective background a text run actually sits on, per doc 04 §4:
/// `alphaBlend(fill, alphaBlend(scrim, scaffold))`.
///
/// Not modelled (documented gap, must be checked on a real device): the
/// decorative top-highlight band (first 18 % of the slab) and the thin
/// specular streak lighten their area a little.
Color effectiveBackground({
  required GlassTokens tokens,
  required Color scaffold,
}) {
  final Color underScrim = Color.alphaBlend(tokens.scrim, scaffold);
  return Color.alphaBlend(tokens.panelFill, underScrim);
}

void main() {
  final List<Color> accents = SettingsPage.accents;

  group('text contrast against every glass surface (C7)', () {
    for (final Brightness brightness in Brightness.values) {
      for (final GlassQuality quality in GlassQuality.values) {
        for (final GlassRole role in GlassRole.values) {
          for (final Color accent in accents) {
            test(
              '${brightness.name} / ${quality.label} / ${role.name} / '
              '#${accent.toARGB32().toRadixString(16)}',
              () {
                final ThemeData theme = buildAggregationTheme(
                  brightness: brightness,
                  accent: accent,
                  quality: quality,
                );
                final GlassTokens tokens = GlassTokens.forRole(
                  brightness: brightness,
                  accent: accent,
                  quality: quality,
                  role: role,
                );
                final Color bg = effectiveBackground(
                  tokens: tokens,
                  scaffold: theme.scaffoldBackgroundColor,
                );
                final ColorScheme scheme = theme.colorScheme;

                expect(
                  contrastRatio(scheme.onSurface, bg),
                  greaterThanOrEqualTo(4.5),
                  reason: 'body text must reach WCAG AA (4.5:1)',
                );
                expect(
                  contrastRatio(scheme.onSurfaceVariant, bg),
                  greaterThanOrEqualTo(3.0),
                  reason: 'secondary text must reach at least 3:1',
                );
              },
            );
          }
        }
      }
    }
  });

  group('accent foreground', () {
    test('colorOnAccent always reaches 4.5:1 on the accent itself', () {
      for (final Color accent in accents) {
        expect(
          contrastRatio(colorOnAccent(accent), accent),
          greaterThanOrEqualTo(4.5),
          reason: '#${accent.toARGB32().toRadixString(16)}',
        );
      }
    });

    test('the theme onPrimary matches colorOnAccent (not a hard-coded white)',
        () {
      for (final Color accent in accents) {
        for (final Brightness brightness in Brightness.values) {
          final ThemeData theme = buildAggregationTheme(
            brightness: brightness,
            accent: accent,
            quality: GlassQuality.balanced,
          );
          expect(theme.colorScheme.onPrimary, colorOnAccent(accent));
        }
      }
    });
  });

  group('no purple smuggled in by the M3 tonal palette (C5 / C6)', () {
    test('secondary / tertiary / containers all come from the accent', () {
      for (final Color accent in accents) {
        for (final Brightness brightness in Brightness.values) {
          final ColorScheme scheme = buildAggregationTheme(
            brightness: brightness,
            accent: accent,
            quality: GlassQuality.balanced,
          ).colorScheme;

          expect(scheme.secondary, accent);
          expect(scheme.tertiary, accent);
          expect(scheme.onSecondaryContainer, accent);
          expect(scheme.onTertiaryContainer, accent);
          expect(scheme.secondaryContainer.a, closeTo(0.18, 0.001));
          expect(scheme.tertiaryContainer.a, closeTo(0.14, 0.001));
        }
      }
    });
  });
}