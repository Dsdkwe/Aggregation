import 'dart:io';

import 'storage_layout.dart';
import 'storage_manager.dart';
import 'storage_provider.dart';

/// Serializes startup, permission returns and foreground checks.
/// Never requests access from a passive check or adopts unmarked data.
class StorageBootstrap {
  StorageBootstrap(this.manager);

  final StorageManager manager;
  Future<void> _tail = Future<void>.value();

  Future<StorageStatus> check({bool requestAccess = false, bool adopt = false}) {
    final Future<StorageStatus> result = _tail.then((_) async {
      if (requestAccess) {
        await manager.requestPermission();
      }
      final StorageStatus status = await manager.init();
      if (adopt && status.health == StorageHealth.needsUserConfirmation &&
          status.permission == StoragePermission.granted &&
          status.readable && status.writable) {
        final String marker = '${manager.rootPath}/${StorageLayout.markerPath}';
        if (await FileSystemEntity.type(marker, followLinks: false) != FileSystemEntityType.notFound) {
          throw const FileSystemException('已有目录标记异常，未覆盖，请先备份检查');
        }
        final LayoutResult layout = await manager.ensureLayout(adoptExisting: true);
        if (!layout.ok) {
          throw FileSystemException(layout.error ?? '无法确认目录');
        }
        return manager.init();
      }
      if (status.permission != StoragePermission.granted ||
          status.health != StorageHealth.uninitialized) {
        return status;
      }
      final Directory root = Directory(manager.rootPath);
      if (status.exists && (!status.readable || !status.writable)) {
        return status;
      }
      if (await File('${root.path}/${StorageLayout.markerPath}').exists()) {
        throw const FileSystemException('目录标记异常，未覆盖原有数据');
      }
      final LayoutResult layout = await manager.ensureLayout();
      if (!layout.ok) {
        throw FileSystemException(layout.error ?? '公共目录初始化失败', root.path);
      }
      return manager.init();
    });
    // Surface errors to this caller without poisoning later retry attempts.
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static bool canUsePublicRoot(StorageStatus status) =>
      status.health == StorageHealth.ok &&
      status.permission == StoragePermission.granted &&
      status.readable && status.writable;
}