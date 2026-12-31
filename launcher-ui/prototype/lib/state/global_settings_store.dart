import 'package:flutter/foundation.dart';

import '../models/global_settings.dart';
import 'settings_persistence.dart';

/// Global settings state (ROUND3 stage 3).
///
/// Real here: every value below is stored locally, validated locally and
/// round-trips through the UI (theme group goes through [UiSettings] instead).
/// Not wired: nothing in this store reaches a Java runtime, a JVM launcher, a
/// graphics/Vulkan hook, a GPU driver, a frame generator, a download engine, a
/// plugin host, or any ADB / Root probe. The permission strings are constant
/// 未接入 labels on purpose — the app never pretends it detected a device state.
class GlobalSettingsStore extends ChangeNotifier {
  GlobalSettingsStore({GlobalSettings? initial, SettingsPersistor? persistence})
      : _value = initial ?? const GlobalSettings(),
        _persistence = persistence;

  final SettingsPersistor? _persistence;

  GlobalSettings _value;
  String? _errorMessage;

  GlobalSettings get value => _value;

  /// The persistence layer attached to this store (null in widget tests).
  SettingsPersistor? get persistence => _persistence;

  /// Serialised form written into `settings.json` → `global`.
  Map<String, Object?> toJson() => _value.toJson();

  /// Applies a persisted `global` section. Never saves (load / rollback path).
  void applyJson(Map<String, Object?> json) {
    final GlobalSettings next = GlobalSettings.fromJson(json);
    if (next == _value) {
      return;
    }
    _value = next;
    notifyListeners();
  }

  /// Last local validation error (e.g. a bad environment variable name).
  String? get errorMessage => _errorMessage;

  /// Nothing in the global settings store is wired to a runtime yet.
  bool get wired => false;

  /// Constant, honest permission labels: no probe is performed.
  String get adbStatusLabel => '未接入（不检测 ADB 授权状态）';
  String get rootStatusLabel => '未接入（不检测 Root 授权状态）';

  void clearError() {
    if (_errorMessage == null) {
      return;
    }
    _errorMessage = null;
    notifyListeners();
  }

  void _set(GlobalSettings next) {
    if (next == _value) {
      return;
    }
    _value = next;
    notifyListeners();
    _persistence?.requestSave();
  }

  void setConfirmBeforeLaunch(bool value) =>
      _set(_value.copyWith(confirmBeforeLaunch: value));

  void setJavaMajor(int major) => _set(_value.copyWith(javaMajor: major));

  void setMemoryMb(int mb) => _set(_value.copyWith(memoryMb: mb));

  void setJvmArgs(String args) => _set(_value.copyWith(jvmArgs: args.trim()));

  void setGraphicsBackend(GraphicsBackend backend) =>
      _set(_value.copyWith(graphicsBackend: backend));

  void setVulkanStrategy(VulkanStrategy strategy) =>
      _set(_value.copyWith(vulkanStrategy: strategy));

  void setDriverChoice(DriverChoice choice) =>
      _set(_value.copyWith(driverChoice: choice));

  void setUpscalingMode(ScaleMode mode) =>
      _set(_value.copyWith(upscalingMode: mode));

  void setFrameGenerationMode(ScaleMode mode) =>
      _set(_value.copyWith(frameGenerationMode: mode));

  void setPerformancePolicy(PerformancePolicy policy) =>
      _set(_value.copyWith(performancePolicy: policy));

  void setMouseTouchPreset(MouseTouchPreset preset) =>
      _set(_value.copyWith(mouseTouchPreset: preset));

  void setAdbEnabled(bool enabled) =>
      _set(_value.copyWith(adbEnabled: enabled));

  void setRootEnabled(bool enabled) =>
      _set(_value.copyWith(rootEnabled: enabled));

  /// Adds (or replaces) one environment variable locally.
  ///
  /// Only shape validation happens — the value is never exported to any
  /// process. Returns false and keeps [errorMessage] for invalid input.
  bool addEnvVar(String name, String value) {
    final String key = name.trim();
    if (!GlobalEnvVar.isValidName(key)) {
      _errorMessage = '环境变量名无效：只接受字母、数字和下划线，且不能以数字开头';
      notifyListeners();
      return false;
    }
    if (value.contains('\n')) {
      _errorMessage = '环境变量值不能换行';
      notifyListeners();
      return false;
    }
    final List<GlobalEnvVar> next = <GlobalEnvVar>[
      for (final GlobalEnvVar item in _value.envVars)
        if (item.name != key) item,
      GlobalEnvVar(key, value),
    ];
    _errorMessage = null;
    _value = _value.copyWith(envVars: List<GlobalEnvVar>.unmodifiable(next));
    notifyListeners();
    _persistence?.requestSave();
    return true;
  }

  bool removeEnvVar(String name) {
    final int before = _value.envVars.length;
    final List<GlobalEnvVar> next = <GlobalEnvVar>[
      for (final GlobalEnvVar item in _value.envVars)
        if (item.name != name) item,
    ];
    if (next.length == before) {
      return false;
    }
    _value = _value.copyWith(envVars: List<GlobalEnvVar>.unmodifiable(next));
    notifyListeners();
    _persistence?.requestSave();
    return true;
  }

  /// Clears every stored value back to the defaults (local only).
  void resetToDefaults() {
    _errorMessage = null;
    _value = const GlobalSettings();
    notifyListeners();
    _persistence?.requestSave();
  }
}