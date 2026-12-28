import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/download_task.dart';
import '../models/minecraft_instance.dart';
import '../state/download_manager_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/glass_full_page.dart';

/// Detail of one download task (ROUND3 stage 2).
///
/// **Nothing here invents a download.** Progress, speed and remaining bytes
/// are only rendered when a task carries a [DownloadProgress] reported by a
/// real engine; with the stage-2 placeholder engine no task exists at all, so
/// every field says 未接入 instead of drawing a fake progress bar.
///
/// What is real: the state model, the pause / resume / cancel / retry state
/// interface, and the failure reason with its retry entry.
class DownloadTaskDetailPage extends StatelessWidget {
  const DownloadTaskDetailPage({
    super.key,
    required this.task,
    required this.manager,
  });

  final DownloadTask task;
  final DownloadManagerStore manager;

  /// Pushes the detail page on top of the shell.
  static Future<void> open(
    BuildContext context, {
    required DownloadTask task,
    required DownloadManagerStore manager,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloadTaskDetailPage(task: task, manager: manager),
      ),
    );
  }

  Future<void> _control(
    BuildContext context, {
    required String action,
    required Future<bool> Function(String taskId) call,
  }) async {
    final bool accepted = await call(task.id);
    if (!context.mounted || accepted) {
      return;
    }
    await showGlassNotice(
      context,
      title: '$action 未生效',
      message: manager.errorMessage ?? '$action 没有被下载引擎接受。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return GlassFullPage(
      title: '下载任务 · ${task.label}',
      subtitle: '下载引擎未接入：不显示任何伪造的进度、速度或成功状态',
      child: GlassPanel(
        role: GlassRole.panel,
        padding: const EdgeInsets.all(GlassScale.cardPad),
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: manager,
            builder: (BuildContext context, _) {
              // Always read the live task: a snapshot would show a status the
              // engine already changed.
              final DownloadTask current = manager.taskById(task.id) ?? task;
              final DownloadProgress? progress = current.progress;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '任务：${current.label}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '任务类型：${current.kind.label}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '状态：${current.status.label}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Minecraft 版本：${current.minecraftVersion}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (current.loader != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      '加载器：${current.loader!.label}'
                      '${(current.loaderVersion ?? '').isEmpty ? '（未指定加载器版本）' : ' ${current.loaderVersion}'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: GlassScale.s2),
                  Text(
                    '注意：Minecraft 版本、加载器版本与实例是三件事；'
                    '这里的任务只是下载队列里的一条记录，不等于实例。',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '进度（仅引擎回报时显示）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  if (progress == null) ...<Widget>[
                    const Text(
                      '未接入：没有收到任何下载进度回报，因此这里不显示百分比、'
                      '速度与剩余数据量。',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '已接收：未接入 / 总计：未接入 / 速度：未接入 / 剩余：未接入'
                      ' / 预计剩余时间：未接入',
                      style: TextStyle(fontSize: 12),
                    ),
                  ] else ...<Widget>[
                    Text(
                      '已接收 ${_bytes(progress.receivedBytes)} / '
                      '总计 ${progress.totalBytes <= 0 ? '未接入' : _bytes(progress.totalBytes)}'
                      '（${(progress.fraction * 100).toStringAsFixed(1)}%）',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '速度：${progress.bytesPerSecond == null ? '未接入（引擎未回报速度）' : '${_bytes(progress.bytesPerSecond!)}/s'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '剩余数据量：${progress.totalBytes <= 0 ? '未接入（引擎未回报总量）' : _bytes(progress.remainingBytes)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '预计剩余时间：${progress.eta == null ? '未接入（缺少速度或总量）' : _duration(progress.eta!)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  const Divider(height: GlassScale.s4),
                  const Text(
                    '失败原因与重试',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: GlassScale.s1),
                  Text(
                    current.failureReason == null
                        ? '没有失败原因：任务当前不是失败状态，也没有引擎回报过错误。'
                        : '失败原因：${current.failureReason}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (manager.errorMessage != null) ...<Widget>[
                    const SizedBox(height: GlassScale.s1),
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
                  const SizedBox(height: GlassScale.s2),
                  Wrap(
                    spacing: GlassScale.s2,
                    runSpacing: GlassScale.s2,
                    children: <Widget>[
                      GlassButton(
                        label: '暂停',
                        icon: Icons.pause,
                        onTap: current.status.canPause
                            ? () => _control(
                                  context,
                                  action: '暂停',
                                  call: manager.pause,
                                )
                            : null,
                      ),
                      GlassButton(
                        label: '继续',
                        icon: Icons.play_arrow,
                        onTap: current.status.canResume
                            ? () => _control(
                                  context,
                                  action: '继续',
                                  call: manager.resume,
                                )
                            : null,
                      ),
                      GlassButton(
                        label: '取消',
                        icon: Icons.close,
                        onTap: current.status.canCancel
                            ? () => _control(
                                  context,
                                  action: '取消',
                                  call: manager.cancel,
                                )
                            : null,
                      ),
                      GlassButton(
                        label: '重试',
                        icon: Icons.refresh,
                        onTap: current.status.canRetry
                            ? () => _control(
                                  context,
                                  action: '重试',
                                  call: manager.retry,
                                )
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s2),
                  Text(
                    '按钮是否可用取决于任务状态（暂停：排队中/下载中；继续：已暂停；'
                    '取消：未结束且未失败；重试：失败）。下载引擎未接入时，'
                    '这些操作都会以明确的未接入错误结束。',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static String _bytes(int value) {
    if (value < 0) {
      return '$value B';
    }
    if (value < 1024) {
      return '$value B';
    }
    final double kb = value / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(1)} KB';
    }
    final double mb = kb / 1024;
    if (mb < 1024) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }

  static String _duration(Duration value) {
    final int seconds = value.inSeconds;
    if (seconds < 60) {
      return '$seconds 秒';
    }
    return '${seconds ~/ 60} 分 ${seconds % 60} 秒';
  }
}
