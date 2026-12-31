import 'dart:convert';
import 'dart:io';

import 'storage_layout.dart';
import 'storage_provider.dart';

/// High level health of the data root, as reported by [StorageManager.init].
enum StorageHealth {
  /// Root exists, marker is current, writes work.
  ok,

  /// All-files access is not granted (never granted, revoked, or the platform
  /// channel is not wired yet).
  needsPermission,

  /// Nothing has been initialised yet: the root (or its marker) is absent and
  /// there is no pre-existing user data to adopt.
  uninitialized,

  /// A populated directory with **no** marker was found. The manager refuses to
  /// touch it until the caller explicitly opts in with
  /// `ensureLayout(adoptExisting: true)`.
  needsUserConfirmation,

  /// Marker schema is older than [StorageLayout.currentSchemaVersion].
  needsUpgrade,

  /// Marker schema is newer than this build understands: read-only, tell the
  /// user to update the app.
  needsAppUpgrade,

  /// Root exists but the read/write probe failed (permission revoked, read-only
  /// mount, …). Never silently downgraded to memory-only.
  degraded,
}

/// Snapshot returned by [StorageManager.init].
class StorageStatus {
  const StorageStatus({
    required this.rootPath,
    required this.permission,
    required this.exists,
    required this.readable,
    required this.writable,
    required this.schemaVersion,
    required this.health,
  });

  final String rootPath;
  final StoragePermission permission;
  final bool exists;
  final bool readable;
  final bool writable;

  /// 0 when no marker file exists.
  final int schemaVersion;

  final StorageHealth health;

  /// True when the marker is older than this build supports.
  bool get needsUpgrade =>
      schemaVersion > 0 &&
      schemaVersion < StorageLayout.currentSchemaVersion;

  /// True when the marker is newer than this build supports (read-only).
  bool get needsAppUpgrade =>
      schemaVersion > StorageLayout.currentSchemaVersion;

  /// The UI may write only in this state.
  bool get canWrite => health == StorageHealth.ok || health == StorageHealth.needsUpgrade;

  @override
  String toString() => 'StorageStatus($health, exists=$exists, '
      'readable=$readable, writable=$writable, schema=$schemaVersion)';
}

/// Result of [StorageManager.ensureLayout].
class LayoutResult {
  const LayoutResult({
    required this.ok,
    this.error,
    this.created = const <String>[],
    this.existing = const <String>[],
    this.markerWritten = false,
    this.markerSkipped = false,
  });

  final bool ok;
  final String? error;

  /// Directories that did not exist and were created by this call.
  final List<String> created;

  /// Directories that already existed and were left untouched.
  final List<String> existing;

  final bool markerWritten;

  /// True when a populated directory had no marker and `adoptExisting` was
  /// false — the marker was deliberately **not** written.
  final bool markerSkipped;
}

/// Result of [StorageManager.verifyIntegrity].
class IntegrityReport {
  const IntegrityReport({
    required this.ok,
    required this.missingDirectories,
    required this.markerPresent,
    required this.markerValid,
    required this.indexPresent,
    required this.indexValid,
  });

  final bool ok;
  final List<String> missingDirectories;
  final bool markerPresent;
  final bool markerValid;
  final bool indexPresent;
  final bool indexValid;
}

/// One step of the reinstall recovery flow (see the audit doc §5).
class RecoveryStep {
  const RecoveryStep(this.name, this.ok, this.detail);

  final String name;
  final bool ok;
  final String detail;

  @override
  String toString() => 'RecoveryStep($name, ok=$ok, $detail)';
}

/// Result of [StorageManager.recover].
class RecoveryReport {
  const RecoveryReport({
    required this.steps,
    required this.scannedInstanceIds,
    required this.candidateDirectoryIds,
    required this.indexRebuilt,
    required this.indexBackupPath,
    required this.needsUserConfirmation,
    required this.credentialsRequireRelogin,
    required this.configFileCount,
  });

  final List<RecoveryStep> steps;
  final List<String> scannedInstanceIds;

  /// Directories under `instances/` that carry no `instance.json`. They are
  /// reported, **never deleted**.
  final List<String> candidateDirectoryIds;

