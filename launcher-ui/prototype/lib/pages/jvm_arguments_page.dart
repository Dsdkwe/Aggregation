import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/jvm_arguments.dart';
import '../models/minecraft_instance.dart';
import '../services/jvm_argument_builder.dart';
import '../state/jvm_arguments_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// JVM argument / memory page (ROUND3 stage 4, module 2).
///
/// Own page on purpose: the memory fields, the GC capability readout, the
/// presets, the argv editor and the validation list do not belong inside
/// `settings_page.dart` (that page only carries an entry button).
///
/// Real here: the argv list is built by [JvmArgumentBuilder] as
/// `List<String>` (never a shell command line), the validation findings come
/// from [JvmArgumentValidator], and the GC verdicts from
/// [JvmArgumentsStore.gcCapabilities] (version tables only). Not wired:
/// nothing launches a JVM, `java -version` / `-XX:+PrintFlagsFinal` are never
/// run, no `deviceVerified` can become true, and everything is memory-only.
class JvmArgumentsPage extends StatefulWidget {
  const JvmArgumentsPage({
    super.key,
    required this.store,
    this.instances = const <MinecraftInstance>[],
  });

  final JvmArgumentsStore store;

  /// Instances offered as per-instance override targets. Empty → the page
  /// edits the global default only (no fake rows).
  final List<MinecraftInstance> instances;

  static Future<void> open(
    BuildContext context,
    JvmArgumentsStore store, {
    List<MinecraftInstance> instances = const <MinecraftInstance>[],
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JvmArgumentsPage(store: store, instances: instances),
      ),
    );
  }

  @override
  State<JvmArgumentsPage> createState() => _JvmArgumentsPageState();
}

class _JvmArgumentsPageState extends State<JvmArgumentsPage> {
  /// `null` = 全局默认；否则是实例 id（覆盖值）。
  String? _targetInstanceId;
  String? _localError;

  JvmArgumentsStore get _store => widget.store;

  JvmArguments get _current => _targetInstanceId == null
      ? _store.global
      : _store.argumentsForInstance(_targetInstanceId!);

  bool get _isInstanceTarget => _targetInstanceId != null;

  bool get _isInherited =>
      _isInstanceTarget && !_store.hasInstanceOverride(_targetInstanceId!);

  void _apply(JvmArguments next) {
    if (_targetInstanceId == null) {
      _store.setGlobal(next);
    } else {
      _store.setInstanceArguments(_targetInstanceId!, next);
    }
  }

  Future<void> _editMemory({required bool isMax}) async {
    final int current = isMax ? _current.maxHeapMb : _current.initialHeapMb;
    final String? input = await showGlassTextPrompt(
      context,
      title: isMax ? '设置最大内存（MB）' : '设置初始内存（MB）',
      initialValue: current == 0 ? '' : '$current',
      hintText: '0 表示不设置，例如 4096',
      subtitle: '允许 0–65536 的整数；只存在内存里，不会传给任何进程',
      confirmLabel: '保存',
    );
    if (input == null) {
      return;
    }
    final String text = input.trim();
    if (text.isEmpty) {
      setState(() => _localError = '内存值不能为空（要清空请用「清除内存设置」）');
      return;
    }
    final int? value = int.tryParse(text);
    if (value == null) {
      setState(() => _localError = '「$text」不是整数');
      return;
    }
    if (value < 0 || value > 65536) {
      setState(() => _localError = '内存必须在 0–65536 MB 之间，收到 $value');
      return;
    }
    setState(() => _localError = null);
    _apply(
      isMax
          ? _current.copyWith(maxHeapMb: value, presetId: '')
          : _current.copyWith(initialHeapMb: value, presetId: ''),
    );
  }

  Future<void> _addArg() async {
    final String? input = await showGlassTextPrompt(
      context,
      title: '添加单个参数',
      hintText: '-Dfml.ignoreInvalidMinecraftCertificates=true',
      subtitle: '整段文本作为一项 argv，含空格也会保持为一项',
      confirmLabel: '添加',
    );
    if (input == null) {
      return;
    }
    final String arg = input.trim();
    if (arg.isEmpty) {
      setState(() => _localError = '参数不能为空');
      return;
    }
    setState(() => _localError = null);
    _apply(
      _current.withExtraArgs(<String>[..._current.extraArgs, arg])
          .copyWith(presetId: ''),
    );
  }

  Future<void> _pasteArgs() async {
    final String? input = await showGlassTextPrompt(
      context,
      title: '粘贴参数文本',
      hintText: '-XX:+UseG1GC -Dfile.encoding=UTF-8',
      subtitle: '只做词法分词：空白分项，支持单/双引号与反斜杠；不做 shell 展开',
      confirmLabel: '分词并追加',
    );
    if (input == null) {
      return;
    }
    final List<String> tokens = JvmArgumentTokenizer.tokenize(input);
    if (tokens.isEmpty) {
      setState(() => _localError = '这段文本里没有解析出任何参数');
      return;
    }
    setState(() => _localError = null);
    _apply(
      _current.withExtraArgs(<String>[..._current.extraArgs, ...tokens])
          .copyWith(presetId: ''),
    );
  }

