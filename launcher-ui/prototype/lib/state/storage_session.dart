import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/storage_bootstrap.dart';
import '../services/storage_manager.dart';
import '../services/storage_provider.dart';

/// One app-lifetime access decision shared by settings and instance storage.
class StorageSession extends ChangeNotifier with WidgetsBindingObserver {
  StorageSession(this.bootstrap);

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
    final int generation = ++_generation;
    checking = true;
    error = null;
    notifyListeners();
    try {
      final StorageStatus next = await bootstrap.check(requestAccess: requestAccess, adopt: adopt);
      if (generation != _generation) return;
      _status = next;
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