  final bool indexRebuilt;
  final String? indexBackupPath;
  final bool needsUserConfirmation;

  /// Always true: credentials live in the app-private store and are gone after
  /// an uninstall — the UI must ask the user to sign in again.
  final bool credentialsRequireRelogin;

  final int configFileCount;
}

/// Result of [StorageManager.upgradeSchema].
class SchemaUpgradeResult {
  const SchemaUpgradeResult({
    required this.ok,
    required this.upgraded,
    required this.from,
    required this.to,
    this.backupPath,
    this.error,
  });

  final bool ok;
  final bool upgraded;
  final int from;
  final int to;
  final String? backupPath;
  final String? error;
}

class _ScannedInstance {
  _ScannedInstance(this.id, this.name, this.hasMeta);

  final String id;
  final String name;
  final bool hasMeta;
}

/// Owns the data root: layout creation, permission probing, schema upgrades and
/// the reinstall recovery flow.
///
/// Hard rules (audit doc §4):
///  * **never deletes** user data;
///  * never silently falls back to memory-only — the caller gets a [StorageHealth];
///  * writes go through a temp file + rename so a half written file is never
///    mistaken for valid data.
class StorageManager {
  StorageManager({StorageProvider? provider, String? rootPath})
      : _provider = provider ?? const AndroidStorageProvider(),
        rootPath = rootPath ??
            (provider != null
                ? provider.defaultRootPath()
                : StorageLayout.defaultRootPath);

  final StorageProvider _provider;

  /// Absolute path of the data root. Defaults to
  /// `/storage/emulated/0/Aggregation` (see [StorageLayout]).
  final String rootPath;


  // ---------------------------------------------------------------- status

  /// Detect the current state of the root without modifying anything.
  Future<StorageStatus> init() async {
    final StoragePermission permission = await _provider.current();
    final bool exists = await Directory(rootPath).exists();
    final bool readable = exists ? await _canList(rootPath) : false;
    final int schemaVersion = await _readSchemaVersion();

    bool writable = false;
    if (exists && permission == StoragePermission.granted) {
      writable = await _probeWritable();
    }

    StorageHealth health;
    if (permission != StoragePermission.granted) {
      health = StorageHealth.needsPermission;
    } else if (!exists) {
      health = StorageHealth.uninitialized;
    } else if (!writable) {
      health = StorageHealth.degraded;
    } else if (schemaVersion == 0) {
      health = await _hasUserData()
          ? StorageHealth.needsUserConfirmation
          : StorageHealth.uninitialized;
    } else if (schemaVersion > StorageLayout.currentSchemaVersion) {
      health = StorageHealth.needsAppUpgrade;
    } else if (schemaVersion < StorageLayout.currentSchemaVersion) {
      health = StorageHealth.needsUpgrade;
    } else {
      health = StorageHealth.ok;
    }

    return StorageStatus(
      rootPath: rootPath,
      permission: permission,
      exists: exists,
      readable: readable,
      writable: writable,
      schemaVersion: schemaVersion,
      health: health,
    );
  }

  /// Ask the platform for all-files access, then re-probe.
  Future<StoragePermission> requestPermission() async {
    final StoragePermission result = await _provider.request();
    return result;
  }

  // ---------------------------------------------------------------- layout

