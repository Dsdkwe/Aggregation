import 'package:flutter/foundation.dart';
import 'minecraft_instance.dart';

/// 下载中心左侧的分类（ROUND3 阶段 5 · 方向调整后的下载中心）。
///
/// 每个分类拥有**自己的**筛选能力：只有整合包 / 模组才与「模组加载器」
/// 相关，「版本」分类本身就是版本清单，不需要再筛 MC 版本。
/// 这样右侧筛选项会随分类动态变化，而不是所有分类共用一套条件。
enum DownloadCategoryKind { version, modpack, mod, save, resourcePack, datapack }

extension DownloadCategoryKindX on DownloadCategoryKind {
  String get label => switch (this) {
        DownloadCategoryKind.version => '版本',
        DownloadCategoryKind.modpack => '整合包',
        DownloadCategoryKind.mod => '模组',
        DownloadCategoryKind.save => '存档',
        DownloadCategoryKind.resourcePack => '材质',
        DownloadCategoryKind.datapack => '数据包',
      };

  String get wireName => name;

  /// 该分类是否使用「Minecraft 版本」筛选。
  bool get usesGameVersionFilter => this != DownloadCategoryKind.version;

  /// 该分类是否使用「模组加载器」筛选。
  ///
  /// 只有整合包与模组与加载器相关；存档 / 材质 / 数据包不显示该筛选项。
  bool get usesLoaderFilter =>
      this == DownloadCategoryKind.modpack ||
      this == DownloadCategoryKind.mod;

  /// 该分类是否使用关键词搜索。
  bool get usesKeywordSearch => this != DownloadCategoryKind.version;

  /// 该分类的类型筛选条目；空表示该分类没有类型筛选。
  List<DownloadTypeFilter> get typeFilters => switch (this) {
        DownloadCategoryKind.version => const <DownloadTypeFilter>[],
        DownloadCategoryKind.modpack => DownloadTypeFilter.modpack,
        DownloadCategoryKind.mod => DownloadTypeFilter.mod,
        DownloadCategoryKind.save => DownloadTypeFilter.save,
        DownloadCategoryKind.resourcePack => DownloadTypeFilter.resourcePack,
        DownloadCategoryKind.datapack => DownloadTypeFilter.datapack,
      };
}

/// 一个「类型筛选」条目。
///
/// [id] 只是本地稳定标识，**不映射任何平台的外部分类 id**；平台分类映射
/// 要等真实搜索接口接入时再对齐，这里不编造外部 id。
@immutable
class DownloadTypeFilter {
  const DownloadTypeFilter({required this.id, required this.label});

  final String id;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadTypeFilter && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);

  @override
  String toString() => 'DownloadTypeFilter($id)';

  /// 「全部」：不做类型过滤。
  static const DownloadTypeFilter any =
      DownloadTypeFilter(id: 'any', label: '全部');

  static const List<DownloadTypeFilter> mod = <DownloadTypeFilter>[
    any,
    DownloadTypeFilter(id: 'tech', label: '科技'),
    DownloadTypeFilter(id: 'magic', label: '魔法'),
    DownloadTypeFilter(id: 'adventure', label: '冒险'),
    DownloadTypeFilter(id: 'worldgen', label: '世界生成'),
    DownloadTypeFilter(id: 'decoration', label: '装饰'),
    DownloadTypeFilter(id: 'utility', label: '实用'),
    DownloadTypeFilter(id: 'optimization', label: '优化'),
  ];

  static const List<DownloadTypeFilter> modpack = <DownloadTypeFilter>[
    any,
    DownloadTypeFilter(id: 'tech', label: '科技'),
    DownloadTypeFilter(id: 'magic', label: '魔法'),
    DownloadTypeFilter(id: 'adventure', label: '冒险'),
    DownloadTypeFilter(id: 'skyblock', label: '空岛'),
    DownloadTypeFilter(id: 'lightweight', label: '轻量'),
    DownloadTypeFilter(id: 'challenging', label: '硬核'),
  ];

  static const List<DownloadTypeFilter> save = <DownloadTypeFilter>[
    any,
    DownloadTypeFilter(id: 'survival', label: '生存'),
    DownloadTypeFilter(id: 'creative', label: '创造'),
    DownloadTypeFilter(id: 'adventure', label: '冒险'),
    DownloadTypeFilter(id: 'building', label: '建筑'),
  ];

  static const List<DownloadTypeFilter> resourcePack = <DownloadTypeFilter>[
    any,
    DownloadTypeFilter(id: 'realistic', label: '写实'),
    DownloadTypeFilter(id: 'cartoon', label: '卡通'),
    DownloadTypeFilter(id: 'themed', label: '主题'),
    DownloadTypeFilter(id: 'lowres', label: '低分辨率'),
    DownloadTypeFilter(id: 'highres', label: '高分辨率'),
  ];

  static const List<DownloadTypeFilter> datapack = <DownloadTypeFilter>[
    any,
    DownloadTypeFilter(id: 'gameplay', label: '玩法'),
    DownloadTypeFilter(id: 'data', label: '数据'),
    DownloadTypeFilter(id: 'decoration', label: '装饰'),
    DownloadTypeFilter(id: 'adventure', label: '冒险'),
  ];
}

