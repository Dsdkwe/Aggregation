import 'package:flutter/foundation.dart';

/// Mod loader family of a Minecraft: Java Edition instance.
enum LoaderKind { vanilla, forge, fabric, quilt, neoForge }

extension LoaderKindX on LoaderKind {
  String get label => switch (this) {
        LoaderKind.vanilla => 'Vanilla',
        LoaderKind.forge => 'Forge',
        LoaderKind.fabric => 'Fabric',
        LoaderKind.quilt => 'Quilt',
        LoaderKind.neoForge => 'NeoForge',
      };

  /// Stable wire name (used by the JSON persistence, never shown in the UI).
  String get wireName => name;

  /// Only loaders need a loader version string.
  bool get hasVersion => this != LoaderKind.vanilla;

  static LoaderKind fromWire(String? value) {
    for (final LoaderKind kind in LoaderKind.values) {
      if (kind.name == value) {
        return kind;
      }
    }
    return LoaderKind.vanilla;
  }
}

/// One Minecraft: Java Edition instance (launcher-side configuration only).
///
/// ROUND3 stage 1: this is **local configuration**, not a scan result. Nothing
/// here claims that the files exist on disk — the version/loader fields are
/// what the user (or a later real scanner) wrote into the store.
@immutable
class MinecraftInstance {
  const MinecraftInstance({
    required this.id,
    required this.name,
    this.minecraftVersion = '',
    this.loader = LoaderKind.vanilla,
    this.loaderVersion = '',
    this.javaMajor = 0,
    this.memoryMb = 0,
    this.jvmArgs = '',
  });

  final String id;
  final String name;

  /// Minecraft version, e.g. `1.21.4`. Empty = not chosen yet.
  final String minecraftVersion;
  final LoaderKind loader;
  final String loaderVersion;

  /// 0 = not set.
  final int javaMajor;

  /// 0 = not set.
  final int memoryMb;

  /// Free-form extra JVM arguments, stored verbatim.
  final String jvmArgs;

  bool get hasVersion => minecraftVersion.trim().isNotEmpty;

  /// `1.21.4 · Fabric 0.16.10` / `1.21.4` / `未选择版本`.
  String get versionLabel {
    final String mc = minecraftVersion.trim();
    final String base = mc.isEmpty ? '未选择版本' : mc;
    if (loader == LoaderKind.vanilla) {
      return base;
    }
    final String lv = loaderVersion.trim();
    return lv.isEmpty ? '$base · ${loader.label}' : '$base · ${loader.label} $lv';
  }

  String get javaLabel => javaMajor <= 0 ? '未设置' : 'Java $javaMajor';

  String get memoryLabel => memoryMb <= 0 ? '未设置' : '$memoryMb MB';

  MinecraftInstance copyWith({
    String? name,
    String? minecraftVersion,
    LoaderKind? loader,
    String? loaderVersion,
    int? javaMajor,
    int? memoryMb,
    String? jvmArgs,
  }) {
    return MinecraftInstance(
      id: id,
      name: name ?? this.name,
      minecraftVersion: minecraftVersion ?? this.minecraftVersion,
      loader: loader ?? this.loader,
      loaderVersion: loaderVersion ?? this.loaderVersion,
      javaMajor: javaMajor ?? this.javaMajor,
      memoryMb: memoryMb ?? this.memoryMb,
      jvmArgs: jvmArgs ?? this.jvmArgs,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'minecraftVersion': minecraftVersion,
        'loader': loader.name,
        'loaderVersion': loaderVersion,
        'javaMajor': javaMajor,
        'memoryMb': memoryMb,
        'jvmArgs': jvmArgs,
      };

  /// Tolerant decode: any malformed field falls back to a safe default so a
  /// half-written file can never crash the launcher.
  factory MinecraftInstance.fromJson(Map<String, dynamic> json) {
    return MinecraftInstance(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      minecraftVersion: '${json['minecraftVersion'] ?? ''}',
      loader: LoaderKindX.fromWire(
        json['loader'] is String ? json['loader'] as String : null,
      ),
      loaderVersion: '${json['loaderVersion'] ?? ''}',
      javaMajor: _asInt(json['javaMajor']),
      memoryMb: _asInt(json['memoryMb']),
      jvmArgs: '${json['jvmArgs'] ?? ''}',
    );
  }

  static int _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('$value') ?? 0;
  }
}