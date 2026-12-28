import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/mc_version.dart';
import '../models/minecraft_instance.dart';
import '../models/version_catalog.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/glass_full_page.dart';

/// Details of one **Minecraft version id** (ROUND3 stage 2).
///
/// Keeps the three concepts apart on purpose:
///   * Minecraft 版本 — [entry] (e.g. `1.21.4`, 快照版 `24w33a`)
///   * 加载器版本 — e.g. Fabric `0.16.10`, a different object entirely
///   * 实例 — a local record in [InstanceStore]
///
/// Nothing here claims a file exists on disk: a disk scan and the download
/// engine are not wired, and the page says so.
class VersionDetailPage extends StatelessWidget {
  const VersionDetailPage({
    super.key,
    required this.entry,
    required this.instances,
  });

  final McVersionEntry entry;
  final InstanceStore instances;

  /// Pushes the detail page on top of the shell.
  static Future<void> open(
    BuildContext context, {
    required McVersionEntry entry,
    required InstanceStore instances,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VersionDetailPage(
          entry: entry,
          instances: instances,
        ),
      ),
    );
  }

  Future<void> _applyToSelected(BuildContext context) async {
    final MinecraftInstance? selected = instances.selected;
    if (selected == null) {
      await showGlassNotice(
        context,
        title: '没有可应用的实例',
        message: '实例列表是空的。请先到实例页新建一个实例，再把版本写进它的本地配置。',
      );
      return;
    }
    instances.update(selected.copyWith(minecraftVersion: entry.id));
    if (!context.mounted) {
      return;
    }
    await showGlassNotice(
      context,
      title: '已写入本地配置',
      message: '已把 Minecraft 版本 ${entry.id} 写入实例「${selected.name}」的本地配置。'
          '没有下载任何文件，也没有改动磁盘上的游戏目录。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int? java = VersionCatalog.recommendedJava(entry.id);
    return GlassFullPage(
      title: '版本详情 · ${entry.id}',
      subtitle: '内置候选条目；未接入真实版本清单与下载',
      child: GlassPanel(
        role: GlassRole.panel,
        padding: const EdgeInsets.all(GlassScale.cardPad),
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: instances,
            builder: (BuildContext context, _) {
              final List<MinecraftInstance> using = instances.instances
                  .where((MinecraftInstance i) => i.minecraftVersion == entry.id)
                  .toList(growable: false);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Minecraft 版本：${entry.id}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '版本类型：${entry.type.label}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    java == null
                        ? 'Java 建议：未知'
                        : 'Java 建议：Java $java（仅提示，未接入运行时）',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: GlassScale.s2),
                  Text(
                    '注意：Minecraft 版本（${entry.id}）、加载器版本（例如 Fabric 0.16.10）'
                    '和实例是三件事，互不等同。',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '加载器候选（未接入加载器元数据）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  for (final LoaderKind kind in LoaderKind.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${kind.label}：${_loaderSummary(kind)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '使用该版本的实例（仅本地配置）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  if (using.isEmpty)
                    const Text(
                      '没有实例使用该版本。',
                      style: TextStyle(fontSize: 12),
                    )
                  else
                    for (final MinecraftInstance instance in using)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '${instance.name} · ${instance.versionLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  const SizedBox(height: GlassScale.s3),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: GlassButton(
                      label: '应用到当前实例',
                      icon: Icons.playlist_add_check,
                      primary: true,
                      onTap: () => _applyToSelected(context),
                    ),
                  ),
                  const SizedBox(height: GlassScale.s2),
                  const Text(
                    '未接入：版本 JSON 解析、客户端 JAR 校验与下载都没有接入；'
                    '上面的按钮只写本地配置。',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _loaderSummary(LoaderKind kind) {
    final List<String> versions =
        VersionCatalog.loaderVersions[kind] ?? const <String>[];
    if (versions.isEmpty) {
      return '无独立加载器版本';
    }
    return versions.join(' / ');
  }
}