import 'package:flutter/material.dart';

import '../glass/glass_engine.dart';
import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../state/ui_settings.dart';

/// Settings page used to validate: theme switching, glass quality switching,
/// and the degradation path on low-end devices.
///
/// Everything shown here is derived from [UiSettings] (UI-only) and
/// [DeviceProfile] (read-only device facts) — no launcher business data.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.profile,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  static const List<Color> _accents = <Color>[
    Color(0xFF3D7BFF),
    Color(0xFF00B894),
    Color(0xFFFF7A45),
    Color(0xFFB36BFF),
  ];

  @override
  Widget build(BuildContext context) {
    final engine = GlassEngine.instance;
    final deviceDefault = pickGlassQuality(profile);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _SectionTitle('外观与主题'),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const _RowLabel('主题模式'),
                const SizedBox(height: 8),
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
                const SizedBox(height: 20),
                const _RowLabel('主题色'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  children: <Widget>[
                    for (final color in _accents)
                      _AccentDot(
                        color: color,
                        selected: settings.accent == color,
                        onTap: () => settings.setAccent(color),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionTitle('玻璃画质（低端降级验证）'),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final quality in GlassQuality.values)
                      ChoiceChip(
                        label: Text(quality.label),
                        selected: settings.quality == quality,
                        onSelected: (_) => settings.setQuality(quality),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('设备默认档位：${deviceDefault.label}'),
                const SizedBox(height: 4),
                Text(
                  '当前档位：${settings.quality.label}'
                  '${settings.qualityOverridden ? '（已手动覆盖）' : ''}',
                ),
                if (settings.quality == GlassQuality.full &&
                    !engine.shaderFilterSupported)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      '当前后端不支持 shader 滤镜（非 Impeller），'
                      '已自动降级为「模糊+高光」。',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionTitle('预览'),
          GlassPanel(
            padding: const EdgeInsets.all(28),
            child: Row(
              children: <Widget>[
                const Expanded(child: Text('玻璃面板预览：折射/模糊/高光与主题联动')),
                const SizedBox(width: 12),
                GlassButton(label: '按钮', icon: Icons.touch_app_outlined),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionTitle('运行环境与 shader 状态（只读）'),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('设备：${profile.cores} 核 / ${profile.ramMb} MB（来源 ${profile.source}）'),
                const SizedBox(height: 4),
                Text('Impeller shader 滤镜支持：${engine.shaderFilterSupported}'),
                const SizedBox(height: 4),
                Text('shader 资源已加载：${engine.programReady}'),
                const SizedBox(height: 4),
                Text('shader 资源：${GlassEngine.shaderAsset}'),
              ],
            ),
          ),
        ],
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
            color: selected ? Colors.white : Colors.white24,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected
            ? const Icon(Icons.check, size: 18, color: Colors.white)
            : null,
      ),
    );
  }
}