/// 下载中心右栏的筛选条件。
///
/// 每个分类各存一份；[adaptedTo] 会按目标分类的能力裁剪掉用不到的字段，
/// 所以存档 / 材质 / 数据包永远不会带着模组加载器条件。
@immutable
class DownloadQuery {
  const DownloadQuery({
    this.keyword = '',
    this.gameVersion,
    this.loader,
    this.typeId = 'any',
  });

  final String keyword;
  final String? gameVersion;
  final LoaderKind? loader;
  final String typeId;

  DownloadQuery copyWith({
    String? keyword,
    String? gameVersion,
    LoaderKind? loader,
    String? typeId,
    bool clearGameVersion = false,
    bool clearLoader = false,
  }) {
    return DownloadQuery(
      keyword: keyword ?? this.keyword,
      gameVersion: clearGameVersion ? null : (gameVersion ?? this.gameVersion),
      loader: clearLoader ? null : (loader ?? this.loader),
      typeId: typeId ?? this.typeId,
    );
  }

  /// 按分类能力裁剪：用不到的筛选条件一律清空。
  DownloadQuery adaptedTo(DownloadCategoryKind category) {
    final String tid = category.typeFilters.isEmpty ? 'any' : typeId;
    final bool typeKnown = category.typeFilters
        .any((DownloadTypeFilter filter) => filter.id == tid);
    return DownloadQuery(
      keyword: category.usesKeywordSearch ? keyword : '',
      gameVersion: category.usesGameVersionFilter ? gameVersion : null,
      loader: category.usesLoaderFilter ? loader : null,
      typeId: typeKnown ? tid : 'any',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadQuery &&
          other.keyword == keyword &&
          other.gameVersion == gameVersion &&
          other.loader == loader &&
          other.typeId == typeId;

  @override
  int get hashCode => Object.hash(keyword, gameVersion, loader, typeId);

  @override
  String toString() =>
      'DownloadQuery(keyword: $keyword, version: $gameVersion, '
      'loader: $loader, type: $typeId)';
}

/// 一条搜索结果（将来由真实搜索接口填充）。
///
/// 这里只是数据结构：没有 URL 的条目不会被 UI 当作可下载项。
@immutable
class DownloadResourceItem {
  const DownloadResourceItem({
    required this.id,
    required this.category,
    required this.name,
    required this.sourceId,
    this.summary = '',
    this.gameVersions = const <String>[],
    this.loaders = const <LoaderKind>[],
    this.typeId = 'any',
    this.downloadUrl,
  });

  final String id;
  final DownloadCategoryKind category;
  final String name;

  /// 来自哪个下载源配置。
  final String sourceId;
  final String summary;
  final List<String> gameVersions;
  final List<LoaderKind> loaders;
  final String typeId;

  /// 真实下载地址；null = 该条目还没解析出地址。
  final String? downloadUrl;

  bool get hasDownloadUrl =>
      downloadUrl != null && downloadUrl!.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is DownloadResourceItem && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'DownloadResourceItem($id, $name)';
}
