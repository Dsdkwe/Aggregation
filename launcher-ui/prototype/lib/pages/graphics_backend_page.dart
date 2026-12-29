import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/graphics_backend.dart';
import '../models/minecraft_instance.dart';
import '../state/graphics_backend_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// Graphics backend / Vulkan capability page (ROUND3 stage 4, module 3).
///
/// Own page on purpose: the plane selector, the translation-layer catalog, the
/// Vulkan file listing and the rule findings do not belong inside
/// `settings_page.dart` (that page only carries an entry button).
///
/// Real here: the plane selection is kept per global default / per instance and
/// the Vulkan report is a real read-only file listing (`existsSync` /
/// `listSync` / `readAsStringSync`). Not wired: no graphics backend is
/// switched, no GL context is created, libvulkan is never `dlopen`ed and
/// `vkCreateInstance` is never called — so every verdict says 「本机未验证」 and
/// the translation plane stays distinct from native Vulkan.
class GraphicsBackendPage extends StatefulWidget {
  const GraphicsBackendPage({
    super.key,
    required this.store,
    this.instances = const <MinecraftInstance>[],
  });

  final GraphicsBackendStore store;

  /// Instances offered as per-instance override targets. Empty → the page
  /// edits the global default only (no fake rows).
  final List<MinecraftInstance> instances;

  static Future<void> open(
    BuildContext context,
    GraphicsBackendStore store, {
    List<MinecraftInstance> instances = const <MinecraftInstance>[],
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            GraphicsBackendPage(store: store, instances: instances),
      ),
    );
  }

  @override
  State<GraphicsBackendPage> createState() => _GraphicsBackendPageState();
}

class _GraphicsBackendPageState extends State<GraphicsBackendPage> {
  /// `null` = 全局默认；否则是实例 id（覆盖值）。
  String? _targetInstanceId;
  String? _localError;

  GraphicsBackendStore get _store => widget.store;

  GraphicsConfiguration get _current => _targetInstanceId == null
      ? _store.global
      : _store.configurationForInstance(_targetInstanceId!);

  bool get _isInstanceTarget => _targetInstanceId != null;

  bool get _isInherited =>
      _isInstanceTarget && !_store.hasInstanceOverride(_targetInstanceId!);

  void _apply(GraphicsConfiguration next) {
    setState(() => _localError = null);
    if (_targetInstanceId == null) {
      _store.setGlobal(next);
    } else {
      _store.setInstanceConfiguration(_targetInstanceId!, next);
    }
  }

  void _reprobe() {
    final VulkanCapabilityReport report = _store.reprobe();
    setState(() {
      _localError = _store.lastError ??
          (report.notes.isEmpty ? null : report.notes.first);
    });
  }

  String _targetLabel() {
    if (_targetInstanceId == null) {
      return '全局默认';
    }
    for (final MinecraftInstance instance in widget.instances) {
      if (instance.id == _targetInstanceId) {
        return instance.name.isEmpty ? instance.id : instance.name;
      }
    }
    return _targetInstanceId!;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (BuildContext context, _) {
        return GlassFullPage(
          title: '图形后端与 Vulkan',
          subtitle: '三平面分离与只读文件探测；未接入图形后端切换',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _header(context),
                  const SizedBox(height: GlassScale.s4),
                  _targetSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _planeSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _translationSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _vulkanSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _rulesSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _footerSection(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final VulkanCapabilityReport report = _store.report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('图形后端与 Vulkan 能力'),
        const UnwiredBadge(label: '未接入图形后端切换'),
        const SizedBox(height: GlassScale.s2),
        SettingsNote(
          'Vulkan 探测：${report.probeName.isEmpty ? '未探测' : report.probeName} · '
          '设备级探测能力：${_store.probe.canProbeDevice ? '有' : '无'}',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('当前选择：${_current.summary}'),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '本页不切换任何图形后端、不创建 GL 上下文、不加载 libvulkan、也不调用 vkCreateInstance；'
          '所有结论都带「本机未验证」，配置只存在内存里。',
        ),
        if (_localError != null) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          SettingsNote('提示：$_localError'),
        ],
      ],
    );
  }

