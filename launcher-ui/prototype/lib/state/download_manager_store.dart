import 'package:flutter/foundation.dart';
import '../models/download_task.dart';
import '../models/minecraft_instance.dart';
import '../models/unwired_capability.dart';

/// What the UI asks the engine to fetch.
///
/// A request is *not* a task: nothing becomes a [DownloadTask] until an engine
/// accepts it.
@immutable
class DownloadRequest {
  const DownloadRequest({
    required this.kind,
    required this.minecraftVersion,
    this.loader,
    this.loaderVersion,
  });

  final DownloadKind kind;
  final String minecraftVersion;
  final LoaderKind? loader;
  final String? loaderVersion;

  /// Human label used by the entry buttons / notices.
  String get label {
    if (kind == DownloadKind.loader) {
      final LoaderKind kind = loader ?? LoaderKind.fabric;
      final String version = loaderVersion ?? '';
      return version.isEmpty
          ? '${kind.label} 加载器'
          : '${kind.label} $version';
    }
    return 'Minecraft $minecraftVersion 核心';
  }

  @override
  String toString() => 'DownloadRequest($label)';
}

/// The download engine contract.
///
/// ROUND3 stage 2 ships no implementation that actually moves bytes: the
/// default [UnwiredDownloadEngine] throws [UnwiredCapabilityException] for
/// every call. The interface exists so a later stage can plug a real engine in
/// without touching the UI or the state model.
abstract class DownloadEngine {
  /// True only for a real engine.
  bool get wired;

  Future<void> enqueue(DownloadRequest request);
  Future<void> pause(String taskId);
  Future<void> resume(String taskId);
  Future<void> cancel(String taskId);
  Future<void> retry(String taskId);
}

/// The stage-2 default: downloads are not wired.
///
/// It throws instead of returning anything invented — no fake task, no fake
/// progress, no fake success.
class UnwiredDownloadEngine implements DownloadEngine {
  const UnwiredDownloadEngine();

  @override
  bool get wired => false;

  Never _fail() {
    throw const UnwiredCapabilityException(
      '下载引擎',
      detail: '下载队列、进度回报与文件校验都没有接入，这里不会显示任何伪造的进度或速度',
    );
  }

  @override
  Future<void> enqueue(DownloadRequest request) async => _fail();

  @override
  Future<void> pause(String taskId) async => _fail();

  @override
  Future<void> resume(String taskId) async => _fail();

  @override
  Future<void> cancel(String taskId) async => _fail();

  @override
  Future<void> retry(String taskId) async => _fail();
}

/// Where a download may come from.
///
/// These are **local candidate labels** only: no endpoint has been verified and
/// no HTTP request is made in stage 2.
@immutable
class DownloadSource {
  const DownloadSource({
    required this.id,
    required this.label,
    required this.note,
    this.url,
  });

  final String id;
  final String label;
  final String note;

  /// Only set for user-imported sources; still unverified.
  final String? url;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is DownloadSource && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Download manager state (ROUND3 stage 2).
///
/// Real here: the task list model, the pause/resume/cancel/retry **state
/// interface**, the download entry points, the source selection and the local
/// source import.
///
/// Not wired: everything that would move bytes. With the default engine every
/// action ends in a real 未接入 error and the task list stays empty.
class DownloadManagerStore extends ChangeNotifier {
  DownloadManagerStore({
    DownloadEngine engine = const UnwiredDownloadEngine(),
    List<DownloadTask>? initialTasks,
    List<DownloadSource>? sources,
    String? selectedSourceId,
  })  : _engine = engine,
        _tasks = <DownloadTask>[...?initialTasks],
        _sources = <DownloadSource>[...(sources ?? candidateSources)],
        _selectedSourceId = selectedSourceId ?? candidateSources.first.id;

  /// Built-in candidate sources. None of them has been verified.
  static const List<DownloadSource> candidateSources = <DownloadSource>[
    DownloadSource(
      id: 'official',
      label: 'Mojang 官方',
      note: '候选条目：未接入，未验证可达性',
      url: 'https://piston-meta.mojang.com',
    ),
    DownloadSource(
      id: 'mirror',
      label: '国内镜像（候选）',
      note: '候选条目：未接入，未验证可达性',
    ),
  ];

