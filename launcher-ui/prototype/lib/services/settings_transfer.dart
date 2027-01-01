import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Null means absent, not unreadable. Keep the exact snapshot for stale checks.
class SettingsPair {
  const SettingsPair(this.shared, this.local);
  final List<int>? shared;
  final List<int>? local;

  static bool valid(List<int>? bytes) {
    if (bytes == null) return false;
    try {
      final dynamic doc = jsonDecode(utf8.decode(bytes));
      return doc is Map && doc['schemaVersion'] == 1 &&
          doc['ui'] is Map && doc['global'] is Map;
    } catch (_) {
      return false;
    }
  }

  bool get publicOk => valid(shared);
  bool get privateOk => valid(local);
  bool get same => publicOk && listEquals(shared, local);
  bool get needsChoice => (local != null && !same) || (shared != null && !publicOk);
  String get description {
    if (same) return '两份设置相同，无需迁移';
    if (shared == null && local == null) return '没有待迁移的设置';
    if (shared != null && !publicOk) return '公共设置损坏或版本不兼容';
    if (local != null && !privateOk) return '私有设置损坏或版本不兼容';
    if (shared == null) return '仅有私有设置，可复制到公共目录';
    return local == null ? '已使用公共设置' : '两份设置不同，请选择保留哪份';
  }
}

class SettingsTransfer {
  SettingsTransfer(this.shared, this.local);
  final File shared;
  final File local;

  Future<List<int>?> _read(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) throw const FileSystemException('设置路径不是普通文件');
    return file.readAsBytes();
  }

  Future<SettingsPair> inspect() async => SettingsPair(await _read(shared), await _read(local));

  Future<void> resolve(SettingsPair before, {required bool useLocal,
      required bool Function() allowed}) async {
    if (!before.needsChoice || !(useLocal ? before.privateOk : before.publicOk)) {
      throw StateError('所选设置不可用');
    }
    Future<void> verify() async {
      final current = await inspect();
      if (!allowed() || !listEquals(before.local, current.local) ||
          !listEquals(before.shared, current.shared)) {
        throw StateError('权限或文件已变化，请重新检测');
      }
    }
    await verify();
    if (useLocal) {
      await shared.parent.create(recursive: true);
      final dir = await shared.parent.createTemp('.settings-transfer-');
      final temp = File('${dir.path}/new.json');
      await temp.writeAsBytes(before.local!, flush: true);
      if (!listEquals(await temp.readAsBytes(), before.local)) throw StateError('临时文件校验失败');
      if (before.shared != null) {
        final backup = File('${dir.path}/original.json');
        await backup.writeAsBytes(before.shared!, flush: true);
        if (!listEquals(await backup.readAsBytes(), before.shared)) throw StateError('备份校验失败');
      }
      await verify();
      await temp.rename(shared.path);
      if (!listEquals(await _read(shared), before.local)) throw StateError('公共设置回读失败');
      if (before.shared == null) await dir.delete();
    }
    // Keep private bytes in a unique archive; never unlink the source.
    final archive = await local.parent.createTemp('settings-archive-');
    if (!listEquals(await _read(shared), useLocal ? before.local : before.shared) ||
        !listEquals(await _read(local), before.local) || !allowed()) {
      throw StateError('状态已变化，私有副本未归档，请重新检测');
    }
    await local.rename('${archive.path}/settings.json');
  }
}
