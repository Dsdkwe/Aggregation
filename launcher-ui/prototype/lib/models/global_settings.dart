import 'package:flutter/foundation.dart';

/// The 13 global-setting categories (ROUND3 stage 3).
///
/// Mirrors `docs/requirements/UI_REQUIREMENTS_ADDENDUM.md` §3 (13 items) plus
/// the existing 外观与主题 group; 超分辨率 and 帧生成 share one category so the
/// total stays 13. [wired] is true only for the appearance group — every other
/// category is local configuration only and must be labelled 未接入 in the UI.
enum GlobalSettingsCategory {
  appearance('外观与主题', '主题模式、主题色、玻璃画质与预览（本轮唯一已接入的分组）', wired: true),
  launcher('启动器', '启动器通用行为：启动前确认、鼠标与触控入口（仅本地配置）'),
  jvmDefaults('JVM 默认', 'Java 运行时、内存与 JVM 参数的全局默认值（仅本地配置）'),
  environment('环境变量', '全局环境变量列表（仅本地配置）'),
  graphics('图形设置', 'OpenGL ES / Vulkan 后端（仅本地配置）'),
  vulkanStrategy('Vulkan 策略', 'Vulkan 原生直通与 OpenGL → Vulkan 转译（仅本地配置）'),
  driverDefaults('驱动默认值', 'GPU 驱动选择（仅本地配置）'),
  upscaling('超分与帧生成', '超分辨率 A/B 与帧生成 A/B（仅本地配置）'),
  performance('性能优化', '性能策略偏好（仅本地配置）'),
  downloadSources('下载源管理', '下载源导入、导出与可用性检测（未接入）'),
  plugins('插件管理', '插件宿主与插件列表（未接入）'),
  adb('ADB 管理', 'ADB 授权与能力开关（未接入）'),
  root('Root 管理', 'Root 授权与能力开关（未接入）');

  const GlobalSettingsCategory(this.label, this.note, {this.wired = false});

  final String label;
  final String note;

  /// True only when this category can really change something today.
  final bool wired;
}

/// Global graphics backend preference (local configuration only).
enum GraphicsBackend {
  unset('未设置'),
  openglEs('OpenGL ES'),
  vulkan('Vulkan');

  const GraphicsBackend(this.label);
  final String label;
}

/// Vulkan policy preference (local configuration only).
enum VulkanStrategy {
  unset('未设置'),
  off('关闭'),
  systemDriver('系统驱动直通'),
  nativePassthrough('Vulkan 原生直通'),
  translation('OpenGL → Vulkan 转译');

  const VulkanStrategy(this.label);
  final String label;
}

/// GPU driver preference (local configuration only).
enum DriverChoice {
  system('系统驱动'),
  custom('自定义驱动（未接入）');

  const DriverChoice(this.label);
  final String label;
}

/// Shared A/B mode switch for 超分辨率 and 帧生成.
enum ScaleMode {
  off('关闭'),
  modeA('A 模式'),
  modeB('B 模式');

  const ScaleMode(this.label);
  final String label;
}

/// Performance policy preference. Same four names as the frequency presets so
/// the user can keep one mental model; nothing here touches any governor.
enum PerformancePolicy {
  unset('未设置'),
  powersave('省电'),
  balanced('均衡'),
  performance('性能'),
  extreme('破坏神');

  const PerformancePolicy(this.label);
  final String label;
}

/// Mouse / touch preset preference (local configuration only).
enum MouseTouchPreset {
  unset('未设置'),
  standard('标准'),
  custom('自定义（未接入）');

  const MouseTouchPreset(this.label);
  final String label;
}

/// One global environment variable (local configuration only).
@immutable
class GlobalEnvVar {
  const GlobalEnvVar(this.name, this.value);

  final String name;
  final String value;

  String get display => '$name=$value';

  /// A POSIX-ish name: letters, digits and `_`, not starting with a digit.
  static bool isValidName(String name) {
    if (name.isEmpty) {
      return false;
    }
    return RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlobalEnvVar && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);
}

