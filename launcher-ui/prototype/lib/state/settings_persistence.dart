import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/settings_storage.dart';

/// The one method a store needs from the persistence layer.
///
/// Stores never touch the filesystem themselves: they just say "something
/// changed, please persist", which keeps `UiSettings` / `GlobalSettingsStore`
/// testable without any IO.
abstract class SettingsPersistor {
  /// Fire-and-forget save. Ordering is guaranteed by [SettingsPersistence].
  void requestSave();
}

typedef SettingsSectionBuilder = Map<String, Object?> Function();
typedef SettingsSectionApplier = void Function(Map<String, Object?> section);

/// Coordinates the single settings document.
///
/// Document shape (schema 1):
/// `{ "schemaVersion": 1, "ui": {...}, "global": {...} }`
///
/// Contract (user rule, stage 1):
///  * read on startup, apply before the first frame;
///  * every mutation is persisted;
///  * a write that did not reach a file is **reported**, never hidden, and the
///    in-memory value is rolled back to the last persisted snapshot so the UI
///    can never show a value that is not on disk.
class SettingsPersistence extends ChangeNotifier implements SettingsPersistor {
  SettingsPersistence({SettingsStorage? storage})
      : storage = storage ?? SettingsStorage();

  static const int schemaVersion = 1;

  final SettingsStorage storage;

  /// Where the document was last read from / written to.
  SettingsLocation location = SettingsLocation.none;

  /// Honest, user-visible message: write failure, degraded location, or a
  /// corrupt document. Null means "nothing to report".
  String? message;

  /// True when the last write landed in the app-private fallback (survives the
  /// process, **not** an uninstall).
  bool degraded = false;

  /// True when the last write reached no file at all (memory was rolled back).
  bool failed = false;

  /// True once a startup document was parsed and applied.
  bool loadedFromDisk = false;

  /// Path of the last successful write, when any.
  String? lastSavedPath;

  SettingsSectionBuilder? _uiSection;
  SettingsSectionBuilder? _globalSection;
  SettingsSectionApplier? _applyUi;
  SettingsSectionApplier? _applyGlobal;

  Map<String, Object?> _baselineUi = const <String, Object?>{};
  Map<String, Object?> _baselineGlobal = const <String, Object?>{};

  Future<void> _chain = Future<void>.value();
  bool _disposed = false;

  /// Wires the two state objects. Called once from `main()` before [load].
  void bind({
    required SettingsSectionBuilder uiSection,
    required SettingsSectionBuilder globalSection,
    required SettingsSectionApplier applyUi,
    required SettingsSectionApplier applyGlobal,
  }) {
    _uiSection = uiSection;
    _globalSection = globalSection;
    _applyUi = applyUi;
    _applyGlobal = applyGlobal;
    // Snapshot the startup defaults: they are what a failed first write rolls
    // back to.
    _baselineUi = uiSection();
    _baselineGlobal = globalSection();
  }

  /// Reads the document and applies it. Never throws: a corrupt file is
  /// reported through [message] and the defaults stay in place.
  Future<void> load() async {
    final SettingsLoadResult result = await storage.read();
    location = result.location;
    degraded = false;
    failed = false;
    if (result.message != null) {
      message = result.message;
      degraded = result.location == SettingsLocation.appPrivateFallback;
    } else {
      message = null;
    }

    if (!result.hasData) {
      _baselineUi = _uiSection?.call() ?? const <String, Object?>{};
      _baselineGlobal = _globalSection?.call() ?? const <String, Object?>{};
      _notify();
      return;
    }

    try {
      final Object? decoded = jsonDecode(result.raw!);
      if (decoded is! Map) {
        throw const FormatException('根节点不是 JSON 对象');
      }
      final Object? ui = decoded['ui'];
      final Object? global = decoded['global'];
      if (ui is Map) {
        _applyUi?.call(Map<String, Object?>.from(ui));
      }
      if (global is Map) {
        _applyGlobal?.call(Map<String, Object?>.from(global));
      }
      loadedFromDisk = true;
      _baselineUi = _uiSection?.call() ?? const <String, Object?>{};
      _baselineGlobal = _globalSection?.call() ?? const <String, Object?>{};
    } catch (e) {
      loadedFromDisk = false;
      failed = true;
      message = '设置文件解析失败（${result.location.name}）：$e；已改用默认值';
      _baselineUi = _uiSection?.call() ?? const <String, Object?>{};
      _baselineGlobal = _globalSection?.call() ?? const <String, Object?>{};
    }
    _notify();
  }

  @override
  void requestSave() {
    unawaited(save());
  }

  int _pending = 0;
  bool get saving => _pending > 0;

  Future<void> save() {
    _pending++;
    _chain = _chain.then((_) async {
      try {
        await _writeNow();
      } catch (error) {
        failed = true;
        degraded = false;
        message = '设置保存失败：$error';
        if (_pending == 1) {
          _applyUi?.call(_baselineUi);
          _applyGlobal?.call(_baselineGlobal);
        }
      } finally {
        _pending--;
        _notify();
      }
    });
    if (_pending == 1) {
      _notify();
    }
    return _chain;
  }

  /// Awaits every queued write. Tests use this to observe the real result.
  Future<void> flush() => _chain;

  Future<void> _writeNow() async {
    final Map<String, Object?> ui = _uiSection?.call() ?? const <String, Object?>{};
    final Map<String, Object?> global =
        _globalSection?.call() ?? const <String, Object?>{};
    final String json = const JsonEncoder.withIndent('  ').convert(
      <String, Object?>{
        'schemaVersion': schemaVersion,
        'ui': ui,
        'global': global,
      },
    );
    final SettingsSaveResult result = await storage.write(json);
    if (result.saved) {
      location = result.location;
      lastSavedPath = result.path;
      _baselineUi = ui;
      _baselineGlobal = global;
      failed = false;
      degraded = result.location == SettingsLocation.appPrivateFallback;
      message = result.message;
    } else {
      location = result.location;
      failed = true;
      degraded = false;
      message = result.message;
      // Never pretend it was saved: put the persisted snapshot back.
      if (_pending == 1) {
        _applyUi?.call(_baselineUi);
        _applyGlobal?.call(_baselineGlobal);
      }
    }
  }

  void clearMessage() {
    if (message == null) {
      return;
    }
    message = null;
    _notify();
  }

  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}