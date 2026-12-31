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
        final target = session.privateSelected ? '应用私有目录' :
            session.writable ? '公共目录' : '暂停写入';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('存储管理', style: Theme.of(context).textTheme.titleMedium),
            Text(session.bootstrap.manager.rootPath),
            if (busy) const Text('正在检查存储…') else ...[
              Text('所有文件权限：$permission'),
              Text(granted && status != null
                  ? '目录探测：${status.readable ? '可读' : '不可读'} · ${status.writable ? '可写' : '不可写'}'
                  : '目录探测：未验证'),
              Text('设置写入：$target'),
              if (local) const Text('私有设置卸载后会丢失。尚未执行迁移，请勿卸载。'),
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
          ],
        );
      },
    );
  }
}
