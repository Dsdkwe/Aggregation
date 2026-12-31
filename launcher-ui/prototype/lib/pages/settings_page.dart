import '../state/storage_session.dart';
import 'storage_controls.dart';
import 'package:flutter/material.dart';

import '../glass/glass_engine.dart';
import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../models/driver_management.dart';
import '../models/global_settings.dart';
import '../models/version_catalog.dart';
import '../state/driver_store.dart';
import '../state/global_settings_store.dart';
import '../state/graphics_backend_store.dart';
import '../state/java_runtime_store.dart';
import '../state/jvm_arguments_store.dart';
import '../state/settings_persistence.dart';
import '../state/ui_settings.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/perf_panel.dart';
import '../widgets/settings_widgets.dart';
import 'adb_settings_page.dart';
import 'driver_management_page.dart';
import 'graphics_backend_page.dart';
import 'java_runtime_page.dart';
import 'jvm_arguments_page.dart';
import 'root_settings_page.dart';

/// Global settings page (ROUND3 stage 3): 13 categories, two columns (ZL2).
///
/// Left: category column (a `card`, no blur on purpose). Right: one `panel`
/// holding the selected category. Backdrop budget stays `GlassLayerBudget
/// .settings` = 2 (right panel + the bottom nav owned by [HomeShell]).
///
/// Only 外观与主题 is really wired (it drives [UiSettings] and [DeviceProfile]).
/// Every other category edits the local [GlobalSettings] value only and says so
/// out loud with a `未接入` badge — no Java runtime, JVM, graphics hook, driver,
/// frame generator, download engine, plugin host or ADB / Root probe exists.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.profile,
    this.globalSettings,
    this.javaRuntime,
    this.jvmArguments,
    this.graphicsBackend,
    this.drivers,
    this.storageSession,
    this.persistence,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  /// ROUND3 stage 4 module 1 store. Optional; when omitted the page owns a
  /// memory-only fallback so the frozen stage-3 widget tests keep working.
  final JavaRuntimeStore? javaRuntime;
  /// ROUND3 stage 4 module 2 store. Optional; when omitted the page owns a
  /// memory-only fallback (the JVM argument page still works, it just starts
  /// from the empty default).
  final JvmArgumentsStore? jvmArguments;
  /// ROUND3 stage 4 module 3 store. Optional; when omitted the page owns a
  /// memory-only fallback (the graphics page still works, it just starts from
  /// an empty global default and an unprobed Vulkan report).
  final GraphicsBackendStore? graphicsBackend;
  /// ROUND3 stage 4 module 4 store. Optional; when omitted the page owns a
  /// memory-only fallback (the driver page still works, it just starts from
  /// 「跟随系统驱动」 and an unscanned report).
  final DriverStore? drivers;

  /// ROUND3 stage 3 store. When omitted the page owns a memory-only fallback
  /// so the frozen ROUND2 widget tests keep working unchanged.
  final GlobalSettingsStore? globalSettings;

  /// ROUND3 stage 1 persistence. When omitted the page shows no storage banner
  /// (widget tests keep working with no file on disk).
  final StorageSession? storageSession;
  final SettingsPersistence? persistence;

  static const List<Color> accents = <Color>[
    Color(0xFF3D7BFF),
    Color(0xFF00B894),
    Color(0xFFFF7A45),
    Color(0xFFB36BFF),
  ];

  /// Stable keys for the widget tests (`settings-category-<name>`).
  static Key categoryKey(GlobalSettingsCategory category) =>
      Key('settings-category-${category.name}');

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  GlobalSettingsCategory _category = GlobalSettingsCategory.appearance;
  GlobalSettingsStore? _fallbackStore;

  GlobalSettingsStore get _store =>
      widget.globalSettings ?? (_fallbackStore ??= GlobalSettingsStore());

  JavaRuntimeStore? _fallbackJavaRuntime;

  JavaRuntimeStore get _javaStore =>
      widget.javaRuntime ?? (_fallbackJavaRuntime ??= JavaRuntimeStore());
  JvmArgumentsStore? _fallbackJvmArguments;
  JvmArgumentsStore get _jvmStore =>
      widget.jvmArguments ??
      (_fallbackJvmArguments ??= JvmArgumentsStore());
  GraphicsBackendStore? _fallbackGraphicsBackend;
  GraphicsBackendStore get _graphicsStore =>
      widget.graphicsBackend ??
      (_fallbackGraphicsBackend ??= GraphicsBackendStore());
  DriverStore? _fallbackDrivers;
  DriverStore get _driverStore =>
      widget.drivers ?? (_fallbackDrivers ??= DriverStore());

  String? _lastStorageMessage;

  @override
  void initState() {
    super.initState();
    _lastStorageMessage = widget.persistence?.message;
    widget.persistence?.addListener(_onPersistenceChanged);
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.persistence != widget.persistence) {
      oldWidget.persistence?.removeListener(_onPersistenceChanged);
      _lastStorageMessage = widget.persistence?.message;
      widget.persistence?.addListener(_onPersistenceChanged);
    }
  }

  /// Surfaces a *new* storage problem once; the banner keeps the last one.
  void _onPersistenceChanged() {
    final SettingsPersistence? persistence = widget.persistence;
    if (persistence == null || !mounted) {
      return;
    }
    final String? message = persistence.message;
    if (message != null && message != _lastStorageMessage) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
    }
    _lastStorageMessage = message;
  }

  /// Honest storage status row: shown only when the last read / write really
  /// failed or fell back to the app-private directory.
  Widget? _storageBanner(BuildContext context) {
    final SettingsPersistence? persistence = widget.persistence;
    if (persistence == null) {
      return null;
    }
    final String? message = persistence.message;
    if (message == null && !persistence.saving) {
      return null;
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('settings-storage-banner'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: GlassScale.s3),
      padding: const EdgeInsets.symmetric(
        horizontal: GlassScale.s3,
        vertical: GlassScale.s2,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(GlassScale.rXs),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            persistence.saving ? Icons.schedule : persistence.failed
                ? Icons.error_outline
                : Icons.warning_amber_outlined,
            size: 16,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: GlassScale.s2),
          Expanded(
            child: Text(
              persistence.saving ? '正在保存设置…' : message!,
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: persistence.saving ? null : persistence.clearMessage,
            child: Text(
              '知道了',
              style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    widget.persistence?.removeListener(_onPersistenceChanged);
    _fallbackStore?.dispose();
    _fallbackJavaRuntime?.dispose();
    _fallbackJvmArguments?.dispose();
    _fallbackGraphicsBackend?.dispose();
    _fallbackDrivers?.dispose();
    super.dispose();
  }

  static const Map<GlobalSettingsCategory, IconData> _icons =
      <GlobalSettingsCategory, IconData>{
    GlobalSettingsCategory.appearance: Icons.palette_outlined,
    GlobalSettingsCategory.launcher: Icons.rocket_launch_outlined,
    GlobalSettingsCategory.jvmDefaults: Icons.memory,
    GlobalSettingsCategory.environment: Icons.terminal,
    GlobalSettingsCategory.graphics: Icons.layers_outlined,
    GlobalSettingsCategory.vulkanStrategy: Icons.bolt_outlined,
    GlobalSettingsCategory.driverDefaults: Icons.build_outlined,
    GlobalSettingsCategory.upscaling: Icons.auto_awesome_outlined,
    GlobalSettingsCategory.performance: Icons.speed,
    GlobalSettingsCategory.downloadSources: Icons.cloud_download_outlined,
    GlobalSettingsCategory.plugins: Icons.extension_outlined,
    GlobalSettingsCategory.adb: Icons.usb,
    GlobalSettingsCategory.root: Icons.shield_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 132,
          child: _CategoryColumn(
            categories: GlobalSettingsCategory.values,
            icons: _icons,
            selected: _category,
            onSelected: (GlobalSettingsCategory value) =>
                setState(() => _category = value),
          ),
        ),
        const SizedBox(width: GlassScale.s3),
        Expanded(
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable?>[
                _store,
                widget.persistence,
              ]),
              builder: (BuildContext context, _) {
                final Widget? banner = _storageBanner(context);
                if (banner == null) {
                  return SingleChildScrollView(child: _content(context));
                }
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[banner, _content(context)],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    switch (_category) {
      case GlobalSettingsCategory.appearance:
        return _appearance(context);
      case GlobalSettingsCategory.launcher:
        return _launcher(context);
      case GlobalSettingsCategory.jvmDefaults:
        return _jvmDefaults(context);
      case GlobalSettingsCategory.environment:
        return _environment(context);
      case GlobalSettingsCategory.graphics:
        return _graphics(context);
      case GlobalSettingsCategory.vulkanStrategy:
        return _vulkanStrategy(context);
      case GlobalSettingsCategory.driverDefaults:
        return _driverDefaults(context);
      case GlobalSettingsCategory.upscaling:
        return _upscaling(context);
      case GlobalSettingsCategory.performance:
        return _performance(context);
      case GlobalSettingsCategory.downloadSources:
        return _downloadSources(context);
      case GlobalSettingsCategory.plugins:
        return _plugins(context);
      case GlobalSettingsCategory.adb:
        return _adb(context);
      case GlobalSettingsCategory.root:
        return _root(context);
    }
  }

  // ── 外观与主题（唯一已接入的分组，内容沿用 ROUND2 实现） ─────────────────
  Widget _appearance(BuildContext context) {
    final UiSettings settings = widget.settings;
    final GlassEngine engine = GlassEngine.instance;
    final GlassQuality deviceDefault = pickGlassQuality(widget.profile);
    final DeviceProfile profile = widget.profile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('外观与主题'),
        const SettingsRowLabel('主题模式'),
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
          onSelectionChanged: (Set<ThemeMode> selection) =>
              settings.setThemeMode(selection.first),
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsRowLabel('主题色'),
        const SizedBox(height: GlassScale.s2),
        Wrap(
          spacing: GlassScale.s3,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final Color color in SettingsPage.accents)
              _AccentDot(
                color: color,
                selected: settings.accent == color,
                onTap: () => settings.setAccent(color),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('玻璃画质（低端降级验证）'),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final GlassQuality quality in GlassQuality.values)
              ChoiceChip(
                label: Text(quality.label),
                selected: settings.quality == quality,
                onSelected: (_) => settings.setQuality(quality),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        SettingsNote('设备默认档位：${deviceDefault.label}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          '当前档位：${settings.quality.label}'
          '${settings.qualityOverridden ? '（已手动覆盖）' : ''}',
        ),
        if (settings.quality == GlassQuality.full &&
            !engine.shaderFilterSupported)
          const Padding(
            padding: EdgeInsets.only(top: GlassScale.s2),
            child: SettingsNote(
              '当前后端不支持 shader 滤镜（非 Impeller），'
              '已自动降级为「模糊+高光」。',
            ),
          ),
        const SizedBox(height: GlassScale.s3),
        SettingsNote(
          '玻璃层数（BackdropFilter 区域）：主界面 ${GlassLayerBudget.home} · '
          '设置页 ${GlassLayerBudget.settings}',
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('预览'),
        GlassPanel(
          role: GlassRole.inner,
          padding: const EdgeInsets.all(GlassScale.s4),
          child: Row(
            children: const <Widget>[
              Expanded(child: Text('玻璃面板预览：折射/模糊/高光与主题联动')),
              SizedBox(width: GlassScale.s3),
              GlassButton(label: '按钮', icon: Icons.touch_app_outlined),
            ],
          ),
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('运行环境与 shader 状态（只读）'),
        SettingsNote(
          '设备：${profile.cores} 核 / ${profile.ramMb} MB（来源 ${profile.source}）',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('Impeller shader 滤镜支持：${engine.shaderFilterSupported}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('shader 资源已加载：${engine.programReady}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('shader 资源：${GlassEngine.shaderAsset}'),
        const SizedBox(height: GlassScale.s4),
        const PerfPanel(),
      ],
    );
  }

  // ── 启动器 ────────────────────────────────────────────────────────────
  Widget _launcher(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.storageSession != null)
          StorageControls(session: widget.storageSession!, persistence: widget.persistence),
        const SettingsSectionTitle('启动器'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        Row(
          children: <Widget>[
            const Expanded(child: Text('启动前确认')),
            Switch(
              value: store.value.confirmBeforeLaunch,
              onChanged: store.setConfirmBeforeLaunch,
            ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsRowLabel('鼠标与触控'),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<MouseTouchPreset>(
          values: MouseTouchPreset.values,
          selected: store.value.mouseTouchPreset,
          labelOf: (MouseTouchPreset value) => value.label,
          onSelected: store.setMouseTouchPreset,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地配置：未接入启动流程，也没有输入映射实现。'),
      ],
    );
  }

  // ── JVM 默认（Java 运行时 / 内存 / JVM 参数） ───────────────────────────
  Widget _jvmDefaults(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('JVM 默认配置'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        const SettingsRowLabel('Java 运行时（默认）'),
        const SizedBox(height: GlassScale.s2),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            ChoiceChip(
              label: const Text('未设置'),
              selected: store.value.javaMajor == 0,
              onSelected: (_) => store.setJavaMajor(0),
            ),
            for (final int major in VersionCatalog.javaMajors)
              ChoiceChip(
                label: Text('Java $major'),
                selected: store.value.javaMajor == major,
                onSelected: (_) => store.setJavaMajor(major),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s4),
        const SettingsRowLabel('内存分配（默认）'),
        const SizedBox(height: GlassScale.s2),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            ChoiceChip(
              label: const Text('未设置'),
              selected: store.value.memoryMb == 0,
              onSelected: (_) => store.setMemoryMb(0),
            ),
            for (final int mb in VersionCatalog.memoryPresets)
              ChoiceChip(
                label: Text('$mb MB'),
                selected: store.value.memoryMb == mb,
                onSelected: (_) => store.setMemoryMb(mb),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s4),
        const SettingsRowLabel('JVM 参数'),
        const SizedBox(height: GlassScale.s2),
        _JvmArgsField(store: store),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote(
          '只保存文本：本页不执行 java，也还没有 JVM 启动实现；'
          '下面的 Java 运行时页只做真实的本地扫描与检测。',
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('Java 运行时管理（独立页面）'),
        SettingsNote(
          '已发现运行时：${_javaStore.runtimes.length} · '
          '默认：${_javaStore.defaultRuntime?.summary ?? '未设置'} · '
          '本机架构：${_javaStore.hostArch.label}',
        ),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('settings-open-java-runtime'),
          label: '打开 Java 运行时页',
          icon: Icons.memory,
          onTap: () => JavaRuntimePage.open(context, _javaStore),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote(
          '该页会读取磁盘上的 release / libjvm.so 并解析 ELF 架构与 SHA-256；'
          '默认运行时与实例绑定只存在内存里，尚未持久化，也没有 JVM 启动通道。',
        ),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('JVM 参数与内存（独立页面）'),
        SettingsNote(
          '实例覆盖：${_jvmStore.instanceIds.length} 个 · '
          'Java 主版本：${_jvmStore.javaMajor > 0 ? _jvmStore.javaMajor : '未设置'} · '
          '设备内存：${_jvmStore.deviceRamMb > 0 ? '${_jvmStore.deviceRamMb} MB' : '未知'}',
        ),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('settings-open-jvm-arguments'),
          label: '打开 JVM 参数与内存页',
          icon: Icons.tune,
          onTap: () => JvmArgumentsPage.open(context, _jvmStore),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote(
          '该页把 -Xms / -Xmx / GC 选择与额外参数装配成 List<String> argv（每项一个参数），'
          '只做词法分词与规则校验，不会拼成 shell 命令行，也不执行任何进程。'
          'GC 可用性来自版本声明规则：本机是否真的编入该 GC 尚未验证，因此状态一律标「本机未验证」。'
          '参数只存在内存里，尚未持久化，也没有 JVM 启动通道。',
        ),
      ],
    );
  }
  // ── 环境变量 ──────────────────────────────────────────────────────────
  Widget _environment(BuildContext context) {
    final GlobalSettingsStore store = _store;
    final List<GlobalEnvVar> vars = store.value.envVars;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('全局环境变量'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        if (vars.isEmpty)
          const SettingsNote('尚未配置任何环境变量。')
        else
          for (final GlobalEnvVar item in vars)
            Padding(
              padding: const EdgeInsets.only(bottom: GlassScale.s2),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(item.display)),
                  GlassButton(
                    label: '删除',
                    onTap: () => store.removeEnvVar(item.name),
                  ),
                ],
              ),
            ),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          label: '添加环境变量',
          icon: Icons.add,
          onTap: () => _addEnvVar(context, store),
        ),
        if (store.errorMessage != null) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          SettingsNote('校验失败：${store.errorMessage}'),
        ],
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('仅保存在本地配置里：不会注入任何进程，变量名按 POSIX 规则做形状校验。'),
      ],
    );
  }

  Future<void> _addEnvVar(
    BuildContext context,
    GlobalSettingsStore store,
  ) async {
    final String? text = await showGlassTextPrompt(
      context,
      title: '添加环境变量',
      hintText: 'NAME=VALUE',
    );
    if (text == null || text.trim().isEmpty) {
      return;
    }
    final String trimmed = text.trim();
    final int eq = trimmed.indexOf('=');
    final String name = eq < 0 ? trimmed : trimmed.substring(0, eq);
    final String value = eq < 0 ? '' : trimmed.substring(eq + 1);
    store.addEnvVar(name, value);
  }

  // ── 图形设置 ──────────────────────────────────────────────────────────
  Widget _graphics(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('图形设置'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        const SettingsRowLabel('图形后端'),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<GraphicsBackend>(
          values: GraphicsBackend.values,
          selected: store.value.graphicsBackend,
          labelOf: (GraphicsBackend value) => value.label,
          onSelected: store.setGraphicsBackend,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地选择：未接入任何图形后端切换或 GL 上下文创建。'),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('图形后端与 Vulkan（独立页面）'),
        SettingsNote(
          '图形平面：${_graphicsStore.global.summary} · '
          'Vulkan 探测：${_graphicsStore.report.statusLabel} · '
          '转译层：${_graphicsStore.translationLayers.length} 个',
        ),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('settings-open-graphics-backend'),
          label: '打开图形后端与 Vulkan 页',
          icon: Icons.layers_outlined,
          onTap: () => GraphicsBackendPage.open(context, _graphicsStore),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote(
          '该页把三个图形平面分开（OpenGL 原生直通 / Vulkan 原生直通 / OpenGL → Vulkan 转译），'
          '并只读地列出设备上的 libvulkan.so 与 icd.d/*.json。'
          '它不切换图形后端、不创建 GL 上下文、不加载 libvulkan，也不调用 vkCreateInstance，'
          '因此所有结论都带「本机未验证」，配置只存在内存里。',
        ),
      ],
    );
  }

  // ── Vulkan 策略 ───────────────────────────────────────────────────────
  Widget _vulkanStrategy(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('全局 Vulkan 策略'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<VulkanStrategy>(
          values: VulkanStrategy.values,
          selected: store.value.vulkanStrategy,
          labelOf: (VulkanStrategy value) => value.label,
          onSelected: store.setVulkanStrategy,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地选择：未接入 Vulkan 加载、原生直通或转译层。'),
        const SizedBox(height: GlassScale.s2),
        const SettingsNote(
          '图形平面与只读 Vulkan 文件探测在「图形设置」分类的独立页面里；'
          '本页的策略值只作为该页规则校验的对照项。',
        ),
      ],
    );
  }

  // ── 驱动默认值 ────────────────────────────────────────────────────────
  Widget _driverDefaults(BuildContext context) {
    final GlobalSettingsStore store = _store;
    final DriverScanReport report = _driverStore.report;
    final DriverValidationResult result = _driverStore.validateGlobal();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('全局驱动默认值'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<DriverChoice>(
          values: DriverChoice.values,
          selected: store.value.driverChoice,
          labelOf: (DriverChoice value) => value.label,
          onSelected: store.setDriverChoice,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地选择：未接入驱动包扫描、加载或替换。'),
        const SizedBox(height: GlassScale.s5),
        const SettingsSectionTitle('驱动管理（独立页面）'),
        SettingsNote(
          '全局绑定：${_driverStore.global.summary} · '
          '扫描：${report.statusLabel} · '
          '规则：${result.summary}',
        ),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('settings-open-driver-management'),
          label: '打开驱动管理页',
          icon: Icons.memory,
          onTap: () => DriverManagementPage.open(context, _driverStore),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote(
          '该页把驱动清单、许可证核查、内核接口与用户空间兼容性、只读扫描和实例绑定分开，'
          '驱动清单是声明式的（不来自设备检测），扫描只回答「文件在不在」。'
          '它不加载驱动、不插入内核模块、不替换系统驱动，因此绑定一律显示「未加载，未生效」。',
        ),
      ],
    );
  }

  // ── 超分与帧生成 ──────────────────────────────────────────────────────
  Widget _upscaling(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('超分与帧生成'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        const SettingsRowLabel('超分辨率'),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<ScaleMode>(
          values: ScaleMode.values,
          selected: store.value.upscalingMode,
          labelOf: (ScaleMode value) => value.label,
          onSelected: store.setUpscalingMode,
        ),
        const SizedBox(height: GlassScale.s4),
        const SettingsRowLabel('帧生成'),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<ScaleMode>(
          values: ScaleMode.values,
          selected: store.value.frameGenerationMode,
          labelOf: (ScaleMode value) => value.label,
          onSelected: store.setFrameGenerationMode,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地选择：未接入超分/插帧管线，也没有光流或帧生成实现。'),
      ],
    );
  }

  // ── 性能优化 ──────────────────────────────────────────────────────────
  Widget _performance(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('性能优化'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        SettingsChipGroup<PerformancePolicy>(
          values: PerformancePolicy.values,
          selected: store.value.performancePolicy,
          labelOf: (PerformancePolicy value) => value.label,
          onSelected: store.setPerformancePolicy,
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('只保存本地偏好：不读写任何 CPU/GPU 频率、温度或调度器。'),
      ],
    );
  }

  // ── 下载源管理 ────────────────────────────────────────────────────────
  Widget _downloadSources(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsSectionTitle('下载源管理'),
        UnwiredBadge(),
        SizedBox(height: GlassScale.s2),
        SettingsNote('下载源导入/导出与可用性检测未接入：不会探测任何镜像，也不会伪造响应时间。'),
        SizedBox(height: GlassScale.s2),
        SettingsNote('「下载与插件」页当前以只读方式展示内置下载源清单。'),
      ],
    );
  }

  // ── 插件管理 ──────────────────────────────────────────────────────────
  Widget _plugins(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsSectionTitle('插件管理'),
        UnwiredBadge(),
        SizedBox(height: GlassScale.s2),
        SettingsNote('插件宿主未接入：无法加载、列出或启用任何插件。'),
        SizedBox(height: GlassScale.s3),
        GlassButton(label: '导入插件', icon: Icons.extension_outlined),
      ],
    );
  }

  // ── ADB 管理 ──────────────────────────────────────────────────────────
  Widget _adb(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('ADB 管理'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        SettingsNote('ADB 授权状态：${store.adbStatusLabel}'),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          label: '打开 ADB 管理页',
          icon: Icons.usb,
          onTap: () => AdbSettingsPage.open(context, store),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('ADB 拥有独立设置页面；本应用不会连接 adbd，也不会伪造授权状态。'),
      ],
    );
  }

  // ── Root 管理 ─────────────────────────────────────────────────────────
  Widget _root(BuildContext context) {
    final GlobalSettingsStore store = _store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('Root 管理'),
        const UnwiredBadge(),
        const SizedBox(height: GlassScale.s2),
        SettingsNote('Root 授权状态：${store.rootStatusLabel}'),
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          label: '打开 Root 管理页',
          icon: Icons.shield_outlined,
          onTap: () => RootSettingsPage.open(context, store),
        ),
        const SizedBox(height: GlassScale.s3),
        const SettingsNote('Root 拥有独立设置页面；本应用不会调用 su，也不会伪造授权状态。'),
      ],
    );
  }
}