/// Global settings value (ROUND3 stage 3): **local configuration only**.
///
/// Nothing in here is consumed by a runtime yet — no Java runtime manager, no
/// JVM launcher, no graphics hook, no download engine, no plugin host, no ADB
/// or Root probe. The values exist so the UI can already hold the user's
/// intent while every row stays explicitly marked 未接入.
@immutable
class GlobalSettings {
  const GlobalSettings({
    this.confirmBeforeLaunch = true,
    this.javaMajor = 0,
    this.memoryMb = 0,
    this.jvmArgs = '',
    this.envVars = const <GlobalEnvVar>[],
    this.graphicsBackend = GraphicsBackend.unset,
    this.vulkanStrategy = VulkanStrategy.unset,
    this.driverChoice = DriverChoice.system,
    this.upscalingMode = ScaleMode.off,
    this.frameGenerationMode = ScaleMode.off,
    this.performancePolicy = PerformancePolicy.unset,
    this.mouseTouchPreset = MouseTouchPreset.unset,
    this.adbEnabled = false,
    this.rootEnabled = false,
  });

  final bool confirmBeforeLaunch;

  /// 0 = 未设置.
  final int javaMajor;

  /// 0 = 未设置.
  final int memoryMb;

  final String jvmArgs;

  final List<GlobalEnvVar> envVars;

  final GraphicsBackend graphicsBackend;
  final VulkanStrategy vulkanStrategy;
  final DriverChoice driverChoice;
  final ScaleMode upscalingMode;
  final ScaleMode frameGenerationMode;
  final PerformancePolicy performancePolicy;
  final MouseTouchPreset mouseTouchPreset;
  final bool adbEnabled;
  final bool rootEnabled;

  GlobalSettings copyWith({
    bool? confirmBeforeLaunch,
    int? javaMajor,
    int? memoryMb,
    String? jvmArgs,
    List<GlobalEnvVar>? envVars,
    GraphicsBackend? graphicsBackend,
    VulkanStrategy? vulkanStrategy,
    DriverChoice? driverChoice,
    ScaleMode? upscalingMode,
    ScaleMode? frameGenerationMode,
    PerformancePolicy? performancePolicy,
    MouseTouchPreset? mouseTouchPreset,
    bool? adbEnabled,
    bool? rootEnabled,
  }) {
    return GlobalSettings(
      confirmBeforeLaunch: confirmBeforeLaunch ?? this.confirmBeforeLaunch,
      javaMajor: javaMajor ?? this.javaMajor,
      memoryMb: memoryMb ?? this.memoryMb,
      jvmArgs: jvmArgs ?? this.jvmArgs,
      envVars: envVars ?? this.envVars,
      graphicsBackend: graphicsBackend ?? this.graphicsBackend,
      vulkanStrategy: vulkanStrategy ?? this.vulkanStrategy,
      driverChoice: driverChoice ?? this.driverChoice,
      upscalingMode: upscalingMode ?? this.upscalingMode,
      frameGenerationMode:
          frameGenerationMode ?? this.frameGenerationMode,
      performancePolicy: performancePolicy ?? this.performancePolicy,
      mouseTouchPreset: mouseTouchPreset ?? this.mouseTouchPreset,
      adbEnabled: adbEnabled ?? this.adbEnabled,
      rootEnabled: rootEnabled ?? this.rootEnabled,
    );
  }
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlobalSettings &&
          other.confirmBeforeLaunch == confirmBeforeLaunch &&
          other.javaMajor == javaMajor &&
          other.memoryMb == memoryMb &&
          other.jvmArgs == jvmArgs &&
          listEquals(other.envVars, envVars) &&
          other.graphicsBackend == graphicsBackend &&
          other.vulkanStrategy == vulkanStrategy &&
          other.driverChoice == driverChoice &&
          other.upscalingMode == upscalingMode &&
          other.frameGenerationMode == frameGenerationMode &&
          other.performancePolicy == performancePolicy &&
          other.mouseTouchPreset == mouseTouchPreset &&
          other.adbEnabled == adbEnabled &&
          other.rootEnabled == rootEnabled;

