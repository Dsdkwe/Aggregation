import '../models/jvm_arguments.dart';

/// Capability detection interface for GC support (ROUND3 stage 4, module 2).
///
/// Why an interface: Android / Bionic is **not** a desktop Linux userland. A
/// JVM build for Android may be compiled without ZGC / Shenandoah, and even
/// when the flag exists it may need a kernel or allocator feature that is not
/// there. So "Java 21 knows ZGC" must never be reported as "this device can run
/// ZGC".
///
/// Today only [DeclarativeGcCapabilityProbe] exists: it follows the upstream
/// version tables and always reports `deviceVerified == false`. A future probe
/// that really launches `java -XX:+PrintFlagsFinal` (or reads the runtime's
/// flag table) implements this interface and can flip `deviceVerified` to true
/// for the specific runtime directory it verified.
abstract class GcCapabilityProbe {
  const GcCapabilityProbe();
  /// Human readable name, shown in the UI so the user knows what was checked.
  String get probeName;

  /// True only when this probe can actually execute / inspect a real JVM.
  /// Everything shipped so far returns false — no JVM is ever executed.
  bool get canProbeDevice;

  /// Judges one collector for [javaMajor]; `0` means "版本未知".
  JvmGcCapability evaluate(JvmGc gc, {int javaMajor = 0});

  /// Judges every collector in [JvmGc], in declaration order.
  List<JvmGcCapability> evaluateAll({int javaMajor = 0}) => <JvmGcCapability>[
        for (final JvmGc gc in JvmGc.values) evaluate(gc, javaMajor: javaMajor),
      ];
}

/// Version-table-only judgement. No JVM is started, nothing is probed.
///
/// The declared table mirrors the upstream OpenJDK release notes:
///   * Serial / Parallel / G1 — every Java 8+ desktop JVM
///   * Shenandoah — Java 12 (experimental) → 15 (production)
///   * ZGC — Java 15 (experimental) → 21 (production)
///   * Epsilon — Java 11 (production, needs `-XX:+UnlockExperimentalVMOptions`
///     only on 11 with some builds; we do not add the unlock for it)
class DeclarativeGcCapabilityProbe extends GcCapabilityProbe {
  const DeclarativeGcCapabilityProbe();

  @override
  String get probeName => '版本声明规则（未接入本机 JVM 探针）';

  @override
  bool get canProbeDevice => false;

  @override
  JvmGcCapability evaluate(JvmGc gc, {int javaMajor = 0}) {
    if (!gc.isSpecified) {
      return JvmGcCapability(
        gc: gc,
        javaMajor: javaMajor,
        availability: GcAvailability.unknown,
        deviceVerified: false,
        notes: const <String>['未指定 GC：交给 JVM 自己决定，本页不做任何推断'],
      );
    }
    if (javaMajor <= 0) {
      return JvmGcCapability(
        gc: gc,
        javaMajor: 0,
        availability: GcAvailability.unknown,
        deviceVerified: false,
        notes: <String>[
          '缺少 Java 主版本，无法按版本推断 ${gc.label} 是否包含在该 JVM 里',
          '本机未验证：没有可用的 JVM 探针，不会执行 java',
        ],
      );
    }
    if (javaMajor < gc.declaredSinceMajor) {
      return JvmGcCapability(
        gc: gc,
        javaMajor: javaMajor,
        availability: GcAvailability.notDeclared,
        deviceVerified: false,
        notes: <String>[
          '${gc.label} 自 Java ${gc.declaredSinceMajor} 起才出现，Java $javaMajor 的官方版本不含该收集器',
        ],
        blockingReason:
            'Java $javaMajor 不含 ${gc.label}（该 GC 自 Java ${gc.declaredSinceMajor} 起才有）',
      );
    }
    final bool unlock = gc.needsExperimentalUnlock(javaMajor);
    return JvmGcCapability(
      gc: gc,
      javaMajor: javaMajor,
      availability: GcAvailability.declared,
      deviceVerified: false,
      requiresExperimentalUnlock: unlock,
      notes: <String>[
        'Java $javaMajor 的官方文档包含 ${gc.label}',
        unlock
            ? 'Java $javaMajor 上它仍是实验特性，需要先加 -XX:+UnlockExperimentalVMOptions'
            : 'Java $javaMajor 上它是正式特性，不需要实验开关',
        '本机未验证：Android / Bionic 上的这个 JVM 构建是否真的编入了 ${gc.label}，需要真实探针才能确认',
      ],
    );
  }
}
