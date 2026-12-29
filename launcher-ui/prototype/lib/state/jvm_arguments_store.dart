import 'package:flutter/foundation.dart';

import '../models/jvm_arguments.dart';
import '../services/jvm_argument_builder.dart';
import '../services/jvm_gc_capability.dart';

/// Holds the JVM argument / memory configuration (ROUND3 stage 4, module 2).
///
/// Global default + optional per-instance override. An instance without an
/// override inherits the global value ([argumentsForInstance] falls back), and
/// [hasInstanceOverride] tells the UI whether the row is inherited or own.
///
/// Memory only: nothing is written to disk and nothing launches a JVM.
class JvmArgumentsStore extends ChangeNotifier {
  JvmArgumentsStore({
    JvmArguments global = const JvmArguments(),
    int javaMajor = 0,
    int deviceRamMb = 0,
    GcCapabilityProbe probe = const DeclarativeGcCapabilityProbe(),
  })  : _global = global,
        _javaMajor = javaMajor < 0 ? 0 : javaMajor,
        _deviceRamMb = deviceRamMb < 0 ? 0 : deviceRamMb,
        _probe = probe;

  JvmArguments _global;
  final Map<String, JvmArguments> _instanceArguments = <String, JvmArguments>{};
  int _javaMajor;
  int _deviceRamMb;
  final GcCapabilityProbe _probe;
  String? _lastError;

  JvmArguments get global => _global;

  /// Java 主版本（0 = 未知）。用于 GC 能力判定与实验特性开关。
  int get javaMajor => _javaMajor;

  /// 设备物理内存（MB，0 = 未知）。
  int get deviceRamMb => _deviceRamMb;

  GcCapabilityProbe get probe => _probe;

  /// 最近一次被拒绝的操作原因；成功操作后清空。
  String? get lastError => _lastError;

  Map<String, JvmArguments> get instanceArguments =>
      Map<String, JvmArguments>.unmodifiable(_instanceArguments);

  List<String> get instanceIds => _instanceArguments.keys.toList(growable: false);

  bool hasInstanceOverride(String instanceId) =>
      _instanceArguments.containsKey(instanceId.trim());

  /// Per-instance value, or the global default when there is no override.
  JvmArguments argumentsForInstance(String instanceId) {
    final String id = instanceId.trim();
    return _instanceArguments[id] ?? _global;
  }

  void setJavaMajor(int value) {
    final int next = value < 0 ? 0 : value;
    if (next == _javaMajor) {
      return;
    }
    _javaMajor = next;
    _lastError = null;
    notifyListeners();
  }

  void setDeviceRamMb(int value) {
    final int next = value < 0 ? 0 : value;
    if (next == _deviceRamMb) {
      return;
    }
    _deviceRamMb = next;
    _lastError = null;
    notifyListeners();
  }

  /// Replaces the global default. Rejects negative memory values (the rule
  /// itself is reported by [JvmArgumentValidator] as `memory.max.negative`).
  bool setGlobal(JvmArguments next) {
    final String? error = _memoryError(next);
    if (error != null) {
      _lastError = error;
      notifyListeners();
      return false;
    }
    _global = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// Sets (or with `null` clears) one instance override.
  bool setInstanceArguments(String instanceId, JvmArguments? next) {
    final String id = instanceId.trim();
    if (id.isEmpty) {
      _lastError = '实例标识不能为空';
      notifyListeners();
      return false;
    }
    if (next == null) {
      _instanceArguments.remove(id);
      _lastError = null;
      notifyListeners();
      return true;
    }
    final String? error = _memoryError(next);
    if (error != null) {
      _lastError = error;
      notifyListeners();
      return false;
    }
    _instanceArguments[id] = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// Applies one of [JvmPreset.all] to the global default.
  bool applyPreset(JvmPreset preset) => setGlobal(preset.arguments);

  /// Applies one of [JvmPreset.all] to an instance (creating an override).
  bool applyPresetToInstance(String instanceId, JvmPreset preset) =>
      setInstanceArguments(instanceId, preset.arguments);

  void clearInstanceOverride(String instanceId) {
    final String id = instanceId.trim();
    if (_instanceArguments.remove(id) != null) {
      _lastError = null;
      notifyListeners();
    }
  }

  void resetGlobal() {
    _global = const JvmArguments();
    _lastError = null;
    notifyListeners();
  }

  // ── 派生：构建与校验 ────────────────────────────────────────────────────

  List<String> buildGlobal() => JvmArgumentBuilder.build(
        _global,
        javaMajor: _javaMajor,
        probe: _probe,
      );

  List<String> buildForInstance(String instanceId) => JvmArgumentBuilder.build(
        argumentsForInstance(instanceId),
        javaMajor: _javaMajor,
        probe: _probe,
      );

  JvmValidationResult validate(JvmArguments arguments) =>
      JvmArgumentValidator.validate(
        arguments,
        javaMajor: _javaMajor,
        deviceRamMb: _deviceRamMb,
        probe: _probe,
      );

  JvmValidationResult validateGlobal() => validate(_global);

  JvmValidationResult validateForInstance(String instanceId) =>
      validate(argumentsForInstance(instanceId));

  /// GC capability for one collector at the store's current Java major.
  JvmGcCapability gcCapability(JvmGc gc) =>
      _probe.evaluate(gc, javaMajor: _javaMajor);

  List<JvmGcCapability> gcCapabilities() =>
      _probe.evaluateAll(javaMajor: _javaMajor);

  String? _memoryError(JvmArguments arguments) {
    if (arguments.maxHeapMb < 0) {
      return '最大内存不能为负数';
    }
    if (arguments.initialHeapMb < 0) {
      return '初始内存不能为负数';
    }
    return null;
  }

  JvmArguments _normalize(JvmArguments arguments) => arguments.copyWith(
        extraArgs: List<String>.unmodifiable(arguments.extraArgs),
      );
}