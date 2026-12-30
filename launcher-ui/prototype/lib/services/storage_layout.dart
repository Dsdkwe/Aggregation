/// The on-disk layout of the Aggregation data root.
///
/// Design record: `docs/ui/ROUND3/02_存储架构审计与方案.md` §3.
/// Every path here is **relative to the resolved root**, so the same code works
/// against a real device root (`/storage/emulated/0/Aggregation`) and against a
/// temp directory in tests.
///
/// Hard rule: nothing in this layout may live under `/Android/data` or
/// `/Android/obb` — those directories are wiped on uninstall, which defeats the
/// whole point of a user-visible data root.
class StorageLayout {
  const StorageLayout._();

  /// Directory name of the default root on shared storage.
  static const String rootDirName = 'Aggregation';

  /// Default data root. Chosen by the user: survives uninstall, re-detectable
  /// after a reinstall.
  static const String defaultRootPath = '/storage/emulated/0/$rootDirName';

  // --- internal metadata -------------------------------------------------
  static const String metaDirName = '.aggregation';
  static const String markerFileName = 'storage.json';
  static const String indexFileName = 'instances.json';
  static const String markerPath = '$metaDirName/$markerFileName';
  static const String indexPath = '$metaDirName/$indexFileName';
  static const String logsDir = '$metaDirName/logs';

  // --- user visible data -------------------------------------------------
  static const String instancesDir = 'instances';
  static const String sharedDir = 'shared';
  static const String sharedVersionsDir = '$sharedDir/versions';
  static const String sharedLibrariesDir = '$sharedDir/libraries';
  static const String sharedAssetsDir = '$sharedDir/assets';
  static const String sharedJreDir = '$sharedDir/jre';
  static const String pluginsDir = 'plugins';
  static const String downloadsDir = 'downloads';
  static const String configDir = 'config';

  /// Bumped when the layout or the marker schema changes incompatibly.
  static const int currentSchemaVersion = 1;

  /// Directories created by `StorageManager.ensureLayout()`.
  ///
  /// Creation is **additive only** — the manager never deletes a directory that
  /// already exists, so a reinstall can never wipe user data on startup.
  static const List<String> directories = <String>[
    metaDirName,
    logsDir,
    instancesDir,
    sharedDir,
    sharedVersionsDir,
    sharedLibrariesDir,
    sharedAssetsDir,
    sharedJreDir,
    pluginsDir,
    downloadsDir,
    configDir,
  ];

  /// Per-instance layout: one isolated game directory per instance so that
  /// mods/config of different versions never contaminate each other.
  static String instanceDir(String instanceId) => '$instancesDir/$instanceId';
  static String instanceMetaPath(String instanceId) =>
      '$instancesDir/$instanceId/instance.json';
  static String instanceGameDir(String instanceId) =>
      '$instancesDir/$instanceId/minecraft';

  /// Sub-directories created inside each instance's game directory.
  static const List<String> instanceGameSubdirs = <String>[
    'mods',
    'saves',
    'resourcepacks',
    'shaderpacks',
    'config',
  ];
}
