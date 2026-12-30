import 'package:flutter/foundation.dart';
import '../models/download_center.dart';
import '../models/download_source_config.dart';

/// 下载源配置状态（ROUND3 阶段 5）—— 独立的下载源配置模型。
///
/// 覆盖用户要求的四件事：
///   * 启用 / 禁用（[setEnabled]）
///   * 优先级（[setPriority]，数字越小越优先）
///   * 按分类配置地址（[setEndpoint] / [clearEndpoint]，留空即「尚未配置」）
///   * 失败回退（[chainFor] 给出回退顺序，[recordFailure] 把失败的源降级到链尾）
///
/// 记忆态（与 DriverStore / GraphicsBackendStore 一致）：没有写文件，也没有
/// 发过任何网络请求 —— 地址只做 http/https 形状校验，不验证可达性。
class DownloadSourceStore extends ChangeNotifier {
  DownloadSourceStore({List<DownloadSourceConfig>? sources})
      : _sources = <DownloadSourceConfig>[
          ...(sources ?? DownloadSourceConfig.defaults()),
        ];

  final List<DownloadSourceConfig> _sources;

  /// 分类 → (源 id → 失败原因)。只记录真的失败过的（目前只能由调用方提供）。
  final Map<DownloadCategoryKind, Map<String, String>> _failures =
      <DownloadCategoryKind, Map<String, String>>{};

  String? _lastError;

  List<DownloadSourceConfig> get sources {
    final List<DownloadSourceConfig> sorted = <DownloadSourceConfig>[..._sources];
    sorted.sort(_comparePriority);
    return List<DownloadSourceConfig>.unmodifiable(sorted);
  }

  /// 最近一次被拒绝的操作原因（成功操作会清空）。
  String? get lastError => _lastError;

  DownloadSourceConfig? byId(String id) {
    for (final DownloadSourceConfig source in _sources) {
      if (source.id == id) {
        return source;
      }
    }
    return null;
  }

  int _comparePriority(DownloadSourceConfig a, DownloadSourceConfig b) {
    final int p = a.priority.compareTo(b.priority);
    if (p != 0) {
      return p;
    }
    return _sources.indexOf(a).compareTo(_sources.indexOf(b));
  }

  void _replace(String id, DownloadSourceConfig next) {
    final int index =
        _sources.indexWhere((DownloadSourceConfig source) => source.id == id);
    if (index >= 0) {
      _sources[index] = next;
    }
  }

  /// 启用 / 禁用。禁用只影响可用性，不动已配置的地址。
  bool setEnabled(String id, bool enabled) {
    final DownloadSourceConfig? source = byId(id);
    if (source == null) {
      _lastError = '没有这个下载源：$id';
      notifyListeners();
      return false;
    }
    if (source.enabled == enabled) {
      return true;
    }
    _replace(id, source.copyWith(enabled: enabled));
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// 设置优先级（>= 0，数字越小越优先）。
  bool setPriority(String id, int priority) {
    if (priority < 0) {
      _lastError = '优先级不能小于 0';
      notifyListeners();
      return false;
    }
    final DownloadSourceConfig? source = byId(id);
    if (source == null) {
      _lastError = '没有这个下载源：$id';
      notifyListeners();
      return false;
    }
    _replace(id, source.copyWith(priority: priority));
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// 设置某个分类的地址。
  ///
  /// 空字符串 = 清除配置，回到「尚未配置」。非空时必须形如 http/https 地址。
  bool setEndpoint(
    String id,
    DownloadCategoryKind category,
    String rawUrl,
  ) {
    final DownloadSourceConfig? source = byId(id);
    if (source == null) {
      _lastError = '没有这个下载源：$id';
      notifyListeners();
      return false;
    }
    final String value = rawUrl.trim();
    if (value.isEmpty) {
      return clearEndpoint(id, category);
    }
    if (!DownloadSourceConfig.isValidEndpoint(value)) {
      _lastError = '地址无效：只接受 http/https 地址（未发起任何网络请求）';
      notifyListeners();
      return false;
    }
    final Map<DownloadCategoryKind, String> next =
        <DownloadCategoryKind, String>{...source.endpoints};
    next[category] = value;
    _replace(id, source.copyWith(endpoints: next));
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// 清除某个分类的地址 → UI 回到「尚未配置」。
  bool clearEndpoint(String id, DownloadCategoryKind category) {
    final DownloadSourceConfig? source = byId(id);
    if (source == null) {
      _lastError = '没有这个下载源：$id';
      notifyListeners();
      return false;
    }
    if (!source.endpoints.containsKey(category)) {
      return true;
    }
    final Map<DownloadCategoryKind, String> next =
        <DownloadCategoryKind, String>{...source.endpoints}
          ..remove(category);
    _replace(id, source.copyWith(endpoints: next));
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// 该分类是否有可用源（启用 + 已配置地址）。
  bool hasUsableSource(DownloadCategoryKind category) =>
      _sources.any((DownloadSourceConfig source) =>
          source.isUsableFor(category));

  /// 失败回退链：可用源按优先级升序排列；最近失败过的源降到链尾。
  ///
  /// 调用方按返回顺序逐个尝试，第一个成功的就是实际使用的源。
  List<DownloadSourceConfig> chainFor(DownloadCategoryKind category) {
    final List<DownloadSourceConfig> usable = _sources
        .where((DownloadSourceConfig source) => source.isUsableFor(category))
        .toList();
    final Map<String, String> failed =
        _failures[category] ?? const <String, String>{};
    usable.sort((DownloadSourceConfig a, DownloadSourceConfig b) {
      final bool aFailed = failed.containsKey(a.id);
      final bool bFailed = failed.containsKey(b.id);
      if (aFailed != bFailed) {
        return aFailed ? 1 : -1;
      }
      return _comparePriority(a, b);
    });
    return List<DownloadSourceConfig>.unmodifiable(usable);
  }

  /// 记录一次真实失败：这个源在该分类上被降到回退链尾。
  void recordFailure(
    DownloadCategoryKind category,
    String sourceId,
    String reason,
  ) {
    _failures
        .putIfAbsent(category, () => <String, String>{})[sourceId] = reason;
    notifyListeners();
  }

  /// 记录一次成功：清掉这个源在该分类上的失败记录。
  void recordSuccess(DownloadCategoryKind category, String sourceId) {
    final Map<String, String>? failed = _failures[category];
    if (failed == null || !failed.containsKey(sourceId)) {
      return;
    }
    failed.remove(sourceId);
    notifyListeners();
  }

  String? failureFor(DownloadCategoryKind category, String sourceId) =>
      _failures[category]?[sourceId];

  Map<String, String> failuresFor(DownloadCategoryKind category) =>
      Map<String, String>.unmodifiable(
          _failures[category] ?? const <String, String>{});

  void clearFailures(DownloadCategoryKind category) {
    if (_failures.remove(category) != null) {
      notifyListeners();
    }
  }
}