  @override
  int get hashCode => Object.hash(
        confirmBeforeLaunch,
        javaMajor,
        memoryMb,
        jvmArgs,
        envVars.length,
        graphicsBackend,
        vulkanStrategy,
        driverChoice,
        upscalingMode,
        frameGenerationMode,
        performancePolicy,
        mouseTouchPreset,
        adbEnabled,
        rootEnabled,
      );

  /// Serialised form written into `settings.json` → `global`.
  ///
  /// Enums are stored by [Enum.name] (stable across label rewrites); the
  /// environment variables become `[{name, value}]`.
  Map<String, Object?> toJson() => <String, Object?>{
        'confirmBeforeLaunch': confirmBeforeLaunch,
        'javaMajor': javaMajor,
        'memoryMb': memoryMb,
        'jvmArgs': jvmArgs,
        'envVars': <Map<String, Object?>>[
          for (final GlobalEnvVar item in envVars)
            <String, Object?>{'name': item.name, 'value': item.value},
        ],
        'graphicsBackend': graphicsBackend.name,
        'vulkanStrategy': vulkanStrategy.name,
        'driverChoice': driverChoice.name,
        'upscalingMode': upscalingMode.name,
        'frameGenerationMode': frameGenerationMode.name,
        'performancePolicy': performancePolicy.name,
        'mouseTouchPreset': mouseTouchPreset.name,
        'adbEnabled': adbEnabled,
        'rootEnabled': rootEnabled,
      };

  /// Reads a persisted `global` section.
  ///
  /// Missing keys and unknown enum names keep the default value instead of
  /// throwing: a hand-edited or older document must never crash the launcher.
  static GlobalSettings fromJson(Map<String, Object?> json) {
    const GlobalSettings defaults = GlobalSettings();
    final Object? rawJava = json['javaMajor'];
    final Object? rawMemory = json['memoryMb'];
    final Object? rawArgs = json['jvmArgs'];
    final Object? rawConfirm = json['confirmBeforeLaunch'];
    final Object? rawAdb = json['adbEnabled'];
    final Object? rawRoot = json['rootEnabled'];
    final List<GlobalEnvVar> envVars = <GlobalEnvVar>[];
    final Object? rawEnv = json['envVars'];
    if (rawEnv is List) {
      for (final Object? entry in rawEnv) {
        if (entry is Map) {
          final Object? name = entry['name'];
          final Object? value = entry['value'];
          if (name is String && value is String && GlobalEnvVar.isValidName(name)) {
            envVars.add(GlobalEnvVar(name, value));
          }
        }
      }
    }
    return GlobalSettings(
      confirmBeforeLaunch: rawConfirm is bool ? rawConfirm : defaults.confirmBeforeLaunch,
      javaMajor: rawJava is int ? rawJava : defaults.javaMajor,
      memoryMb: rawMemory is int ? rawMemory : defaults.memoryMb,
      jvmArgs: rawArgs is String ? rawArgs : defaults.jvmArgs,
      envVars: List<GlobalEnvVar>.unmodifiable(envVars),
      graphicsBackend: _enumByName(GraphicsBackend.values, json['graphicsBackend'], defaults.graphicsBackend),
      vulkanStrategy: _enumByName(VulkanStrategy.values, json['vulkanStrategy'], defaults.vulkanStrategy),
      driverChoice: _enumByName(DriverChoice.values, json['driverChoice'], defaults.driverChoice),
      upscalingMode: _enumByName(ScaleMode.values, json['upscalingMode'], defaults.upscalingMode),
      frameGenerationMode: _enumByName(ScaleMode.values, json['frameGenerationMode'], defaults.frameGenerationMode),
      performancePolicy: _enumByName(PerformancePolicy.values, json['performancePolicy'], defaults.performancePolicy),
      mouseTouchPreset: _enumByName(MouseTouchPreset.values, json['mouseTouchPreset'], defaults.mouseTouchPreset),
      adbEnabled: rawAdb is bool ? rawAdb : defaults.adbEnabled,
      rootEnabled: rawRoot is bool ? rawRoot : defaults.rootEnabled,
    );
  }

  static T _enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final T value in values) {
      if (value.name == raw) {
        return value;
      }
    }
    return fallback;
  }
}