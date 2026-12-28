import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/minecraft_instance.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../theme/layout_metrics.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/version_selector_sheet.dart';
import 'instance_settings_page.dart';

/// Landscape main screen skeleton following UI_REQUIREMENTS_ADDENDUM §2.
///
/// Layout anchors (frozen since v1 — ROUND3 only fills them with real data):
///   * bottom-right : start game button;
///   * above it     : version selector;
///   * left of the selector: per-instance settings gear;
///   * top-right    : global settings gear;
///   * rest of the screen: instance info + entries for plugin center and
///     download manager.
///
/// ROUND3 stage 1 data source: [InstanceStore] (local configuration only).
/// Everything that is not wired yet (launching the game, downloading versions,
/// installing plugins) shows an explicit "未接入" notice instead of faking a
/// state.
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
  const MainPage({
    super.key,
    required this.store,
    required this.onOpenSettings,
    required this.onOpenDownloads,
  });

  final InstanceStore store;

  /// Switches the shell to the global settings tab.
  final VoidCallback onOpenSettings;

  /// Switches the shell to the "下载与插件" tab.
  final VoidCallback onOpenDownloads;

  Future<void> _launch(BuildContext context, MinecraftInstance? instance) {
    return showGlassNotice(
      context,
      title: '开始游戏（未接入）',
      message: '游戏启动链路尚未接入：没有版本文件校验、没有 Java 运行时、'
          '没有 JVM 参数组装，也不会拉起任何进程。\n\n'
          '当前只保存了实例的本地配置'
          '（${instance == null ? '未选择实例' : instance.versionLabel}）。',
    );
  }

  Future<void> _openVersionSelector(
    BuildContext context,
    MinecraftInstance? instance,
  ) async {
    if (instance == null) {
      await showGlassNotice(
        context,
        title: '版本选择器',
        message: '还没有实例。请先在「实例」页新建一个实例配置。',
      );
      return;
    }
    await showVersionSelectorSheet(
      context,
      store: store,
      instanceId: instance.id,
    );
  }

  Future<void> _openInstanceSettings(
    BuildContext context,
    MinecraftInstance? instance,
  ) async {
    if (instance == null) {
      await showGlassNotice(
        context,
        title: '实例独立设置',
        message: '还没有实例。请先在「实例」页新建一个实例配置。',
      );
      return;
    }
    await InstanceSettingsPage.open(
      context,
      store: store,
      instanceId: instance.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) {
        final MinecraftInstance? instance = store.selected;
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final LayoutTier tier = layoutTierForHeight(constraints.maxHeight);
            final bool dense = tier != LayoutTier.roomy;

            final Widget top = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: _InstanceInfoPanel(instance: instance, dense: dense),
                ),
                const SizedBox(width: GlassScale.s3),
                _TopActions(
                  onOpenDownloads: onOpenDownloads,
                  onOpenSettings: onOpenSettings,
                ),
              ],
            );

            final Widget bottom = Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                GlassButton(
                  label: '实例独立设置',
                  icon: Icons.tune,
                  onTap: () => _openInstanceSettings(context, instance),
                ),
                const SizedBox(width: GlassScale.s3),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _VersionSelector(
                      instance: instance,
                      onTap: () => _openVersionSelector(context, instance),
                    ),
                    SizedBox(height: dense ? GlassScale.s2 : GlassScale.s3),
                    GlassButton(
                      label: '开始游戏',
                      icon: Icons.play_arrow_rounded,
                      primary: true,
                      onTap: () => _launch(context, instance),
                    ),
                  ],
                ),
              ],
            );

            // L5: no ClipRect / no shrinkWrap / no text clipping — if a tier
            // gets the maths wrong the overflow stripes must stay visible.
            if (tier == LayoutTier.roomy) {
              // Pins the bottom cluster to the bottom edge, but stays
              // overflow-proof. CI log: natural content height is 236 dp, so
              // the 800x300 test window (220 dp of content box) overflowed by
              // 16 dp with a bare Column + Spacer. The minHeight box makes the
              // column stretch to the viewport when it fits (spaceBetween then
              // pins the bottom cluster) and grow to its natural height when it
              // does not (the scroll view takes over). No IntrinsicHeight on
              // purpose: GlassPanel contains a LayoutBuilder, which cannot
              // report intrinsic dimensions.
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
      },
    );
  }
}

/// Top-left instance information panel (`panel` role — one blur region).
class _InstanceInfoPanel extends StatelessWidget {
  const _InstanceInfoPanel({required this.instance, required this.dense});

  final MinecraftInstance? instance;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final MinecraftInstance? current = instance;
    return GlassPanel(
      role: GlassRole.panel,
      padding: EdgeInsets.all(dense ? GlassScale.cardPad : GlassScale.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            current == null ? '没有可用实例' : current.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          if (!dense) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              current == null
                  ? '请在「实例」页新建一个实例配置'
                  : '${current.versionLabel} · ${current.javaLabel} · '
                      '内存 ${current.memoryLabel}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              '实例信息来自本地配置（未扫描磁盘、未接入启动）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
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
  const _TopActions({
    required this.onOpenDownloads,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenDownloads;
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
            onTap: onOpenDownloads,
          ),
          const SizedBox(width: GlassScale.s1),
          GlassButton(
            label: '下载管理',
            icon: Icons.download_outlined,
            onTap: onOpenDownloads,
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
  const _VersionSelector({required this.instance, required this.onTap});

  final MinecraftInstance? instance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final MinecraftInstance? current = instance;
    final String label =
        current == null ? '未选择版本' : current.versionLabel;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: GlassPanel(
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
            Text('版本选择器 $label', style: textTheme.bodyMedium),
            const SizedBox(width: GlassScale.s1),
            const Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
  }
}