import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/minecraft_instance.dart';
import '../services/storage_layout.dart';

/// Persistence backend for the instance list.
///
/// Contract: **never throws** — a launcher must survive a missing directory or
/// a read-only filesystem and simply fall back to memory-only mode.
abstract class InstanceStorage {
  /// Raw JSON, or null when nothing has been stored yet.
  Future<String?> read();

  /// Returns false when the write did not land.
  Future<bool> write(String data);
}

/// JSON index of the instance list. It lives **inside the shared data root**
/// (`<root>/.aggregation/instances.json`, see [StorageLayout]) so that it
/// survives an uninstall and can be re-detected by the next install.
///
/// Hard rule: this path must never point into `/Android/data` — that directory
/// is wiped on uninstall, which is exactly what the old app-private location
/// did. No plugin dependency (`dart:io` only).
///
/// Writing needs storage permission; when it is missing [write] returns false
/// and the store stays in memory-only mode, which the UI surfaces.
class FileInstanceStorage implements InstanceStorage {
  FileInstanceStorage({
    this.canReadPublic,
    this.canWritePublic,
    this.path = defaultPath,
    this.legacyPath = defaultLegacyPath,
  });

  /// `/storage/emulated/0/Aggregation/.aggregation/instances.json`.
  static const String defaultPath =
      '${StorageLayout.defaultRootPath}/${StorageLayout.indexPath}';

  /// Pre-ROUND3 app-private location. **Read-only**: it is never written to
  /// again, and an uninstall wipes it — which is why the store moved out.
  static const String defaultLegacyPath =
      '/data/user/0/com.dsdkwe.aggregation/files/aggregation_ui/instances.json';

  final bool Function()? canReadPublic;
  final bool Function()? canWritePublic;
  final String path;

  /// Old location read as a fallback when [path] has no data yet. Set to null
  /// to disable the fallback entirely (tests do this).
  final String? legacyPath;

  @override
  Future<String?> read() async {
    final String? primary = (canReadPublic?.call() ?? true)
        ? await _readPath(path)
        : null;
    if (primary != null) {
      return primary;
    }
    final String? legacy = legacyPath;
    if (legacy == null || legacy == path) {
      return null;
    }
    return _readPath(legacy);
  }

