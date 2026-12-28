import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/download_task.dart';
import '../models/minecraft_instance.dart';
import '../models/version_catalog.dart';
import '../state/download_manager_store.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import 'download_task_detail_page.dart';

/// Download management tab (ROUND3 stage 2).
///
/// **Hard rule: nothing here may look like a real download.** There is no
/// engine yet, so:
///   * the task list is empty and says why,
///   * every entry point ends in an explicit 未接入 error,
///   * no percentage, speed, ETA or "success" is ever rendered.
///
/// What is real: the task state model, the pause / resume / cancel / retry
/// state interface, the entry points, the download source list and the local
/// source import.
class DownloadManagerPage extends StatefulWidget {
  const DownloadManagerPage({
    super.key,
    required this.instances,
    this.manager,
  });

  final InstanceStore instances;

  /// Injected by tests; when omitted the page owns its own store.
  final DownloadManagerStore? manager;

  @override
  State<DownloadManagerPage> createState() => _DownloadManagerPageState();
}

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  DownloadManagerStore? _owned;

  DownloadManagerStore get _manager => widget.manager ?? _owned!;

  @override
  void initState() {
    super.initState();
    if (widget.manager == null) {
      _owned = DownloadManagerStore();
    }
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  /// Minecraft version the core entry points at: the selected instance's
  /// configured version, or the newest built-in candidate when none is set.
  String get _targetVersion {
    final String configured =
        widget.instances.selected?.minecraftVersion.trim() ?? '';
    if (configured.isNotEmpty) {
      return configured;
    }
    return VersionCatalog.minecraftVersions.first;
  }

  Future<void> _submit(DownloadRequest request) async {
    final DownloadManagerStore manager = _manager;
    await manager.requestDownload(request);
    if (!mounted) {
      return;
    }
    await showGlassNotice(
      context,
      title: manager.engineWired ? '已提交到下载队列' : '未接入下载引擎',
      message: manager.errorMessage ??
          '请求已被下载引擎接受，但当前版本还不能显示进度。',
    );
  }

  Future<void> _importSource() async {
    final String? value = await showGlassTextPrompt(
      context,
      title: '导入下载源',
      subtitle: '只保存在本地：未发起网络请求，也不会验证可达性',
      hintText: 'https://example.com/maven',
      confirmLabel: '保存',
    );
    if (value == null || !mounted) {
      return;
    }
    final DownloadManagerStore manager = _manager;
    final bool added = manager.importSource(value);
    if (!mounted) {
      return;
    }
    if (!added) {
      return;
    }
    await showGlassNotice(
      context,
      title: '已保存本地下载源',
      message: '「${manager.selectedSource.label}」已写入本地候选列表。'
          '未接入：尚未验证可达性，下载引擎也还没有接入。',
    );
  }

  String? _firstLoaderVersion(LoaderKind kind) {
    final List<String> versions =
        VersionCatalog.loaderVersions[kind] ?? const <String>[];
    if (versions.isEmpty) {
      return null;
    }
    return versions.first;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _manager,
      builder: (BuildContext context, _) {
        final DownloadManagerStore manager = _manager;
        final List<DownloadTask> tasks = manager.tasks;
        return SingleChildScrollView(
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '下载管理',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '下载引擎未接入：不显示任何伪造的进度、速度或成功状态',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (manager.errorMessage != null) ...<Widget>[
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
                const Divider(height: GlassScale.s4),
                const Text(
                  '下载入口（未接入下载引擎）',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: GlassScale.s1),
                Text(
                  '目标版本取自当前选中实例的配置（未配置时用内置候选），'
                  '点击只会提交请求；引擎未接入时请求以明确的未接入错误结束，'
                  '不会创建任务。',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GlassScale.s2),
                Wrap(
                  spacing: GlassScale.s2,
                  runSpacing: GlassScale.s2,
                  children: <Widget>[
                    GlassButton(
                      label: 'Minecraft 核心 $_targetVersion',
                      icon: Icons.download_outlined,
                      onTap: () => _submit(
                        DownloadRequest(
                          kind: DownloadKind.minecraftCore,
                          minecraftVersion: _targetVersion,
                        ),
                      ),
                    ),
                    for (final LoaderKind kind in LoaderKind.values)
                      if (kind.hasVersion)
                        GlassButton(
                          label: '${kind.label} 加载器',
                          icon: Icons.extension_outlined,
                          onTap: () => _submit(
                            DownloadRequest(
                              kind: DownloadKind.loader,
                              minecraftVersion: _targetVersion,
                              loader: kind,
                              loaderVersion: _firstLoaderVersion(kind),
                            ),
                          ),
                        ),
                  ],
                ),
                const Divider(height: GlassScale.s4),
                const Text(
                  '下载任务',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: GlassScale.s1),
                if (tasks.isEmpty)
                  const Text(
                    '还没有下载任务。下载引擎未接入，任务不会凭空出现，'
                    '这里也不会显示任何伪造的进度。',
                    style: TextStyle(fontSize: 12),
                  )
                else
                  for (final DownloadTask task in tasks) ...<Widget>[
                    _TaskRow(
                      task: task,
                      onDetail: () => DownloadTaskDetailPage.open(
                        context,
                        task: task,
                        manager: manager,
                      ),
                    ),
                    if (task != tasks.last)
                      const Divider(height: GlassScale.s3),
                  ],
                const Divider(height: GlassScale.s4),
                const Text(
                  '下载源',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: GlassScale.s1),
                Wrap(
                  spacing: GlassScale.s2,
                  runSpacing: GlassScale.s1,
                  children: <Widget>[
                    for (final DownloadSource source in manager.sources)
                      ChoiceChip(
                        label: Text(source.label),
                        selected: manager.selectedSourceId == source.id,
                        onSelected: (_) => manager.selectSource(source.id),
                      ),
                  ],
                ),
                const SizedBox(height: GlassScale.s1),
                Text(
                  '当前来源：${manager.selectedSource.label}（${manager.selectedSource.note}）',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GlassScale.s2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassButton(
                    label: '导入下载源',
                    icon: Icons.link,
                    onTap: _importSource,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task, required this.onDetail});

  final DownloadTask task;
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
                task.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${task.kind.label} · ${task.status.label}',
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