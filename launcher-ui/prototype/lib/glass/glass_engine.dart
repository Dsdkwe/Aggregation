import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import 'glass_quality.dart';

/// Owns the optional fragment-shader path used by the glass widgets.
///
/// Contract, deliberately narrow:
///   * every entry point may return `null` — call sites must fall back to blur;
///   * no capability probe throws, no business logic lives here;
///   * shader availability is gated on [ui.ImageFilter.isShaderFilterSupported]
///     (true only when the Impeller backend is active).
class GlassEngine {
  GlassEngine._();

  static final GlassEngine instance = GlassEngine._();

  static const String shaderAsset = 'shaders/glass_refract.frag';

  ui.FragmentProgram? _program;
  bool _loadAttempted = false;

  /// True when the current rendering backend can apply a shader image filter.
  bool get shaderFilterSupported => ui.ImageFilter.isShaderFilterSupported;

  /// True when the compiled shader asset was loaded successfully.
  bool get programReady => _program != null;

  /// Loads the compiled shader once. Safe to call before `runApp`.
  Future<void> warmup() async {
    if (_loadAttempted) {
      return;
    }
    _loadAttempted = true;
    try {
      _program = await ui.FragmentProgram.fromAsset(shaderAsset);
    } catch (_) {
      _program = null;
    }
  }

  /// Builds a refraction filter for a glass box, or returns `null` when the
  /// shader path is unavailable (backend, asset, or quality tier).
  /// [role] gates the shader (only chrome / panel may refract) and scales the
  /// displacement + dispersion (chrome 1.0, panel 0.667, otherwise 0).
  ui.ImageFilter? refraction({
    required GlassTokens tokens,
    required GlassQuality quality,
    required Size logicalBoxSize,
    required double devicePixelRatio,
    GlassRole role = GlassRole.panel,
  }) {
    if (quality != GlassQuality.full) {
      return null;
    }
    if (!role.allowsRefraction) {
      return null;
    }
    final double roleMultiplier = role.refractionMultiplier;
    if (roleMultiplier <= 0) {
      return null;
    }
    if (!shaderFilterSupported) {
      return null;
    }
    final program = _program;
    if (program == null) {
      return null;
    }
    if (logicalBoxSize.width <= 0 || logicalBoxSize.height <= 0) {
      return null;
    }

    try {
      final shader = program.fragmentShader();
      final width = logicalBoxSize.width * devicePixelRatio;
      final height = logicalBoxSize.height * devicePixelRatio;

      // NOTE: `uImageSize` (the first vec2 uniform) and `uBackdrop` (the first
      // sampler2D) are filled by the engine; only our own uniforms go here.
      shader.getUniformVec2('uBoxSize').set(width, height);
      shader
          .getUniformFloat('uRadius')
          .set(tokens.panelRadius * devicePixelRatio);
      shader.getUniformFloat('uRefract').set(
          tokens.refractPx * roleMultiplier * devicePixelRatio);
      shader
          .getUniformFloat('uDispersion')
          .set(tokens.dispersion * roleMultiplier);
      final rim = tokens.rimColor;
      shader.getUniformVec4('uRimColor').set(rim.r, rim.g, rim.b, rim.a);

      return ui.ImageFilter.shader(shader);
    } catch (_) {
      // Any failure degrades to the blur-only path; never surfaces to the user.
      return null;
    }
  }
}