import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../services/storage_manager.dart';
import '../services/storage_provider.dart';
import '../state/storage_session.dart';

/// Only gates entry. A foreground recheck must not unmount an active shell.
class StorageGate extends StatefulWidget {
  const StorageGate({super.key, required this.session, required this.child});
  final StorageSession? session;
  final Widget child;

  @override
  State<StorageGate> createState() => _StorageGateState();
}

class _StorageGateState extends State<StorageGate> {
  late bool entered = (widget.session?.writable ?? true) || (widget.session?.privateSelected ?? false);

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (entered || session == null) return widget.child;
    return StorageGuide(
      session: session,
      onContinue: () => setState(() => entered = true),
    );
  }
}

class StorageGuide extends StatelessWidget {
  const StorageGuide({super.key, required this.session, required this.onContinue});
  final StorageSession session;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: GlassPanel(
                child: ListenableBuilder(listenable: session, builder: _content),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Widget? child) {
    final status = session.status;
    final busy = session.checking;
    final ready = session.writable;
    final adopt = status?.health == StorageHealth.needsUserConfirmation;
    final request = status?.health == StorageHealth.needsPermission;
    final denied = status?.permission == StoragePermission.denied;
    final title = session.pair?.needsChoice == true ? '需要选择设置副本' : busy ? '正在检查存储…' : ready ? '公共目录已就绪' :
        adopt ? '发现已有游戏数据' : request ? '选择游戏数据位置' : '公共目录暂不可用';
    final detail = session.error ?? (ready ? '设置和实例将保存到以下公共目录。' :
        adopt ? '确认后将补齐目录和标记，保留已有文件。请先核对路径。' :
        request ? '管理所有文件权限允许读写共享存储，用于保存游戏与配置。' :
        status?.health == StorageHealth.needsAppUpgrade ? '目录版本较新，请先升级启动器。' :
        '请检查目录权限、可用空间和数据版本，然后重试。');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(session.bootstrap.manager.rootPath),
        if (!busy) Text(detail),
        if (!ready && !busy) Text(denied
            ? '暂不授权：设置仅存应用私有目录，卸载后会丢失；实例修改仅本次有效。'
            : '跳过后公共目录保持只读或不可用，修改可能无法保存。'),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 4, children: <Widget>[
          FilledButton(
            key: const Key('storage-guide-action'),
            onPressed: busy ? null : ready ? onContinue : () => session.refresh(
              requestAccess: request, adopt: adopt,
            ),
            child: Text(busy ? '检查中' : ready ? '进入启动器' : adopt ? '确认使用此目录' :
                request ? '前往授权' : '重新检查'),
          ),
          if (!ready) TextButton(
            onPressed: busy ? null : () async {
              if (denied) await session.selectPrivate();
              if (!context.mounted) return;
              onContinue();
            },
            child: Text(request ? '暂不授权' : session.pair?.needsChoice == true ? '进入启动器处理' : '暂时跳过'),
          ),
        ]),
      ],
    );
  }
}
