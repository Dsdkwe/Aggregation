import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/mc_version.dart';
import '../models/minecraft_instance.dart';
import '../models/version_catalog.dart';
import '../state/instance_store.dart';
import '../state/version_manager_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_full_page.dart';
import 'version_detail_page.dart';

/// Version management page (ROUND3 stage 2).
///
/// What is **real** here:
///   * the built-in candidate list with its type (正式版 / 快照版 / 旧版本)
///   * the type filter
///   * the instance ↔ version association, read from [InstanceStore]
///     (local configuration only)
///   * applying a Minecraft version to the currently selected instance
///
/// What is **not wired** and is reported as 未接入 instead of simulated:
///   * fetching `version_manifest_v2.json` (刷新清单 ends in a real error)
///   * scanning the `.minecraft` directory for installed versions
///   * downloading client jars / loader installers
class VersionManagementPage extends StatefulWidget {
  const VersionManagementPage({
    super.key,
    required this.instances,
    this.manager,
  });

  final InstanceStore instances;

  /// Injected by tests; when omitted the page owns its own store.
  final VersionManagerStore? manager;

  /// Pushes the page on top of the shell.
  static Future<void> open(
    BuildContext context, {
    required InstanceStore store,
    VersionManagerStore? manager,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VersionManagementPage(
          instances: store,
          manager: manager,
        ),
      ),
    );
  }

  @override
  State<VersionManagementPage> createState() => _VersionManagementPageState();
}

class _VersionManagementPageState extends State<VersionManagementPage> {
  VersionManagerStore? _owned;

  VersionManagerStore get _manager => widget.manager ?? _owned!;

  @override
  void initState() {
    super.initState();
    if (widget.manager == null) {
      _owned = VersionManagerStore(instances: widget.instances);
    }
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_manager, widget.instances]),
      builder: (BuildContext context, _) {
        final VersionManagerStore manager = _manager;
        final List<McVersionEntry> visible = manager.visibleEntries;
        final bool loading = manager.status == VersionListStatus.loading;
        return GlassFullPage(
          title: '版本管理',
          subtitle: '内置候选条目（非真实版本清单）；磁盘扫描与下载未接入',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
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
                              '版本清单',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              manager.listSource == VersionListSource.manifest
                                  ? '来源：已获取的真实版本清单'
                                  : '来源：内置候选条目（未接入真实清单）',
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
                        label: loading ? '获取中…' : '刷新清单',
                        icon: Icons.refresh,
                        onTap: loading
                            ? null
                            : () {
                                manager.refreshManifest();
                              },
                      ),
                    ],
                  ),
                  if (manager.status == VersionListStatus.error &&
                      manager.errorMessage != null) ...<Widget>[
                    const SizedBox(height: GlassScale.s2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.error_outline,
                          size: 16,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: GlassScale.s1),
                        Expanded(
                          child: Text(
                            manager.errorMessage!,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: GlassScale.s3),
                  Wrap(
                    spacing: GlassScale.s2,
                    runSpacing: GlassScale.s1,
                    children: <Widget>[
                      _TypeChip(
                        label: '全部',
                        selected: manager.filter == null,
                        onTap: () => manager.setFilter(null),
                      ),
                      for (final McVersionType type in McVersionType.values)
                        _TypeChip(
                          label: type.label,
                          selected: manager.filter == type,
                          onTap: () => manager.setFilter(type),
                        ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s2),
                  if (visible.isEmpty)
                    const Text(
                      '当前筛选没有匹配的内置候选条目。',
                      style: TextStyle(fontSize: 12),
                    )
                  else
                    for (final McVersionEntry entry in visible) ...<Widget>[
                      _VersionRow(
                        entry: entry,
                        instanceCount:
                            manager.instancesUsingVersion(entry.id).length,
                        onDetail: () => VersionDetailPage.open(
                          context,
                          entry: entry,
                          instances: widget.instances,
                        ),
                      ),
                      if (entry != visible.last)
                        const Divider(height: GlassScale.s3),
                    ],
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '加载器信息（未接入加载器元数据）',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  for (final LoaderKind kind in LoaderKind.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${kind.label}：${_loaderSummary(kind)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: GlassScale.s1),
                  const Text(
                    '加载器版本与 Minecraft 版本是两回事：上面是各加载器可用的候选版本号，'
                    '安装器与元数据接口尚未接入。',
                    style: TextStyle(fontSize: 12),
                  ),
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '实例与版本关联',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  const Text(
                    '仅本地配置：以下内容来自 InstanceStore，未扫描磁盘。',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  if (widget.instances.instances.isEmpty)
                    const Text(
                      '还没有实例配置。',
                      style: TextStyle(fontSize: 12),
                    )
                  else
                    for (final MinecraftInstance instance
                        in widget.instances.instances)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '${instance.name} · ${instance.versionLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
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

  String _loaderSummary(LoaderKind kind) {
    final List<String> versions =
        VersionCatalog.loaderVersions[kind] ?? const <String>[];
    final int using = widget.instances.instances
        .where((MinecraftInstance instance) => instance.loader == kind)
        .length;
    if (versions.isEmpty) {
      return '无独立加载器版本 · $using 个实例';
    }
    return '${versions.join(' / ')} · $using 个实例';
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({
    required this.entry,
    required this.instanceCount,
    required this.onDetail,
  });

  final McVersionEntry entry;
  final int instanceCount;
  final VoidCallback onDetail;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                entry.id,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${entry.type.label} · $instanceCount 个实例使用',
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
          label: '详情',
          icon: Icons.info_outline,
          onTap: onDetail,
        ),
      ],
    );
  }
}