  void _removeArg(int index) {
    final List<String> next = <String>[..._current.extraArgs];
    if (index < 0 || index >= next.length) {
      return;
    }
    next.removeAt(index);
    _apply(_current.withExtraArgs(next).copyWith(presetId: ''));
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
          title: 'JVM 参数与内存',
          subtitle: '本地配置与规则校验；未接入 JVM 启动',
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
                  _memorySection(context),
                  const SizedBox(height: GlassScale.s5),
                  _gcSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _presetSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _argsSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _validationSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _previewSection(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final JvmArgumentsStore store = widget.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('JVM 参数与内存'),
        const UnwiredBadge(label: '未接入 JVM 启动'),
        const SizedBox(height: GlassScale.s2),
        SettingsNote(
          'Java 主版本：${store.javaMajor == 0 ? '未知' : 'Java ${store.javaMajor}'} · '
          '设备内存：${store.deviceRamMb == 0 ? '未知' : '${store.deviceRamMb} MB'}',
        ),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '生成结果是 List<String>：每项一个 argv，不会拼成 shell 命令行，也不会做任何 shell 展开。'
          '本页不执行 java，所有配置只存在内存里。',
        ),
        if (_localError != null) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          SettingsNote('输入未接受：$_localError'),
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
          key: const Key('jvm-target-select'),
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
              _targetInstanceId = (value == null || value.isEmpty) ? null : value;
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
            key: const Key('jvm-clear-override'),
            label: '恢复继承全局',
            icon: Icons.undo,
            onTap: () => _store.clearInstanceOverride(_targetInstanceId!),
          ),
        ],
      ],
    );
  }

  Widget _memorySection(BuildContext context) {
    final JvmArguments current = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('内存（-Xms / -Xmx）'),
        SettingsNote(
          '最大内存 -Xmx：${current.maxHeapMb == 0 ? '未设置' : '${current.maxHeapMb} MB'}',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          '初始内存 -Xms：${current.initialHeapMb == 0 ? '未设置' : '${current.initialHeapMb} MB'}',
        ),
        const SizedBox(height: GlassScale.s3),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            GlassButton(
              key: const Key('jvm-set-max-heap'),
              label: '设置最大内存',
              icon: Icons.memory,
              onTap: () => _editMemory(isMax: true),
            ),
            GlassButton(
              key: const Key('jvm-set-initial-heap'),
              label: '设置初始内存',
              icon: Icons.straighten,
              onTap: () => _editMemory(isMax: false),
            ),
            GlassButton(
              key: const Key('jvm-clear-heap'),
              label: '清除内存设置',
              icon: Icons.backspace_outlined,
              onTap: () => _apply(
                current.copyWith(maxHeapMb: 0, initialHeapMb: 0, presetId: ''),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _gcSection(BuildContext context) {
    final JvmArguments current = _current;
    final List<JvmGcCapability> capabilities = _store.gcCapabilities();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('垃圾收集器（GC）'),
        SettingsNote(
          '能力判定来源：${_store.probe.probeName} · '
          '本机探测可用：${_store.probe.canProbeDevice ? '是' : '否'}'
          '（未接入 JVM 探针，deviceVerified 恒为 false）',
        ),
        const SizedBox(height: GlassScale.s3),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final JvmGc gc in JvmGc.values)
              ChoiceChip(
                key: Key('jvm-gc-${gc.name}'),
                label: Text(gc.label),
                selected: current.gc == gc,
                onSelected: (_) => _apply(
                  current.copyWith(gc: gc, presetId: ''),
                ),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        for (final JvmGcCapability capability in capabilities)
          if (capability.gc.isSpecified) ...<Widget>[
            SettingsNote('· ${capability.gc.label}：${capability.statusLabel}'),
            const SizedBox(height: GlassScale.s1),
          ],
        const SizedBox(height: GlassScale.s2),
        for (final String note in _store.gcCapability(current.gc).notes) ...<Widget>[
          SettingsNote('  - $note'),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _presetSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('预设'),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            for (final JvmPreset preset in JvmPreset.all)
              GlassButton(
                key: Key('jvm-preset-${preset.id}'),
                label: preset.label,
                onTap: () => _apply(preset.arguments),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        for (final JvmPreset preset in JvmPreset.all) ...<Widget>[
          SettingsNote('· ${preset.label}：${preset.description}'),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _argsSection(BuildContext context) {
    final List<String> args = _current.extraArgs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('额外参数（List<String>）'),
        if (args.isEmpty)
          const SettingsNote('尚未添加额外参数。')
        else
          for (int i = 0; i < args.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: GlassScale.s2),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(args[i])),
                  GlassButton(
                    key: Key('jvm-arg-remove-$i'),
                    label: '删除',
                    onTap: () => _removeArg(i),
                  ),
                ],
              ),
            ),
        const SizedBox(height: GlassScale.s2),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            GlassButton(
              key: const Key('jvm-add-arg'),
              label: '添加参数',
              icon: Icons.add,
              onTap: _addArg,
            ),
            GlassButton(
              key: const Key('jvm-paste-args'),
              label: '粘贴参数文本',
              icon: Icons.content_paste,
              onTap: _pasteArgs,
            ),
          ],
        ),
      ],
    );
  }

  Widget _validationSection(BuildContext context) {
    final JvmValidationResult result = _store.validate(_current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('合法性检查'),
        SettingsNote('结论：${result.summary}'),
        if (result.hasIssues) const SizedBox(height: GlassScale.s2),
        for (final JvmValidationIssue issue in result.issues) ...<Widget>[
          SettingsNote('· ${issue.blocking ? '【阻断】' : '【提示】'}${issue.message}'),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _previewSection(BuildContext context) {
    final List<String> argv = JvmArgumentBuilder.build(
      _current,
      javaMajor: _store.javaMajor,
      probe: _store.probe,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('生成结果（argv）'),
        SettingsNote('共 ${argv.length} 项：'
            '${argv.isEmpty ? '（无参数）' : argv.join(' ')}'),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '上面这行只是预览文本；真正启动时会按数组逐项传给进程，不经过 shell。'
          '当前没有启动通道，这份 argv 不会被任何进程使用。',
        ),
      ],
    );
  }
}