import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/minecraft_instance.dart';
import '../models/version_catalog.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/version_selector_sheet.dart';

/// Per-instance settings (ROUND3 stage 1).
///
/// Everything here edits the **local instance configuration** through
/// [InstanceStore]; it does not touch the filesystem layout of a real `.minecraft`
/// directory and it does not start a game. The Java / JVM / memory rows are
/// configuration values only — no runtime is wired yet.
class InstanceSettingsPage extends StatefulWidget {
  const InstanceSettingsPage({
    super.key,
    required this.store,
    required this.instanceId,
  });

  final InstanceStore store;
  final String instanceId;

  /// Pushes the page on top of the shell.
  static Future<void> open(
    BuildContext context, {
    required InstanceStore store,
    required String instanceId,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InstanceSettingsPage(
          store: store,
          instanceId: instanceId,
        ),
      ),
    );
  }

  @override
  State<InstanceSettingsPage> createState() => _InstanceSettingsPageState();
}

class _InstanceSettingsPageState extends State<InstanceSettingsPage> {
  final TextEditingController _jvmArgs = TextEditingController();
  String? _syncedInstanceId;

  @override
  void dispose() {
    _jvmArgs.dispose();
    super.dispose();
  }

  /// Keeps the free-form field in sync without fighting the user's typing.
  void _syncJvmArgs(MinecraftInstance instance) {
    if (_syncedInstanceId == instance.id && _jvmArgs.text == instance.jvmArgs) {
      return;
    }
    if (_syncedInstanceId != instance.id ||
        !_jvmArgs.text.startsWith(instance.jvmArgs)) {
      _jvmArgs.text = instance.jvmArgs;
    }
    _syncedInstanceId = instance.id;
  }

  Future<void> _rename(MinecraftInstance instance) async {
    final String? name = await showGlassTextPrompt(
      context,
      title: '重命名实例',
      initialValue: instance.name,
      hintText: '实例名称',
    );
    if (name == null) {
      return;
    }
    widget.store.rename(instance.id, name);
  }

  Future<void> _openVersionSelector(MinecraftInstance instance) {
    return showVersionSelectorSheet(
      context,
      store: widget.store,
      instanceId: instance.id,
    );
  }

  Future<void> _delete(MinecraftInstance instance) async {
    final bool ok = await showGlassConfirm(
      context,
      title: '删除实例',
      message: '将从实例列表中移除「${instance.name}」。'
          '该操作只删除本地配置，不会删除磁盘上的游戏文件。',
    );
    if (!ok) {
      return;
    }
    widget.store.delete(instance.id);
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (BuildContext context, _) {
        final MinecraftInstance? instance = widget.store.byId(widget.instanceId);
        if (instance == null) {
          return const GlassFullPage(
            title: '实例设置',
            child: _MissingInstance(),
          );
        }
        _syncJvmArgs(instance);
        return GlassFullPage(
          title: '实例设置 · ${instance.name}',
          subtitle: '仅编辑本地配置；未扫描磁盘、未接入启动',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _SettingRow(
                    label: '实例名称',
                    value: instance.name,
                    action: GlassButton(
                      label: '重命名',
                      icon: Icons.edit_outlined,
                      onTap: () => _rename(instance),
                    ),
                  ),
                  _SettingRow(
                    label: 'Minecraft 版本',
                    value: instance.hasVersion
                        ? instance.minecraftVersion
                        : '未选择版本',
                    action: GlassButton(
                      label: '版本选择',
                      icon: Icons.inventory_2_outlined,
                      onTap: () => _openVersionSelector(instance),
                    ),
                  ),
                  _SettingRow(
                    label: '加载器',
                    value: instance.loaderVersion.isEmpty
                        ? instance.loader.label
                        : '${instance.loader.label} '
                            '${instance.loaderVersion}',
                  ),
                  const SizedBox(height: GlassScale.s4),
                  const _SectionLabel('Java 运行时（仅配置，未接入运行时管理）'),
                  const SizedBox(height: GlassScale.s2),
                  Wrap(
                    spacing: GlassScale.s2,
                    runSpacing: GlassScale.s2,
                    children: <Widget>[
                      ChoiceChip(
                        label: const Text('未设置'),
                        selected: instance.javaMajor == 0,
                        onSelected: (_) => widget.store
                            .update(instance.copyWith(javaMajor: 0)),
                      ),
                      for (final int major in VersionCatalog.javaMajors)
                        ChoiceChip(
                          label: Text('Java $major'),
                          selected: instance.javaMajor == major,
                          onSelected: (_) => widget.store
                              .update(instance.copyWith(javaMajor: major)),
                        ),
                    ],
                  ),
                  if (VersionCatalog.recommendedJava(
                        instance.minecraftVersion,
                      ) !=
                      null) ...<Widget>[
                    const SizedBox(height: GlassScale.s1),
                    Text(
                      '按 ${instance.minecraftVersion} 推断的推荐值：'
                      'Java ${VersionCatalog.recommendedJava(instance.minecraftVersion)}'
                      '（推断，不代表本机已安装）',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: GlassScale.s4),
                  const _SectionLabel('内存分配（仅配置，未接入 JVM 启动）'),
                  const SizedBox(height: GlassScale.s2),
                  Wrap(
                    spacing: GlassScale.s2,
                    runSpacing: GlassScale.s2,
                    children: <Widget>[
                      ChoiceChip(
                        label: const Text('未设置'),
                        selected: instance.memoryMb == 0,
                        onSelected: (_) => widget.store
                            .update(instance.copyWith(memoryMb: 0)),
                      ),
                      for (final int mb in VersionCatalog.memoryPresets)
                        ChoiceChip(
                          label: Text('$mb MB'),
                          selected: instance.memoryMb == mb,
                          onSelected: (_) => widget.store
                              .update(instance.copyWith(memoryMb: mb)),
                        ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s4),
                  const _SectionLabel('JVM 参数（仅保存文本）'),
                  const SizedBox(height: GlassScale.s2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _jvmArgs,
                          decoration: const InputDecoration(
                            hintText: '-XX:+UseG1GC …',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: GlassScale.s2),
                      GlassButton(
                        label: '保存参数',
                        onTap: () => widget.store.update(
                          instance.copyWith(jvmArgs: _jvmArgs.text.trim()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s5),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: GlassButton(
                      label: '删除实例',
                      icon: Icons.delete_outline,
                      onTap: () => _delete(instance),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MissingInstance extends StatelessWidget {
  const _MissingInstance();

  @override
  Widget build(BuildContext context) {
    return const GlassPanel(
      role: GlassRole.panel,
      padding: EdgeInsets.all(GlassScale.cardPad),
      child: Text('该实例已被删除。'),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.value,
    this.action,
  });

  final String label;
  final String value;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: GlassScale.s3),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    );
  }
}