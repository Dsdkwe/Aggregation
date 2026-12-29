import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/java_runtime.dart';
import 'elf_inspector.dart';
import 'sha256.dart';

/// Real, local-only Java runtime scanning (ROUND3 stage 4, module 1).
///
/// What it does: walks the directories it is given (one level deep), reads the
/// OpenJDK `release` file, locates `libjvm.so`, parses its ELF header for the
/// architecture and computes its SHA-256. What it never does: download a
/// runtime, execute `java -version`, guess a version from a path name, or claim
/// a runtime works. A directory that lacks the files is reported as
/// [JavaRuntimeStatus.missing] instead of being silently dropped.
class JavaRuntimeScanner {
  const JavaRuntimeScanner();

  /// Directories the launcher owns and will scan on request. Nothing outside
  /// this list is touched unless the user explicitly imports a path. These are
  /// launcher-owned conventions, not Android sandbox facts — a missing folder
  /// is reported in the scan notes rather than treated as an error.
  static const List<String> defaultScanRoots = <String>[
    '/sdcard/Aggregation/java',
    '/data/local/tmp/java',
  ];

  /// Relative locations `libjvm.so` lives in, across HotSpot layouts.
  static const List<String> jvmLibraryCandidates = <String>[
    'lib/server/libjvm.so',
    'lib/libjvm.so',
    'lib/arm64/server/libjvm.so',
    'lib/aarch64/server/libjvm.so',
    'lib/amd64/server/libjvm.so',
    'jre/lib/server/libjvm.so',
    'jre/lib/aarch64/server/libjvm.so',
    'jre/lib/arm/server/libjvm.so',
    'jre/lib/amd64/server/libjvm.so',
    'jre/lib/i386/server/libjvm.so',
    'bin/server/libjvm.so',
  ];

  /// Scans [roots] (each root plus its direct children). Missing roots are
  /// reported through [JavaScanReport.notes]; unreadable folders never throw.
  JavaScanReport scanRoots(List<String> roots) {
    final List<JavaRuntime> found = <JavaRuntime>[];
    final List<String> notes = <String>[];
    final Set<String> seen = <String>{};
    for (final String root in roots) {
      final Directory dir = Directory(root);
      if (!dir.existsSync()) {
        notes.add('扫描根目录不存在：$root');
        continue;
      }
      final List<Directory> candidates = <Directory>[
        dir,
        ..._childDirectories(dir),
      ];
      for (final Directory candidate in candidates) {
        if (!seen.add(candidate.path)) {
          continue;
        }
        if (!_looksLikeRuntimeDirectory(candidate)) {
          continue;
        }
        found.add(inspectDirectory(candidate.path));
      }
    }
    if (found.isEmpty && notes.isEmpty) {
      notes.add('没有在这些目录里找到 Java 运行时目录（需要 release / libjvm.so）');
    }
    return JavaScanReport(
      runtimes: List<JavaRuntime>.unmodifiable(found),
      notes: List<String>.unmodifiable(notes),
      roots: List<String>.unmodifiable(roots),
    );
  }

