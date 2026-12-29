import 'package:flutter/foundation.dart';

import '../models/java_runtime.dart';
import '../models/minecraft_instance.dart';

/// Result verdict of a Java × Minecraft × loader compatibility check.
enum CompatibilityVerdict {
  compatible('兼容'),
  incompatible('不兼容'),
  unknown('无法判定');

  const CompatibilityVerdict(this.label);
  final String label;
}

/// One reason behind a [JavaCompatibilityResult].
@immutable
class CompatibilityIssue {
  const CompatibilityIssue(this.code, this.message, {this.blocking = false});

  /// Stable machine code, e.g. `java.tooLow` / `arch.mismatch`.
  final String code;

  /// Human readable explanation shown verbatim in the UI.
  final String message;

  /// True when this issue alone makes the pair unusable.
  final bool blocking;
}

/// Outcome of one compatibility check.
///
/// This is a **rule engine over metadata** — it reads what the runtime's
/// `release` file and `libjvm.so` say, plus the user's Minecraft / loader
/// choice. It does not launch anything, so [CompatibilityVerdict.compatible]
/// means "the rules allow it and nothing contradicts it", never "it was
/// verified on this device".
@immutable
class JavaCompatibilityResult {
  const JavaCompatibilityResult({
    required this.verdict,
    required this.issues,
    this.requiredMajor,
  });

  final CompatibilityVerdict verdict;
  final List<CompatibilityIssue> issues;

  /// Java major this Minecraft version needs; `null` when unparseable.
  final int? requiredMajor;

  List<CompatibilityIssue> get blockers =>
      issues.where((CompatibilityIssue i) => i.blocking).toList(growable: false);

  String get label => verdict.label;
}

/// Java × Minecraft × Mod loader compatibility rules (ROUND3 stage 4).
///
/// Sources: `docs/jvm/JVM_RUNTIME_MANAGER_DESIGN.md` (JRE 8/17/21 对应关系,
/// 老 Forge 需要 Java 8) and the usual vanilla tiers. Every rule is a pure
/// function so it can be unit-tested without a device.
class JavaCompatibilityChecker {
  const JavaCompatibilityChecker();

  /// Java major required by a Minecraft version.
  ///
  /// `1.21+` → 21, `1.20.5+` → 21, `1.17 – 1.20.4` → 17, `≤ 1.16.5` → 8.
  /// Returns `null` when the string is not a `1.x[.y]` version.
  static int? requiredMajorFor(String minecraftVersion) {
    final _McVersion? version = _parseMc(minecraftVersion);
    if (version == null) {
      return null;
    }
    if (version.minor >= 21) {
      return 21;
    }
    if (version.minor == 20) {
      return version.patch >= 5 ? 21 : 17;
    }
    if (version.minor >= 17) {
      return 17;
    }
    return 8;
  }

  /// Loader-aware Java requirement. Legacy Forge (Minecraft 1.16.5 and older)
  /// only runs on Java 8; NeoForge needs 17 or newer.
  static int? requiredMajorForLoader(
    String minecraftVersion,
    LoaderKind loader,
  ) {
    final int? base = requiredMajorFor(minecraftVersion);
    if (base == null) {
      return null;
    }
    final _McVersion? version = _parseMc(minecraftVersion);
    if (loader == LoaderKind.forge && version != null && version.minor <= 16) {
      return 8;
    }
    if (loader == LoaderKind.neoForge) {
      return base < 17 ? 17 : base;
    }
    return base;
  }

  /// Runs the rule set.
  ///
  /// [javaMajor] `0` means "no runtime chosen yet" → [CompatibilityVerdict
  /// .unknown]. [runtimeArch] / [hostArch] are only compared when both are
  /// known; an unknown architecture is reported as an issue instead of being
  /// silently treated as compatible.
  static JavaCompatibilityResult check({
    required String minecraftVersion,
    required LoaderKind loader,
    String loaderVersion = '',
    required int javaMajor,
    JavaArch runtimeArch = JavaArch.unknown,
    JavaArch hostArch = JavaArch.unknown,
  }) {
    final List<CompatibilityIssue> issues = <CompatibilityIssue>[];
    final _McVersion? version = _parseMc(minecraftVersion);
    final int? required = requiredMajorForLoader(minecraftVersion, loader);
    if (version == null || required == null) {
      issues.add(const CompatibilityIssue(
        'mc.unknown',
        '无法解析 Minecraft 版本（需要形如 1.21.4 的版本号），不做兼容性判定',
      ));
      return JavaCompatibilityResult(
        verdict: CompatibilityVerdict.unknown,
        issues: List<CompatibilityIssue>.unmodifiable(issues),
      );
    }

    if (loader == LoaderKind.forge && version.minor <= 16) {
      issues.add(CompatibilityIssue(
        'forge.legacy',
        'Minecraft ${version.raw} 的 Forge 只支持 Java 8',
      ));
    }

    if (javaMajor <= 0) {
      issues.add(const CompatibilityIssue(
        'java.unset',
        '未选择 Java 运行时，无法判定兼容性',
      ));
      return JavaCompatibilityResult(
        verdict: CompatibilityVerdict.unknown,
        issues: List<CompatibilityIssue>.unmodifiable(issues),
        requiredMajor: required,
      );
    }

    if (javaMajor < required) {
      issues.add(CompatibilityIssue(
        'java.tooLow',
        'Java $javaMajor 低于该组合所需的 Java $required',
        blocking: true,
      ));
    } else if (javaMajor > required) {
      final bool legacy = required == 8;
      issues.add(CompatibilityIssue(
        'java.tooHigh',
        legacy && loader != LoaderKind.vanilla
            ? '老版本 ${loader.label} 在 Java $javaMajor 上没有可用记录，通常无法启动'
            : 'Java $javaMajor 高于该组合所需的 Java $required（未在本机验证）',
        blocking: legacy && loader != LoaderKind.vanilla,
      ));
    }

    if (loader == LoaderKind.neoForge && javaMajor < 17) {
      issues.add(const CompatibilityIssue(
        'neoforge.java',
        'NeoForge 需要 Java 17 或更高',
        blocking: true,
      ));
    }

    if (runtimeArch == JavaArch.unknown) {
      issues.add(const CompatibilityIssue(
        'arch.unknown',
        '没有绑定可检测架构的运行时，架构未校验',
      ));
    } else if (hostArch != JavaArch.unknown && runtimeArch != hostArch) {
      issues.add(CompatibilityIssue(
        'arch.mismatch',
        '运行时架构 ${runtimeArch.label} 与本机 ${hostArch.label} 不一致',
        blocking: true,
      ));
    }

    final bool blocked =
        issues.any((CompatibilityIssue issue) => issue.blocking);
    return JavaCompatibilityResult(
      verdict: blocked
          ? CompatibilityVerdict.incompatible
          : CompatibilityVerdict.compatible,
      issues: List<CompatibilityIssue>.unmodifiable(issues),
      requiredMajor: required,
    );
  }

  static _McVersion? _parseMc(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) {
      return null;
    }
    final List<String> parts = value.split('.');
    if (parts.length < 2) {
      return null;
    }
    final int? major = int.tryParse(parts[0]);
    final int? minor = int.tryParse(parts[1]);
    if (major == null || minor == null || major != 1) {
      return null;
    }
    final int patch = parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
    return _McVersion(major: major, minor: minor, patch: patch, raw: value);
  }
}

@immutable
class _McVersion {
  const _McVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.raw,
  });

  final int major;
  final int minor;
  final int patch;
  final String raw;
}