  static Future<String?> _readPath(String target) async {
    try {
      final File file = File(target);
      if (!await file.exists()) {
        return null;
      }
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  /// Copies a legacy app-private index into the new root **once**.
  ///
  /// Never overwrites an index that already sits in the new root and never
  /// deletes the legacy file (it stays readable until the next uninstall
  /// removes it). Returns true when usable data is present in the new root.
  Future<bool> migrateLegacy() async {
    if (!(canWritePublic?.call() ?? true)) return false;
    final String? legacy = legacyPath;
    if (legacy == null || legacy == path) {
      return false;
    }
    if (await _readPath(path) != null) {
      return true;
    }
    final String? old = await _readPath(legacy);
    if (old == null || old.trim().isEmpty) {
      return false;
    }
    return write(old);
  }

  @override
  Future<bool> write(String data) async {
    if (!(canWritePublic?.call() ?? true)) return false;
    try {
      final File file = File(path);
      await file.parent.create(recursive: true);
      if (!(canWritePublic?.call() ?? true)) return false;
      await file.writeAsString(data, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }
}
/// The launcher's instance list + which one is selected.
///
/// ROUND3 stage 1 scope: create / rename / delete / select / edit per-instance
/// configuration. It does **not** scan the game directory and does not launch
/// anything — those layers are not wired yet and the UI says so.
class InstanceStore extends ChangeNotifier {
  InstanceStore({List<MinecraftInstance>? initial, this.storage}) {
    _instances = <MinecraftInstance>[...?initial];
    _selectedId = _instances.isEmpty ? null : _instances.first.id;
  }

  /// A brand-new install: one empty instance so the main page has something to
  /// point at. Its version fields are empty → the UI shows "未选择版本".
  factory InstanceStore.seeded({InstanceStorage? storage}) {
    return InstanceStore(
      storage: storage,
      initial: const <MinecraftInstance>[
        MinecraftInstance(id: 'default', name: '默认实例'),
      ],
    );
  }

  final InstanceStorage? storage;

  List<MinecraftInstance> _instances = <MinecraftInstance>[];
  String? _selectedId;
  int _seq = 0;
  bool _writeFailed = false;

  List<MinecraftInstance> get instances =>
      List<MinecraftInstance>.unmodifiable(_instances);

  bool get isEmpty => _instances.isEmpty;

  String? get selectedId => _selectedId;

  /// The selected instance, falling back to the first one.
  MinecraftInstance? get selected {
    for (final MinecraftInstance instance in _instances) {
      if (instance.id == _selectedId) {
        return instance;
      }
    }
    return _instances.isEmpty ? null : _instances.first;
  }

  /// True when a [storage] is attached and the last write did not fail.
  /// When false the UI must state that changes are memory-only.
  bool _accessible = true;
  bool get hasUnsavedChanges => _writeFailed;
  bool get persistenceAvailable => storage != null && !_writeFailed && _accessible;

  void setStorageAccessible(bool value) {
    if (_accessible == value) return;
    _accessible = value;
    notifyListeners();
  }

  void select(String id) {
    if (_selectedId == id) {
      return;
    }
    if (!_instances.any((MinecraftInstance i) => i.id == id)) {
      return;
    }
    _selectedId = id;
    _afterChange();
  }

  MinecraftInstance create({String? name, String? minecraftVersion}) {
    final String id =
        'inst-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
    final String trimmed = (name ?? '').trim();
    final MinecraftInstance instance = MinecraftInstance(
      id: id,
      name: trimmed.isEmpty ? '新实例' : trimmed,
      minecraftVersion: (minecraftVersion ?? '').trim(),
    );
    _instances = <MinecraftInstance>[..._instances, instance];
    _selectedId = id;
    _afterChange();
    return instance;
  }

  /// Replaces the instance with the same id. Returns false when it is gone.
  bool update(MinecraftInstance instance) {
    final int index =
        _instances.indexWhere((MinecraftInstance i) => i.id == instance.id);
    if (index < 0) {
      return false;
    }
    _instances = <MinecraftInstance>[..._instances]..[index] = instance;
    _afterChange();
    return true;
  }

  bool rename(String id, String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    final MinecraftInstance? current = _byId(id);
    if (current == null) {
      return false;
    }
    return update(current.copyWith(name: trimmed));
  }

  bool delete(String id) {
    final int index = _instances.indexWhere((MinecraftInstance i) => i.id == id);
    if (index < 0) {
      return false;
    }
    _instances = <MinecraftInstance>[..._instances]..removeAt(index);
    if (_selectedId == id) {
      _selectedId = _instances.isEmpty ? null : _instances.first.id;
    }
    _afterChange();
    return true;
  }

  MinecraftInstance? byId(String id) => _byId(id);

  MinecraftInstance? _byId(String id) {
    for (final MinecraftInstance instance in _instances) {
      if (instance.id == id) {
        return instance;
      }
    }
    return null;
  }

  // ── persistence ────────────────────────────────────────────────────────

  /// Reads the stored list. Never throws: a corrupt file leaves the current
  /// state untouched (and the app still works in memory-only mode).
  Future<void> restore() async {
    final InstanceStorage? storage = this.storage;
    if (storage == null) {
      return;
    }
    final String? raw = await storage.read();
    if (raw == null || raw.trim().isEmpty) {
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return;
      }
      final Object? list = decoded['instances'];
      if (list is! List) {
        return;
      }
      final List<MinecraftInstance> restored = <MinecraftInstance>[];
      for (final Object? entry in list) {
        if (entry is Map) {
          final MinecraftInstance instance =
              MinecraftInstance.fromJson(Map<String, dynamic>.from(entry));
          if (instance.id.isNotEmpty) {
            restored.add(instance);
          }
        }
      }
      if (restored.isEmpty) {
        return;
      }
      _instances = restored;
      final Object? selected = decoded['selectedId'];
      _selectedId = restored.any((MinecraftInstance i) => i.id == selected)
          ? selected as String
          : restored.first.id;
      notifyListeners();
    } catch (_) {
      // Corrupt JSON: keep whatever is in memory.
    }
  }

  String encode() => jsonEncode(<String, dynamic>{
        'schemaVersion': 1,
        'selectedId': _selectedId,
        'instances': <Map<String, dynamic>>[
          for (final MinecraftInstance instance in _instances) instance.toJson(),
        ],
      });

  void _afterChange() {
    notifyListeners();
    _persist();
  }

  void _persist() {
    final InstanceStorage? storage = this.storage;
    if (storage == null) {
      return;
    }
    storage.write(encode()).then((bool ok) {
      if (_writeFailed == ok) {
        _writeFailed = !ok;
        notifyListeners();
      }
    }).catchError((Object _) {
      if (!_writeFailed) {
        _writeFailed = true;
        notifyListeners();
      }
    });
  }
}