  /// Inspects a single directory as a Java runtime home.
  ///
  /// Never throws: a path that does not exist yields a `missing` result with a
  /// detail string, so the UI can show 缺失 rather than crashing.
  JavaRuntime inspectDirectory(
    String path, {
    JavaRuntimeSource source = JavaRuntimeSource.scanned,
  }) {
    final String home = _normalize(path);
    final String id = _idFor(home);
    final Directory dir = Directory(home);
    if (!dir.existsSync()) {
      return JavaRuntime(
        id: id,
        homePath: home,
        status: JavaRuntimeStatus.missing,
        statusDetail: '目录不存在：$home',
        source: source,
      );
    }

    final Map<String, String> release = _readRelease(dir.path);
    final String javaVersion = release['JAVA_VERSION'] ?? '';
    final String vendor = release['IMPLEMENTOR'] ?? '';
    final int major = parseJavaMajor(javaVersion);

    final String? libjvm = _findJvmLibrary(dir.path);
    final String? javaBinary = _existingFile('${dir.path}/bin/java');

    if (libjvm == null) {
      return JavaRuntime(
        id: id,
        homePath: home,
        javaVersion: javaVersion,
        major: major,
        vendor: vendor,
        javaBinaryPath: javaBinary,
        status: JavaRuntimeStatus.missing,
        statusDetail: '缺少 libjvm.so：这不是一个可用的 Java 运行时目录',
        source: source,
      );
    }

    final ElfHeader? header = ElfHeader.readFromFile(libjvm);
    final String? sha = Sha256.hexOfFile(libjvm);
    if (header == null) {
      return JavaRuntime(
        id: id,
        homePath: home,
        javaVersion: javaVersion,
        major: major,
        vendor: vendor,
        jvmLibraryPath: libjvm,
        jvmSha256: sha,
        javaBinaryPath: javaBinary,
        status: JavaRuntimeStatus.unavailable,
        statusDetail: 'libjvm.so 不是可识别的 ELF 文件（$libjvm）',
        source: source,
      );
    }
    final JavaArch arch = JavaArch.fromElf(header.machine, header.elfClass);
    if (arch == JavaArch.unknown) {
      return JavaRuntime(
        id: id,
        homePath: home,
        javaVersion: javaVersion,
        major: major,
        arch: JavaArch.unknown,
        vendor: vendor,
        jvmLibraryPath: libjvm,
        jvmSha256: sha,
        javaBinaryPath: javaBinary,
        status: JavaRuntimeStatus.unavailable,
        statusDetail:
            '无法识别 libjvm.so 的架构（e_machine=${header.machineLabel}，'
            'EI_CLASS=${header.elfClass}）',
        source: source,
      );
    }
    if (javaVersion.isEmpty || major <= 0) {
      return JavaRuntime(
        id: id,
        homePath: home,
        javaVersion: javaVersion,
        major: major,
        arch: arch,
        vendor: vendor,
        jvmLibraryPath: libjvm,
        jvmSha256: sha,
        javaBinaryPath: javaBinary,
        status: JavaRuntimeStatus.unavailable,
        statusDetail: '缺少 release 文件或 JAVA_VERSION 无法解析，无法确认 Java 版本',
        source: source,
      );
    }
    if (javaBinary == null) {
      return JavaRuntime(
        id: id,
        homePath: home,
        javaVersion: javaVersion,
        major: major,
        arch: arch,
        vendor: vendor,
        jvmLibraryPath: libjvm,
        jvmSha256: sha,
        javaBinaryPath: null,
        status: JavaRuntimeStatus.unavailable,
        statusDetail: '缺少 bin/java 可执行文件',
        source: source,
      );
    }
    return JavaRuntime(
      id: id,
      homePath: home,
      javaVersion: javaVersion,
      major: major,
      arch: arch,
      vendor: vendor,
      jvmLibraryPath: libjvm,
      jvmSha256: sha,
      javaBinaryPath: javaBinary,
      status: JavaRuntimeStatus.ready,
      statusDetail: 'release + libjvm.so（${arch.label}，${header.machineLabel}）均已确认',
      source: source,
    );
  }

  /// True when the runtime's architecture can run on [host]. A runtime whose
  /// arch is unknown can never be called compatible.
  static bool directoryExists(String path) {
    if (path.trim().isEmpty) {
      return false;
    }
    try {
      return FileSystemEntity.isDirectorySync(path.trim());
    } on FileSystemException {
      return false;
    }
  }

  static JavaRuntimeStatus archStatusFor(JavaArch runtimeArch, JavaArch host) {
    if (runtimeArch == JavaArch.unknown || host == JavaArch.unknown) {
      return JavaRuntimeStatus.unavailable;
    }
    if (runtimeArch != host) {
      return JavaRuntimeStatus.archMismatch;
    }
    return JavaRuntimeStatus.ready;
  }