  Widget _targetSection(BuildContext context) {
    if (widget.instances.isEmpty) {
      return const SettingsNote('未传入实例列表：本页只编辑全局默认配置。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('编辑目标'),
        DropdownButton<String>(
          key: const Key('graphics-target-select'),
          value: _targetInstanceId ?? '',
          isExpanded: true,
          items: <DropdownMenuItem<String>>[
            const DropdownMenuItem<String>(
              value: '',
              child: Text('全局默认'),
            ),
            for (final MinecraftInstance instance in widget.instances)
              DropdownMenuItem<String>(
                value: instance.id,
                child: Text(
                  instance.name.isEmpty ? instance.id : instance.name,
                ),
              ),
          ],
          onChanged: (String? value) {
            setState(() {
              _targetInstanceId =
                  (value == null || value.isEmpty) ? null : value;
              _localError = null;
            });
          },
        ),
        const SizedBox(height: GlassScale.s2),
        SettingsNote(
          _isInstanceTarget
              ? (_isInherited
                  ? '「${_targetLabel()}」当前继承全局默认；任何修改都会为它建立独立覆盖。'
                  : '「${_targetLabel()}」已有独立覆盖，不再跟随全局默认。')
              : '正在编辑全局默认；没有独立覆盖的实例都会继承它。',
        ),
        if (_isInstanceTarget && !_isInherited) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          GlassButton(
            key: const Key('graphics-clear-override'),
            label: '恢复继承全局',
            icon: Icons.undo,
            onTap: () => _store.clearInstanceOverride(_targetInstanceId!),
          ),
        ],
      ],
    );
  }

  Widget _planeSection(BuildContext context) {
    final GraphicsConfiguration current = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('图形平面（三平面分离）'),
        const SettingsNote(
          '三个平面互不等同：OpenGL 原生直通、Vulkan 原生直通、OpenGL → Vulkan 转译。'
          '「有 Vulkan」不等于原生可跑，转译路径也不会被当成原生 Vulkan。',
        ),
        const SizedBox(height: GlassScale.s3),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final GraphicsPlane plane in GraphicsPlane.values)
              ChoiceChip(
                key: Key('graphics-plane-${plane.name}'),
                label: Text(plane.label),
                selected: current.plane == plane,
                onSelected: (_) => _apply(
                  current.copyWith(
                    plane: plane,
                    translationLayerId: plane.needsTranslationLayer
                        ? current.translationLayerId
                        : '',
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        for (final GraphicsPlane plane in GraphicsPlane.values) ...<Widget>[
          SettingsNote(
            '· ${plane.label}：${_store.availabilityFor(plane).label} — '
            '${plane.description}',
          ),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _translationSection(BuildContext context) {
    final GraphicsConfiguration current = _current;
    final List<TranslationLayerEntry> layers = _store.translationLayers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('GL → Vulkan 转译层'),
        if (layers.isEmpty)
          const SettingsNote(
            '本机没有注册任何可用转译层（未捆绑 Zink 一类转译层，也未做任何检测）；'
            '因此转译平面一律判为未支持。',
          )
        else
          for (final TranslationLayerEntry layer in layers) ...<Widget>[
            SettingsNote(
              '· ${layer.label}：${layer.available ? '已登记为可用' : '未验证/不可用'}'
              '${layer.source.isEmpty ? '' : '（来源：${layer.source}）'}',
            ),
            const SizedBox(height: GlassScale.s1),
          ],
        if (current.plane.needsTranslationLayer) ...<Widget>[
          const SizedBox(height: GlassScale.s3),
          SettingsNote(
            '当前转译层：'
            '${current.translationLayerId.isEmpty ? '未选择' : current.translationLayerId}',
          ),
        ],
      ],
    );
  }

  Widget _vulkanSection(BuildContext context) {
    final VulkanCapabilityReport report = _store.report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('Vulkan 文件探测（只读）'),
        SettingsNote('状态：${report.statusLabel}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          'libvulkan.so：'
          '${report.loaderPaths.isEmpty ? '未找到' : report.loaderPaths.join('、')}',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          'ICD 目录：'
          '${report.icdDirectories.isEmpty ? '未找到' : report.icdDirectories.join('、')}',
        ),
        const SizedBox(height: GlassScale.s1),
        if (report.icds.isEmpty)
          const SettingsNote('ICD 清单：未读到任何 icd.d/*.json')
        else
          for (final VulkanIcdEntry icd in report.icds) ...<Widget>[
            SettingsNote('· ${icd.shortName}：${icd.summary}'),
            const SizedBox(height: GlassScale.s1),
          ],
        if (report.apiVersion.isNotEmpty) ...<Widget>[
          const SizedBox(height: GlassScale.s1),
          SettingsNote(
            'ICD 声明的最高 API 版本：${report.apiVersion}'
            '（编码值 ${report.apiVersionNumber}；规则下限 '
            '${VulkanCapabilityReport.vulkan11Number}）',
          ),
        ],
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('graphics-reprobe'),
          label: '重新探测（只读）',
          icon: Icons.refresh,
          onTap: _reprobe,
        ),
        const SizedBox(height: GlassScale.s3),
        for (final String note in report.notes) ...<Widget>[
          SettingsNote('  - $note'),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _rulesSection(BuildContext context) {
    final GraphicsValidationResult result = _store.validate(_current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('规则校验'),
        SettingsNote('结论：${result.summary}'),
        if (result.hasIssues) const SizedBox(height: GlassScale.s2),
        for (final GraphicsIssue issue in result.issues) ...<Widget>[
          SettingsNote(
            '· ${issue.blocking ? '【阻断】' : '【提示】'}${issue.message}',
          ),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _footerSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('本页真实接入与未接入'),
        const SettingsNote(
          '已接入：图形平面的本地选择（全局默认 + 实例覆盖）、转译层目录（当前为空）、'
          'Vulkan 文件探测（只读 loader / ICD / 驱动库存在性）与规则校验。',
        ),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '未接入：图形后端切换、GL 上下文创建、libvulkan 加载、vkCreateInstance、'
          '转译层加载与任何驱动替换。驱动库存在不等于设备能创建 Vulkan 实例。',
        ),
      ],
    );
  }
}