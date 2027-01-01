import 'dart:convert';
import 'dart:io';

import 'storage_layout.dart';

/// Where a settings document was last read from / written to.
enum SettingsLocation {
  /// The user-visible data root: `<root>/config/settings.json`.
  /// Survives uninstall.
  publicRoot,

  /// App-private fallback (`/data/user/0/.../files/...`). **Wiped on uninstall.**
  /// Used only when the public root is not writable (e.g. before the storage
  /// permission is granted).
  appPrivateFallback,

  /// Nothing was read, or the write failed everywhere.
  none,
}

/// Result of [SettingsStorage.read].
class SettingsLoadResult {
  const SettingsLoadResult({
    this.raw,
    this.location = SettingsLocation.none,
    this.message,
  });

  /// File content, or null when neither location had usable data.
  final String? raw;

  final SettingsLocation location;

  /// Honest note for the UI (e.g. "public root unreadable, read the private copy").
  final String? message;

  bool get hasData => raw != null;
}

/// Result of [SettingsStorage.write].
class SettingsSaveResult {
  const SettingsSaveResult({
    required this.saved,
    required this.location,
    required this.path,
    this.message,
  });

  /// True only when the bytes really reached a file. A failed write must never
  /// be reported as success.
  final bool saved;

  final SettingsLocation location;

  /// Path that was actually written (or the primary path when nothing was).
  final String path;

  /// Reason when [saved] is false, or the degraded-location warning when the
  /// fallback had to be used.
  final String? message;
}

/// File IO for the settings document.
///
/// One JSON document holds every persisted preference:
/// `{ "schemaVersion": 1, "ui": {...}, "global": {...} }`.
///
/// Order of preference is fixed by the user: **public root first**
/// (`<root>/config/settings.json`), app-private fallback only when the public
/// root cannot be written, and a real failure (never a silent success) when
/// neither works.
class SettingsStorage {
  SettingsStorage({
    this.usePrivate,
    this.canReadPublic,
    this.canWritePublic,
    this.primaryPath = defaultPrimaryPath,
    this.fallbackPath = defaultFallbackPath,
  });

  /// `/storage/emulated/0/Aggregation/config/settings.json`.
  static const String defaultPrimaryPath =
      '${StorageLayout.defaultRootPath}/${StorageLayout.configDir}/settings.json';

  /// App-private copy. Same directory the pre-ROUND3 instance index used, so
  /// the location stays recognisable. Wiped by an uninstall — the UI must say
  /// so whenever this file is the one being written.
  static const String defaultFallbackPath =
      '/data/user/0/com.dsdkwe.aggregation/files/aggregation_ui/settings.json';

  final bool Function()? usePrivate;
  final bool Function()? canReadPublic;
  final bool Function()? canWritePublic;
  final String primaryPath;

  /// Set to null to disable the fallback (tests do this).
  final String? fallbackPath;

  /// Reads the public copy first, then the private copy.
  Future<SettingsLoadResult> read() async {
    final _Probe primary = (canReadPublic?.call() ?? true)
        ? await _probe(primaryPath)
        : const _Probe(false, null, '公共目录不可用');
    if (primary.exists) {
      return SettingsLoadResult(
        raw: primary.raw,
        location: SettingsLocation.publicRoot,
      );
    }
    final String? fallback = fallbackPath;
    if (fallback != null && fallback != primaryPath) {
      final _Probe fallbackProbe = await _probe(fallback);
      if (fallbackProbe.exists) {
        return SettingsLoadResult(
          raw: fallbackProbe.raw,
          location: SettingsLocation.appPrivateFallback,
          message: '公共目录设置不可读（${primary.error ?? '文件不存在'}），'
              '已读取应用私有目录的旧设置（卸载后会丢失）',
        );
      }
    }
    return const SettingsLoadResult();
  }

  static Future<_Probe> _probe(String path) async {
    try {
      final File file = File(path);
      if (!await file.exists()) {
        return const _Probe(false, null, null);
      }
      final String raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return const _Probe(false, null, '文件为空');
      }
      return _Probe(true, raw, null);
    } catch (e) {
      return _Probe(false, null, e.toString());
    }
  }

  /// Writes [json] to the public root; on failure tries the private fallback.
  ///
  /// The write goes to `<path>.tmp` first and is renamed, so an interrupted
  /// write never leaves a half-written settings file behind.
  Future<SettingsSaveResult> write(String json) async {
    if (usePrivate?.call() ?? false) {
      final String? target = fallbackPath;
      try {
        if (target == null || target == primaryPath) {
          throw const FileSystemException('私有目录不可用');
        }
        await _writeAtomically(target, json);
        return SettingsSaveResult(
          saved: true,
          location: SettingsLocation.appPrivateFallback,
          path: target,
          message: '设置已保存到应用私有目录，卸载后会丢失',
        );
      } catch (e) {
        return SettingsSaveResult(
          saved: false,
          location: SettingsLocation.none,
          path: target ?? primaryPath,
          message: '设置保存失败：$e',
        );
      }
    }
    if (!(canWritePublic?.call() ?? true)) {
      return SettingsSaveResult(
        saved: false,
        location: SettingsLocation.none,
        path: primaryPath,
        message: '设置保存失败：公共目录尚不可写，请检查授权或确认已有目录。',
      );
    }
    String primaryError;
    try {
      await _writeAtomically(primaryPath, json);
      return SettingsSaveResult(
        saved: true,
        location: SettingsLocation.publicRoot,
        path: primaryPath,
      );
    } catch (e) {
      primaryError = e.toString();
      if (usePrivate != null) {
        return SettingsSaveResult(saved: false, location: SettingsLocation.none,
          path: primaryPath, message: '设置保存失败：$primaryError，请重新检测权限');
      }
    }

    final String? fallback = fallbackPath;
    if (fallback != null && fallback != primaryPath) {
      try {
        await _writeAtomically(fallback, json);
        return SettingsSaveResult(
          saved: true,
          location: SettingsLocation.appPrivateFallback,
          path: fallback,
          message: '公共目录设置写入失败（$primaryError），'
              '已降级写入应用私有目录：$fallback（卸载后会丢失）',
        );
      } catch (e) {
        return SettingsSaveResult(
          saved: false,
          location: SettingsLocation.none,
          path: primaryPath,
          message: '设置保存失败：公共目录（$primaryError）；'
              '私有目录（$e）',
        );
      }
    }

    return SettingsSaveResult(
      saved: false,
      location: SettingsLocation.none,
      path: primaryPath,
      message: '设置保存失败：$primaryError',
    );
  }

  static Future<void> _writeAtomically(String path, String json) async {
    final File target = File(path);
    await target.parent.create(recursive: true);
    final File tmp = File('$path.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(path);
  }
}

/// Exposed so the UI can show how big / how old the persisted document is
/// without re-parsing it.
int encodedSettingsLength(String json) => utf8.encode(json).length;

class _Probe {
  const _Probe(this.exists, this.raw, this.error);

  final bool exists;
  final String? raw;
  final String? error;
}