  /// Parses the major version from an OpenJDK `JAVA_VERSION` string.
  ///
  /// `1.8.0_392` → 8, `17.0.10` → 17, `21` → 21, `25-ea` → 25, anything else → 0.
  static int parseJavaMajor(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) {
      return 0;
    }
    final String head = value.split(RegExp(r'[^0-9.]')).first;
    if (head.isEmpty) {
      return 0;
    }
    final List<String> parts = head.split('.');
    final int first = int.tryParse(parts.first) ?? 0;
    if (first == 1 && parts.length > 1) {
      return int.tryParse(parts[1]) ?? 0;
    }
    return first;
  }

  // ── internals ───────────────────────────────────────────────────────────

  static String _normalize(String path) {
    String value = path.trim();
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String _idFor(String home) =>
      'java-${Sha256.hexOfString(home).substring(0, 12)}';

  static List<Directory> _childDirectories(Directory dir) {
    try {
      return dir
          .listSync(followLinks: false)
          .whereType<Directory>()
          .toList(growable: false);
    } on FileSystemException {
      return const <Directory>[];
    }
  }

  static bool _looksLikeRuntimeDirectory(Directory dir) {
    if (File('${dir.path}/release').existsSync()) {
      return true;
    }
    for (final String relative in jvmLibraryCandidates) {
      if (File('${dir.path}/$relative').existsSync()) {
        return true;
      }
    }
    return false;
  }

  static String? _existingFile(String path) =>
      File(path).existsSync() ? path : null;

  static String? _findJvmLibrary(String home) {
    for (final String relative in jvmLibraryCandidates) {
      final String candidate = '$home/$relative';
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }

  /// Reads a `key=value` (optionally `key="value"`) release file.
  static Map<String, String> _readRelease(String home) {
    final File file = File('$home/release');
    if (!file.existsSync()) {
      return const <String, String>{};
    }
    try {
      final Map<String, String> values = <String, String>{};
      for (final String line in file.readAsLinesSync()) {
        final String trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) {
          continue;
        }
        final int eq = trimmed.indexOf('=');
        if (eq <= 0) {
          continue;
        }
        final String key = trimmed.substring(0, eq).trim();
        String value = trimmed.substring(eq + 1).trim();
        if (value.length >= 2 &&
            value.startsWith('"') &&
            value.endsWith('"')) {
          value = value.substring(1, value.length - 1);
        }
        values[key] = value;
      }
      return values;
    } on FileSystemException {
      return const <String, String>{};
    } on FormatException {
      return const <String, String>{};
    }
  }
}

/// Result of one scan pass: the inspected runtimes plus honest notes about
/// roots that were missing (never an invented "scan failed" banner).
@immutable
class JavaScanReport {
  const JavaScanReport({
    required this.runtimes,
    required this.notes,
    required this.roots,
  });

  final List<JavaRuntime> runtimes;
  final List<String> notes;
  final List<String> roots;
}

/// Host CPU architecture, read from Dart's own ABI (no guessing from
/// `/proc/cpuinfo` and no network call). Returns [JavaArch.unknown] on anything
/// this mapping does not cover — the caller then refuses to judge compatibility.
JavaArch detectHostArch() {
  final Abi abi = Abi.current();
  if (abi == Abi.androidArm64 || abi == Abi.linuxArm64) {
    return JavaArch.arm64;
  }
  if (abi == Abi.androidArm || abi == Abi.linuxArm) {
    return JavaArch.arm32;
  }
  if (abi == Abi.androidX64 || abi == Abi.linuxX64) {
    return JavaArch.x86_64;
  }
  if (abi == Abi.androidIA32 || abi == Abi.linuxIA32) {
    return JavaArch.x86;
  }
  return JavaArch.unknown;
}