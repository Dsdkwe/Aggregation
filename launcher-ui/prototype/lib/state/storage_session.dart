import '../services/index_recovery.dart';
import 'dart:async';
import 'dart:io';
import '../services/settings_transfer.dart';

import 'package:flutter/widgets.dart';

import '../services/storage_bootstrap.dart';
import '../services/storage_manager.dart';
import '../services/storage_provider.dart';

/// One app-lifetime access decision shared by settings and instance storage.
class StorageSession extends ChangeNotifier with WidgetsBindingObserver {
  StorageSession(this.bootstrap, {this.transfer, this.preference, this.recovery});
  final IndexRecovery? recovery;
  IndexReview? review;
  String? repairReport;
  bool repairing = false;
  bool Function()? dirtyInstances;
  Future<bool> Function()? reloadIndex;
  bool get indexWritable => writable && (recovery == null || review?.blocked == false);

  Future<void> repairIndex(IndexReview plan) async {
    if (!writable || !identical(plan, review) || !plan.repairable || recovery == null) return;
    checking = transferring = repairing = true;
    repairReport = null;
    error = null;
    notifyListeners();
    try {
      final status = await bootstrap.check();
      if (!StorageBootstrap.canUsePublicRoot(status)) throw StateError('公共目录不可用');
      final backup = await recovery!.rebuild(plan,
          () => !_disposed && !_recheck && !(dirtyInstances?.call() ?? false));
      if (_disposed) return;
      if (dirtyInstances?.call() == true || await reloadIndex?.call() != true) {
        throw StateError('索引已写入，未能重新载入，请重新启动');
      }
      repairReport = '已恢复 ${plan.entries.length} 个实例（${plan.change}）' + (backup == null ? '' : '，原索引备份：$backup');
    } catch (e) {
      repairReport = '恢复未完成：$e';
    } finally {
      transferring = repairing = checking = _recheck = false;
    }
    if (!_disposed) await refresh();
  }

  final File? preference;
  Future<void> selectPrivate() async {
    if (_status?.permission != StoragePermission.denied || checking) return;
    privateSelected = true;
    try {
      final flag = preference;
      if (flag != null) {
        await flag.parent.create(recursive: true);
        await flag.writeAsString('private', flush: true);
      }
    } on FileSystemException {
      error = '无法记住选择，仅本次使用私有设置';
    }
    if (!_disposed) notifyListeners();
  }

  final SettingsTransfer? transfer;
  SettingsPair? pair;
  bool transferring = false;
  bool _recheck = false;
  Future<void> Function()? flush;
  bool get canSaveSettings => writable && !(pair?.needsChoice ?? false);

  Future<void> choose({required bool useLocal}) async {
    final before = pair;
    if (checking || transferring || before == null || transfer == null) return;
    transferring = true;
    checking = true;
    error = null;
    notifyListeners();
    try {
      await flush?.call();
      final current = await bootstrap.check();
      if (!StorageBootstrap.canUsePublicRoot(current)) {
        _status = current;
        _ready = false;
        throw StateError('公共目录不可用，请重新检测');
      }
      await transfer!.resolve(before, useLocal: useLocal,
          allowed: () => !_disposed && !_recheck);
      privateSelected = false;
      _ready = false;
      pair = null;
    } catch (e) {
      error = '迁移未完成：$e';
    } finally {
      transferring = false;
      checking = false;
    }
    final retry = _recheck;
    _recheck = false;
    if (_disposed) return;
    if (error == null || retry) {
      await refresh();
    } else {
      notifyListeners();
    }
  }

  final StorageBootstrap bootstrap;
  StorageStatus? _status;
  StorageStatus? get status => _status;
  String? error;
  bool _attached = false;
  int _generation = 0;
  bool checking = false;
  bool privateSelected = false;
  bool _disposed = false;
  bool _ready = false;
  bool get readable => _status?.permission == StoragePermission.granted &&
      _status!.readable && (_status!.health == StorageHealth.ok ||
          _status!.health == StorageHealth.needsUserConfirmation ||
          _status!.health == StorageHealth.degraded);
  bool get writable => !checking && _ready && _status != null &&
      StorageBootstrap.canUsePublicRoot(_status!);

  /// A grant must not let an empty in-memory store overwrite existing data.
  Future<bool> Function()? prepare;

  void attach() {
    if (_attached || _disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _attached = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refresh());
    }
  }

  Future<void> refresh({bool requestAccess = false, bool adopt = false}) async {
    if (_disposed) return;
    if (transferring) {
      _recheck = true;
      return;
    }
    final int generation = ++_generation;
    checking = true;
    error = null;
    notifyListeners();
    try {
      final StorageStatus next = await bootstrap.check(requestAccess: requestAccess, adopt: adopt);
      if (generation != _generation) return;
      final flag = preference;
      if (flag != null) {
        try {
          final remembered = await flag.exists() && await flag.readAsString() == 'private';
          if (generation != _generation) return;
          privateSelected = remembered && next.permission == StoragePermission.denied;
          if (remembered && StorageBootstrap.canUsePublicRoot(next)) await flag.delete();
        } on FileSystemException {
          privateSelected = false;
        }
        if (generation != _generation) return;
      }
      final previous = review;
      review = null;
      if (StorageBootstrap.canUsePublicRoot(next) && recovery != null) {
        final scan = await recovery!.inspect();
        if (generation != _generation) return;
        review = scan;
        if (previous?.blocked == true && !scan.blocked) _ready = false;
      }
      _status = next;
      pair = null;
      if (StorageBootstrap.canUsePublicRoot(next) && transfer != null) {
        await flush?.call();
        final files = await transfer!.inspect();
        if (generation != _generation) return;
        pair = files;
        if (files.needsChoice) {
          _ready = false;
          error = '请在设置 → 启动器 → 存储管理中处理设置副本';
          return;
        }
        privateSelected = false;
      }
      if (!StorageBootstrap.canUsePublicRoot(next)) {
        _ready = false;
      } else if (!_ready) {
        final bool prepared = await prepare?.call() ?? true;
        if (generation != _generation) return;
        _ready = prepared;
        if (!prepared) error = '存在未同步的本地修改，已暂停公共目录写入';
      }
    } catch (e) {
      if (generation != _generation) return;
      pair = null;
      _status = null;
      _ready = false;
      error = '公共存储检查失败：$e';
    } finally {
      if (generation == _generation) {
        checking = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    if (_attached) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
