import 'package:flutter/foundation.dart';

import '../models/java_runtime.dart';
import '../models/minecraft_instance.dart';
import '../services/java_compatibility.dart';
import '../services/java_runtime_scanner.dart';

/// State for the Java runtime manager (ROUND3 stage 4, module 1).
///
/// Real here: the runtime list is produced by [JavaRuntimeScanner] reading
/// real files, the host architecture comes from Dart's own ABI, and
/// compatibility comes from [JavaCompatibilityChecker]'s rules. Not wired:
/// nothing launches a JVM, no `java -version` / GC probe is executed, and
/// nothing is downloaded. The default / per-instance selection lives in memory
/// only — there is no persistence file yet, and the UI says so.
class JavaRuntimeStore extends ChangeNotifier {
  JavaRuntimeStore({
    JavaRuntimeScanner scanner = const JavaRuntimeScanner(),
    List<String> scanRoots = JavaRuntimeScanner.defaultScanRoots,
    JavaArch? hostArch,
  })  : _scanner = scanner,
        _scanRoots = List<String>.unmodifiable(scanRoots),
        _hostArch = hostArch ?? detectHostArch();

  final JavaRuntimeScanner _scanner;
  final List<String> _scanRoots;
  final JavaArch _hostArch;

  List<JavaRuntime> _runtimes = const <JavaRuntime>[];
  List<String> _scanNotes = const <String>[];
  String? _defaultRuntimeId;
  Map<String, String> _instanceRuntimes = const <String, String>{};
  bool _hasScanned = false;
  String? _lastError;

  List<JavaRuntime> get runtimes => _runtimes;
  List<String> get scanRoots => _scanRoots;
  List<String> get scanNotes => _scanNotes;
  String? get defaultRuntimeId => _defaultRuntimeId;
  Map<String, String> get instanceRuntimes => _instanceRuntimes;
  bool get hasScanned => _hasScanned;
  String? get lastError => _lastError;
  JavaArch get hostArch => _hostArch;

  JavaRuntime? get defaultRuntime =>
      _defaultRuntimeId == null ? null : byId(_defaultRuntimeId!);

  JavaRuntime? byId(String id) {
    for (final JavaRuntime runtime in _runtimes) {
      if (runtime.id == id) {
        return runtime;
      }
    }
    return null;
  }

  /// Runtimes that could realistically be launched (usable, right arch).
  List<JavaRuntime> get usableRuntimes =>
      _runtimes.where((JavaRuntime runtime) => runtime.usable).toList();

  /// Scans the configured roots **now** (synchronous file IO, small trees) and
  /// merges the result with previously imported runtimes.
  void scan() {
    final JavaScanReport report = _scanner.scanRoots(_scanRoots);
    final Map<String, JavaRuntime> merged = <String, JavaRuntime>{};
    for (final JavaRuntime runtime in _runtimes) {
      if (runtime.source == JavaRuntimeSource.imported) {
        merged[runtime.id] = runtime;
      }
    }
    for (final JavaRuntime runtime in report.runtimes) {
      merged[runtime.id] = _withHostCheck(runtime);
    }
    _runtimes = List<JavaRuntime>.unmodifiable(merged.values);
    _scanNotes = report.notes;
    _hasScanned = true;
    _lastError = null;
    _pruneBindings();
    notifyListeners();
  }

  /// Imports one directory and inspects it.
  ///
  /// A path that does not exist returns `null` and sets [lastError]; a
  /// directory that exists but is not a usable runtime is still added, with
  /// its 缺失 / 不可用 / 架构不匹配 status, so the UI can show the truth.
  JavaRuntime? importRuntime(String path) {
    final String trimmed = path.trim();
    if (trimmed.isEmpty) {
      _lastError = '路径不能为空';
      notifyListeners();
      return null;
    }
    if (!JavaRuntimeScanner.directoryExists(trimmed)) {
      _lastError = '目录不存在：$trimmed';
      notifyListeners();
      return null;
    }
    final JavaRuntime runtime = _withHostCheck(
      _scanner.inspectDirectory(trimmed, source: JavaRuntimeSource.imported),
    );
    final List<JavaRuntime> next = <JavaRuntime>[
      for (final JavaRuntime item in _runtimes)
        if (item.id != runtime.id) item,
      runtime,
    ];
    _runtimes = List<JavaRuntime>.unmodifiable(next);
    _hasScanned = true;
    _lastError = null;
    notifyListeners();
    return runtime;
  }

  /// Removes a runtime from the list (never touches files on disk).
  bool removeRuntime(String id) {
    if (byId(id) == null) {
      return false;
    }
    _runtimes = List<JavaRuntime>.unmodifiable(
      _runtimes.where((JavaRuntime runtime) => runtime.id != id),
    );
    if (_defaultRuntimeId == id) {
      _defaultRuntimeId = null;
    }
    _pruneBindings();
    notifyListeners();
    return true;
  }

