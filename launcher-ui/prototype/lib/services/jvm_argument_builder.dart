import '../models/jvm_arguments.dart';
import 'jvm_gc_capability.dart';

/// Splits a pasted line into argv entries (ROUND3 stage 4, module 2).
///
/// This is a *tokenizer only*: the result is a `List<String>` handed to a
/// future `Process.start(executable, args)`; nothing here ever builds a shell
/// command line, so `;`, `|`, `$(...)` and friends stay literal argv text and
/// are never interpreted.
class JvmArgumentTokenizer {
  const JvmArgumentTokenizer._();

  /// Whitespace separates tokens; `'...'` keeps everything literal; `"..."` and
  /// unquoted text honour `\` escapes. Unterminated quotes simply run to the
  /// end of the input (no exception, so a half-typed line stays editable).
  static List<String> tokenize(String raw) {
    final List<String> tokens = <String>[];
    final StringBuffer current = StringBuffer();
    bool inSingle = false;
    bool inDouble = false;
    bool hasToken = false;

    void flush() {
      if (hasToken) {
        tokens.add(current.toString());
        current.clear();
        hasToken = false;
      }
    }

    for (int i = 0; i < raw.length; i++) {
      final String ch = raw[i];
      if (inSingle) {
        hasToken = true;
        if (ch == "'") {
          inSingle = false;
        } else {
          current.write(ch);
        }
        continue;
      }
      if (inDouble) {
        hasToken = true;
        if (ch == '"') {
          inDouble = false;
        } else if (ch == r'\' && i + 1 < raw.length) {
          i++;
          current.write(raw[i]);
        } else {
          current.write(ch);
        }
        continue;
      }
      if (ch == "'") {
        inSingle = true;
        hasToken = true;
        continue;
      }
      if (ch == '"') {
        inDouble = true;
        hasToken = true;
        continue;
      }
      if (ch == r'\' && i + 1 < raw.length) {
        i++;
        current.write(raw[i]);
        hasToken = true;
        continue;
      }
      if (ch.trim().isEmpty) {
        flush();
        continue;
      }
      current.write(ch);
      hasToken = true;
    }
    flush();
    return tokens;
  }
}

/// Turns [JvmArguments] into the argv list a launcher would pass to the JVM.
class JvmArgumentBuilder {
  const JvmArgumentBuilder._();

  static const GcCapabilityProbe defaultProbe = DeclarativeGcCapabilityProbe();

  /// Order: `-Xms` → `-Xmx` → (experimental unlock) → GC flag → extra args.
  ///
  /// `-XX:+UnlockExperimentalVMOptions` is only emitted when the probe says
  /// the collector is still experimental on [javaMajor]; with an unknown
  /// version nothing is injected (no guessing).
  static List<String> build(
    JvmArguments arguments, {
    int javaMajor = 0,
    GcCapabilityProbe probe = defaultProbe,
  }) {
    final List<String> argv = <String>[];
    if (arguments.initialHeapMb > 0) {
      argv.add('-Xms${arguments.initialHeapMb}m');
    }
    if (arguments.maxHeapMb > 0) {
      argv.add('-Xmx${arguments.maxHeapMb}m');
    }
    if (arguments.gc.isSpecified) {
      final JvmGcCapability capability =
          probe.evaluate(arguments.gc, javaMajor: javaMajor);
      if (capability.requiresExperimentalUnlock) {
        argv.add('-XX:+UnlockExperimentalVMOptions');
      }
      argv.add(arguments.gc.flag);
    }
    argv.addAll(arguments.extraArgs);
    return argv;
  }

  /// A single-line preview for the UI. Display only — never exec.
  static String preview(
    JvmArguments arguments, {
    int javaMajor = 0,
    GcCapabilityProbe probe = defaultProbe,
  }) {
    final List<String> argv = build(arguments, javaMajor: javaMajor, probe: probe);
    return argv.isEmpty ? '（无参数）' : argv.join(' ');
  }
}

/// Pure validation rules for [JvmArguments].
class JvmArgumentValidator {
  const JvmArgumentValidator._();

  static const GcCapabilityProbe defaultProbe = DeclarativeGcCapabilityProbe();

  static final RegExp _gcFlagPattern = RegExp(r'^-XX:\+Use[A-Za-z0-9]+GC$');

