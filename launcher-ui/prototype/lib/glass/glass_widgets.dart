import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import 'glass_engine.dart';
import 'glass_quality.dart';

/// Presentational glass surface (design system v2, layered material).
///
/// Hard rule: **no business logic** — callers pass plain children, callbacks
/// and (optionally) an explicit [quality] / [role].
///
/// Layer stack, bottom → top:
///  1. outer shadow        (chrome / panel only, painted outside the clip)
///  2. `BackdropFilter`    (chrome / panel only, and never on the Low tier)
///  3. scrim               (card 0.10 / inner 0.16 — better text contrast)
///  4. fill + side hairline
///  5. foreground gradients: top highlight band → bottom inner shadow,
///     plus the 135° specular streak on chrome / panel at Full or High
///
/// `card` and `inner` deliberately never create a `BackdropFilter`: nesting
/// blur over blur is what produced the "plastic" look and wasted GPU.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius,
    this.quality,
    this.tint,
    this.role = GlassRole.panel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;
  final GlassQuality? quality;

  /// Optional accent tint blended into the panel fill (e.g. primary buttons).
  final Color? tint;

  final GlassRole role;

  @override
  Widget build(BuildContext context) {
    final base = GlassTokens.of(context);
    final effectiveQuality = quality ?? base.quality;
    final tokens = effectiveQuality == base.quality
        ? base.withRole(role)
        : GlassTokens.forRole(
            brightness: base.brightness,
            accent: base.accent,
            quality: effectiveQuality,
            role: role,
          );

    final effectiveRadius = radius ?? tokens.panelRadius;
    final borderRadius = BorderRadius.circular(effectiveRadius);
    final fill = tint == null
        ? tokens.panelFill
        : Color.alphaBlend(tint!, tokens.panelFill);

    final Widget content = Padding(padding: padding, child: child);

    // 4 + 5: fill, hairline, foreground gradients.
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: tokens.borderColor, width: 1),
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: _verticalGlassOverlay(tokens),
        ),
        child: tokens.specular.a > 0
            ? DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  gradient: _specularOverlay(tokens),
                ),
                child: content,
              )
            : content,
      ),
    );

    // 3: scrim under the fill.
    if (tokens.scrim.a > 0) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.scrim,
          borderRadius: borderRadius,
        ),
        child: body,
      );
    }

    // 2: backdrop blur (+ refraction on chrome / panel at Full).
    final bool needsBackdrop = role.createsBackdrop &&
        effectiveQuality != GlassQuality.off &&
        tokens.blurSigma > 0;

    if (needsBackdrop) {
      final blur = ui.ImageFilter.blur(
        sigmaX: tokens.blurSigma,
        sigmaY: tokens.blurSigma,
        tileMode: TileMode.decal,
      );

      // Capture the current layer stack: the builder below runs during layout,
      // after `body` has been reassigned — closing over `body` directly would
      // make the subtree reference itself.
      final Widget filteredChild = body;

      body = ClipRRect(
        borderRadius: borderRadius,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boxSize = Size(
              constraints.hasBoundedWidth ? constraints.maxWidth : 0,
              constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            );
            final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;

            final refract = GlassEngine.instance.refraction(
              tokens: tokens,
              quality: effectiveQuality,
              logicalBoxSize: boxSize,
              devicePixelRatio: dpr,
              role: role,
            );

            // C11: refract the sharp backdrop first, then soften with blur.
            // Needs a real-device A/B; reverting is a one-line change.
            final filter = refract == null
                ? blur
                : ui.ImageFilter.compose(inner: refract, outer: blur);

            return BackdropFilter(filter: filter, child: filteredChild);
          },
        ),
      );
    }

    // 1: outer shadow, outside the clip so it is not cut off.
    if (tokens.boxShadows.isEmpty) {
      return body;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: tokens.boxShadows,
      ),
      child: body,
    );
  }
}

/// Top highlight band (first 18 %) + bottom inner shadow (last 22 %).
LinearGradient _verticalGlassOverlay(GlassTokens tokens) {
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[
      tokens.rimColor,
      tokens.rimColor.withValues(alpha: 0),
      tokens.innerShadow.withValues(alpha: 0),
      tokens.innerShadow,
    ],
    stops: const <double>[0.0, 0.18, 0.78, 1.0],
  );
}

/// 135° specular streak across the upper ~40 % of the slab.
LinearGradient _specularOverlay(GlassTokens tokens) {
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      tokens.specular,
      tokens.specular.withValues(alpha: 0),
      tokens.specular.withValues(alpha: 0),
    ],
    stops: const <double>[0.0, 0.40, 1.0],
  );
}

/// Glass pill button with an animated press scale.
///
/// Defaults to the [GlassRole.card] role: a button must not own a backdrop
/// filter, otherwise a toolbar of pills would blow the ≤3 blurred regions
/// budget.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.primary = false,
    this.quality,
    this.role = GlassRole.card,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;
  final GlassQuality? quality;
  final GlassRole role;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // C7: white-on-accent can be below 4.5:1 — pick by luminance instead.
    final foreground = widget.primary ? colorOnAccent(accent) : scheme.onSurface;
    final tint = widget.primary ? accent.withValues(alpha: 0.86) : null;

    return AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: GlassPanel(
          quality: widget.quality,
          role: widget.role,
          radius: GlassScale.rFull,
          tint: tint,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (widget.icon != null) ...<Widget>[
                Icon(widget.icon, size: 20, color: foreground),
                const SizedBox(width: GlassScale.s2),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One entry of [GlassBottomNav].
@immutable
class GlassNavItem {
  const GlassNavItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// Glass bottom navigation bar (presentation only — index is owned by caller).
class GlassBottomNav extends StatelessWidget {
  const GlassBottomNav({
    super.key,
    required this.items,
    required this.index,
    required this.onSelected,
    this.quality,
  });

  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onSelected;
  final GlassQuality? quality;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return GlassPanel(
      quality: quality,
      role: GlassRole.chrome,
      radius: GlassScale.rXl,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int i = 0; i < items.length; i++)
            _GlassNavButton(
              item: items[i],
              selected: i == index,
              accent: scheme.primary,
              selectedFill: scheme.primary.withValues(alpha: 0.22),
              animationDuration: tokens.animationDuration,
              onTap: () => onSelected(i),
            ),
        ],
      ),
    );
  }
}

class _GlassNavButton extends StatelessWidget {
  const _GlassNavButton({
    required this.item,
    required this.selected,
    required this.accent,
    required this.selectedFill,
    required this.animationDuration,
    required this.onTap,
  });

  final GlassNavItem item;
  final bool selected;
  final Color accent;
  final Color selectedFill;
  final Duration animationDuration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    // C7: secondary text alpha 0.72 → 0.86.
    final color = selected ? accent : onSurface.withValues(alpha: 0.86);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: animationDuration,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: selected ? selectedFill : Colors.transparent,
          borderRadius: BorderRadius.circular(GlassScale.rFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(item.icon, size: 20, color: color),
            const SizedBox(width: GlassScale.s2),
            Text(
              item.label,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}