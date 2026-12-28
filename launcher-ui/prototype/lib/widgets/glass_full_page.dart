import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../theme/layout_metrics.dart';
import 'glass_page_background.dart';

/// Full-screen page shell for routes pushed on top of [HomeShell] (ROUND3).
///
/// Reuses the frozen visual language: same backdrop, same [LayoutMetrics]
/// insets, same glass roles. Blur budget for a pushed page:
///   1. the header `chrome` group
///   2. the content `panel` (each page owns one)
/// = 2 regions, inside `GlassLayerBudget.perPageMax` (3).
class GlassFullPage extends StatelessWidget {
  const GlassFullPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions = const <Widget>[],
  });

  final String title;
  final String? subtitle;
  final Widget child;

  /// Extra pills rendered on the right side of the header bar.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final LayoutMetrics metrics = LayoutMetrics.of(context);
    // Same padding as the shell, minus the floating nav bar reserve: a pushed
    // page has no bottom nav, so the content may run to the gesture inset.
    final EdgeInsets padding = EdgeInsets.fromLTRB(
      metrics.pagePad + metrics.viewPadding.left + LayoutMetrics.f3SafeWidth,
      metrics.pagePad + metrics.viewPadding.top,
      metrics.pagePad + metrics.viewPadding.right,
      metrics.pagePad + metrics.viewPadding.bottom,
    );

    final theme = Theme.of(context);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(child: GlassPageBackground()),
          Positioned.fill(
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      GlassPanel(
                        role: GlassRole.chrome,
                        radius: GlassScale.rXl,
                        padding: const EdgeInsets.all(GlassScale.s1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            GlassButton(
                              label: '返回',
                              icon: Icons.arrow_back,
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                            const SizedBox(width: GlassScale.s1),
                            for (final Widget action in actions) ...<Widget>[
                              action,
                              const SizedBox(width: GlassScale.s1),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: GlassScale.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (subtitle != null)
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s3),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}