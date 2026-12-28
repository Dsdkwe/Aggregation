import 'package:flutter/foundation.dart';

import 'minecraft_instance.dart';

/// Built-in candidate entries for the ROUND3 stage-1 pickers.
///
/// IMPORTANT: this is **not** a real version manifest. The launcher does not
/// fetch `version_manifest_v2.json` or the loader metadata yet (stage 2 wires
/// the download/version manager). These lists exist so the user can already
/// fill in a per-instance configuration that survives a restart.
@immutable
class VersionCatalog {
  const VersionCatalog._();

  /// Release versions offered as candidates, newest first.
  static const List<String> minecraftVersions = <String>[
    '1.21.4',
    '1.21.1',
    '1.21',
    '1.20.6',
    '1.20.4',
    '1.20.1',
    '1.19.4',
    '1.18.2',
    '1.16.5',
    '1.12.2',
  ];

  /// Loader versions offered per loader. Only a couple of common entries, again
  /// as *candidate labels* rather than verified artifacts.
  static const Map<LoaderKind, List<String>> loaderVersions =
      <LoaderKind, List<String>>{
    LoaderKind.vanilla: <String>[],
    LoaderKind.fabric: <String>['0.16.10', '0.16.9', '0.15.11'],
    LoaderKind.quilt: <String>['0.27.0', '0.26.4'],
    LoaderKind.forge: <String>['47.3.12', '43.3.13'],
    LoaderKind.neoForge: <String>['21.4.80', '21.1.72'],
  };

  /// Java majors that Minecraft actually ships against.
  static const List<int> javaMajors = <int>[8, 17, 21];

  /// Memory presets (MB).
  static const List<int> memoryPresets = <int>[
    1024,
    2048,
    3072,
    4096,
    6144,
    8192,
  ];

  /// Recommended Java major for a given Minecraft version string.
  ///
  /// A hint only — the per-instance value stays whatever the user picked.
  static int? recommendedJava(String minecraftVersion) {
    if (minecraftVersion.trim().isEmpty) {
      return null;
    }
    final List<int> parts = <int>[
      for (final String p in minecraftVersion.split('.')) int.tryParse(p) ?? 0,
    ];
    final int minor = parts.length > 1 ? parts[1] : 0;
    if (minor >= 18) {
      return 21;
    }
    if (minor >= 17) {
      return 17;
    }
    return 8;
  }
}