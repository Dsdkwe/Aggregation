import 'package:flutter/foundation.dart';
import '../models/mc_version.dart';
import '../models/minecraft_instance.dart';
import '../models/unwired_capability.dart';
import '../models/version_catalog.dart';
import 'instance_store.dart';

/// Where the version list currently comes from.
enum VersionListSource {
  /// Built-in candidate labels shipped with the app (not a real manifest).
  builtInCandidates,

  /// A list that was really fetched through [VersionManifestSource].
  manifest,
}

/// State of the last manifest fetch attempt.
enum VersionListStatus { ready, loading, error }

/// Fetches a real Minecraft version manifest.
///
/// Nothing implements this with a network call yet. The default source
/// ([UnwiredVersionManifestSource]) throws [UnwiredCapabilityException] so the
/// page can show an honest error banner while keeping the built-in candidates.
abstract class VersionManifestSource {
  Future<List<McVersionEntry>> fetch();
}

/// The stage-2 default: the manifest endpoint is not wired.
class UnwiredVersionManifestSource implements VersionManifestSource {
  const UnwiredVersionManifestSource();

  @override
  Future<List<McVersionEntry>> fetch() async {
    throw const UnwiredCapabilityException(
      '版本清单',
      detail: 'version_manifest_v2.json 尚未接入，当前列表来自内置候选条目',
    );
  }
}

/// Version management state (ROUND3 stage 2).
///
/// Real here: the type filter, the selected entry and the instance↔version
/// association (read from [InstanceStore], local configuration only).
/// Not wired: fetching the manifest, scanning the game directory and
/// downloading artifacts — those are reported, never simulated.
class VersionManagerStore extends ChangeNotifier {
  VersionManagerStore({
    InstanceStore? instances,
    VersionManifestSource source = const UnwiredVersionManifestSource(),
    List<McVersionEntry>? entries,
  })  : _instances = instances,
        _source = source,
        _entries = List<McVersionEntry>.of(
          entries ?? VersionCatalog.versionEntries,
        );

  final InstanceStore? _instances;
  final VersionManifestSource _source;

  List<McVersionEntry> _entries;
  McVersionType? _filter;
  VersionListStatus _status = VersionListStatus.ready;
  VersionListSource _listSource = VersionListSource.builtInCandidates;
  String? _errorMessage;
  String? _selectedVersionId;

  /// All known Minecraft version entries.
  List<McVersionEntry> get entries =>
      List<McVersionEntry>.unmodifiable(_entries);

  /// Entries after applying [filter].
  List<McVersionEntry> get visibleEntries {
    final McVersionType? type = _filter;
    if (type == null) {
      return entries;
    }
    return _entries
        .where((McVersionEntry entry) => entry.type == type)
        .toList(growable: false);
  }

  /// Active type filter; `null` = 全部.
  McVersionType? get filter => _filter;

  VersionListStatus get status => _status;

  /// True only when the list really came from [VersionManifestSource].
  VersionListSource get listSource => _listSource;

  /// Message of the last failed fetch (always starts with 未接入 for the
  /// unwired default source).
  String? get errorMessage => _errorMessage;

  String? get selectedVersionId => _selectedVersionId;

  McVersionEntry? get selectedEntry {
    final String? id = _selectedVersionId;
    if (id == null) {
      return null;
    }
    for (final McVersionEntry entry in _entries) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }

  /// True when the version list was fetched from a real manifest.
  bool get manifestWired => _listSource == VersionListSource.manifest;

  void setFilter(McVersionType? type) {
    if (_filter == type) {
      return;
    }
    _filter = type;
    notifyListeners();
  }

  void selectVersion(String? id) {
    if (_selectedVersionId == id) {
      return;
    }
    _selectedVersionId = id;
    notifyListeners();
  }

  /// Attempts to fetch the real version manifest.
  ///
  /// With the default unwired source this ends in [VersionListStatus.error]
  /// and keeps the built-in candidates — it never installs fake entries.
  Future<void> refreshManifest() async {
    if (_status == VersionListStatus.loading) {
      return;
    }
    _status = VersionListStatus.loading;
    _errorMessage = null;
    notifyListeners();
    try {
      final List<McVersionEntry> fetched = await _source.fetch();
      if (fetched.isEmpty) {
        _status = VersionListStatus.error;
        _errorMessage = '版本清单为空，已保留内置候选条目。';
        notifyListeners();
        return;
      }
      _entries = fetched;
      _listSource = VersionListSource.manifest;
      _status = VersionListStatus.ready;
      _errorMessage = null;
      notifyListeners();
    } catch (error) {
      _status = VersionListStatus.error;
      _errorMessage = error is UnwiredCapabilityException
          ? error.message
          : '版本清单获取失败：$error';
      notifyListeners();
    }
  }

  // ── instance ↔ version association (local configuration only) ───────────

  List<MinecraftInstance> get _instanceList =>
      _instances?.instances ?? const <MinecraftInstance>[];

  /// Instances whose local configuration points at [versionId].
  ///
  /// This is **not** a disk scan: it only reads what the user wrote into
  /// [InstanceStore].
  List<MinecraftInstance> instancesUsingVersion(String versionId) {
    return _instanceList
        .where((MinecraftInstance instance) =>
            instance.minecraftVersion == versionId)
        .toList(growable: false);
  }

  /// Instances configured with [kind] as their loader.
  List<MinecraftInstance> instancesUsingLoader(LoaderKind kind) {
    return _instanceList
        .where((MinecraftInstance instance) => instance.loader == kind)
        .toList(growable: false);
  }

  /// Instances that already have a Minecraft version chosen.
  List<MinecraftInstance> get configuredInstances {
    return _instanceList
        .where((MinecraftInstance instance) => instance.hasVersion)
        .toList(growable: false);
  }
}