  final DownloadEngine _engine;
  final List<DownloadTask> _tasks;
  final List<DownloadSource> _sources;
  String _selectedSourceId;
  String? _errorMessage;

  DownloadEngine get engine => _engine;

  /// False while the engine is the stage-2 placeholder.
  bool get engineWired => _engine.wired;

  /// Tasks reported by the engine. Empty while nothing is wired.
  List<DownloadTask> get tasks => List<DownloadTask>.unmodifiable(_tasks);

  List<DownloadSource> get sources =>
      List<DownloadSource>.unmodifiable(_sources);

  String get selectedSourceId => _selectedSourceId;

  DownloadSource get selectedSource => _sources.firstWhere(
        (DownloadSource source) => source.id == _selectedSourceId,
        orElse: () => _sources.first,
      );

  /// Message of the last failed action (always starts with 未接入 for the
  /// unwired engine).
  String? get errorMessage => _errorMessage;

  DownloadTask? taskById(String id) {
    for (final DownloadTask task in _tasks) {
      if (task.id == id) {
        return task;
      }
    }
    return null;
  }

  void clearError() {
    if (_errorMessage == null) {
      return;
    }
    _errorMessage = null;
    notifyListeners();
  }

  void selectSource(String id) {
    if (_selectedSourceId == id) {
      return;
    }
    _selectedSourceId = id;
    notifyListeners();
  }

  /// Imports a user supplied download source **locally**.
  ///
  /// Only shape validation happens (http/https). Nothing is requested from the
  /// network, so the new entry is stored with an explicit "未验证可达性" note.
  /// Returns true when the entry was added.
  bool importSource(String rawUrl) {
    final String value = rawUrl.trim();
    if (value.isEmpty) {
      _errorMessage = '请输入下载源地址（http/https）';
      notifyListeners();
      return false;
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      _errorMessage = '下载源地址无效：只接受 http/https 地址';
      notifyListeners();
      return false;
    }
    final String id = 'custom-${_sources.length + 1}';
    _sources.add(
      DownloadSource(
        id: id,
        label: uri.host,
        note: '本地导入：未验证可达性，未发起任何网络请求',
        url: value,
      ),
    );
    _selectedSourceId = id;
    _errorMessage = null;
    notifyListeners();
    return true;
  }

  /// Asks the engine to queue a download.
  ///
  /// With the unwired engine nothing is created: [tasks] stays empty and
  /// [errorMessage] carries the 未接入 reason. Returns true only when an engine
  /// really accepted the request.
  Future<bool> requestDownload(DownloadRequest request) async {
    try {
      await _engine.enqueue(request);
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  Future<bool> pause(String taskId) =>
      _control(taskId, DownloadTaskStatus.paused, _engine.pause);

  Future<bool> resume(String taskId) =>
      _control(taskId, DownloadTaskStatus.running, _engine.resume);

  Future<bool> cancel(String taskId) =>
      _control(taskId, DownloadTaskStatus.cancelled, _engine.cancel);

  Future<bool> retry(String taskId) =>
      _control(taskId, DownloadTaskStatus.queued, _engine.retry);

  /// Runs an engine control call; the local status only changes after the
  /// engine accepted it, so the UI can never show a state the engine denied.
  Future<bool> _control(
    String taskId,
    DownloadTaskStatus next,
    Future<void> Function(String taskId) call,
  ) async {
    final int index =
        _tasks.indexWhere((DownloadTask task) => task.id == taskId);
    try {
      await call(taskId);
      if (index >= 0) {
        _tasks[index] = _tasks[index].copyWith(
          status: next,
          clearFailure: next != DownloadTaskStatus.failed,
        );
      }
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  String _describe(Object error) {
    if (error is UnwiredCapabilityException) {
      return error.message;
    }
    return '下载操作失败：$error';
  }
}