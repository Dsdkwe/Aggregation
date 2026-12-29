import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/models/java_runtime.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/java_runtime_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/services/elf_inspector.dart';
import 'package:aggregation_ui_prototype/services/java_compatibility.dart';
import 'package:aggregation_ui_prototype/services/java_runtime_scanner.dart';
import 'package:aggregation_ui_prototype/services/sha256.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/java_runtime_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

/// 64-byte ELF header with the class / data / type / machine fields set. Only
/// the fields [ElfHeader.parse] reads are filled — the rest stays zero, which
/// is exactly what the scanner must tolerate.
Uint8List _elf(int machine, {int elfClass = 2}) {
  final Uint8List bytes = Uint8List(64);
  bytes[0] = 0x7F;
  bytes[1] = 0x45;
  bytes[2] = 0x4C;
  bytes[3] = 0x46;
  bytes[4] = elfClass;
  bytes[5] = 1;
  final ByteData view = ByteData.sublistView(bytes);
  view.setUint16(16, 3, Endian.little); // ET_DYN
  view.setUint16(18, machine, Endian.little);
  return bytes;
}

/// Builds one fake runtime directory. Every switch exists so a test can create
/// the exact broken shape it wants to see reported.
String _writeRuntime(
  Directory root, {
  required String name,
  String javaVersion = '17.0.10',
  String implementor = 'Eclipse Adoptium',
  int machine = 0xB7,
  int elfClass = 2,
  bool release = true,
  bool libjvm = true,
  bool binary = true,
  List<int>? rawJvm,
}) {
  final String home = '${root.path}/$name';
  Directory(home).createSync(recursive: true);
  if (release) {
    File('$home/release').writeAsStringSync(
      'JAVA_VERSION="$javaVersion"\nIMPLEMENTOR="$implementor"\nOS_ARCH="aarch64"\n',
    );
  }
  if (libjvm) {
    final String dir = '$home/lib/aarch64/server';
    Directory(dir).createSync(recursive: true);
    File('$dir/libjvm.so').writeAsBytesSync(
      rawJvm ?? _elf(machine, elfClass: elfClass),
    );
  }
  if (binary) {
    Directory('$home/bin').createSync(recursive: true);
    File('$home/bin/java').writeAsStringSync('#!/bin/sh\n');
  }
  return home;
}

