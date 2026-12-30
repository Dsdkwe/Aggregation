import 'package:flutter/foundation.dart';

import '../models/download_access.dart';
import '../models/download_center.dart';
import '../models/download_source_config.dart';
import '../models/minecraft_instance.dart';
import 'account_store.dart';
import 'download_source_store.dart';

/// 结果区状态。
///
/// [notWired] 表示「真实搜索接口还没接入」—— 这时既不显示条目，也不显示
/// 「没有结果」，避免把「没接」说成「查过了但没有」。
enum DownloadFeedStatus { notWired, ready, empty }

extension DownloadFeedStatusX on DownloadFeedStatus {
  String get wireName => name;

  String get label => switch (this) {
        DownloadFeedStatus.notWired => '尚未接入',
        DownloadFeedStatus.ready => '已返回结果',
        DownloadFeedStatus.empty => '无匹配结果',
      };
}

/// 下载中心的状态层（仅内存态，不写文件、不发网络请求）。
///
/// 职责边界：
///   * 持有「当前分类」与**每分类独立的一份** [DownloadQuery]；
///   * 切换分类时必须经过 [DownloadQuery.adaptedTo] 裁剪，动态筛选的唯一收口；
///   * 结果列表只允许由真实引擎通过 [applyResults] 写入 —— 本类不会造数据，
///     默认每个分类都是 [DownloadFeedStatus.notWired]；
///   * 下载权限交给 [DownloadAccessPolicy]，本类不重复实现规则。
class DownloadCenterStore extends ChangeNotifier {
  DownloadCenterStore({
    DownloadSourceStore? sources,
    AccountStore? accounts,
    DownloadAccessPolicy policy = const DownloadAccessPolicy(),
  })  : sources = sources ?? DownloadSourceStore(),
        accounts = accounts ?? AccountStore(),
        _policy = policy,
        _queries = <DownloadCategoryKind, DownloadQuery>{
          for (final DownloadCategoryKind kind in DownloadCategoryKind.values)
            kind: const DownloadQuery(),
        },
        _items = <DownloadCategoryKind, List<DownloadResourceItem>>{},
        _statuses = <DownloadCategoryKind, DownloadFeedStatus>{
          for (final DownloadCategoryKind kind in DownloadCategoryKind.values)
            kind: DownloadFeedStatus.notWired,
        };

  /// 下载源配置（三个来源 + 按分类的地址 + 失败回退链）。
  final DownloadSourceStore sources;

  /// 账号与地区检测状态（真实登录 / 真实 IP 检测前的「未检测」）。
  final AccountStore accounts;

  final DownloadAccessPolicy _policy;
  final Map<DownloadCategoryKind, DownloadQuery> _queries;
  final Map<DownloadCategoryKind, List<DownloadResourceItem>> _items;
  final Map<DownloadCategoryKind, DownloadFeedStatus> _statuses;

  DownloadCategoryKind _category = DownloadCategoryKind.version;

  /// 当前分类。
  DownloadCategoryKind get category => _category;

  /// 当前分类的筛选条件。
  DownloadQuery get query => _queries[_category]!;

  /// 某个分类的筛选条件（用于切回该分类时恢复用户上次的选择）。
  DownloadQuery queryFor(DownloadCategoryKind kind) => _queries[kind]!;

  /// 当前分类的动态筛选表（版本分类为空表）。
  List<DownloadTypeFilter> get typeFilters => _category.typeFilters;

  /// 当前分类可选的加载器；不支持加载器筛选的分类返回空。
  List<LoaderKind> get loaderOptions => _category.usesLoaderFilter
      ? LoaderKind.values
      : const <LoaderKind>[];

  /// 当前分类的结果区状态。
  DownloadFeedStatus get feedStatus => _statuses[_category]!;

  /// 当前分类的结果列表（未接入时为空）。
  List<DownloadResourceItem> get results =>
      List<DownloadResourceItem>.unmodifiable(
          _items[_category] ?? const <DownloadResourceItem>[]);