  /// Create the directory skeleton. Additive only: existing entries are left
  /// alone and nothing is ever deleted.
  ///
  /// When a populated directory has no marker, the marker is **not** written
  /// unless [adoptExisting] is true — a foreign or legacy directory must be
  /// confirmed by the user first.
  Future<LayoutResult> ensureLayout({bool adoptExisting = false}) async {
    final List<String> created = <String>[];
    final List<String> existing = <String>[];
    try {
      // Snapshot taken *before* anything is created: otherwise a brand new root
      // would look like a legacy directory just because we made the skeleton.
      final bool hasUserData = await _hasUserData();
      final File marker = File(_abs(StorageLayout.markerPath));
      final bool markerExists = await marker.exists();
      final String? markerRaw =
          markerExists ? await readString(StorageLayout.markerPath) : null;
      final bool markerValid =
          markerRaw != null && _decodeMap(markerRaw) != null;

      final Directory root = Directory(rootPath);
      if (await root.exists()) {
        existing.add(rootPath);
      } else {
        await root.create(recursive: true);
        created.add(rootPath);
      }

      for (final String rel in StorageLayout.directories) {
        final Directory dir = Directory(_abs(rel));
        if (await dir.exists()) {
          existing.add(rel);
        } else {
          await dir.create(recursive: true);
          created.add(rel);
        }
      }

      bool markerWritten = false;
      bool markerSkipped = false;
      if (!markerValid) {
        if ((markerExists || hasUserData) && !adoptExisting) {
          // Populated directory or unreadable marker: ask the user first,
          // never overwrite silently.
          markerSkipped = true;
        } else {
          if (markerExists) {
            try {
              await marker.copy('${marker.path}.bak');
            } catch (_) {
              // Best effort: an unreadable marker is still replaced below.
            }
          }
          markerWritten = await _writeMarker(adoptedExisting: hasUserData);
        }
      }
      return LayoutResult(
        ok: true,
        created: created,
        existing: existing,
        markerWritten: markerWritten,
        markerSkipped: markerSkipped,
      );
    } catch (error) {
      return LayoutResult(ok: false, error: error.toString());
    }
  }
  /// Create the isolated directory tree for one instance.
  ///
  /// Returns false for an id that could escape the instances directory.
  Future<bool> ensureInstanceDir(String instanceId) async {
    if (!_isSafeId(instanceId)) {
      return false;
    }
    try {
      final List<String> rels = <String>[
        StorageLayout.instanceDir(instanceId),
        StorageLayout.instanceGameDir(instanceId),
        for (final String sub in StorageLayout.instanceGameSubdirs)
          '${StorageLayout.instanceGameDir(instanceId)}/$sub',
      ];
      for (final String rel in rels) {
        final Directory dir = Directory(_abs(rel));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------ read/write

  /// Absolute path for a root-relative [relativePath].
  String absolute(String relativePath) => _abs(relativePath);

  /// Read a root-relative file; null when missing or unreadable.
  Future<String?> readString(String relativePath) async {
    if (relativePath.isEmpty) {
      return null;
    }
    try {
      final File file = File(_abs(relativePath));
      if (!await file.exists()) {
        return null;
      }
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  /// Write a root-relative file atomically (temp file + rename).
  Future<bool> writeString(String relativePath, String data) async {
    if (relativePath.isEmpty) {
      return false;
    }
    try {
      final File target = File(_abs(relativePath));
      await target.parent.create(recursive: true);
      final File tmp = File('${target.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      await tmp.rename(target.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Convenience wrapper for JSON documents.
  Future<bool> writeJson(String relativePath, Object value) =>
      writeString(relativePath, const JsonEncoder.withIndent('  ').convert(value));

  // ------------------------------------------------------------- integrity

  /// Check that the skeleton, the marker and the index are present and parse.
  Future<IntegrityReport> verifyIntegrity() async {
    final List<String> missing = <String>[];
    for (final String rel in StorageLayout.directories) {
      if (!await Directory(_abs(rel)).exists()) {
        missing.add(rel);
      }
    }

    final String? marker = await readString(StorageLayout.markerPath);
    final bool markerValid = marker != null && _decodeMap(marker) != null;

    final String? index = await readString(StorageLayout.indexPath);
    final bool indexValid = index != null && _decodeIndexIds(index) != null;

    return IntegrityReport(
      ok: missing.isEmpty && markerValid && indexValid,
      missingDirectories: missing,
      markerPresent: marker != null,
      markerValid: markerValid,
      indexPresent: index != null,
      indexValid: indexValid,
    );
  }

  // ---------------------------------------------------------------- schema

  /// Upgrade the marker to [StorageLayout.currentSchemaVersion].
  ///
  /// Never downgrades: a marker newer than this build is left untouched.
  Future<SchemaUpgradeResult> upgradeSchema() async {
    final int from = await _readSchemaVersion();
    const int to = StorageLayout.currentSchemaVersion;
    if (from == 0) {
      return SchemaUpgradeResult(
        ok: false,
        upgraded: false,
        from: from,
        to: to,
        error: 'no marker',
      );
    }
    if (from > to) {
      return SchemaUpgradeResult(
        ok: false,
        upgraded: false,
        from: from,
        to: to,
        error: 'marker is newer than this build ($from > $to)',
      );
    }
    if (from == to) {
      return SchemaUpgradeResult(
        ok: true,
        upgraded: false,
        from: from,
        to: to,
      );
    }
    String? backupPath;
    try {
      final File marker = File(_abs(StorageLayout.markerPath));
      final File backup = File('${marker.path}.bak');
      if (await marker.exists()) {
        await marker.copy(backup.path);
        backupPath = backup.path;
      }
      final bool written =
          await _writeMarker(adoptedExisting: false, schemaVersion: to);
      return SchemaUpgradeResult(
        ok: written,
        upgraded: written,
        from: from,
        to: to,
        backupPath: backupPath,
        error: written ? null : 'marker write failed',
      );
    } catch (error) {
      return SchemaUpgradeResult(
        ok: false,
        upgraded: false,
        from: from,
        to: to,
        backupPath: backupPath,
        error: error.toString(),
      );
    }
  }

  // --------------------------------------------------------------- recover

  /// The reinstall recovery flow, in the order fixed by the audit doc §5:
  /// detect directory → check marker → scan instances → rebuild index →
  /// restore non-sensitive config → report credentials needing a new sign-in.
  Future<RecoveryReport> recover() async {
    final List<RecoveryStep> steps = <RecoveryStep>[];

    final bool exists = await Directory(rootPath).exists();
    steps.add(RecoveryStep('detect-existing-directory', exists,
        exists ? rootPath : 'root directory not found'));

    final int schema = await _readSchemaVersion();
    final bool hasData = exists && await _hasUserData();
    steps.add(RecoveryStep(
      'check-storage-marker',
      schema > 0,
      schema > 0
          ? 'schemaVersion=$schema'
          : (hasData ? 'no marker, data present' : 'no marker, no data'),
    ));

    if (!exists) {
      steps.add(const RecoveryStep(
          'scan-instances', false, 'skipped: root missing'));
      steps.add(const RecoveryStep(
          'rebuild-instance-index', false, 'skipped: root missing'));
      steps.add(const RecoveryStep(
          'restore-non-sensitive-config', false, 'skipped: root missing'));
      steps.add(const RecoveryStep(
          'credentials-relogin', false, 'skipped: root missing'));
      return RecoveryReport(
        steps: steps,
        scannedInstanceIds: const <String>[],
        candidateDirectoryIds: const <String>[],
        indexRebuilt: false,
        indexBackupPath: null,
        needsUserConfirmation: false,
        credentialsRequireRelogin: true,
        configFileCount: 0,
      );
    }

    // 3) scan instances
    final List<_ScannedInstance> scanned = await _scanInstances();
    final List<String> ids =
        scanned.map((_ScannedInstance s) => s.id).toList(growable: false);
    final List<String> candidates = scanned
        .where((_ScannedInstance s) => !s.hasMeta)
        .map((_ScannedInstance s) => s.id)
        .toList(growable: false);
    steps.add(RecoveryStep('scan-instances', scanned.isNotEmpty,
        'found ${ids.length} instance dir(s), ${candidates.length} without instance.json'));

    // 4) rebuild the index from what's actually on disk (disk wins)
    bool indexRebuilt = false;
    String? backupPath;
    if (scanned.isNotEmpty) {
      final String? existingIndex = await readString(StorageLayout.indexPath);
      final List<String>? existingIds =
          existingIndex == null ? null : _decodeIndexIds(existingIndex);
      // Index entries that have no directory on disk yet are **kept**:
      // rebuilding the index must never be a way to lose an instance.
      final List<String> indexOnly = existingIds == null
          ? const <String>[]
          : existingIds
              .where((String id) => !ids.contains(id))
              .toList(growable: false);
      final List<String> targetIds = <String>[...ids, ...indexOnly];
      final bool same = existingIds != null && _sameOrder(existingIds, targetIds);
      if (!same) {
        if (existingIndex != null) {
          try {
            final File index = File(_abs(StorageLayout.indexPath));
            final File backup = File('${index.path}.bak');
            await index.copy(backup.path);
            backupPath = backup.path;
          } catch (_) {
            // A failed backup must not block recovery; it is reported as null.
          }
        }
        final Map<String, Map<String, Object?>> previous =
            _indexRecords(existingIndex);
        final Map<String, Object?>? existingMap =
            existingIndex == null ? null : _decodeMap(existingIndex);
        final Object? previousSelected = existingMap == null
            ? null
            : existingMap['selectedId'];
        indexRebuilt = await writeJson(StorageLayout.indexPath, <String, Object?>{
          'schemaVersion': StorageLayout.currentSchemaVersion,
          'selectedId':
              targetIds.contains(previousSelected) ? previousSelected : null,
          'instances': <Map<String, Object?>>[
            for (final _ScannedInstance s in scanned)
              _mergeRecord(previous[s.id], <String, Object?>{
                'id': s.id,
                'name': s.name,
              }),
            for (final String id in indexOnly)
              _mergeRecord(previous[id], <String, Object?>{'id': id}),
          ],
        });
      }
      steps.add(RecoveryStep(
        'rebuild-instance-index',
        indexRebuilt || same,
        same ? 'index already matches disk' : (indexRebuilt ? 'rebuilt from disk' : 'write failed'),
      ));
    } else {
      steps.add(const RecoveryStep(
          'rebuild-instance-index', true, 'no instances to index'));
    }

    // 5) non-sensitive config
    final int configCount = (await _listNames(StorageLayout.configDir)).length;
    steps.add(RecoveryStep('restore-non-sensitive-config', true,
        'config/ has $configCount file(s); credentials are never read from disk'));

    // 6) credentials: not recoverable by design
    steps.add(const RecoveryStep('credentials-relogin', true,
        'credentials live in the app-private store and were removed with the app — ask the user to sign in again'));

    return RecoveryReport(
      steps: steps,
      scannedInstanceIds: ids,
      candidateDirectoryIds: candidates,
      indexRebuilt: indexRebuilt,
      indexBackupPath: backupPath,
      needsUserConfirmation: schema == 0 && hasData,
      credentialsRequireRelogin: true,
      configFileCount: configCount,
    );
  }

  // -------------------------------------------------------------- internals

  String _abs(String relativePath) {
    if (rootPath.endsWith('/')) {
      return '$rootPath$relativePath';
    }
    return '$rootPath/$relativePath';
  }

  static bool _isSafeId(String id) {
    if (id.isEmpty || id == '.' || id == '..') {
      return false;
    }
    return !id.contains('/') && !id.contains('\\');
  }

  Future<bool> _canList(String path) async {
    try {
      final Directory dir = Directory(path);
      await dir.list(followLinks: false).take(1).toList();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _probeWritable() async {
    Directory? temp;
    try {
      temp = await Directory(rootPath).createTemp('.aggregation_probe_');
      final File probe = File('${temp.path}/check');
      await probe.writeAsString('probe', flush: true);
      final bool valid = await probe.readAsString() == 'probe';
      await probe.delete();
      await temp.delete();
      return valid;
    } on FileSystemException {
      if (temp != null) {
        try {
          await temp.delete();
        } on FileSystemException {
          // Never recursively remove unexpected files from shared storage.
        }
      }
      return false;
    }
  }

  Future<int> _readSchemaVersion() async {
    final String? raw = await readString(StorageLayout.markerPath);
    if (raw == null) {
      return 0;
    }
    final Map<String, Object?>? decoded = _decodeMap(raw);
    if (decoded == null) {
      return 0;
    }
    final Object? version = decoded['schemaVersion'];
    if (version is int) {
      return version;
    }
    if (version is String) {
      return int.tryParse(version) ?? 0;
    }
    return 0;
  }

  static Map<String, Object?>? _decodeMap(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
      if (decoded is Map) {
        return decoded.map((Object? k, Object? v) =>
            MapEntry<String, Object?>('$k', v));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Reads the `instances` array of an existing index into id -> record, so a
  /// rebuild keeps the fields the launcher stored (version, loader, memory …)
  /// instead of flattening every entry to `{id, name}`.
  static Map<String, Map<String, Object?>> _indexRecords(String? raw) {
    final Map<String, Map<String, Object?>> records =
        <String, Map<String, Object?>>{};
    if (raw == null) {
      return records;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        final Object? list = decoded['instances'];
        if (list is List) {
          for (final Object? item in list) {
            if (item is Map) {
              final Object? id = item['id'];
              if (id is String && id.isNotEmpty) {
                records[id] = item.map(
                    (Object? k, Object? v) => MapEntry<String, Object?>('$k', v));
              }
            }
          }
        }
      }
    } catch (_) {
      // A corrupt index yields no previous records: the on-disk scan wins.
    }
    return records;
  }

  /// Overlays [base] on top of a previously stored record.
  static Map<String, Object?> _mergeRecord(
    Map<String, Object?>? previous,
    Map<String, Object?> base,
  ) {
    return <String, Object?>{
      if (previous != null) ...previous,
      ...base,
    };
  }

  static List<String>? _decodeIndexIds(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        final Object? list = decoded['instances'];
        if (list is List) {
          final List<String> ids = <String>[];
          for (final Object? item in list) {
            if (item is Map) {
              final Object? id = item['id'];
              if (id is String && id.isNotEmpty) {
                ids.add(id);
              }
            } else if (item is String) {
              ids.add(item);
            }
          }
          return ids;
        }
        return null;
      }
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .toList(growable: false);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static bool _sameOrder(List<String> a, List<String> b) {
    // Lengths must match too: a shorter index (e.g. one instance on disk while
    // the old index lists two) is NOT "the same order" and must be rebuilt.
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _hasUserData() async {
    final List<String> names = await _listNames('');
    for (final String name in names) {
      if (name != StorageLayout.metaDirName) {
        return true;
      }
    }
    return false;
  }

  Future<List<String>> _listNames(String relativeDir) async {
    try {
      final Directory dir = Directory(relativeDir.isEmpty ? rootPath : _abs(relativeDir));
      if (!await dir.exists()) {
        return const <String>[];
      }
      final List<String> names = <String>[];
      await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
        final List<String> segments = entity.uri.pathSegments
            .where((String s) => s.isNotEmpty)
            .toList(growable: false);
        if (segments.isNotEmpty) {
          names.add(segments.last);
        }
      }
      names.sort();
      return names;
    } catch (_) {
      return const <String>[];
    }
  }

  Future<List<_ScannedInstance>> _scanInstances() async {
    final List<_ScannedInstance> result = <_ScannedInstance>[];
    try {
      final Directory dir = Directory(_abs(StorageLayout.instancesDir));
      if (!await dir.exists()) {
        return result;
      }
      await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
        if (entity is! Directory) {
          continue;
        }
        final List<String> segments = entity.uri.pathSegments
            .where((String s) => s.isNotEmpty)
            .toList(growable: false);
        if (segments.isEmpty) {
          continue;
        }
        final String id = segments.last;
        String? name;
        bool hasMeta = false;
        final File meta = File('${entity.path}/instance.json');
        if (await meta.exists()) {
          hasMeta = true;
          try {
            final Map<String, Object?>? decoded = _decodeMap(await meta.readAsString());
            final Object? rawName = decoded?['name'];
            if (rawName is String && rawName.isNotEmpty) {
              name = rawName;
            }
          } catch (_) {
            // A corrupt instance.json is reported via hasMeta; the directory
            // still shows up as a scanned instance.
          }
        }
        result.add(_ScannedInstance(id, name ?? id, hasMeta));
      }
    } catch (_) {
      // Unreadable directory: return whatever was scanned so far.
    }
    result.sort((_ScannedInstance a, _ScannedInstance b) => a.id.compareTo(b.id));
    return result;
  }

  Future<bool> _writeMarker({
    required bool adoptedExisting,
    int? schemaVersion,
  }) async {
    return writeJson(StorageLayout.markerPath, <String, Object?>{
      'schemaVersion': schemaVersion ?? StorageLayout.currentSchemaVersion,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'lastOpenedBy': 'com.dsdkwe.aggregation',
      'rootLayout': 'v1',
      'adoptedExisting': adoptedExisting,
    });
  }
}