  /// Sets (or clears) the global default runtime. Only a usable runtime can
  /// become the default — otherwise [lastError] explains why.
  bool setDefaultRuntime(String? id) {
    if (id == null) {
      _defaultRuntimeId = null;
      _lastError = null;
      notifyListeners();
      return true;
    }
    final JavaRuntime? runtime = byId(id);
    if (runtime == null) {
      _lastError = '找不到该运行时';
      notifyListeners();
      return false;
    }
    if (!runtime.usable) {
      _lastError = '该运行时状态为「${runtime.status.label}」，不能设为默认';
      notifyListeners();
      return false;
    }
    _defaultRuntimeId = id;
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// Binds (or unbinds) a runtime to one instance. `null` restores "follow
  /// the global default".
  bool setInstanceRuntime(String instanceId, String? runtimeId) {
    if (instanceId.trim().isEmpty) {
      return false;
    }
    final Map<String, String> next = <String, String>{
      for (final MapEntry<String, String> entry in _instanceRuntimes.entries)
        if (entry.key != instanceId) entry.key: entry.value,
    };
    if (runtimeId == null) {
      _instanceRuntimes = Map<String, String>.unmodifiable(next);
      _lastError = null;
      notifyListeners();
      return true;
    }
    final JavaRuntime? runtime = byId(runtimeId);
    if (runtime == null) {
      _lastError = '找不到该运行时';
      notifyListeners();
      return false;
    }
    if (!runtime.usable) {
      _lastError = '该运行时状态为「${runtime.status.label}」，不能绑定到实例';
      notifyListeners();
      return false;
    }
    next[instanceId] = runtimeId;
    _instanceRuntimes = Map<String, String>.unmodifiable(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  String? instanceRuntimeId(String instanceId) => _instanceRuntimes[instanceId];

  /// The runtime an instance would use: its own binding, else the default.
  JavaRuntime? runtimeForInstance(String instanceId) {
    final String? bound = _instanceRuntimes[instanceId];
    if (bound != null) {
      return byId(bound);
    }
    return defaultRuntime;
  }

  /// Compatibility for one instance. When the instance bound a runtime (or a
  /// default exists) its measured major/arch win; otherwise the instance's own
  /// `javaMajor` field is used and the arch stays unknown.
  JavaCompatibilityResult checkForInstance(MinecraftInstance instance) {
    final JavaRuntime? runtime = runtimeForInstance(instance.id);
    return JavaCompatibilityChecker.check(
      minecraftVersion: instance.minecraftVersion,
      loader: instance.loader,
      loaderVersion: instance.loaderVersion,
      javaMajor: runtime?.major ?? instance.javaMajor,
      runtimeArch: runtime?.arch ?? JavaArch.unknown,
      hostArch: _hostArch,
    );
  }

  /// Ad-hoc check without an instance (used by the runtime page's picker).
  JavaCompatibilityResult check({
    required String minecraftVersion,
    required LoaderKind loader,
    String loaderVersion = '',
    int javaMajor = 0,
    JavaArch runtimeArch = JavaArch.unknown,
  }) {
    return JavaCompatibilityChecker.check(
      minecraftVersion: minecraftVersion,
      loader: loader,
      loaderVersion: loaderVersion,
      javaMajor: javaMajor,
      runtimeArch: runtimeArch,
      hostArch: _hostArch,
    );
  }

  void clearError() {
    if (_lastError == null) {
      return;
    }
    _lastError = null;
    notifyListeners();
  }

  // ── internals ───────────────────────────────────────────────────────────

  /// Applies the host architecture check to a runtime whose own status is
  /// still [JavaRuntimeStatus.ready].
  JavaRuntime _withHostCheck(JavaRuntime runtime) {
    if (runtime.status != JavaRuntimeStatus.ready) {
      return runtime;
    }
    final JavaRuntimeStatus archStatus =
        JavaRuntimeScanner.archStatusFor(runtime.arch, _hostArch);
    if (archStatus == JavaRuntimeStatus.ready) {
      return runtime;
    }
    if (archStatus == JavaRuntimeStatus.archMismatch) {
      return runtime.copyWith(
        status: JavaRuntimeStatus.archMismatch,
        statusDetail:
            '运行时架构 ${runtime.arch.label} 与本机 ${_hostArch.label} 不一致',
      );
    }
    return runtime.copyWith(
      status: JavaRuntimeStatus.unavailable,
      statusDetail: '无法确认本机架构，拒绝判定该运行时是否可用',
    );
  }

  void _pruneBindings() {
    final Set<String> known =
        _runtimes.map((JavaRuntime runtime) => runtime.id).toSet();
    if (_defaultRuntimeId != null && !known.contains(_defaultRuntimeId)) {
      _defaultRuntimeId = null;
    }
    final Map<String, String> next = <String, String>{
      for (final MapEntry<String, String> entry in _instanceRuntimes.entries)
        if (known.contains(entry.value)) entry.key: entry.value,
    };
    _instanceRuntimes = Map<String, String>.unmodifiable(next);
  }
}