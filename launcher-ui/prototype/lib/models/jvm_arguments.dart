import 'package:flutter/foundation.dart';

/// Which garbage collector a launch would request (ROUND3 stage 4, module 2).
///
/// `declaredSinceMajor` / `productionSinceMajor` encode **only** what the
/// upstream OpenJDK release notes say for desktop JVMs. They are *not* a claim
/// that the JVM build installed on this Android device was compiled with that
/// collector — see `JvmGcCapability` / `GcCapabilityProbe`, which always report
/// `deviceVerified == false` until a real JVM probe exists.
enum JvmGc {
  unspecified('跟随 JVM 默认', '', 0, 0),
  serial('Serial GC', '-XX:+UseSerialGC', 8, 8),
  parallel('Parallel GC', '-XX:+UseParallelGC', 8, 8),
  g1('G1 GC', '-XX:+UseG1GC', 8, 8),
  zgc('ZGC', '-XX:+UseZGC', 15, 21),
  shenandoah('Shenandoah GC', '-XX:+UseShenandoahGC', 12, 15),
  epsilon('Epsilon GC', '-XX:+UseEpsilonGC', 11, 11);

  const JvmGc(
    this.label,
    this.flag,
    this.declaredSinceMajor,
    this.productionSinceMajor,
  );

  final String label;

  /// The single JVM flag that selects this collector; empty when unspecified.
  final String flag;

  /// First Java major version whose release notes mention this collector.
  final int declaredSinceMajor;

  /// First Java major version where it is no longer experimental.
  final int productionSinceMajor;

  bool get isSpecified => flag.isNotEmpty;

  /// Java 15–20 need `-XX:+UnlockExperimentalVMOptions` before `-XX:+UseZGC`.
  /// Returns false when [javaMajor] is unknown (0) — no guessing.
  bool needsExperimentalUnlock(int javaMajor) {
    if (!isSpecified || javaMajor <= 0) {
      return false;
    }
    return javaMajor >= declaredSinceMajor && javaMajor < productionSinceMajor;
  }
}

/// JVM launch arguments for the global default or one instance.
///
/// The extra arguments are kept as an ordered `List<String>` on purpose: they
/// are handed to a future process launch as argv entries and are **never**
/// concatenated into a shell command line.
@immutable
class JvmArguments {
  const JvmArguments({
    this.maxHeapMb = 0,
    this.initialHeapMb = 0,
    this.gc = JvmGc.unspecified,
    this.extraArgs = const <String>[],
    this.presetId = '',
  });

  /// `-Xmx`, 0 = 不设置（交给 JVM 默认）。
  final int maxHeapMb;

  /// `-Xms`, 0 = 不设置。
  final int initialHeapMb;

  final JvmGc gc;

  /// 额外参数，逐项保存，作为独立 argv 传递。
  final List<String> extraArgs;

  /// 套用了哪个预设（空 = 自定义 / 未套用）。
  final String presetId;

  bool get hasMemory => maxHeapMb > 0 || initialHeapMb > 0;

  JvmArguments copyWith({
    int? maxHeapMb,
    int? initialHeapMb,
    JvmGc? gc,
    List<String>? extraArgs,
    String? presetId,
  }) {
    return JvmArguments(
      maxHeapMb: maxHeapMb ?? this.maxHeapMb,
      initialHeapMb: initialHeapMb ?? this.initialHeapMb,
      gc: gc ?? this.gc,
      extraArgs: extraArgs ?? this.extraArgs,
      presetId: presetId ?? this.presetId,
    );
  }

  JvmArguments withExtraArgs(List<String> next) =>
      copyWith(extraArgs: List<String>.unmodifiable(next));

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is JvmArguments &&
        other.maxHeapMb == maxHeapMb &&
        other.initialHeapMb == initialHeapMb &&
        other.gc == gc &&
        other.presetId == presetId &&
        listEquals<String>(other.extraArgs, extraArgs);
  }

  @override
  int get hashCode => Object.hash(
        maxHeapMb,
        initialHeapMb,
        gc,
        presetId,
        Object.hashAll(extraArgs),
      );

  @override
  String toString() =>
      'JvmArguments(max=$maxHeapMb, initial=$initialHeapMb, gc=${gc.name}, '
      'extra=${extraArgs.length}, preset=$presetId)';
}

/// One of the built-in presets offered in the editor.
@immutable
class JvmPreset {
  const JvmPreset({
    required this.id,
    required this.label,
    required this.description,
    required this.arguments,
  });

  final String id;
  final String label;
  final String description;
  final JvmArguments arguments;