  /// `deviceRamMb` = 设备物理内存（0 = 未知，不做内存上限推断）。
  static JvmValidationResult validate(
    JvmArguments arguments, {
    int javaMajor = 0,
    int deviceRamMb = 0,
    GcCapabilityProbe probe = defaultProbe,
  }) {
    final List<JvmValidationIssue> issues = <JvmValidationIssue>[];

    // ── 内存 ───────────────────────────────────────────────────────────
    if (arguments.maxHeapMb < 0) {
      issues.add(const JvmValidationIssue(
        'memory.max.negative',
        '最大内存不能为负数',
        blocking: true,
      ));
    }
    if (arguments.initialHeapMb < 0) {
      issues.add(const JvmValidationIssue(
        'memory.initial.negative',
        '初始内存不能为负数',
        blocking: true,
      ));
    }
    if (arguments.maxHeapMb > 0 && arguments.maxHeapMb < 256) {
      issues.add(JvmValidationIssue(
        'memory.max.tiny',
        '最大内存只有 ${arguments.maxHeapMb} MB，正式版 Minecraft 通常需要至少 512 MB',
      ));
    }
    if (arguments.initialHeapMb > 0 && arguments.maxHeapMb == 0) {
      issues.add(const JvmValidationIssue(
        'memory.initialWithoutMax',
        '设置了初始内存但没有设置最大内存：JVM 会自己挑一个上限（通常与本机内存挂钩），建议同时设置',
      ));
    }
    if (arguments.maxHeapMb > 0 &&
        arguments.initialHeapMb > 0 &&
        arguments.initialHeapMb > arguments.maxHeapMb) {
      issues.add(JvmValidationIssue(
        'memory.initialOverMax',
        '初始内存 ${arguments.initialHeapMb} MB 大于最大内存 ${arguments.maxHeapMb} MB：JVM 会直接拒绝启动',
        blocking: true,
      ));
    }
    if (arguments.maxHeapMb > 0 && deviceRamMb > 0) {
      if (arguments.maxHeapMb > deviceRamMb) {
        issues.add(JvmValidationIssue(
          'memory.max.overRam',
          '最大内存 ${arguments.maxHeapMb} MB 超过本机物理内存 ${deviceRamMb} MB',
          blocking: true,
        ));
      } else if (arguments.maxHeapMb * 10 > deviceRamMb * 8) {
        issues.add(JvmValidationIssue(
          'memory.max.nearRam',
          '最大内存已超过本机物理内存的 80%（${deviceRamMb} MB），系统与显卡侧内存可能不足',
        ));
      }
    }

    // ── 额外参数 ──────────────────────────────────────────────────────
    final Set<String> seen = <String>{};
    bool extraHasHeap = false;
    bool extraHasGcFlag = false;
    String extraGcFlag = '';
    for (final String raw in arguments.extraArgs) {
      final String arg = raw.trim();
      if (arg.isEmpty) {
        issues.add(const JvmValidationIssue(
          'arg.blank',
          '存在空白参数项：它会被当作一个空 argv 传给 JVM',
          blocking: true,
        ));
        continue;
      }
      if (arg.contains('\n') || arg.contains('\r') || arg.contains('\u0000')) {
        issues.add(JvmValidationIssue(
          'arg.controlChar',
          '参数含换行或 NUL 字符：${_show(raw)}',
          blocking: true,
        ));
      }
      if (arg.contains(' ') || arg.contains('\t')) {
        issues.add(JvmValidationIssue(
          'arg.whitespace',
          '参数项内部含空白：${_show(raw)} —— 它会被当作单个 argv 项，通常不是你想要的',
        ));
      }
      if (!arg.startsWith('-')) {
        issues.add(JvmValidationIssue(
          'arg.notFlag',
          '「${_show(raw)}」不是以 - 开头：可能是某个选项的值，请确认',
        ));
      }
      if (arg.startsWith('-Xmx') || arg.startsWith('-Xms')) {
        extraHasHeap = true;
      }
      if (_gcFlagPattern.hasMatch(arg)) {
        extraHasGcFlag = true;
        extraGcFlag = arg;
      }
      if (!seen.add(arg)) {
        issues.add(JvmValidationIssue(
          'arg.duplicate',
          '参数重复：${_show(arg)}',
        ));
      }
    }
    if (extraHasHeap) {
      issues.add(const JvmValidationIssue(
        'arg.heapConflict',
        '额外参数里又出现了 -Xmx / -Xms：与上方的内存设置冲突，两块都生效时以后出现的为准',
        blocking: true,
      ));
    }
    if (extraHasGcFlag) {
      if (arguments.gc.isSpecified) {
        issues.add(JvmValidationIssue(
          'arg.gcConflict',
          '额外参数里指定了 $extraGcFlag，与上方选择的 ${arguments.gc.label} 冲突',
          blocking: true,
        ));
      } else {
        issues.add(JvmValidationIssue(
          'arg.gcInArgs',
          '额外参数里指定了 $extraGcFlag，但上方的 GC 选择仍是「跟随 JVM 默认」；'
          '建议改成对应的 GC 选项，好让能力检测生效',
        ));
      }
    }

    // ── GC 能力 ───────────────────────────────────────────────────────
    if (arguments.gc.isSpecified) {
      final JvmGcCapability capability =
          probe.evaluate(arguments.gc, javaMajor: javaMajor);
      switch (capability.availability) {
        case GcAvailability.notDeclared:
          issues.add(JvmValidationIssue(
            'gc.notDeclared',
            capability.blockingReason ?? 'Java $javaMajor 不包含 ${arguments.gc.label}',
            blocking: true,
          ));
          break;
        case GcAvailability.unknown:
          issues.add(JvmValidationIssue(
            'gc.unknown',
            'Java 版本未知，无法按版本推断 ${arguments.gc.label} 是否包含在该 JVM 里',
          ));
          break;
        case GcAvailability.declared:
          issues.add(JvmValidationIssue(
            'gc.unverified',
            '${capability.statusLabel}：${capability.notes.last}',
          ));
          break;
      }
    }

    return JvmValidationResult(List<JvmValidationIssue>.unmodifiable(issues));
  }

  static String _show(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.length <= 60) {
      return trimmed;
    }
    return '${trimmed.substring(0, 57)}...';
  }
}