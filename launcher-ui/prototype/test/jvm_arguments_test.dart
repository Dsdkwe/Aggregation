import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/models/jvm_arguments.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/jvm_arguments_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/services/jvm_argument_builder.dart';
import 'package:aggregation_ui_prototype/services/jvm_gc_capability.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/jvm_arguments_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

const MinecraftInstance _instance = MinecraftInstance(
  id: 'inst-1',
  name: 'My World',
  minecraftVersion: '1.20.4',
  loader: LoaderKind.vanilla,
  javaMajor: 17,
);

Future<void> _pumpPage(WidgetTester tester, JvmArgumentsStore store) async {
  tester.view.physicalSize = const Size(1200, 540) * 2.0;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAggregationTheme(
        brightness: Brightness.light,
        accent: const Color(0xFF3D7BFF),
        quality: GlassQuality.lite,
      ),
      home: JvmArgumentsPage(store: store),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('JvmArgumentTokenizer', () {
    test('splits on whitespace and drops empty pieces', () {
      expect(
        JvmArgumentTokenizer.tokenize('  -Xmx1G   -Xms1G '),
        <String>['-Xmx1G', '-Xms1G'],
      );
      expect(JvmArgumentTokenizer.tokenize('   '), isEmpty);
      expect(JvmArgumentTokenizer.tokenize(''), isEmpty);
    });

    test('single quotes keep everything literal', () {
      expect(
        JvmArgumentTokenizer.tokenize("-Dfoo='a b'"),
        <String>['-Dfoo=a b'],
      );
      expect(
        JvmArgumentTokenizer.tokenize(r"'-Xmx1G -Xms1G'"),
        <String>['-Xmx1G -Xms1G'],
      );
    });

    test('double quotes honour backslash escapes', () {
      expect(
        JvmArgumentTokenizer.tokenize(r'-Dq="a\"b"'),
        <String>['-Dq=a"b'],
      );
      expect(
        JvmArgumentTokenizer.tokenize(r'-Dq="a b"'),
        <String>['-Dq=a b'],
      );
    });

    test('backslash escapes outside quotes are lexed, not interpreted', () {
      expect(
        JvmArgumentTokenizer.tokenize(r'-Dx=C:\games\mc'),
        <String>['-Dx=C:gamesmc'],
      );
      expect(
        JvmArgumentTokenizer.tokenize(r'-Dx=a\ b'),
        <String>['-Dx=a b'],
      );
    });

    test('unterminated quotes run to the end without throwing', () {
      expect(
        JvmArgumentTokenizer.tokenize("-Dfoo='a b"),
        <String>['-Dfoo=a b'],
      );
      expect(
        JvmArgumentTokenizer.tokenize('-Dfoo="a b'),
        <String>['-Dfoo=a b'],
      );
    });

    test('shell metacharacters stay literal argv text', () {
      expect(
        JvmArgumentTokenizer.tokenize(';|&\$(id)'),
        <String>[';|&\$(id)'],
      );
      expect(
        JvmArgumentTokenizer.tokenize('-Da=1;rm -rf /'),
        <String>['-Da=1;rm', '-rf', '/'],
      );
    });
  });

  group('JvmArgumentBuilder', () {
    test('empty arguments build no argv and preview a placeholder', () {
      expect(JvmArgumentBuilder.build(const JvmArguments()), isEmpty);
      expect(JvmArgumentBuilder.preview(const JvmArguments()), '（无参数）');
    });

    test('order is -Xms, -Xmx, GC flag, then extra args', () {
      const JvmArguments args = JvmArguments(
        maxHeapMb: 4096,
        initialHeapMb: 1024,
        gc: JvmGc.g1,
        extraArgs: <String>['-Dfile.encoding=UTF-8'],
      );
      expect(
        JvmArgumentBuilder.build(args, javaMajor: 17),
        <String>[
          '-Xms1024m',
          '-Xmx4096m',
          '-XX:+UseG1GC',
          '-Dfile.encoding=UTF-8',
        ],
      );
    });

    test('extra args with spaces stay one argv entry', () {
      const JvmArguments args = JvmArguments(
        extraArgs: <String>['-XX:OnError=echo hi'],
      );
      expect(
        JvmArgumentBuilder.build(args),
        <String>['-XX:OnError=echo hi'],
      );
    });

    test('ZGC gets the experimental unlock only on Java 15-20', () {
      const JvmArguments zgc = JvmArguments(gc: JvmGc.zgc);
      expect(
        JvmArgumentBuilder.build(zgc, javaMajor: 17),
        <String>['-XX:+UnlockExperimentalVMOptions', '-XX:+UseZGC'],
      );
      expect(
        JvmArgumentBuilder.build(zgc, javaMajor: 21),
        <String>['-XX:+UseZGC'],
      );
    });

    test('unknown java version never injects the unlock flag', () {
      const JvmArguments zgc = JvmArguments(gc: JvmGc.zgc);
      expect(JvmArgumentBuilder.build(zgc), <String>['-XX:+UseZGC']);
      expect(JvmArgumentBuilder.build(zgc, javaMajor: 0),
          <String>['-XX:+UseZGC']);
    });

    test('Shenandoah unlock window is Java 12-14', () {
      const JvmArguments sh = JvmArguments(gc: JvmGc.shenandoah);
      expect(
        JvmArgumentBuilder.build(sh, javaMajor: 12),
        <String>['-XX:+UnlockExperimentalVMOptions', '-XX:+UseShenandoahGC'],
      );
      expect(
        JvmArgumentBuilder.build(sh, javaMajor: 15),
        <String>['-XX:+UseShenandoahGC'],
      );
    });

    test('Epsilon is never treated as experimental', () {
      const JvmArguments ep = JvmArguments(gc: JvmGc.epsilon);
      expect(
        JvmArgumentBuilder.build(ep, javaMajor: 11),
        <String>['-XX:+UseEpsilonGC'],
      );
    });

    test('preview joins argv in order', () {
      const JvmArguments args = JvmArguments(
        maxHeapMb: 2048,
        initialHeapMb: 512,
        gc: JvmGc.serial,
      );
      expect(
        JvmArgumentBuilder.preview(args, javaMajor: 17),
        '-Xms512m -Xmx2048m -XX:+UseSerialGC',
      );
    });
  });

  group('DeclarativeGcCapabilityProbe', () {
    const DeclarativeGcCapabilityProbe probe = DeclarativeGcCapabilityProbe();

    test('never claims a device verified result', () {
      expect(probe.canProbeDevice, isFalse);
      expect(probe.probeName, contains('未接入'));
      final List<JvmGcCapability> all = probe.evaluateAll(javaMajor: 17);
      expect(all.length, JvmGc.values.length);
      for (final JvmGcCapability capability in all) {
        expect(capability.deviceVerified, isFalse);
        expect(capability.notes.join(), isNotEmpty);
      }
    });

    test('unspecified GC is not judged at all', () {
      final JvmGcCapability capability =
          probe.evaluate(JvmGc.unspecified, javaMajor: 17);
      expect(capability.availability, GcAvailability.unknown);
      expect(capability.statusLabel, '无法判定');
      expect(capability.blockingReason, isNull);
    });

    test('missing java major gives unknown, not a guess', () {
      final JvmGcCapability capability = probe.evaluate(JvmGc.zgc);
      expect(capability.availability, GcAvailability.unknown);
      expect(capability.deviceVerified, isFalse);
      expect(capability.requiresExperimentalUnlock, isFalse);
      expect(capability.statusLabel, '无法判定 · 缺少 Java 主版本');
    });

    test('java 11 does not declare ZGC and blocks it', () {
      final JvmGcCapability capability =
          probe.evaluate(JvmGc.zgc, javaMajor: 11);
      expect(capability.availability, GcAvailability.notDeclared);
      expect(capability.blockingReason, isNotNull);
      expect(capability.blockingReason, contains('Java 11 不含 ZGC'));
      expect(capability.statusLabel, 'Java 11 不包含 ZGC');
    });

    test('java 17 declares ZGC but is still unverified on device', () {
      final JvmGcCapability capability =
          probe.evaluate(JvmGc.zgc, javaMajor: 17);
      expect(capability.availability, GcAvailability.declared);
      expect(capability.requiresExperimentalUnlock, isTrue);
      expect(capability.deviceVerified, isFalse);
      expect(capability.statusLabel, 'Java 17 声明包含 · 本机未验证');
      expect(capability.notes.last, contains('本机未验证'));
    });

    test('java 21 ZGC needs no experimental unlock', () {
      final JvmGcCapability capability =
          probe.evaluate(JvmGc.zgc, javaMajor: 21);
      expect(capability.requiresExperimentalUnlock, isFalse);
      expect(capability.availability, GcAvailability.declared);
    });

    test('G1 on java 17 is declared', () {
      final JvmGcCapability capability =
          probe.evaluate(JvmGc.g1, javaMajor: 17);
      expect(capability.availability, GcAvailability.declared);
      expect(capability.requiresExperimentalUnlock, isFalse);
    });
  });

  group('JvmArgumentValidator', () {
    test('a default configuration reports nothing', () {
      final JvmValidationResult result =
          JvmArgumentValidator.validate(const JvmArguments());
      expect(result.hasIssues, isFalse);
      expect(result.blocked, isFalse);
      expect(result.summary, '参数合法');
    });

    test('negative memory is blocking', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: -1, initialHeapMb: -2),
      );
      expect(result.hasCode('memory.max.negative'), isTrue);
      expect(result.hasCode('memory.initial.negative'), isTrue);
      expect(result.blocked, isTrue);
      expect(result.blockers.length, 2);
      expect(result.summary, '存在 2 项阻断问题');
    });

    test('tiny max heap is only a hint', () {
      final JvmValidationResult result =
          JvmArgumentValidator.validate(const JvmArguments(maxHeapMb: 128));
      expect(result.hasCode('memory.max.tiny'), isTrue);
      expect(result.blocked, isFalse);
      expect(result.summary, '有 1 项提示，无阻断问题');
    });

    test('initial heap without max heap is a hint', () {
      final JvmValidationResult result =
          JvmArgumentValidator.validate(const JvmArguments(initialHeapMb: 512));
      expect(result.hasCode('memory.initialWithoutMax'), isTrue);
      expect(result.blocked, isFalse);
    });

    test('initial heap over max heap blocks the launch', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: 1024, initialHeapMb: 2048),
      );
      expect(result.hasCode('memory.initialOverMax'), isTrue);
      expect(result.blocked, isTrue);
    });

    test('max heap over device memory blocks', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: 16384),
        deviceRamMb: 12000,
      );
      expect(result.hasCode('memory.max.overRam'), isTrue);
      expect(result.blocked, isTrue);
    });

    test('max heap over 80% of device memory is a hint only', () {
      final JvmValidationResult over = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: 10000),
        deviceRamMb: 12000,
      );
      expect(over.hasCode('memory.max.nearRam'), isTrue);
      expect(over.blocked, isFalse);

      // exactly 80% is not "over 80%"
      final JvmValidationResult exact = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: 10000),
        deviceRamMb: 12500,
      );
      expect(exact.hasCode('memory.max.nearRam'), isFalse);
      expect(exact.hasCode('memory.max.overRam'), isFalse);
    });

    test('unknown device memory disables the memory ceiling rules', () {
      final JvmValidationResult result =
          JvmArgumentValidator.validate(const JvmArguments(maxHeapMb: 65536));
      expect(result.hasCode('memory.max.overRam'), isFalse);
      expect(result.hasCode('memory.max.nearRam'), isFalse);
    });

    test('blank and control characters in extra args are blocking', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(extraArgs: <String>['  ', '-Da=1\n-Db=2']),
      );
      expect(result.hasCode('arg.blank'), isTrue);
      expect(result.hasCode('arg.controlChar'), isTrue);
      expect(result.blocked, isTrue);
    });

    test('whitespace and non-flag tokens are hints', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(extraArgs: <String>['-Dfoo=a b', 'value']),
      );
      expect(result.hasCode('arg.whitespace'), isTrue);
      expect(result.hasCode('arg.notFlag'), isTrue);
      expect(result.blocked, isFalse);
    });

    test('duplicate extra args are reported once', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(
          extraArgs: <String>['-Dfoo=1', '-Dfoo=1', '-Dfoo=2'],
        ),
      );
      expect(result.hasCode('arg.duplicate'), isTrue);
      expect(
        result.issues.where((JvmValidationIssue i) => i.code == 'arg.duplicate').length,
        1,
      );
    });

    test('extra -Xmx conflicts with the memory fields', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(maxHeapMb: 4096, extraArgs: <String>['-Xmx2G']),
      );
      expect(result.hasCode('arg.heapConflict'), isTrue);
      expect(result.blocked, isTrue);
    });

    test('extra GC flag conflicts with the GC selector', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(gc: JvmGc.g1, extraArgs: <String>['-XX:+UseZGC']),
        javaMajor: 17,
      );
      expect(result.hasCode('arg.gcConflict'), isTrue);
      expect(result.blocked, isTrue);
      expect(result.hasCode('arg.gcInArgs'), isFalse);
    });

    test('extra GC flag with no selector is a hint', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(extraArgs: <String>['-XX:+UseZGC']),
        javaMajor: 17,
      );
      expect(result.hasCode('arg.gcInArgs'), isTrue);
      expect(result.blocked, isFalse);
    });

    test('a collector missing from that java version is blocking', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(gc: JvmGc.zgc),
        javaMajor: 11,
      );
      expect(result.hasCode('gc.notDeclared'), isTrue);
      expect(result.blocked, isTrue);
    });

    test('unknown java version yields gc.unknown, not a block', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(gc: JvmGc.zgc),
      );
      expect(result.hasCode('gc.unknown'), isTrue);
      expect(result.hasCode('gc.unverified'), isFalse);
      expect(result.blocked, isFalse);
    });

    test('declared collector still carries the unverified hint', () {
      final JvmValidationResult result = JvmArgumentValidator.validate(
        const JvmArguments(gc: JvmGc.g1),
        javaMajor: 17,
      );
      expect(result.hasCode('gc.unverified'), isTrue);
      expect(result.blocked, isFalse);
      expect(
        result.issues
            .firstWhere((JvmValidationIssue i) => i.code == 'gc.unverified')
            .message,
        contains('本机未验证'),
      );
    });

    test('long argument text is truncated in messages', () {
      final String long = '-D${'x' * 120}';
      final JvmValidationResult result = JvmArgumentValidator.validate(
        JvmArguments(extraArgs: <String>[long, long]),
      );
      final String message = result.issues
          .firstWhere((JvmValidationIssue i) => i.code == 'arg.duplicate')
          .message;
      expect(message, contains('...'));
      expect(message.length, lessThan(120));
    });
  });

  group('JvmPreset', () {
    test('presets are stable and lookup by id works', () {
      expect(JvmPreset.all.length, 4);
      expect(JvmPreset.byId('balanced')!.arguments.maxHeapMb, 4096);
      expect(JvmPreset.byId('low-memory')!.arguments.gc, JvmGc.serial);
      expect(JvmPreset.byId('zgc')!.label, contains('未验证'));
      expect(JvmPreset.byId('nope'), isNull);
    });

    test('preset ids round-trip through JvmArguments.copyWith', () {
      const JvmArguments base = JvmArguments(maxHeapMb: 4096, presetId: 'p');
      expect(base.copyWith(presetId: '').presetId, '');
      expect(base.copyWith(maxHeapMb: 2048).presetId, 'p');
    });

    test('JvmArguments equality covers extra args', () {
      expect(
        const JvmArguments(extraArgs: <String>['-Da=1']),
        const JvmArguments(extraArgs: <String>['-Da=1']),
      );
      expect(
        const JvmArguments(extraArgs: <String>['-Da=1']),
        isNot(const JvmArguments(extraArgs: <String>['-Da=2'])),
      );
      expect(
        const JvmArguments(maxHeapMb: 4096).withExtraArgs(<String>['-Da=1']),
        const JvmArguments(maxHeapMb: 4096, extraArgs: <String>['-Da=1']),
      );
    });
  });

  group('JvmArgumentsStore', () {
    test('starts empty and normalises negative inputs', () {
      final JvmArgumentsStore store = JvmArgumentsStore(
        javaMajor: -3,
        deviceRamMb: -1,
      );
      addTearDown(store.dispose);
      expect(store.javaMajor, 0);
      expect(store.deviceRamMb, 0);
      expect(store.global, const JvmArguments());
      expect(store.lastError, isNull);
      expect(store.instanceIds, isEmpty);
      expect(store.probe.canProbeDevice, isFalse);
    });

    test('setGlobal rejects negative memory and records the reason', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      int notifications = 0;
      store.addListener(() => notifications++);

      expect(store.setGlobal(const JvmArguments(maxHeapMb: -1)), isFalse);
      expect(store.lastError, '最大内存不能为负数');
      expect(store.global.maxHeapMb, 0);
      expect(notifications, 1);

      expect(store.setGlobal(const JvmArguments(initialHeapMb: -1)), isFalse);
      expect(store.lastError, '初始内存不能为负数');

      expect(store.setGlobal(const JvmArguments(maxHeapMb: 4096)), isTrue);
      expect(store.lastError, isNull);
      expect(store.global.maxHeapMb, 4096);
      expect(notifications, 3);
    });

    test('extra args are stored as an unmodifiable list', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      store.setGlobal(const JvmArguments(extraArgs: <String>['-Da=1']));
      expect(store.global.extraArgs, <String>['-Da=1']);
      expect(
        () => store.global.extraArgs.add('-Db=2'),
        throwsUnsupportedError,
      );
    });

    test('instance override wins and falls back to the global default', () {
      final JvmArgumentsStore store = JvmArgumentsStore(
        global: const JvmArguments(maxHeapMb: 4096),
      );
      addTearDown(store.dispose);

      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(store.argumentsForInstance('inst-1').maxHeapMb, 4096);

      expect(
        store.setInstanceArguments(' inst-1 ', const JvmArguments(maxHeapMb: 2048)),
        isTrue,
      );
      expect(store.hasInstanceOverride('inst-1'), isTrue);
      expect(store.instanceIds, <String>['inst-1']);
      expect(store.argumentsForInstance('inst-1').maxHeapMb, 2048);
      expect(store.argumentsForInstance('inst-2').maxHeapMb, 4096);

      // clearing with null restores inheritance
      expect(store.setInstanceArguments('inst-1', null), isTrue);
      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(store.argumentsForInstance('inst-1').maxHeapMb, 4096);
    });

    test('blank instance id is rejected', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      expect(
        store.setInstanceArguments('  ', const JvmArguments(maxHeapMb: 2048)),
        isFalse,
      );
      expect(store.lastError, '实例标识不能为空');
      expect(store.instanceIds, isEmpty);
    });

    test('instance override also rejects negative memory', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      expect(
        store.setInstanceArguments('inst-1', const JvmArguments(maxHeapMb: -5)),
        isFalse,
      );
      expect(store.lastError, '最大内存不能为负数');
      expect(store.hasInstanceOverride('inst-1'), isFalse);
    });

    test('clearInstanceOverride is a no-op without an override', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      int notifications = 0;
      store.addListener(() => notifications++);
      store.clearInstanceOverride('inst-1');
      expect(notifications, 0);
    });

    test('presets apply to global and to one instance', () {
      final JvmArgumentsStore store = JvmArgumentsStore();
      addTearDown(store.dispose);
      final JvmPreset balanced = JvmPreset.byId('balanced')!;
      expect(store.applyPreset(balanced), isTrue);
      expect(store.global.maxHeapMb, 4096);
      expect(store.global.presetId, 'balanced');

      expect(store.applyPresetToInstance('inst-1', JvmPreset.byId('low-memory')!),
          isTrue);
      expect(store.argumentsForInstance('inst-1').gc, JvmGc.serial);
      expect(store.global.gc, JvmGc.g1);

      store.resetGlobal();
      expect(store.global, const JvmArguments());
      expect(store.argumentsForInstance('inst-1').gc, JvmGc.serial);
    });

    test('build and validate use the store java version and device ram', () {
      final JvmArgumentsStore store = JvmArgumentsStore(
        javaMajor: 17,
        deviceRamMb: 10000,
      );
      addTearDown(store.dispose);
      store.applyPreset(JvmPreset.byId('zgc')!);

      expect(
        store.buildGlobal(),
        <String>[
          '-Xms2048m',
          '-Xmx8192m',
          '-XX:+UnlockExperimentalVMOptions',
          '-XX:+UseZGC',
        ],
      );
      final JvmValidationResult result = store.validateGlobal();
      expect(result.hasCode('gc.unverified'), isTrue);
      expect(result.hasCode('memory.max.nearRam'), isTrue);
      expect(result.blocked, isFalse);

      store.setJavaMajor(11);
      expect(store.validateGlobal().hasCode('gc.notDeclared'), isTrue);
      expect(store.gcCapability(JvmGc.zgc).availability, GcAvailability.notDeclared);
      expect(store.gcCapabilities().length, JvmGc.values.length);

      store.setDeviceRamMb(4096);
      expect(store.validateGlobal().hasCode('memory.max.overRam'), isTrue);

      store.setJavaMajor(-1);
      expect(store.javaMajor, 0);
      store.setDeviceRamMb(-1);
      expect(store.deviceRamMb, 0);
    });

    test('instance build and validation follow the override', () {
      final JvmArgumentsStore store = JvmArgumentsStore(javaMajor: 21);
      addTearDown(store.dispose);
      store.setInstanceArguments(
        'inst-1',
        const JvmArguments(maxHeapMb: 1024, initialHeapMb: 2048),
      );
      expect(store.buildForInstance('inst-1'), <String>['-Xms2048m', '-Xmx1024m']);
      expect(store.validateForInstance('inst-1').hasCode('memory.initialOverMax'),
          isTrue);
      expect(store.validateForInstance('inst-2').blocked, isFalse);
    });
  });

  group('JvmArgumentsPage', () {
    testWidgets('renders the unwired badge, notes and empty preview',
        (WidgetTester tester) async {
      final JvmArgumentsStore store = JvmArgumentsStore(
        javaMajor: 17,
        deviceRamMb: 12000,
      );
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      expect(find.byType(JvmArgumentsPage), findsOneWidget);
      expect(find.text('未接入 JVM 启动'), findsOneWidget);
      expect(find.textContaining('Java 主版本：Java 17'), findsOneWidget);
      expect(find.textContaining('设备内存：12000 MB'), findsOneWidget);
      expect(find.textContaining('不会拼成 shell 命令行'), findsOneWidget);
      expect(find.text('未传入实例列表：本页只编辑全局默认配置。'), findsOneWidget);
      expect(find.text('合法性检查'), findsOneWidget);
      expect(find.textContaining('共 0 项：（无参数）'), findsOneWidget);
      expect(find.text('结论：参数合法'), findsOneWidget);
    });

    testWidgets('tapping a preset updates the store and the preview',
        (WidgetTester tester) async {
      final JvmArgumentsStore store = JvmArgumentsStore(javaMajor: 17);
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      final Finder chip = find.byKey(const Key('jvm-preset-balanced'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();

      expect(store.global.maxHeapMb, 4096);
      expect(store.global.presetId, 'balanced');
      expect(
        find.textContaining('共 3 项：-Xms1024m -Xmx4096m -XX:+UseG1GC'),
        findsOneWidget,
      );
      expect(find.textContaining('Java 17 声明包含 · 本机未验证'), findsWidgets);
    });

    testWidgets('selecting ZGC on Java 17 shows the unlock flag',
        (WidgetTester tester) async {
      final JvmArgumentsStore store = JvmArgumentsStore(javaMajor: 17);
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      final Finder chip = find.byKey(const Key('jvm-gc-zgc'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();

      expect(store.global.gc, JvmGc.zgc);
      expect(
        find.textContaining(
            '共 2 项：-XX:+UnlockExperimentalVMOptions -XX:+UseZGC'),
        findsOneWidget,
      );
      expect(find.textContaining('本机未验证'), findsWidgets);
    });

    testWidgets('blocking problems are rendered with the blocking prefix',
        (WidgetTester tester) async {
      final JvmArgumentsStore store = JvmArgumentsStore(
        global: const JvmArguments(maxHeapMb: 1024, initialHeapMb: 2048),
      );
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      expect(find.text('结论：存在 1 项阻断问题'), findsOneWidget);
      expect(find.textContaining('【阻断】'), findsWidgets);
    });

    testWidgets('instance target shows inheritance and can be switched',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final JvmArgumentsStore store = JvmArgumentsStore(
        javaMajor: 17,
        global: const JvmArguments(maxHeapMb: 4096),
      );
      addTearDown(store.dispose);
      store.setInstanceArguments('inst-1', const JvmArguments(maxHeapMb: 2048));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAggregationTheme(
            brightness: Brightness.light,
            accent: const Color(0xFF3D7BFF),
            quality: GlassQuality.lite,
          ),
          home: JvmArgumentsPage(
            store: store,
            instances: const <MinecraftInstance>[_instance],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder select = find.byKey(const Key('jvm-target-select'));
      expect(select, findsOneWidget);
      expect(find.textContaining('正在编辑全局默认'), findsOneWidget);

      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('My World').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('已有独立覆盖'), findsOneWidget);
      expect(find.byKey(const Key('jvm-clear-override')), findsOneWidget);
      expect(find.textContaining('共 1 项：-Xmx2048m'), findsOneWidget);

      final Finder clear = find.byKey(const Key('jvm-clear-override'));
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(find.textContaining('当前继承全局默认'), findsOneWidget);
      expect(find.textContaining('共 1 项：-Xmx4096m'), findsOneWidget);
    });

    testWidgets('jvm defaults category opens the dedicated argument page',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final GlobalSettingsStore settings = GlobalSettingsStore();
      addTearDown(settings.dispose);
      final JvmArgumentsStore jvmStore =
          JvmArgumentsStore(javaMajor: 17, deviceRamMb: 12000);
      addTearDown(jvmStore.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAggregationTheme(
            brightness: Brightness.light,
            accent: const Color(0xFF3D7BFF),
            quality: GlassQuality.lite,
          ),
          home: Scaffold(
            body: SettingsPage(
              settings: UiSettings(quality: GlassQuality.lite),
              profile: _profile,
              globalSettings: settings,
              jvmArguments: jvmStore,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder tile =
          find.byKey(SettingsPage.categoryKey(GlobalSettingsCategory.jvmDefaults));
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.textContaining('实例覆盖：0 个'), findsOneWidget);
      final Finder entry = find.byKey(const Key('settings-open-jvm-arguments'));
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(JvmArgumentsPage), findsOneWidget);
      expect(find.text('合法性检查'), findsOneWidget);
      expect(find.text('未接入 JVM 启动'), findsOneWidget);
    });
  });
}