  /// Only presets whose arguments are plain, verifiable flags. GC choices that
  /// carry an unverified-on-Android caveat say so in [description].
  static const List<JvmPreset> all = <JvmPreset>[
    JvmPreset(
      id: 'balanced',
      label: '均衡',
      description: '4 GB 上限 / 1 GB 起始 · G1 GC；常见默认组合。',
      arguments: JvmArguments(
        maxHeapMb: 4096,
        initialHeapMb: 1024,
        gc: JvmGc.g1,
        presetId: 'balanced',
      ),
    ),
    JvmPreset(
      id: 'low-memory',
      label: '低内存',
      description: '2 GB 上限 / 512 MB 起始 · Serial GC；小内存设备与老版本。',
      arguments: JvmArguments(
        maxHeapMb: 2048,
        initialHeapMb: 512,
        gc: JvmGc.serial,
        presetId: 'low-memory',
      ),
    ),
    JvmPreset(
      id: 'performance',
      label: '性能',
      description: '8 GB 上限 / 2 GB 起始 · G1 GC；需要设备有足够物理内存。',
      arguments: JvmArguments(
        maxHeapMb: 8192,
        initialHeapMb: 2048,
        gc: JvmGc.g1,
        presetId: 'performance',
      ),
    ),
    JvmPreset(
      id: 'zgc',
      label: 'ZGC（未验证）',
      description:
          '8 GB / 2 GB · ZGC：需要 Java 21+，且 Android / Bionic 上的 JVM 是否编入 ZGC 尚未验证。',
      arguments: JvmArguments(
        maxHeapMb: 8192,
        initialHeapMb: 2048,
        gc: JvmGc.zgc,
        presetId: 'zgc',
      ),
    ),
  ];

  static JvmPreset? byId(String id) {
    for (final JvmPreset preset in all) {
      if (preset.id == id) {
        return preset;
      }
    }
    return null;
  }
}

/// One validation finding. `code` is stable for tests, `message` is user text.
@immutable
class JvmValidationIssue {
  const JvmValidationIssue(this.code, this.message, {this.blocking = false});

  final String code;
  final String message;
  final bool blocking;

  @override
  String toString() => 'JvmValidationIssue($code$blockingLabel)';

  String get blockingLabel => blocking ? ', blocking' : '';
}

/// Validation outcome for one [JvmArguments] value.
@immutable
class JvmValidationResult {
  const JvmValidationResult(this.issues);

  const JvmValidationResult.empty() : issues = const <JvmValidationIssue>[];

  final List<JvmValidationIssue> issues;

  bool get hasIssues => issues.isNotEmpty;

  List<JvmValidationIssue> get blockers =>
      issues.where((JvmValidationIssue i) => i.blocking).toList(growable: false);

  bool get blocked => blockers.isNotEmpty;

  bool hasCode(String code) =>
      issues.any((JvmValidationIssue i) => i.code == code);

  String get summary {
    if (issues.isEmpty) {
      return '参数合法';
    }
    if (blocked) {
      return '存在 ${blockers.length} 项阻断问题';
    }
    return '有 ${issues.length} 项提示，无阻断问题';
  }
}

/// How far we can go when judging a collector on a given Java major version.
enum GcAvailability {
  declared('版本声明包含'),
  notDeclared('版本不包含'),
  unknown('无法判定');

  const GcAvailability(this.label);

  final String label;
}

/// Capability report for one collector.
///
/// [deviceVerified] is **always false** today: there is no JVM probe, so no
/// code may claim "ZGC works on this device". [notes] carries the reasoning.
@immutable
class JvmGcCapability {
  const JvmGcCapability({
    required this.gc,
    required this.javaMajor,
    required this.availability,
    required this.deviceVerified,
    required this.notes,
    this.blockingReason,
    this.requiresExperimentalUnlock = false,
  });

  final JvmGc gc;
  final int javaMajor;
  final GcAvailability availability;

  /// 恒为 false，直到接入真实 JVM 探针。
  final bool deviceVerified;

  final List<String> notes;

  /// Non-null only when the collector cannot work on that Java version at all.
  final String? blockingReason;

  final bool requiresExperimentalUnlock;

  /// Short one-line status shown in the UI.
  String get statusLabel {
    if (!gc.isSpecified) {
      return GcAvailability.unknown.label;
    }
    switch (availability) {
      case GcAvailability.notDeclared:
        return 'Java $javaMajor 不包含 ${gc.label}';
      case GcAvailability.unknown:
        return '无法判定 · 缺少 Java 主版本';
      case GcAvailability.declared:
        return deviceVerified
            ? 'Java $javaMajor 声明包含 · 本机已验证'
            : 'Java $javaMajor 声明包含 · 本机未验证';
    }
  }

  @override
  String toString() =>
      'JvmGcCapability(${gc.name}, java=$javaMajor, ${availability.name}, '
      'deviceVerified=$deviceVerified)';
}