/// JVM arguments text field bound to [GlobalSettingsStore].
class _JvmArgsField extends StatefulWidget {
  const _JvmArgsField({required this.store});

  final GlobalSettingsStore store;

  @override
  State<_JvmArgsField> createState() => _JvmArgsFieldState();
}

class _JvmArgsFieldState extends State<_JvmArgsField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.store.value.jvmArgs);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: _controller,
            decoration: const InputDecoration(
              hintText: '-XX:+UseG1GC …',
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: GlassScale.s2),
        GlassButton(
          label: '保存参数',
          onTap: () => widget.store.setJvmArgs(_controller.text),
        ),
      ],
    );
  }
}

class _CategoryColumn extends StatelessWidget {
  const _CategoryColumn({
    required this.categories,
    required this.icons,
    required this.selected,
    required this.onSelected,
  });

  final List<GlobalSettingsCategory> categories;
  final Map<GlobalSettingsCategory, IconData> icons;
  final GlobalSettingsCategory selected;
  final ValueChanged<GlobalSettingsCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      role: GlassRole.card,
      padding: const EdgeInsets.all(GlassScale.s2),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final GlobalSettingsCategory category in categories)
              _CategoryTile(
                key: SettingsPage.categoryKey(category),
                label: category.label,
                icon: icons[category] ?? Icons.tune,
                wired: category.wired,
                selected: category == selected,
                onTap: () => onSelected(category),
              ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.label,
    required this.icon,
    required this.wired,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool wired;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color color = selected ? scheme.primary : scheme.onSurfaceVariant;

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
            Icon(icon, size: 18, color: color),
            const SizedBox(width: GlassScale.s2),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (!wired)
              Icon(Icons.lock_outline, size: 12, color: scheme.outline),
          ],
        ),
      ),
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
    final ColorScheme scheme = Theme.of(context).colorScheme;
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