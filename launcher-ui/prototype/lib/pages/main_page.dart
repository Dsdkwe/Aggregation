import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';

/// Landscape main screen skeleton following UI_REQUIREMENTS_ADDENDUM §2.
///
/// Layout anchors (all placeholders — no real data, no business logic):
///   * bottom-right : start game button;
///   * above it     : version selector;
///   * left of the selector: per-instance settings gear;
///   * top-right    : global settings gear;
///   * rest of the screen: instance info + entries for plugin center and
///     download manager.
class MainPage extends StatelessWidget {
  const MainPage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // ── Top row: instance info + global entries + settings gear ──────────
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Expanded(
              child: GlassPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '实例信息（占位）',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 6),
                    Text('版本 1.21.4 · Java 21 · LWJGL 3 (占位)'),
                    SizedBox(height: 2),
                    Text('玩家名 / 内存 / 图形后端：由业务层注入'),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            GlassButton(
              label: '插件中心',
              icon: Icons.extension_outlined,
              onTap: () {},
            ),
            const SizedBox(width: 8),
            GlassButton(
              label: '下载管理',
              icon: Icons.download_outlined,
              onTap: () {},
            ),
            const SizedBox(width: 8),
            GlassButton(
              label: '全局设置',
              icon: Icons.settings_outlined,
              onTap: onOpenSettings,
            ),
          ],
        ),

        const Spacer(),

        // ── Bottom-right cluster: per-instance gear + selector + start ───────
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            GlassButton(
              label: '实例独立设置',
              icon: Icons.tune,
              onTap: () {},
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                GlassPanel(
                  radius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.inventory_2_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text('版本选择器 1.21.4', style: textTheme.bodyMedium),
                      const SizedBox(width: 4),
                      const Icon(Icons.expand_more, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const GlassButton(
                  label: '开始游戏',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}