import 'package:flutter/foundation.dart';
import 'download_center.dart';

/// 下载源类别（ROUND3 阶段 5）：官方源 / 官方镜像源 / GitHub 镜像源。
enum DownloadSourceKind { official, officialMirror, githubMirror }

extension DownloadSourceKindX on DownloadSourceKind {
  String get label => switch (this) {
        DownloadSourceKind.official => '官方源',
        DownloadSourceKind.officialMirror => '官方镜像源',
        DownloadSourceKind.githubMirror => 'GitHub 镜像源',
      };

  String get wireName => name;
}

/// 一个下载源的配置。
///
/// 关键点：**地址按「分类」分别配置**。没有配置地址的分类就是「尚未配置」，
/// 不会被任何虚构的默认地址顶替（插件 / 模组 / 整合包等地址等用户提供后
/// 再写入；在那之前 UI 只显示「尚未配置」）。
@immutable
class DownloadSourceConfig {
  const DownloadSourceConfig({
    required this.id,
    required this.kind,
    required this.label,
    this.enabled = true,
    this.priority = 0,
    this.endpoints = const <DownloadCategoryKind, String>{},
  });

  final String id;
  final DownloadSourceKind kind;
  final String label;

  /// 启用 / 禁用开关。
  final bool enabled;

  /// 数字越小越优先（同优先级比配置顺序）。
  final int priority;

  /// 分类 → 基础地址。只存真实配置过的地址。
  final Map<DownloadCategoryKind, String> endpoints;

  String? endpointFor(DownloadCategoryKind category) {
    final String? raw = endpoints[category];
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    return raw.trim();
  }

  bool isConfiguredFor(DownloadCategoryKind category) =>
      endpointFor(category) != null;

  /// 可用 = 启用 且 该分类已配置地址。
  bool isUsableFor(DownloadCategoryKind category) =>
      enabled && isConfiguredFor(category);

  DownloadSourceConfig copyWith({
    String? label,
    bool? enabled,
    int? priority,
    Map<DownloadCategoryKind, String>? endpoints,
  }) {
    return DownloadSourceConfig(
      id: id,
      kind: kind,
      label: label ?? this.label,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      endpoints: endpoints ?? this.endpoints,
    );
  }

  /// 三个内置来源。
  ///
  /// 只有「版本」分类的官方源预填了 Mojang 官方 meta 地址（与
  /// `DownloadManagerStore.candidateSources` 里已有的一致，**未在本机验证
  /// 可达性**）；其余分类地址一律留空 → UI 显示「尚未配置」，绝不编造。
  static List<DownloadSourceConfig> defaults() => <DownloadSourceConfig>[
        const DownloadSourceConfig(
          id: 'official',
          kind: DownloadSourceKind.official,
          label: '官方源',
          priority: 0,
          endpoints: <DownloadCategoryKind, String>{
            DownloadCategoryKind.version: 'https://piston-meta.mojang.com',
          },
        ),
        const DownloadSourceConfig(
          id: 'official-mirror',
          kind: DownloadSourceKind.officialMirror,
          label: '官方镜像源',
          priority: 10,
        ),
        const DownloadSourceConfig(
          id: 'github-mirror',
          kind: DownloadSourceKind.githubMirror,
          label: 'GitHub 镜像源',
          priority: 20,
        ),
      ];

  /// 地址形状校验：只接受 http/https 且有主机名。不发请求、不验证可达性。
  static bool isValidEndpoint(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) {
      return false;
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null) {
      return false;
    }
    return (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadSourceConfig &&
          other.id == id &&
          other.enabled == enabled &&
          other.priority == priority &&
          mapEquals(other.endpoints, endpoints);

  @override
  int get hashCode => Object.hash(
        id,
        enabled,
        priority,
        Object.hashAllUnordered(
          endpoints.entries.map((MapEntry<DownloadCategoryKind, String> e) =>
              Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() =>
      'DownloadSourceConfig($id, enabled: $enabled, priority: $priority, '
      'endpoints: ${endpoints.length})';
}