  /// 结果区提示文案：未接入时明确说明「未接入」，不说「无结果」。
  String get feedMessage => switch (feedStatus) {
        DownloadFeedStatus.notWired => '尚未接入搜索接口：不显示任何下载条目',
        DownloadFeedStatus.ready => '共 ${results.length} 条结果',
        DownloadFeedStatus.empty => '当前筛选条件下没有匹配条目',
      };

  /// 当前下载权限判定（来自真实账号状态 + 真实地区检测）。
  DownloadAccessDecision get access => _policy.evaluate(accounts.snapshot);

  /// 当前分类是否有可用下载源（启用 + 已配置地址）。
  bool get hasUsableSource => sources.hasUsableSource(_category);

  /// 当前分类的失败回退链（按优先级升序，最近失败的源排到最后）。
  List<DownloadSourceConfig> get sourceChain => sources.chainFor(_category);

  /// 切换分类。切过去后筛选条件会被 [DownloadQuery.adaptedTo] 裁剪一次，
  /// 保证用不到的条件不会残留（例如存档不会带着模组加载器条件）。
  void selectCategory(DownloadCategoryKind next) {
    if (next == _category) {
      return;
    }
    _category = next;
    _queries[next] = _queries[next]!.adaptedTo(next);
    notifyListeners();
  }

  /// 修改当前分类的关键词；不支持关键词的分类不会保留关键词。
  void setKeyword(String keyword) {
    _writeQuery(query.copyWith(keyword: keyword));
  }

  /// 修改当前分类的游戏版本条件；传 null 清空。
  void setGameVersion(String? gameVersion) {
    _writeQuery(
      gameVersion == null
          ? query.copyWith(clearGameVersion: true)
          : query.copyWith(gameVersion: gameVersion),
    );
  }

  /// 修改当前分类的加载器条件；传 null 清空。
  void setLoader(LoaderKind? loader) {
    _writeQuery(
      loader == null
          ? query.copyWith(clearLoader: true)
          : query.copyWith(loader: loader),
    );
  }

  /// 修改当前分类的类型筛选；非法类型一律回落为 `any`。
  void setTypeId(String typeId) {
    _writeQuery(query.copyWith(typeId: typeId));
  }

  /// 清空当前分类的筛选条件。
  void resetQuery() {
    final DownloadQuery blank = const DownloadQuery().adaptedTo(_category);
    if (blank == query) {
      return;
    }
    _queries[_category] = blank;
    notifyListeners();
  }

  /// 写入一次真实结果。只有真实引擎可以调用；本类不校验内容、不编造条目。
  void applyResults(
    DownloadCategoryKind kind,
    List<DownloadResourceItem> items,
  ) {
    _items[kind] = List<DownloadResourceItem>.unmodifiable(items);
    _statuses[kind] = items.isEmpty
        ? DownloadFeedStatus.empty
        : DownloadFeedStatus.ready;
    notifyListeners();
  }

  /// 回到「尚未接入」：清掉该分类结果并改回 [DownloadFeedStatus.notWired]。
  void markFeedNotWired(DownloadCategoryKind kind) {
    _items.remove(kind);
    _statuses[kind] = DownloadFeedStatus.notWired;
    notifyListeners();
  }

  /// 某个条目现在能不能真的开始下载。
  ///
  /// 三个条件必须同时满足：条目带真实地址、权限策略允许、该条目所属分类
  /// 至少有一个可用下载源。任一条不满足都不能显示成「可下载」。
  bool canDownload(DownloadResourceItem item) {
    if (!item.hasDownloadUrl) {
      return false;
    }
    if (!access.allowed) {
      return false;
    }
    return sources.chainFor(item.category).isNotEmpty;
  }

  void _writeQuery(DownloadQuery next) {
    final DownloadQuery adapted = next.adaptedTo(_category);
    if (adapted == query) {
      return;
    }
    _queries[_category] = adapted;
    notifyListeners();
  }
}
