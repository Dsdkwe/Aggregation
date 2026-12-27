import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../theme/layout_metrics.dart';

/// Landscape main screen skeleton following UI_REQUIREMENTS_ADDENDUM §2.
///
/// Layout anchors (unchanged from v1 — no real data, no business logic):
///   * bottom-right : start game button;
///   * above it     : version selector;
///   * left of the selector: per-instance settings gear;
///   * top-right    : global settings gear;
///   * rest of the screen: instance info + entries for plugin center and
///     download manager.
///
/// Backdrop budget for this page (see `GlassLayerBudget.home` = 3):
///   1. instance info `panel`
///   2. top action group `chrome` container (pills inside are `card`)
///   3. the bottom nav, owned by [HomeShell]
///
/// L2: the vertical layout has three tiers driven by the real available
/// height, so the 360 dp-tall landscape window never overflows:
///   * `roomy`   (>= 208 dp): full content, bottom cluster pinned to the
///     bottom edge;
///   * `regular` (152–208 dp): subtitles hidden, compact padding;
///   * `compact` (< 152 dp)  : same as regular, inside a scroll view.
class MainPage extends StatelessWidget {
  const MainPage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final LayoutTier tier = layoutTierForHeight(constraints.maxHeight);
        final bool dense = tier != LayoutTier.roomy;

        final Widget top = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: _InstanceInfoPanel(dense: dense)),
            const SizedBox(width: GlassScale.s3),
            _TopActions(onOpenSettings: onOpenSettings),
          ],
        );

        final Widget bottom = Row(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            GlassButton(
              label: '实例独立设置',
              icon: Icons.tune,
              onTap: noopTap,
            ),
            const SizedBox(width: GlassScale.s3),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const _VersionSelector(),
                SizedBox(height: dense ? GlassScale.s2 : GlassScale.s3),
                GlassButton(
                  label: '开始游戏',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  onTap: noopTap,
                ),
              ],
            ),
          ],
        );

        // L5: no ClipRect / no shrinkWrap / no text clipping — if a tier gets
        // the maths wrong the overflow stripes must stay visible.
        if (tier == LayoutTier.roomy) {
          // Pins the bottom cluster to the bottom edge, but stays overflow-proof.
          // CI log: natural content height is 236 dp, so the 800x300 test window
          // (220 dp of content box) overflowed by 16 dp with a bare Column +
          // Spacer. The minHeight box makes the column stretch to the viewport
          // when it fits (spaceBetween then pins the bottom cluster) and grow to
          // its natural height when it does not (the scroll view takes over).
          // No IntrinsicHeight on purpose: GlassPanel contains a LayoutBuilder,
          // which cannot report intrinsic dimensions.
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[top, bottom],
              ),
            ),
          );
        }
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              top,
              SizedBox(height: dense ? GlassScale.s3 : GlassScale.s4),
              bottom,
            ],
          ),
        );
      },
    );
  }
}

/// Placeholder callback for anchors whose business layer is not wired yet.
void noopTap() {}

/// Top-left instance information panel (`panel` role — one blur region).
class _InstanceInfoPanel extends StatelessWidget {
  const _InstanceInfoPanel({required this.dense});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      role: GlassRole.panel,
      padding: EdgeInsets.all(dense ? GlassScale.cardPad : GlassScale.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '实例信息（占位）',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          if (!dense) ...const <Widget>[
            SizedBox(height: 6),
            Text('版本 1.21.4 · Java 21 · LWJGL 3 (占位)'),
            SizedBox(height: 2),
            Text('玩家名 / 内存 / 图形后端：由业务层注入'),
          ],
        ],
      ),
    );
  }
}

/// Top-right action group: one `chrome` container, three `card` pills inside.
///
/// C4: the three pills do **not** create their own BackdropFilter, so the
/// whole toolbar costs exactly one blur region.
class _TopActions extends StatelessWidget {
  const _TopActions({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      role: GlassRole.chrome,
      radius: GlassScale.rXl,
      padding: const EdgeInsets.all(GlassScale.s1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GlassButton(
            label: '插件中心',
            icon: Icons.extension_outlined,
            onTap: noopTap,
          ),
          const SizedBox(width: GlassScale.s1),
          GlassButton(
            label: '下载管理',
            icon: Icons.download_outlined,
            onTap: noopTap,
          ),
          const SizedBox(width: GlassScale.s1),
          GlassButton(
            label: '全局设置',
            icon: Icons.settings_outlined,
            onTap: onOpenSettings,
          ),
        ],
      ),
    );
  }
}

/// Version pill. `card` role (no backdrop filter) to stay inside the budget.
class _VersionSelector extends StatelessWidget {
  const _VersionSelector();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassPanel(
      role: GlassRole.card,
      radius: GlassScale.rFull,
      padding: const EdgeInsets.symmetric(
        horizontal: GlassScale.s4,
        vertical: GlassScale.s2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.inventory_2_outlined, size: 18),
          const SizedBox(width: GlassScale.s2),
          Text('版本选择器 1.21.4', style: textTheme.bodyMedium),
          const SizedBox(width: GlassScale.s1),
          const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
  }
}