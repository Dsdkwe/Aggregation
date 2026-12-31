import '../state/storage_session.dart';
import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../state/global_settings_store.dart';
import '../state/instance_store.dart';
import '../state/settings_persistence.dart';
import '../state/ui_settings.dart';
import '../theme/layout_metrics.dart';
import '../widgets/glass_page_background.dart';
import 'download_manager_page.dart';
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
    this.globalSettings,
    this.storageSession,
    this.persistence,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  /// ROUND3: the instance store. When omitted the shell keeps a memory-only
  /// seeded store so the frozen ROUND2 widget tests keep working unchanged.
  final InstanceStore? store;

  /// ROUND3 stage 3: global settings store. Omitted → memory-only fallback.
  final GlobalSettingsStore? globalSettings;

  /// ROUND3 stage 1: settings persistence (storage banner source). Omitted →
  /// no banner (widget tests keep working without any file).
  final StorageSession? storageSession;
  final SettingsPersistence? persistence;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Owned fallback store (only created when the caller passes none).
  InstanceStore? _fallbackStore;

  GlobalSettingsStore? _fallbackGlobalSettings;

  GlobalSettingsStore get _globalSettings {
    final GlobalSettingsStore? provided = widget.globalSettings;
    if (provided != null) {
      return provided;
    }
    return _fallbackGlobalSettings ??= GlobalSettingsStore();
  }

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
    _fallbackGlobalSettings?.dispose();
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
      // ROUND3 stage 2: the tab is a real page now — task list, task detail,
      // entry points and download sources. The engine itself is NOT wired, so
      // the page states that instead of showing a fake progress bar.
      DownloadManagerPage(instances: _store),
      SettingsPage(
        settings: widget.settings,
        profile: widget.profile,
        globalSettings: _globalSettings,
        storageSession: widget.storageSession,
        persistence: widget.persistence,
      ),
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