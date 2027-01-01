import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../glass/glass_widgets.dart';
import '../services/storage_provider.dart';

const permissionChannel = MethodChannel('aggregation/permissions');

Future<bool> needsPermissionGuide() async {
  try {
    return await permissionChannel.invokeMethod<bool>('seen') != true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return true;
  }
}

/// No audio capture: only checks and requests the Android permission.
class PermissionPanel extends StatefulWidget {
  const PermissionPanel({super.key, this.start, this.storage = const AndroidStorageProvider(), this.locked = false});
  final Future<void> Function(bool skipStorage)? start;
  final StorageProvider storage;
  final bool locked;

  @override
  State<PermissionPanel> createState() => _PermissionPanelState();
}

class _PermissionPanelState extends State<PermissionPanel> with WidgetsBindingObserver {
  String mic = 'unknown';
  StoragePermission files = StoragePermission.unknown;
  bool busy = false;
  bool get first => widget.start != null;
  bool get granted => files == StoragePermission.granted;
  bool get askMic => mic != 'granted' && mic != 'absent';
  static const labels = {
    'unknown': '检测失败', 'absent': '设备无麦克风', 'unasked': '未授权',
    'denied': '已拒绝', 'settings': '请在系统设置中检查', 'granted': '已授权',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) refresh();
  }

  Future<void> refresh({bool storage = false, bool audio = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (first) {
        if (storage && !granted) await widget.storage.request();
        files = await widget.storage.current();
      }
      if (!mounted) return;
      mic = await permissionChannel.invokeMethod<String>('status') ?? 'unknown';
      if (mounted && audio && askMic) {
        await permissionChannel.invokeMethod<String>('request');
        mic = await permissionChannel.invokeMethod<String>('status') ?? 'unknown';
      }
    } catch (_) {
      mic = 'unknown';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> enter() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await permissionChannel.invokeMethod<void>('finish');
    } catch (_) {
      // A preference failure must not prevent entry.
    }
    if (mounted) await widget.start!(!granted);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = busy || widget.locked;
    final content = Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(first ? '欢迎使用 Aggregation · 权限配置' : '麦克风权限',
          style: Theme.of(context).textTheme.titleMedium),
      if (first) ...[
        Text('所有文件访问权限：${granted ? '已授权' : files == StoragePermission.denied ? '未授权' : '未确认'}'),
        const Text('可读写共享存储，用于管理游戏、模组和存档。跳过后设置仅存私有目录，卸载会丢失；实例修改仅本次有效。'),
      ],
      Text('麦克风：${labels[mic] ?? '未知'}（可选）'),
      const Text('供语音模组申请音频输入。授权不会启动录音，也不影响普通游戏。'),
      if (busy) const Text('正在处理权限…'),
      Wrap(spacing: 8, children: [
        if (first && (!granted || askMic)) FilledButton(
          onPressed: disabled ? null : () => refresh(storage: true, audio: true),
          child: const Text('一键授权')),
        if (first && !granted) TextButton(
          onPressed: disabled ? null : () => refresh(storage: true), child: const Text('仅授权文件')),
        if (askMic) TextButton(onPressed: disabled ? null : () => refresh(audio: true),
          child: Text(mic == 'settings' ? '前往系统设置' : '授权麦克风')),
        if (!first) TextButton(onPressed: disabled ? null : () => refresh(), child: const Text('检测麦克风权限')),
        if (first) TextButton(onPressed: disabled ? null : enter,
          child: Text(granted ? '继续' : '暂时跳过')),
      ]),
    ]);
    if (!first) return content;
    return Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(12), child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720), child: GlassPanel(child: content),
      ),
    ))));
  }
}
