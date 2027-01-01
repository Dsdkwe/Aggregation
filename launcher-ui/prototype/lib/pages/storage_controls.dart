import 'permissions.dart';
import 'package:flutter/material.dart';

import '../services/storage_manager.dart';
import '../services/storage_provider.dart';
import '../state/settings_persistence.dart';
import '../state/storage_session.dart';

class StorageControls extends StatelessWidget {
  const StorageControls({super.key, required this.session, this.persistence});
  final StorageSession session;
  final SettingsPersistence? persistence;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([session, persistence]),
      builder: (context, _) {
        final status = session.status;
        final busy = session.checking;
        final locked = busy || (persistence?.saving ?? false);
        final local = session.privateSelected || (persistence?.degraded ?? false);
        final access = status?.permission;
        final granted = access == StoragePermission.granted;
        final permission = granted ? '已授权' : access == StoragePermission.denied ? '未授权' : '未知';
        final adopt = status?.health == StorageHealth.needsUserConfirmation;
        final review = session.review;
        final pair = session.pair;
        final conflict = pair?.needsChoice ?? false;
        final target = conflict ? '暂停写入' : session.privateSelected ? '应用私有目录' :
            session.writable ? '公共目录' : '暂停写入';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('存储管理', style: Theme.of(context).textTheme.titleMedium),
            Text(session.bootstrap.manager.rootPath),
            if (busy) Text(session.repairing ? '正在备份和重建索引…' : session.transferring ? '正在校验并迁移设置…' : '正在检查存储…') else ...[
              Text('所有文件权限：$permission'),
              Text(granted && status != null
                  ? '目录探测：${status.readable ? '可读' : '不可读'} · ${status.writable ? '可写' : '不可写'}'
                  : '目录探测：未验证'),
              Text('设置写入：$target'),
              if (local && !conflict) const Text('私有设置卸载后会丢失。尚未执行迁移，请勿卸载。'),
              if (session.repairReport != null) Text(session.repairReport!),
              if (review != null && review.showReport) ...[
                Text(review.summary),
                if (review.indexOnly.isNotEmpty)
                  Text('暂未创建目录的实例：${review.indexOnly.length}，保留原记录。'),
                if (review.blocked)
                  Text('可新增：${review.entries.length}，未识别：${review.skipped}。'),
                if (review.repairable) ...[
                  Text(review.entries.take(5).map((row) => row['name']).join('、')),
                  FilledButton(
                    onPressed: locked || !session.writable ? null : () async {
                      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                        scrollable: true,
                        title: Text(review.merging ? '确认追加实例？' : '确认重建实例索引？'),
                        content: Text(review.merging ? '备份原索引并追加 ${review.entries.length} 个实例，保留原记录及当前选择。' : '将写入 ${review.entries.length} 个实例，已有损坏索引会先备份。仅存在于旧索引的记录不会合并，当前实例选择也将重置。'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(review.merging ? '确认追加' : '确认重建')),
                        ],
                      ));
                      if (ok == true && context.mounted) await session.repairIndex(review);
                    }, child: Text(review.merging ? '追加未登记实例' : '重建实例索引')),
                ] else if (review.blocked) const Text('无法安全重建，请检查原始文件后重新检测。'),
              ],
              if (pair != null) Text(pair.description),
              if (pair != null && conflict) ...[
                const Text('选择后使用公共目录。原私有文件将归档；替换已有公共设置前会备份。'),
                if (!pair.publicOk && !pair.privateOk)
                  const Text('没有可用副本，请先从备份恢复。'),
                Wrap(spacing: 8, children: [
                  if (pair.privateOk) FilledButton(
                    onPressed: locked ? null : () => session.choose(useLocal: true),
                    child: Text(pair.shared == null ? '迁移私有设置' : '用私有设置替换公共设置'),
                  ),
                  if (pair.publicOk) TextButton(
                    onPressed: locked ? null : () => session.choose(useLocal: false),
                    child: const Text('保留公共设置并归档私有设置'),
                  ),
                ]),
              ],
              if (adopt) const Text('目录内已有文件。请核对路径，确认后将补齐目录和标记。'),
              if (session.error != null) Text(session.error!),
              if (status?.health == StorageHealth.needsAppUpgrade)
                const Text('目录版本较新，请升级启动器。'),
              if (status?.health == StorageHealth.needsUpgrade)
                const Text('目录需要升级，暂不写入。'),
            ],
            Wrap(spacing: 8, children: [
              if (!granted) FilledButton(
                onPressed: locked ? null : () => session.refresh(requestAccess: true),
                child: const Text('前往授权'),
              ),
              if (adopt) FilledButton(
                onPressed: locked ? null : () => session.refresh(adopt: true),
                child: const Text('确认使用此目录'),
              ),
              TextButton(
                key: const Key('storage-recheck'),
                onPressed: locked ? null : () => session.refresh(),
                child: const Text('重新检测'),
              ),
            ]),
            const Divider(),
            PermissionPanel(locked: locked),
            const Divider(),
          ],
        );
      },
    );
  }
}
