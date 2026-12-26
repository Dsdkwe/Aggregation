import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/glass_tokens.dart';
import 'glass_engine.dart';
import 'glass_quality.dart';

/// Presentational glass surface.
///
/// Hard rule: **no business logic** — callers pass plain children, callbacks
/// and (optionally) an explicit [quality]. Nothing here reads app state.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius,
    this.quality,
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;
  final GlassQuality? quality;

  /// Optional accent tint blended into the panel fill (e.g. primary buttons).
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final effectiveQuality = quality ?? tokens.quality;
    final effectiveRadius = radius ?? tokens.panelRadius;
    final borderRadius = BorderRadius.circular(effectiveRadius);
    final fill =
        tint == null ? tokens.panelFill : Color.alphaBlend(tint!, tokens.panelFill);

    final Widget content = Padding(padding: padding, child: child);

    if (effectiveQuality == GlassQuality.off) {
      return Container(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: borderRadius,
          border: Border.all(color: tokens.borderColor),
        ),
        child: content,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final boxSize = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 0,
          constraints.hasBoundedHeight ? constraints.maxHeight : 0,
        );
        final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;

        final blur = ui.ImageFilter.blur(
          sigmaX: tokens.blurSigma,
          sigmaY: tokens.blurSigma,
          tileMode: TileMode.decal,
        );
        final refract = GlassEngine.instance.refraction(
          tokens: tokens,
          quality: effectiveQuality,
          logicalBoxSize: boxSize,
          devicePixelRatio: dpr,
        );
        final filter = refract == null
            ? blur
            : ui.ImageFilter.compose(inner: blur, outer: refract);

        return ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
            filter: filter,
            child: Container(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: borderRadius,
                border: Border.all(color: tokens.borderColor),
              ),
              child: content,
            ),
          ),
        );
      },
    );
  }
}

/// Glass pill button with an animated press scale.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.primary = false,
    this.quality,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;
  final GlassQuality? quality;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = widget.primary ? scheme.onPrimary : scheme.onSurface;
    final tint = widget.primary
        ? scheme.primary.withValues(alpha: 0.60)
        : null;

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
          radius: 999,
          tint: tint,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (widget.icon != null) ...<Widget>[
                Icon(widget.icon, size: 20, color: foreground),
                const SizedBox(width: 8),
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
      radius: 28,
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
    final color = selected ? accent : onSurface.withValues(alpha: 0.72);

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
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(item.icon, size: 20, color: color),
            const SizedBox(width: 8),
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