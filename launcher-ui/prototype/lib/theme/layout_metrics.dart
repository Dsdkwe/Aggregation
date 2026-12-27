import 'package:flutter/widgets.dart';

import 'glass_tokens.dart';

/// Height tiers for the home page content box.
///
/// Landscape on the target device leaves roughly 260–270 dp of content height,
/// so the thresholds sit at 152 / 208 dp.
enum LayoutTier { compact, regular, roomy }

/// Maps an available content height to a layout tier.
///
/// A plain top-level function (not an extension static) so it can be called
/// from anywhere without importing an extension name.
LayoutTier layoutTierForHeight(double height) {
  if (height < 152) {
    return LayoutTier.compact;
  }
  if (height < 208) {
    return LayoutTier.regular;
  }
  return LayoutTier.roomy;
}

/// Layout constants derived from the window, so no page hard-codes insets.
///
/// Uses `viewPadding` (not `padding`) so a `SafeArea` higher in the tree cannot
/// zero the numbers out — and so the automatic insets stay correct while the
/// navigation bar is hidden in immersive mode (`viewPadding` only changes when
/// the system bar is transiently shown).
@immutable
class LayoutMetrics {
  const LayoutMetrics({required this.size, required this.viewPadding});

  factory LayoutMetrics.of(BuildContext context) {
    final mq = MediaQuery.of(context);
    return LayoutMetrics(size: mq.size, viewPadding: mq.viewPadding);
  }

  final Size size;
  final EdgeInsets viewPadding;

  bool get landscape => size.width >= size.height;

  /// Page padding: landscape is only ~360 dp tall, 16 dp wastes too much.
  double get pagePad =>
      landscape ? GlassScale.pagePadLandscape : GlassScale.pagePadPortrait;

  /// Left-hand safe column kept free for the game's F3 overlay (FPS line) and
  /// for rounded corners / punch-holes on the short edge.
  static const double f3SafeWidth = 72;

  static const double navBarHeight = 52;
  static const double navBottomGap = 8;
  static const double navGapAbove = 8;

  /// Vertical space the floating nav bar needs, including the gesture inset.
  double get navReserve =>
      navBarHeight + navBottomGap + navGapAbove + viewPadding.bottom;

  EdgeInsets get contentPadding => EdgeInsets.fromLTRB(
        pagePad + viewPadding.left + f3SafeWidth,
        pagePad + viewPadding.top,
        pagePad + viewPadding.right,
        navReserve,
      );

  /// Bottom offset of the floating nav bar (respects the gesture bar).
  double get navBottom => viewPadding.bottom + navBottomGap;
}