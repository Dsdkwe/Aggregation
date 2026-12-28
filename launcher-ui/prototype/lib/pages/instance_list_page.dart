import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/minecraft_instance.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import 'instance_settings_page.dart';
import 'version_management_page.dart';

/// Instance tab for ROUND3 stage 1.
///
/// The list comes from [InstanceStore] (local configuration only). It does
/// **not** scan a `.minecraft` directory: the UI states that explicitly so a
/// user cannot mistake these rows for discovered installations.
///
/// Blur budget: one `panel` here + the shell's bottom nav = 2 (≤ 3).
class InstanceListPage extends StatelessWidget {
  const InstanceListPage({super.key, required this.store});

  final InstanceStore store;

  Future<void> _create(BuildContext context) async {
    final String? name = await showGlassTextPrompt(
      context,
      title: '新建实例',
      hintText: '实例名称',
      subtitle: '只创建一条本地配置记录；不扫描磁盘、不下载版本文件。',
      confirmLabel: '创建',
    );
    if (name == null) {
      return;
    }
    store.create(name: name);
  }

  Future<void> _rename(BuildContext context, MinecraftInstance instance) async {
    final String? name = await showGlassTextPrompt(
      context,
      title: '重命名实例',
      initialValue: instance.name,
      hintText: '实例名称',
    );
    if (name == null) {
      return;
    }
    store.rename(instance.id, name);
  }

  Future<void> _delete(BuildContext context, MinecraftInstance instance) async {
    final bool ok = await showGlassConfirm(
      context,
      title: '删除实例',
      message: '将从实例列表中移除「${instance.name}」。'
          '该操作只删除本地配置，不会删除磁盘上的游戏文件。',
    );
    if (!ok) {
      return;
    }
    store.delete(instance.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) {
        final List<MinecraftInstance> instances = store.instances;
        return SingleChildScrollView(
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Text(
                            '实例列表',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '仅本地配置；未扫描磁盘（未接入）',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: GlassScale.s2),
                    GlassButton(
                      label: '版本管理',
                      icon: Icons.layers_outlined,
                      onTap: () => VersionManagementPage.open(
                        context,
                        store: store,
                      ),
                    ),
                    const SizedBox(width: GlassScale.s1),
                    GlassButton(
                      label: '新建实例',
                      icon: Icons.add,
                      onTap: () => _create(context),
                    ),
                  ],
                ),
                if (!store.persistenceAvailable) ...<Widget>[
                  const SizedBox(height: GlassScale.s2),
                  Text(
                    '仅内存模式：配置文件 ${FileInstanceStorage.defaultPath} '
                    '未写入成功，重启后这些实例会丢失。',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: GlassScale.s3),
                if (instances.isEmpty)
                  _EmptyHint(onCreate: () => _create(context))
                else
                  for (final MinecraftInstance instance in instances) ...<Widget>[
                    _InstanceRow(
                      instance: instance,
                      selected: instance.id == store.selectedId,
                      onSelect: () => store.select(instance.id),
                      onOpen: () => InstanceSettingsPage.open(
                        context,
                        store: store,
                        instanceId: instance.id,
                      ),
                      onRename: () => _rename(context, instance),
                      onDelete: () => _delete(context, instance),
                    ),
                    if (instance != instances.last)
                      const Divider(height: GlassScale.s3),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          '还没有实例配置。',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: GlassScale.s1),
        const Text(
          '实例只记录版本、加载器、Java 与内存这些本地配置项；'
          '真实目录扫描与版本下载尚未接入。',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: GlassScale.s3),
        Align(
          alignment: Alignment.centerLeft,
          child: GlassButton(
            label: '新建实例',
            icon: Icons.add,
            primary: true,
            onTap: onCreate,
          ),
        ),
      ],
    );
  }
}

class _InstanceRow extends StatelessWidget {
  const _InstanceRow({
    required this.instance,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });

  final MinecraftInstance instance;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      instance.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (selected) ...<Widget>[
                    const SizedBox(width: GlassScale.s1),
                    Text(
                      '· 当前',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${instance.versionLabel} · ${instance.javaLabel} · '
                '${instance.memoryLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: GlassScale.s2),
        if (!selected)
          GlassButton(label: '设为当前', onTap: onSelect),
        const SizedBox(width: GlassScale.s1),
        GlassButton(label: '设置', icon: Icons.tune, onTap: onOpen),
        const SizedBox(width: GlassScale.s1),
        GlassButton(label: '重命名', onTap: onRename),
        const SizedBox(width: GlassScale.s1),
        GlassButton(label: '删除', icon: Icons.delete_outline, onTap: onDelete),
      ],
    );
  }
}
