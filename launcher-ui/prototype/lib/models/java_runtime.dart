import 'package:flutter/foundation.dart';

/// CPU architecture of a Java runtime.
///
/// The value is **derived from the ELF header of `libjvm.so`** (`e_machine` +
/// `EI_CLASS`) by `lib/services/elf_inspector.dart` — never from a directory
/// name, a folder label or a `release` file claim alone. That is why an
/// `unknown` member exists: when the header cannot be read the runtime is
/// reported as unknown instead of being guessed.
enum JavaArch {
  arm64('arm64-v8a', 'aarch64', 0xB7, 2),
  arm32('armeabi-v7a', 'arm', 0x28, 1),
  x86_64('x86_64', 'amd64', 0x3E, 2),
  x86('x86', 'i386', 0x03, 1),
  unknown('未知架构', '', 0, 0);

  const JavaArch(this.label, this.releaseArch, this.elfMachine, this.elfClass);
  /// Short display label (`arm64-v8a`).
  final String label;
  /// The `OS_ARCH` value OpenJDK writes into its `release` file.
  final String releaseArch;
  /// Expected ELF `e_machine`.
  final int elfMachine;
  /// Expected ELF `EI_CLASS` (1 = 32-bit, 2 = 64-bit); 0 = don't care.
  final int elfClass;

  /// Maps an ELF `e_machine` to a [JavaArch]; unknown values stay [unknown].
  static JavaArch fromElfMachine(int machine) {
    for (final JavaArch arch in JavaArch.values) {
      if (arch != JavaArch.unknown && arch.elfMachine == machine) {
        return arch;
      }
    }
    return JavaArch.unknown;
  }

  /// Maps an ELF `e_machine` + `EI_CLASS` pair, requiring the class to match
  /// (an `e_machine == 0xB7` header claiming 32-bit is inconsistent → unknown).
  static JavaArch fromElf(int machine, int elfClass) {
    final JavaArch arch = fromElfMachine(machine);
    if (arch == JavaArch.unknown) {
      return JavaArch.unknown;
    }
    if (arch.elfClass != 0 && arch.elfClass != elfClass) {
      return JavaArch.unknown;
    }
    return arch;
  }
}

/// Runtime health states required by ROUND3 stage 4:
/// 缺失 / 不可用 / 架构不匹配.
enum JavaRuntimeStatus {
  ready('可用', '检测通过'),
  missing('缺失', '目录里没有 release / libjvm.so / bin/java'),
  unavailable('不可用', '存在但无法确认版本或架构'),
  archMismatch('架构不匹配', '运行时的架构与本机不一致');

  const JavaRuntimeStatus(this.label, this.detail);
  final String label;
  final String detail;

  bool get usable => this == JavaRuntimeStatus.ready;
}

/// How the runtime entered the launcher's list.
enum JavaRuntimeSource {
  scanned('目录扫描'),
  imported('手动导入');

  const JavaRuntimeSource(this.label);
  final String label;
}

/// One Java runtime found on this device (ROUND3 stage 4, module 1).
///
/// Everything here is a **measured** fact: [javaVersion] and [vendor] come
/// from the runtime's own `release` file, [arch] and [jvmSha256] from the
/// `libjvm.so` on disk, [status] from the checks in
/// `lib/services/java_runtime_scanner.dart`. Nothing is fetched from the
/// network and no field is filled with a default guess.
@immutable
class JavaRuntime {
  const JavaRuntime({
    required this.id,
    required this.homePath,
    required this.status,
    this.javaVersion = '',
    this.major = 0,
    this.arch = JavaArch.unknown,
    this.jvmLibraryPath,
    this.jvmSha256,
    this.vendor = '',
    this.statusDetail = '',
    this.source = JavaRuntimeSource.scanned,
    this.javaBinaryPath,
  });

  /// Deterministic id derived from [homePath] (see `JavaRuntimeScanner`).
  final String id;

  /// Runtime home directory (the folder that holds `release` / `bin` / `lib`).
  final String homePath;

  /// Health of this runtime, decided by the scanner's real file checks.
  final JavaRuntimeStatus status;

  /// Raw `JAVA_VERSION` (e.g. `17.0.10`, `1.8.0_392`); empty when unreadable.
  final String javaVersion;

  /// Parsed major version (`8`, `17`, `21`); `0` when unknown.
  final int major;

  /// Architecture measured from the `libjvm.so` ELF header.
  final JavaArch arch;

  /// Absolute path of the `libjvm.so` that was inspected.
  final String? jvmLibraryPath;

  /// SHA-256 of that `libjvm.so`; `null` when the file could not be read.
  final String? jvmSha256;

  /// `IMPLEMENTOR` from the `release` file.
  final String vendor;

  /// Human readable explanation for [status] (never empty in practice).
  final String statusDetail;

  final JavaRuntimeSource source;

  /// Path of `bin/java` when it exists.
  final String? javaBinaryPath;

  bool get usable => status.usable;

  String get versionLabel => javaVersion.isEmpty ? '未知版本' : javaVersion;

  String get majorLabel => major <= 0 ? '未知主版本' : 'Java $major';

  /// `Java 17 · arm64-v8a`
  String get summary => '$majorLabel · ${arch.label}';

  /// First 12 hex chars of the digest, for compact display.
  String get shortSha {
    final String? sha = jvmSha256;
    if (sha == null || sha.isEmpty) {
      return '—';
    }
    return sha.length <= 12 ? sha : sha.substring(0, 12);
  }

  JavaRuntime copyWith({
    String? javaVersion,
    int? major,
    JavaArch? arch,
    String? jvmLibraryPath,
    String? jvmSha256,
    String? vendor,
    JavaRuntimeStatus? status,
    String? statusDetail,
    JavaRuntimeSource? source,
    String? javaBinaryPath,
  }) {
    return JavaRuntime(
      id: id,
      homePath: homePath,
      javaVersion: javaVersion ?? this.javaVersion,
      major: major ?? this.major,
      arch: arch ?? this.arch,
      jvmLibraryPath: jvmLibraryPath ?? this.jvmLibraryPath,
      jvmSha256: jvmSha256 ?? this.jvmSha256,
      vendor: vendor ?? this.vendor,
      status: status ?? this.status,
      statusDetail: statusDetail ?? this.statusDetail,
      source: source ?? this.source,
      javaBinaryPath: javaBinaryPath ?? this.javaBinaryPath,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JavaRuntime &&
          other.id == id &&
          other.homePath == homePath &&
          other.javaVersion == javaVersion &&
          other.major == major &&
          other.arch == arch &&
          other.jvmLibraryPath == jvmLibraryPath &&
          other.jvmSha256 == jvmSha256 &&
          other.vendor == vendor &&
          other.status == status &&
          other.statusDetail == statusDetail &&
          other.source == source &&
          other.javaBinaryPath == javaBinaryPath;

  @override
  int get hashCode => Object.hash(
        id,
        homePath,
        javaVersion,
        major,
        arch,
        jvmLibraryPath,
        jvmSha256,
        vendor,
        status,
        statusDetail,
        source,
        javaBinaryPath,
      );

  @override
  String toString() => 'JavaRuntime($id, $summary, ${status.name})';
}