void main() {
  group('Sha256', () {
    test('matches the FIPS 180-4 test vectors', () {
      expect(
        Sha256.hexOfString(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        Sha256.hexOfString('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        Sha256.hexOfString(
          'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
      expect(Sha256.hex(utf8.encode('abc')), Sha256.hexOfString('abc'));
    });

    test('hexOfFile hashes a real file and returns null when missing', () {
      final Directory root = Directory.systemTemp.createTempSync('agg_sha_');
      addTearDown(() => root.deleteSync(recursive: true));
      final File file = File('${root.path}/abc.bin')
        ..writeAsStringSync('abc');
      expect(
        Sha256.hexOfFile(file.path),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(Sha256.hexOfFile('${root.path}/nope.bin'), isNull);
    });
  });

  group('ElfHeader', () {
    test('parses class / endianness / type / machine', () {
      final ElfHeader? header = ElfHeader.parse(_elf(0xB7));
      expect(header, isNotNull);
      expect(header!.machine, 0xB7);
      expect(header.machineLabel, '0xB7');
      expect(header.is64Bit, isTrue);
      expect(header.littleEndian, isTrue);
      expect(header.isSharedObject, isTrue);
    });

    test('rejects non-ELF, short and inconsistent input', () {
      expect(ElfHeader.parse(<int>[1, 2, 3]), isNull);
      expect(ElfHeader.parse(utf8.encode('not an elf file at all, sorry')), isNull);
      final Uint8List badClass = _elf(0xB7)..[4] = 3;
      expect(ElfHeader.parse(badClass), isNull);
      final Uint8List badData = _elf(0xB7)..[5] = 9;
      expect(ElfHeader.parse(badData), isNull);
    });

    test('readFromFile returns null for a missing file', () {
      expect(ElfHeader.readFromFile('/definitely/not/here/libjvm.so'), isNull);
    });
  });

  group('JavaArch', () {
    test('maps ELF machine + class, and refuses inconsistent headers', () {
      expect(JavaArch.fromElf(0xB7, 2), JavaArch.arm64);
      expect(JavaArch.fromElf(0x28, 1), JavaArch.arm32);
      expect(JavaArch.fromElf(0x3E, 2), JavaArch.x86_64);
      expect(JavaArch.fromElf(0x03, 1), JavaArch.x86);
      expect(JavaArch.fromElf(0xB7, 1), JavaArch.unknown);
      expect(JavaArch.fromElf(0x99, 2), JavaArch.unknown);
      expect(JavaArch.fromElfMachine(0x3E), JavaArch.x86_64);
    });
  });

  group('JavaRuntimeScanner', () {
    test('parseJavaMajor handles the release formats', () {
      expect(JavaRuntimeScanner.parseJavaMajor('1.8.0_392'), 8);
      expect(JavaRuntimeScanner.parseJavaMajor('17.0.10'), 17);
      expect(JavaRuntimeScanner.parseJavaMajor('21'), 21);
      expect(JavaRuntimeScanner.parseJavaMajor('25-ea'), 25);
      expect(JavaRuntimeScanner.parseJavaMajor(''), 0);
      expect(JavaRuntimeScanner.parseJavaMajor('garbage'), 0);
    });

    test('archStatusFor only accepts a known, matching architecture', () {
      expect(
        JavaRuntimeScanner.archStatusFor(JavaArch.arm64, JavaArch.arm64),
        JavaRuntimeStatus.ready,
      );
      expect(
        JavaRuntimeScanner.archStatusFor(JavaArch.arm64, JavaArch.x86_64),
        JavaRuntimeStatus.archMismatch,
      );
      expect(
        JavaRuntimeScanner.archStatusFor(JavaArch.unknown, JavaArch.arm64),
        JavaRuntimeStatus.unavailable,
      );
      expect(
        JavaRuntimeScanner.archStatusFor(JavaArch.arm64, JavaArch.unknown),
        JavaRuntimeStatus.unavailable,
      );
    });

    test('a complete runtime directory is ready with measured facts', () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      final String home = _writeRuntime(root, name: 'jre17');

      final JavaRuntime runtime =
          const JavaRuntimeScanner().inspectDirectory(home);

      expect(runtime.status, JavaRuntimeStatus.ready);
      expect(runtime.javaVersion, '17.0.10');
      expect(runtime.major, 17);
      expect(runtime.arch, JavaArch.arm64);
      expect(runtime.vendor, 'Eclipse Adoptium');
      expect(runtime.homePath, home);
      expect(runtime.source, JavaRuntimeSource.scanned);
      expect(runtime.jvmLibraryPath, '$home/lib/aarch64/server/libjvm.so');
      expect(runtime.javaBinaryPath, '$home/bin/java');
      expect(runtime.jvmSha256, hasLength(64));
      expect(runtime.usable, isTrue);
      expect(runtime.summary, 'Java 17 · arm64-v8a');
    });

    test('every broken shape gets its own honest status', () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      const JavaRuntimeScanner scanner = JavaRuntimeScanner();

      final JavaRuntime noJvm =
          scanner.inspectDirectory(_writeRuntime(root, name: 'nojvm', libjvm: false));
      expect(noJvm.status, JavaRuntimeStatus.missing);
      expect(noJvm.statusDetail, contains('缺少 libjvm.so'));

      final JavaRuntime noRelease = scanner
          .inspectDirectory(_writeRuntime(root, name: 'norel', release: false));
      expect(noRelease.status, JavaRuntimeStatus.unavailable);
      expect(noRelease.statusDetail, contains('release'));

      final JavaRuntime notElf = scanner.inspectDirectory(
        _writeRuntime(
          root,
          name: 'notelf',
          rawJvm: utf8.encode('this is not an ELF header'),
        ),
      );
      expect(notElf.status, JavaRuntimeStatus.unavailable);
      expect(notElf.statusDetail, contains('ELF'));

      final JavaRuntime oddArch = scanner
          .inspectDirectory(_writeRuntime(root, name: 'oddarch', machine: 0x99));
      expect(oddArch.status, JavaRuntimeStatus.unavailable);
      expect(oddArch.arch, JavaArch.unknown);
      expect(oddArch.statusDetail, contains('0x99'));

      final JavaRuntime noBinary = scanner
          .inspectDirectory(_writeRuntime(root, name: 'nobin', binary: false));
      expect(noBinary.status, JavaRuntimeStatus.unavailable);
      expect(noBinary.statusDetail, contains('bin/java'));
    });

    test('a missing directory is reported, never thrown', () {
      const JavaRuntimeScanner scanner = JavaRuntimeScanner();
      final JavaRuntime runtime =
          scanner.inspectDirectory('/definitely/not/here/jre');
      expect(runtime.status, JavaRuntimeStatus.missing);
      expect(runtime.usable, isFalse);
      expect(JavaRuntimeScanner.directoryExists('/definitely/not/here'), isFalse);
      expect(JavaRuntimeScanner.directoryExists(''), isFalse);
    });

    test('scanRoots finds a ready runtime and notes missing roots', () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRuntime(root, name: 'jre17');
      _writeRuntime(root, name: 'jre21', javaVersion: '21.0.2');
      Directory('${root.path}/empty').createSync();
      Directory('${root.path}/notaruntime').createSync();

      final JavaScanReport report = const JavaRuntimeScanner().scanRoots(
        <String>[root.path, '${root.path}/missing-root'],
      );

      expect(report.runtimes, hasLength(2));
      expect(
        report.runtimes.map((JavaRuntime r) => r.major).toSet(),
        <int>{17, 21},
      );
      expect(
        report.notes.any((String note) => note.contains('扫描根目录不存在')),
        isTrue,
      );
      expect(report.roots, contains(root.path));
    });
  });

  group('JavaCompatibilityChecker', () {
    test('requiredMajorFor follows the documented tiers', () {
      expect(JavaCompatibilityChecker.requiredMajorFor('1.21.4'), 21);
      expect(JavaCompatibilityChecker.requiredMajorFor('1.20.4'), 17);
      expect(JavaCompatibilityChecker.requiredMajorFor('1.20.5'), 21);
      expect(JavaCompatibilityChecker.requiredMajorFor('1.17'), 17);
      expect(JavaCompatibilityChecker.requiredMajorFor('1.16.5'), 8);
      expect(JavaCompatibilityChecker.requiredMajorFor('1.12.2'), 8);
      expect(JavaCompatibilityChecker.requiredMajorFor('nope'), isNull);
      expect(JavaCompatibilityChecker.requiredMajorFor('2.0.1'), isNull);
      expect(JavaCompatibilityChecker.requiredMajorFor(''), isNull);
    });

    test('requiredMajorForLoader covers legacy Forge and NeoForge', () {
      expect(
        JavaCompatibilityChecker.requiredMajorForLoader('1.16.5', LoaderKind.forge),
        8,
      );
      expect(
        JavaCompatibilityChecker.requiredMajorForLoader('1.20.4', LoaderKind.forge),
        17,
      );
      expect(
        JavaCompatibilityChecker.requiredMajorForLoader(
          '1.16.5',
          LoaderKind.neoForge,
        ),
        17,
      );
      expect(
        JavaCompatibilityChecker.requiredMajorForLoader(
          '1.21.4',
          LoaderKind.fabric,
        ),
        21,
      );
    });

    test('an unknown Minecraft version blocks the verdict', () {
      final JavaCompatibilityResult result = JavaCompatibilityChecker.check(
        minecraftVersion: '',
        loader: LoaderKind.vanilla,
        javaMajor: 17,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(result.verdict, CompatibilityVerdict.unknown);
      expect(result.issues.first.code, 'mc.unknown');
      expect(result.requiredMajor, isNull);
    });

    test('no runtime chosen yet is unknown, not compatible', () {
      final JavaCompatibilityResult result = JavaCompatibilityChecker.check(
        minecraftVersion: '1.21.4',
        loader: LoaderKind.vanilla,
        javaMajor: 0,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(result.verdict, CompatibilityVerdict.unknown);
      expect(result.issues.any((CompatibilityIssue i) => i.code == 'java.unset'),
          isTrue);
      expect(result.requiredMajor, 21);
    });

    test('too old Java is blocking, too new Java only warns on vanilla', () {
      final JavaCompatibilityResult tooLow = JavaCompatibilityChecker.check(
        minecraftVersion: '1.20.4',
        loader: LoaderKind.vanilla,
        javaMajor: 8,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(tooLow.verdict, CompatibilityVerdict.incompatible);
      expect(tooLow.issues.single.code, 'java.tooLow');
      expect(tooLow.issues.single.blocking, isTrue);

      final JavaCompatibilityResult tooHighVanilla =
          JavaCompatibilityChecker.check(
        minecraftVersion: '1.16.5',
        loader: LoaderKind.vanilla,
        javaMajor: 17,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(tooHighVanilla.verdict, CompatibilityVerdict.compatible);
      expect(tooHighVanilla.issues.single.code, 'java.tooHigh');
      expect(tooHighVanilla.issues.single.blocking, isFalse);

      final JavaCompatibilityResult tooHighForge = JavaCompatibilityChecker.check(
        minecraftVersion: '1.16.5',
        loader: LoaderKind.forge,
        javaMajor: 17,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(tooHighForge.verdict, CompatibilityVerdict.incompatible);
      expect(
        tooHighForge.issues.any(
          (CompatibilityIssue i) => i.code == 'forge.legacy',
        ),
        isTrue,
      );
      expect(
        tooHighForge.issues.any(
          (CompatibilityIssue i) => i.code == 'java.tooHigh' && i.blocking,
        ),
        isTrue,
      );
    });

    test('NeoForge requires at least Java 17', () {
      final JavaCompatibilityResult result = JavaCompatibilityChecker.check(
        minecraftVersion: '1.20.4',
        loader: LoaderKind.neoForge,
        javaMajor: 8,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.arm64,
      );
      expect(result.verdict, CompatibilityVerdict.incompatible);
      expect(
        result.issues.any(
          (CompatibilityIssue i) => i.code == 'neoforge.java' && i.blocking,
        ),
        isTrue,
      );
    });

    test('architecture mismatch and unknown architecture are both reported', () {
      final JavaCompatibilityResult mismatch = JavaCompatibilityChecker.check(
        minecraftVersion: '1.21.4',
        loader: LoaderKind.vanilla,
        javaMajor: 21,
        runtimeArch: JavaArch.arm64,
        hostArch: JavaArch.x86_64,
      );
      expect(mismatch.verdict, CompatibilityVerdict.incompatible);
      expect(mismatch.issues.single.code, 'arch.mismatch');

      final JavaCompatibilityResult unknown = JavaCompatibilityChecker.check(
        minecraftVersion: '1.21.4',
        loader: LoaderKind.vanilla,
        javaMajor: 21,
      );
      expect(unknown.verdict, CompatibilityVerdict.compatible);
      expect(unknown.issues.single.code, 'arch.unknown');
      expect(unknown.issues.single.blocking, isFalse);
    });
  });

  group('JavaRuntimeStore', () {
    test('scan reports host-arch mismatch instead of claiming usable', () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRuntime(root, name: 'jre17');

      final JavaRuntimeStore matching = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.arm64,
      );
      matching.scan();
      expect(matching.hasScanned, isTrue);
      expect(matching.runtimes, hasLength(1));
      expect(matching.runtimes.single.status, JavaRuntimeStatus.ready);
      expect(matching.usableRuntimes, hasLength(1));

      final JavaRuntimeStore otherHost = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.x86_64,
      );
      otherHost.scan();
      expect(otherHost.runtimes.single.status, JavaRuntimeStatus.archMismatch);
      expect(otherHost.usableRuntimes, isEmpty);
    });

    test('import rejects a missing directory and keeps an existing broken one',
        () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      final String broken = _writeRuntime(root, name: 'broken', libjvm: false);
      final JavaRuntimeStore store =
          JavaRuntimeStore(scanRoots: const <String>[], hostArch: JavaArch.arm64);

      expect(store.importRuntime('/definitely/not/here'), isNull);
      expect(store.lastError, contains('目录不存在'));
      expect(store.runtimes, isEmpty);

      final JavaRuntime? imported = store.importRuntime(broken);
      expect(imported, isNotNull);
      expect(imported!.status, JavaRuntimeStatus.missing);
      expect(imported.source, JavaRuntimeSource.imported);
      expect(store.runtimes, hasLength(1));
      expect(store.lastError, isNull);

      expect(store.importRuntime('   '), isNull);
      expect(store.lastError, contains('路径不能为空'));
    });

    test('default runtime and per-instance binding only accept usable runtimes',
        () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRuntime(root, name: 'jre17');
      _writeRuntime(root, name: 'broken', libjvm: false);

      final JavaRuntimeStore store = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.arm64,
      );
      store.scan();
      final JavaRuntime good = store.runtimes
          .firstWhere((JavaRuntime r) => r.status == JavaRuntimeStatus.ready);
      final JavaRuntime bad = store.runtimes
          .firstWhere((JavaRuntime r) => r.status != JavaRuntimeStatus.ready);

      expect(store.setDefaultRuntime(bad.id), isFalse);
      expect(store.lastError, contains(bad.status.label));
      expect(store.defaultRuntime, isNull);

      expect(store.setDefaultRuntime(good.id), isTrue);
      expect(store.defaultRuntimeId, good.id);

      expect(store.setInstanceRuntime('inst-1', bad.id), isFalse);
      expect(store.setInstanceRuntime('inst-1', good.id), isTrue);
      expect(store.instanceRuntimeId('inst-1'), good.id);
      expect(store.runtimeForInstance('inst-1')!.id, good.id);

      // Unbinding falls back to the global default.
      expect(store.setInstanceRuntime('inst-1', null), isTrue);
      expect(store.instanceRuntimeId('inst-1'), isNull);
      expect(store.runtimeForInstance('inst-1')!.id, good.id);

      // Removing the default clears the default and every binding.
      expect(store.setInstanceRuntime('inst-1', good.id), isTrue);
      expect(store.removeRuntime(good.id), isTrue);
      expect(store.defaultRuntimeId, isNull);
      expect(store.instanceRuntimeId('inst-1'), isNull);
      expect(store.removeRuntime(good.id), isFalse);
    });

    test('checkForInstance uses the bound runtime, else the instance field',
        () {
      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRuntime(root, name: 'jre17');

      final JavaRuntimeStore store = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.arm64,
      );
      store.scan();
      final JavaRuntime good = store.usableRuntimes.single;
      expect(store.setDefaultRuntime(good.id), isTrue);

      const MinecraftInstance legacy = MinecraftInstance(
        id: 'inst-legacy',
        name: 'Legacy',
        minecraftVersion: '1.16.5',
        loader: LoaderKind.forge,
        loaderVersion: '36.2.39',
        javaMajor: 8,
      );
      final JavaCompatibilityResult withDefault =
          store.checkForInstance(legacy);
      expect(withDefault.verdict, CompatibilityVerdict.incompatible);
      expect(
        withDefault.issues.any((CompatibilityIssue i) => i.code == 'forge.legacy'),
        isTrue,
      );

      // With no default and no binding the instance field (Java 8) is used and
      // the architecture stays unknown.
      expect(store.setDefaultRuntime(null), isTrue);
      final JavaCompatibilityResult fromInstance =
          store.checkForInstance(legacy);
      expect(fromInstance.verdict, CompatibilityVerdict.compatible);
      expect(
        fromInstance.issues.map((CompatibilityIssue i) => i.code),
        contains('arch.unknown'),
      );

      const MinecraftInstance modern = MinecraftInstance(
        id: 'inst-modern',
        name: 'Modern',
        minecraftVersion: '1.21.4',
        loader: LoaderKind.fabric,
        loaderVersion: '0.16.10',
      );
      expect(store.setInstanceRuntime('inst-modern', good.id), isTrue);
      // 1.21.4 needs Java 21; the only runtime on disk is Java 17, so the
      // rule engine must say incompatible instead of guessing.
      expect(store.checkForInstance(modern).verdict,
          CompatibilityVerdict.incompatible);
      expect(
        store
            .checkForInstance(modern)
            .issues
            .any((CompatibilityIssue i) => i.code == 'java.tooLow'),
        isTrue,
      );
      expect(store.checkForInstance(modern).requiredMajor, 21);
    });
  });

  group('Java runtime UI', () {
    testWidgets('runtime page lists measured facts and sets the default',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      final String home = _writeRuntime(root, name: 'jre17');
      final JavaRuntimeStore store = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.arm64,
      );
      store.scan();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAggregationTheme(
            brightness: Brightness.light,
            accent: const Color(0xFF3D7BFF),
            quality: GlassQuality.lite,
          ),
          home: JavaRuntimePage(store: store),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Java 运行时'), findsOneWidget);
      expect(find.text('Java 17 · arm64-v8a'), findsOneWidget);
      expect(find.text('可用'), findsOneWidget);
      expect(find.textContaining(home), findsWidgets);
      expect(store.defaultRuntimeId, isNull);

      final Finder setDefault = find.text('设为默认');
      await tester.ensureVisible(setDefault);
      await tester.pumpAndSettle();
      await tester.tap(setDefault);
      await tester.pumpAndSettle();

      expect(store.defaultRuntimeId, store.runtimes.single.id);
      expect(find.text('已是默认'), findsOneWidget);
    });

    testWidgets('instance binding and compatibility render for a given instance',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final Directory root = Directory.systemTemp.createTempSync('agg_java_');
      addTearDown(() => root.deleteSync(recursive: true));
      _writeRuntime(root, name: 'jre17');
      final JavaRuntimeStore store = JavaRuntimeStore(
        scanRoots: <String>[root.path],
        hostArch: JavaArch.arm64,
      );
      store.scan();

      const MinecraftInstance instance = MinecraftInstance(
        id: 'inst-1',
        name: 'My World',
        minecraftVersion: '1.20.4',
        loader: LoaderKind.vanilla,
        javaMajor: 17,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAggregationTheme(
            brightness: Brightness.light,
            accent: const Color(0xFF3D7BFF),
            quality: GlassQuality.lite,
          ),
          home: JavaRuntimePage(
            store: store,
            instances: const <MinecraftInstance>[instance],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('实例独立运行时'), findsOneWidget);
      expect(find.byKey(const Key('java-binding-inst-1')), findsOneWidget);
      expect(find.textContaining('跟随全局默认'), findsWidgets);
    });

    testWidgets('jvm defaults category opens the dedicated runtime page',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final JavaRuntimeStore javaStore =
          JavaRuntimeStore(scanRoots: const <String>[], hostArch: JavaArch.arm64);
      final GlobalSettingsStore settings = GlobalSettingsStore();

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
              javaRuntime: javaStore,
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

      final Finder entry = find.byKey(const Key('settings-open-java-runtime'));
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(JavaRuntimePage), findsOneWidget);
      expect(find.text('Java 运行时管理'), findsOneWidget);
    });
  });
}