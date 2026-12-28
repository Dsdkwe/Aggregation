import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../state/instance_store.dart';
import '../state/ui_settings.dart';
import '../theme/glass_role.dart';
import '../theme/layout_metrics.dart';
import '../widgets/glass_page_background.dart';
import 'instance_list_page.dart';
import 'main_page.dart';
import 'settings_page.dart';

/// Landscape shell: background + page stack + glass bottom navigation.
///
/// L1: the old hard-coded `EdgeInsets.fromLTRB(16, 16, 16, 92)` is gone. All
/// insets now come from [LayoutMetrics], which reads `MediaQuery.viewPadding`
/// (not `SafeArea`) so the layout does not jump when the gesture bar is
/// transiently shown in immersive mode.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.settings,
    required this.profile,
    this.store,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  /// ROUND3: the instance store. When omitted the shell keeps a memory-only
  /// seeded store so the frozen ROUND2 widget tests keep working unchanged.
  final InstanceStore? store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Owned fallback store (only created when the caller passes none).
  InstanceStore? _fallbackStore;

  InstanceStore get _store {
    final InstanceStore? provided = widget.store;
    if (provided != null) {
      return provided;
    }
    return _fallbackStore ??= InstanceStore.seeded();
  }

  @override
  void dispose() {
    _fallbackStore?.dispose();
    super.dispose();
  }

  static const List<GlassNavItem> _items = <GlassNavItem>[
    GlassNavItem(icon: Icons.sports_esports_outlined, label: '主界面'),
    GlassNavItem(icon: Icons.view_in_ar_outlined, label: '实例'),
    GlassNavItem(icon: Icons.download_outlined, label: '下载与插件'),
    GlassNavItem(icon: Icons.settings_outlined, label: '设置'),
  ];

  @override
  Widget build(BuildContext context) {
    final LayoutMetrics metrics = LayoutMetrics.of(context);

    final pages = <Widget>[
      MainPage(
        store: _store,
        onOpenSettings: () => setState(() => _index = 3),
        onOpenDownloads: () => setState(() => _index = 2),
      ),
      InstanceListPage(store: _store),
      const _PlaceholderPage(
        title: '下载与插件',
        note: '未接入：版本下载、资源/模组安装、队列与进度均未实现。'
            '这里不会显示任何伪造的下载进度。',
      ),
      SettingsPage(settings: widget.settings, profile: widget.profile),
    ];

    return Scaffold(
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: GlassPageBackground()),
          Positioned.fill(
            child: Padding(
              padding: metrics.contentPadding,
              child: IndexedStack(index: _index, children: pages),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: metrics.navBottom,
            child: Center(
              child: GlassBottomNav(
                items: _items,
                index: _index,
                onSelected: (value) => setState(() => _index = value),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: GlassPanel(
        role: GlassRole.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(note),
          ],
        ),
      ),
    );
  }
}