import 'package:flutter/foundation.dart';

/// Which kind of Minecraft version an entry is (ROUND3 stage 2).
///
/// Used for the 正式版 / 快照版 / 旧版本 filter on the version management page.
/// It is deliberately named `McVersionType` so it can never be confused with a
/// *loader* version (see [LoaderKindX] in `minecraft_instance.dart`) or with an
/// *instance* (see `MinecraftInstance`).
enum McVersionType { release, snapshot, legacy }

extension McVersionTypeX on McVersionType {
  /// UI label.
  String get label => switch (this) {
        McVersionType.release => '正式版',
        McVersionType.snapshot => '快照版',
        McVersionType.legacy => '旧版本',
      };

  /// Stable wire name (used by persistence / future manifest parsing).
  String get wireName => switch (this) {
        McVersionType.release => 'release',
        McVersionType.snapshot => 'snapshot',
        McVersionType.legacy => 'old',
      };

  /// Whether this type is a pre-release snapshot.
  bool get isSnapshot => this == McVersionType.snapshot;
}

/// Parses a `version_manifest_v2.json` style type string.
///
/// Unknown values fall back to [McVersionType.release]; the launcher never
/// invents a snapshot out of an unknown type.
McVersionType mcVersionTypeFromWire(Object? value) {
  for (final McVersionType type in McVersionType.values) {
    if (type.wireName == value) {
      return type;
    }
  }
  return McVersionType.release;
}

/// One Minecraft version **id** with its type.
///
/// ROUND3 stage 2: the entries shipped by [VersionCatalog] are built-in
/// candidates, not a fetched manifest — the launcher still does not download
/// `version_manifest_v2.json`. No release date is stored, because that would be
/// fabricated data.
@immutable
class McVersionEntry {
  const McVersionEntry(this.id, this.type, {this.note});

  /// Version id, e.g. `1.21.4` or `24w33a`.
  final String id;

  /// Type of this Minecraft version.
  final McVersionType type;

  /// Optional hint. Only ever filled with something the app actually knows.
  final String? note;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is McVersionEntry &&
          other.id == id &&
          other.type == type &&
          other.note == note;

  @override
  int get hashCode => Object.hash(id, type, note);

  @override
  String toString() => 'McVersionEntry($id, ${type.wireName})';
}