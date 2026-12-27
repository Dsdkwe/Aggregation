import 'package:flutter/foundation.dart';

/// The five glass roles of design system v2 (see
/// `docs/ui/ROUND2/04_液态玻璃设计系统v2.md` §2).
///
/// Core idea: **refraction + backdrop blur are scarce resources.** Only
/// "floating" chrome and the page panel may sample what is behind them.
/// Cards and inner rows are tinted plates that let the panel's blur show
/// through — they must never create their own [BackdropFilter] (C4 nesting
/// ban).
enum GlassRole {
  /// Flat (semi-)opaque surface: global Low-tier fallback, dialog bottoms.
  solid,

  /// Floating bar above content: bottom nav, top button group, pills.
  chrome,

  /// Page-level main container.
  panel,

  /// A card sitting on a [panel].
  card,

  /// A small group inside a [card]: chip row, switch row, tag.
  inner,
}

extension GlassRoleX on GlassRole {
  /// Whether this role owns a `BackdropFilter` (nesting ban, C4).
  bool get createsBackdrop =>
      this == GlassRole.chrome || this == GlassRole.panel;

  /// Whether the refraction shader may be used (only Full tier + chrome/panel).
  bool get allowsRefraction => createsBackdrop;

  /// Blur sigma multiplier relative to the chrome baseline.
  ///
  /// chrome = 1.0, panel = 0.8, card / inner / solid = 0 (no blur at all).
  double get blurMultiplier => switch (this) {
        GlassRole.chrome => 1.0,
        GlassRole.panel => 0.8,
        GlassRole.card => 0.0,
        GlassRole.inner => 0.0,
        GlassRole.solid => 0.0,
      };

  /// Refraction/dispersion multiplier, applied inside `GlassEngine.refraction`.
  ///
  /// chrome = 1.0, panel = 0.667, everything else = 0.
  double get refractionMultiplier => switch (this) {
        GlassRole.chrome => 1.0,
        GlassRole.panel => 0.667,
        GlassRole.card => 0.0,
        GlassRole.inner => 0.0,
        GlassRole.solid => 0.0,
      };

  /// Default corner radius (dp) for this role.
  double get radius => switch (this) {
        GlassRole.chrome => 32,
        GlassRole.panel => 26,
        GlassRole.card => 20,
        GlassRole.inner => 14,
        GlassRole.solid => 20,
      };

  String get label => switch (this) {
        GlassRole.solid => '纯色',
        GlassRole.chrome => '悬浮玻璃条',
        GlassRole.panel => '主面板',
        GlassRole.card => '卡片',
        GlassRole.inner => '内嵌行',
      };
}

/// Static BackdropFilter budget, so the cost of a page is auditable (§8.1).
///
/// The v2 budget is "at most 3 blurred regions per screen".
@immutable
class GlassLayerBudget {
  const GlassLayerBudget._();

  /// Hard cap per screen.
  static const int perPageMax = 3;

  /// Home: main panel + bottom nav + top button group container.
  static const int home = 3;

  /// Settings: right column panel + bottom nav.
  static const int settings = 2;
}
