import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_engine.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/theme/glass_role.dart';
import 'package:aggregation_ui_prototype/theme/glass_tokens.dart';

void main() {
  group('pickGlassQuality', () {
    test('8 cores / 12 GB -> full', () {
      const profile = DeviceProfile(cores: 8, ramMb: 12000, source: 'test');
      expect(pickGlassQuality(profile), GlassQuality.full);
    });

    test('6 cores / 4 GB -> balanced', () {
      const profile = DeviceProfile(cores: 6, ramMb: 4096, source: 'test');
      expect(pickGlassQuality(profile), GlassQuality.balanced);
    });

    test('4 cores / 2 GB -> lite', () {
      const profile = DeviceProfile(cores: 4, ramMb: 2048, source: 'test');
      expect(pickGlassQuality(profile), GlassQuality.lite);
    });

    test('unknown device (probe fallback) -> off', () {
      const profile = DeviceProfile(cores: 1, ramMb: 0, source: 'fallback');
      expect(pickGlassQuality(profile), GlassQuality.off);
    });
  });

  group('GlassTokens', () {
    test('quality tiers map to decreasing cost', () {
      final full = GlassTokens.forQuality(
        brightness: Brightness.dark,
        accent: const Color(0xFF3D7BFF),
        quality: GlassQuality.full,
      );
      final balanced = GlassTokens.forQuality(
        brightness: Brightness.dark,
        accent: const Color(0xFF3D7BFF),
        quality: GlassQuality.balanced,
      );
      final lite = GlassTokens.forQuality(
        brightness: Brightness.dark,
        accent: const Color(0xFF3D7BFF),
        quality: GlassQuality.lite,
      );
      final off = GlassTokens.forQuality(
        brightness: Brightness.dark,
        accent: const Color(0xFF3D7BFF),
        quality: GlassQuality.off,
      );

      expect(full.blurSigma, greaterThan(balanced.blurSigma));
      expect(balanced.blurSigma, greaterThan(lite.blurSigma));
      expect(lite.blurSigma, greaterThan(off.blurSigma));

      expect(full.refractPx, greaterThan(0));
      expect(balanced.refractPx, 0);
      expect(lite.refractPx, 0);
      expect(off.refractPx, 0);
    });

    test('lerp keeps the quality enum discrete', () {
      final a = GlassTokens.fallback;
      final b = a.copyWith(quality: GlassQuality.off, blurSigma: 0);
      expect(a.lerp(b, 0.25).quality, GlassQuality.balanced);
      expect(a.lerp(b, 0.75).quality, GlassQuality.off);
    });
  });

  group('GlassEngine', () {
    test('refraction is opt-in: only the full tier may use the shader', () {
      final engine = GlassEngine.instance;
      for (final quality in <GlassQuality>[
        GlassQuality.off,
        GlassQuality.lite,
        GlassQuality.balanced,
      ]) {
        expect(
          engine.refraction(
            tokens: GlassTokens.fallback,
            quality: quality,
            logicalBoxSize: const Size(320, 120),
            devicePixelRatio: 2.0,
          ),
          isNull,
          reason: '$quality must never touch the shader path',
        );
      }
    });

    test('refraction is null when the shader asset is not loaded', () {
      // warmup() is intentionally not called here: the engine must degrade
      // instead of throwing.
      expect(
        GlassEngine.instance.refraction(
          tokens: GlassTokens.fallback,
          quality: GlassQuality.full,
          logicalBoxSize: const Size(320, 120),
          devicePixelRatio: 2.0,
        ),
        isNull,
      );
    });

    test('empty box size never builds a filter', () {
      expect(
        GlassEngine.instance.refraction(
          tokens: GlassTokens.fallback,
          quality: GlassQuality.full,
          logicalBoxSize: Size.zero,
          devicePixelRatio: 2.0,
        ),
        isNull,
      );
    });
  });

  // C4: cards and inner rows are tinted plates on top of a panel. They must
  // never create their own BackdropFilter, so the role multipliers are pinned
  // here before the widget layer is allowed to rely on them.
  group('GlassRole multipliers (C4 nesting ban)', () {
    GlassTokens tokensFor(GlassRole role) => GlassTokens.forRole(
          brightness: Brightness.dark,
          accent: const Color(0xFF3D7BFF),
          quality: GlassQuality.full,
          role: role,
        );
    test('only chrome and panel create a backdrop', () {
      expect(GlassRole.chrome.createsBackdrop, isTrue);
      expect(GlassRole.panel.createsBackdrop, isTrue);
      expect(GlassRole.card.createsBackdrop, isFalse);
      expect(GlassRole.inner.createsBackdrop, isFalse);
      expect(GlassRole.solid.createsBackdrop, isFalse);
    });
    test('chrome.blurSigma > panel.blurSigma > 0, card/inner/solid == 0', () {
      final chrome = tokensFor(GlassRole.chrome);
      final panel = tokensFor(GlassRole.panel);
      expect(chrome.blurSigma, greaterThan(panel.blurSigma));
      expect(panel.blurSigma, greaterThan(0));
      expect(tokensFor(GlassRole.card).blurSigma, 0);
      expect(tokensFor(GlassRole.inner).blurSigma, 0);
      expect(tokensFor(GlassRole.solid).blurSigma, 0);
    });
    test('only chrome and panel allow refraction', () {
      expect(GlassRole.chrome.refractionMultiplier, greaterThan(0));
      expect(GlassRole.panel.refractionMultiplier, greaterThan(0));
      expect(GlassRole.card.refractionMultiplier, 0);
      expect(GlassRole.inner.refractionMultiplier, 0);
      expect(GlassRole.solid.refractionMultiplier, 0);
    });
    test('the engine refuses refraction for non-backdrop roles', () {
      final engine = GlassEngine.instance;
      for (final role in <GlassRole>[
        GlassRole.card,
        GlassRole.inner,
        GlassRole.solid,
      ]) {
        expect(
          engine.refraction(
            tokens: tokensFor(GlassRole.chrome),
            quality: GlassQuality.full,
            logicalBoxSize: const Size(320, 120),
            devicePixelRatio: 2.0,
            role: role,
          ),
          isNull,
          reason: '$role must never touch the shader path',
        );
      }
    });
  });
}
