import 'package:flutter/material.dart';

import '../glass/glass_engine.dart';
import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../state/ui_settings.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/perf_panel.dart';

/// Settings page (D6: left category column + right content column).
///
/// Everything shown here is derived from [UiSettings] (UI-only) and
/// [DeviceProfile] (read-only device facts) — no launcher business data.
///
/// Backdrop budget (`GlassLayerBudget.settings` = 2):
///   1. the right-hand `panel`
///   2. the bottom nav owned by [HomeShell]
/// The left category column is a `card` (no blur) on purpose.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.profile,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  static const List<Color> accents = <Color>[
    Color(0xFF3D7BFF),
    Color(0xFF00B894),
    Color(0xFFFF7A45),
    Color(0xFFB36BFF),
  ];

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _category = 0;

  static const List<_Category> _categories = <_Category>[
    _Category(icon: Icons.palette_outlined, label: '外观与主题'),
    _Category(icon: Icons.blur_on, label: '玻璃画质'),
    _Category(icon: Icons.preview_outlined, label: '预览'),
    _Category(icon: Icons.memory, label: '运行环境'),
    _Category(icon: Icons.more_horiz, label: '更多'),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 132,
          child: _CategoryColumn(
            categories: _categories,
            selected: _category,
            onSelected: (value) => setState(() => _category = value),
          ),
        ),
        const SizedBox(width: GlassScale.s3),
        Expanded(
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(child: _content(context)),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    switch (_category) {
      case 0:
        return _appearance(context);
      case 1:
        return _glassQuality(context);
      case 2:
        return _preview(context);
      case 3:
        return _environment(context);
      default:
        return _more(context);
    }
  }

  // ── 0 · 外观与主题 ─────────────────────────────────────────────────────
  Widget _appearance(BuildContext context) {
    final settings = widget.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('外观与主题'),
        const _RowLabel('主题模式'),
        const SizedBox(height: GlassScale.s2),
        SegmentedButton<ThemeMode>(
          segments: const <ButtonSegment<ThemeMode>>[
            ButtonSegment<ThemeMode>(
              value: ThemeMode.system,
              label: Text('跟随系统'),
              icon: Icon(Icons.brightness_auto),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.light,
              label: Text('浅色'),
              icon: Icon(Icons.light_mode),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.dark,
              label: Text('深色'),
              icon: Icon(Icons.dark_mode),
            ),
          ],
          selected: <ThemeMode>{settings.themeMode},
          onSelectionChanged: (selection) =>
              settings.setThemeMode(selection.first),
        ),
        const SizedBox(height: GlassScale.s5),
        const _RowLabel('主题色'),
        const SizedBox(height: GlassScale.s2),
        Wrap(
          spacing: GlassScale.s3,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final color in SettingsPage.accents)
              _AccentDot(
                color: color,
                selected: settings.accent == color,
                onTap: () => settings.setAccent(color),
              ),
          ],
        ),
      ],
    );
  }

  // ── 1 · 玻璃画质 ──────────────────────────────────────────────────────
  Widget _glassQuality(BuildContext context) {
    final settings = widget.settings;
    final engine = GlassEngine.instance;
    final deviceDefault = pickGlassQuality(widget.profile);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('玻璃画质（低端降级验证）'),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final quality in GlassQuality.values)
              ChoiceChip(
                label: Text(quality.label),
                selected: settings.quality == quality,
                onSelected: (_) => settings.setQuality(quality),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        Text('设备默认档位：${deviceDefault.label}'),
        const SizedBox(height: GlassScale.s1),
        Text(
          '当前档位：${settings.quality.label}'
          '${settings.qualityOverridden ? '（已手动覆盖）' : ''}',
        ),
        if (settings.quality == GlassQuality.full && !engine.shaderFilterSupported)
          const Padding(
            padding: EdgeInsets.only(top: GlassScale.s2),
            child: Text(
              '当前后端不支持 shader 滤镜（非 Impeller），'
              '已自动降级为「模糊+高光」。',
            ),
          ),
        const SizedBox(height: GlassScale.s3),
        Text(
          '玻璃层数（BackdropFilter 区域）：主界面 ${GlassLayerBudget.home} · '
          '设置页 ${GlassLayerBudget.settings}',
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  // ── 2 · 预览 ──────────────────────────────────────────────────────────
  Widget _preview(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('预览'),
        GlassPanel(
          role: GlassRole.inner,
          padding: const EdgeInsets.all(GlassScale.s4),
          child: Row(
            children: <Widget>[
              const Expanded(child: Text('玻璃面板预览：折射/模糊/高光与主题联动')),
              const SizedBox(width: GlassScale.s3),
              GlassButton(label: '按钮', icon: Icons.touch_app_outlined),
            ],
          ),
        ),
      ],
    );
  }

  // ── 3 · 运行环境 ──────────────────────────────────────────────────────
  Widget _environment(BuildContext context) {
    final engine = GlassEngine.instance;
    final profile = widget.profile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle('运行环境与 shader 状态（只读）'),
        Text('设备：${profile.cores} 核 / ${profile.ramMb} MB（来源 ${profile.source}）'),
        const SizedBox(height: GlassScale.s1),
        Text('Impeller shader 滤镜支持：${engine.shaderFilterSupported}'),
        const SizedBox(height: GlassScale.s1),
        Text('shader 资源已加载：${engine.programReady}'),
        const SizedBox(height: GlassScale.s1),
        Text('shader 资源：${GlassEngine.shaderAsset}'),
        const SizedBox(height: GlassScale.s4),
        const PerfPanel(),
      ],
    );
  }

  // ── 4 · 更多（预留） ──────────────────────────────────────────────────
  Widget _more(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SectionTitle('更多（预留扩展入口）'),
        Text('后续接入的渲染 / 游戏 / 控制等业务设置分类会挂在这里；本轮只保留入口，不新增业务项。'),
      ],
    );
  }
}

@immutable
class _Category {
  const _Category({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class _CategoryColumn extends StatelessWidget {
  const _CategoryColumn({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<_Category> categories;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      role: GlassRole.card,
      padding: const EdgeInsets.all(GlassScale.s2),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < categories.length; i++)
              _CategoryTile(
                category: categories[i],
                selected: i == selected,
                onTap: () => onSelected(i),
              ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final _Category category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: GlassScale.s1),
        padding: const EdgeInsets.symmetric(
          horizontal: GlassScale.s2,
          vertical: GlassScale.s2,
        ),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(GlassScale.rSm),
        ),
        child: Row(
          children: <Widget>[
            Icon(category.icon, size: 18, color: color),
            const SizedBox(width: GlassScale.s2),
            Expanded(
              child: Text(
                category.label,
                style: TextStyle(
                  fontSize: 13,
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _RowLabel extends StatelessWidget {
  const _RowLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}

class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected
            ? Icon(Icons.check, size: 18, color: colorOnAccent(color))
            : null,
      ),
    );
  }
}