import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/models/graphics_backend.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/graphics_backend_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/services/graphics_rules.dart';
import 'package:aggregation_ui_prototype/services/vulkan_capability.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/graphics_backend_store.dart';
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

const VulkanCapabilityReport _emptyReport =
    VulkanCapabilityReport(probeName: '测试探测');

const VulkanCapabilityReport _driverReport = VulkanCapabilityReport(
  loaderPaths: <String>['/system/lib64/libvulkan.so'],
  icdDirectories: <String>['/vendor/etc/vulkan/icd.d'],
  icds: <VulkanIcdEntry>[
    VulkanIcdEntry(
      jsonPath: '/vendor/etc/vulkan/icd.d/a.json',
      libraryPath: '/vendor/lib64/libvulkan.so',
      apiVersion: '1.1.6',
      libraryExists: true,
      readable: true,
    ),
  ],
  status: VulkanLoaderStatus.driverPresent,
  apiVersion: '1.1.6',
  apiVersionNumber: 1001006,
  probeName: '测试探测',
);

const VulkanCapabilityReport _lowApiReport = VulkanCapabilityReport(
  loaderPaths: <String>['/system/lib64/libvulkan.so'],
  icds: <VulkanIcdEntry>[
    VulkanIcdEntry(
      jsonPath: '/vendor/etc/vulkan/icd.d/a.json',
      libraryPath: '/vendor/lib64/libvulkan.so',
      apiVersion: '1.0.0',
      libraryExists: true,
      readable: true,
    ),
  ],
  status: VulkanLoaderStatus.driverPresent,
  apiVersion: '1.0.0',
  apiVersionNumber: 1000000,
  probeName: '测试探测',
);

class _FakeProbe extends VulkanCapabilityProbe {
  const _FakeProbe(this.report);

  final VulkanCapabilityReport report;

  @override
  String get probeName => '假探测';

  @override
  bool get canProbeDevice => false;

  @override
  VulkanCapabilityReport probe() => report;
}

class _ThrowingProbe extends VulkanCapabilityProbe {
  const _ThrowingProbe();

  @override
  String get probeName => '会抛异常的探测';

  @override
  bool get canProbeDevice => false;

  @override
  VulkanCapabilityReport probe() {
    throw StateError('探测炸了');
  }
}

List<String> _codes(List<GraphicsIssue> issues) =>
    <String>[for (final GraphicsIssue issue in issues) issue.code];

Future<void> _pumpPage(
  WidgetTester tester,
  GraphicsBackendStore store, {
  List<MinecraftInstance> instances = const <MinecraftInstance>[],
}) async {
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
      home: GraphicsBackendPage(store: store, instances: instances),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('GraphicsPlane', () {
    test('keeps the three planes separate', () {
      expect(GraphicsPlane.unset.needsVulkan, isFalse);
      expect(GraphicsPlane.openglNative.needsVulkan, isFalse);
      expect(GraphicsPlane.vulkanNative.needsVulkan, isTrue);
      expect(GraphicsPlane.glToVulkan.needsVulkan, isTrue);

      expect(GraphicsPlane.glToVulkan.needsTranslationLayer, isTrue);
      expect(GraphicsPlane.vulkanNative.needsTranslationLayer, isFalse);
      expect(GraphicsPlane.openglNative.needsTranslationLayer, isFalse);
      expect(GraphicsPlane.unset.needsTranslationLayer, isFalse);

      expect(GraphicsPlane.vulkanNative.isNativeVulkan, isTrue);
      expect(GraphicsPlane.glToVulkan.isNativeVulkan, isFalse);

      expect(GraphicsPlane.unset.isChosen, isFalse);
      expect(GraphicsPlane.openglNative.isChosen, isTrue);
    });

    test('GraphicAvailability has no ready value', () {
      expect(
        <String>[
          for (final GraphicAvailability value in GraphicAvailability.values)
            value.name,
        ],
        <String>['unknown', 'unverified', 'unsupported', 'unavailable'],
      );
    });
  });

  group('GraphicsConfiguration', () {
    test('summary never claims a working plane', () {
      expect(
        const GraphicsConfiguration().summary,
        '未选择图形平面',
      );
      expect(
        const GraphicsConfiguration(plane: GraphicsPlane.openglNative).summary,
        'OpenGL 原生直通',
      );
      expect(
        const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative).summary,
        'Vulkan 原生直通',
      );
      expect(
        const GraphicsConfiguration(plane: GraphicsPlane.glToVulkan).summary,
        'OpenGL → Vulkan 转译（转译层：未选择转译层）',
      );
      expect(
        const GraphicsConfiguration(
          plane: GraphicsPlane.glToVulkan,
          translationLayerId: 'zink',
        ).summary,
        'OpenGL → Vulkan 转译（转译层：zink）',
      );
    });

    test('copyWith keeps the layer id unless replaced', () {
      const GraphicsConfiguration base = GraphicsConfiguration(
        plane: GraphicsPlane.glToVulkan,
        translationLayerId: 'zink',
      );
      expect(base.copyWith(plane: GraphicsPlane.vulkanNative).translationLayerId,
          'zink');
      expect(base.copyWith(translationLayerId: ''),
          const GraphicsConfiguration(plane: GraphicsPlane.glToVulkan));
      expect(base == base.copyWith(), isTrue);
      expect(base.hashCode, base.copyWith().hashCode);
    });
  });

  group('VulkanCapabilityReport', () {
    test('encodeApiVersion parses and rejects', () {
      expect(VulkanCapabilityReport.encodeApiVersion('1.1.6'), 1001006);
      expect(VulkanCapabilityReport.encodeApiVersion('1.3.0'), 1003000);
      expect(VulkanCapabilityReport.encodeApiVersion(' 1.2 '), 1002000);
      expect(VulkanCapabilityReport.encodeApiVersion(''), 0);
      expect(VulkanCapabilityReport.encodeApiVersion('x.y.z'), 0);
      expect(VulkanCapabilityReport.encodeApiVersion('0.0.0'), 0);
      expect(VulkanCapabilityReport.vulkan11Number, 1001000);
    });

    test('derived fields of an empty report', () {
      expect(_emptyReport.hasLoader, isFalse);
      expect(_emptyReport.hasDriverLibrary, isFalse);
      expect(_emptyReport.statusLabel, '尚未探测（本机未验证）');
      expect(_emptyReport.deviceVerified, isFalse);
    });

    test('derived fields of a driver report', () {
      expect(_driverReport.hasLoader, isTrue);
      expect(_driverReport.hasDriverLibrary, isTrue);
      expect(_driverReport.driverLibraries, <String>['/vendor/lib64/libvulkan.so']);
      expect(_driverReport.statusLabel, '找到 loader 与驱动库（本机未验证）');
      expect(_driverReport.deviceVerified, isFalse);
      expect(_driverReport.icds.first.shortName, 'a.json');
      expect(
        _driverReport.icds.first.summary,
        '/vendor/lib64/libvulkan.so · api_version=1.1.6 · 驱动库存在',
      );
    });

    test('icd summary handles missing fields', () {
      const VulkanIcdEntry entry = VulkanIcdEntry(jsonPath: '/x/b.json');
      expect(entry.shortName, 'b.json');
      expect(
        entry.summary,
        '未声明 library_path · api_version=未声明 api_version · 驱动库不存在',
      );
      expect(const VulkanIcdEntry().shortName, '（未知 ICD）');
    });
  });

  group('FileSystemVulkanCapabilityProbe', () {
    test('loader only → loaderOnly', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_a');
      addTearDown(() => dir.deleteSync(recursive: true));
      final File loader = File('${dir.path}/libvulkan.so')
        ..writeAsStringSync('not a real library');

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>[loader.path],
        icdDirectories: <String>['${dir.path}/missing_icd_dir'],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.status, VulkanLoaderStatus.loaderOnly);
      expect(report.hasLoader, isTrue);
      expect(report.loaderPaths, <String>[loader.path]);
      expect(report.icdDirectories, isEmpty);
      expect(report.icds, isEmpty);
      expect(report.hasDriverLibrary, isFalse);
      expect(report.apiVersionNumber, 0);
      expect(report.deviceVerified, isFalse);
      expect(
        report.notes.any((String note) => note.contains('ICD 目录不存在或不可读')),
        isTrue,
      );
      expect(
        report.notes.any((String note) => note.contains('找到部分 Vulkan 文件')),
        isTrue,
      );
      expect(probe.canProbeDevice, isFalse);
      expect(probe.probeName.contains('文件系统'), isTrue);
    });

    test('nothing found → loaderMissing', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_b');
      addTearDown(() => dir.deleteSync(recursive: true));

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>['${dir.path}/nope/libvulkan.so'],
        icdDirectories: <String>['${dir.path}/nope/icd.d'],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.status, VulkanLoaderStatus.loaderMissing);
      expect(report.hasLoader, isFalse);
      expect(report.icds, isEmpty);
      expect(
        report.notes.any((String note) => note.contains('未找到 loader')),
        isTrue,
      );
      expect(report.deviceVerified, isFalse);
    });

    test('loader + icd json pointing at a real library → driverPresent', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_c');
      addTearDown(() => dir.deleteSync(recursive: true));
      final File loader = File('${dir.path}/libvulkan.so')
        ..writeAsStringSync('loader');
      final File driver = File('${dir.path}/libmali_vulkan.so')
        ..writeAsStringSync('driver');
      final Directory icdDir = Directory('${dir.path}/icd.d')..createSync();
      File('${icdDir.path}/x.json').writeAsStringSync(
        '{"file_format_version":"1.0.0","ICD":{'
        '"library_path":"${driver.path}","api_version":"1.1.6"}}',
      );
      // A non-json sibling must be ignored.
      File('${icdDir.path}/readme.txt').writeAsStringSync('ignore me');

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>[loader.path],
        icdDirectories: <String>[icdDir.path],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.status, VulkanLoaderStatus.driverPresent);
      expect(report.hasDriverLibrary, isTrue);
      expect(report.driverLibraries, <String>[driver.path]);
      expect(report.apiVersion, '1.1.6');
      expect(report.apiVersionNumber, 1001006);
      expect(report.icdDirectories, <String>[icdDir.path]);
      expect(report.icds, hasLength(1));
      expect(report.icds.first.readable, isTrue);
      expect(report.icds.first.libraryExists, isTrue);
      expect(report.icds.first.shortName, 'x.json');
      expect(report.deviceVerified, isFalse);
      expect(
        report.notes.any(
          (String note) => note.contains('驱动库存在不等于设备能创建 Vulkan 实例'),
        ),
        isTrue,
      );
    });

    test('a json without library_path is reported, not trusted', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_d');
      addTearDown(() => dir.deleteSync(recursive: true));
      final Directory icdDir = Directory('${dir.path}/icd.d')..createSync();
      File('${icdDir.path}/broken.json').writeAsStringSync('this is not json');

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>['${dir.path}/nope/libvulkan.so'],
        icdDirectories: <String>[icdDir.path],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.icds, hasLength(1));
      expect(report.icds.first.readable, isTrue);
      expect(report.icds.first.libraryPath, '');
      expect(report.icds.first.libraryExists, isFalse);
      expect(report.status, VulkanLoaderStatus.loaderOnly);
      expect(
        report.notes.any((String note) => note.contains('ICD 缺少 library_path')),
        isTrue,
      );
    });

    test('a relative library_path skips the existence check', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_e');
      addTearDown(() => dir.deleteSync(recursive: true));
      final Directory icdDir = Directory('${dir.path}/icd.d')..createSync();
      File('${icdDir.path}/rel.json').writeAsStringSync(
        '{"ICD":{"library_path":"libvulkan.so","api_version":"1.3.0"}}',
      );

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>['${dir.path}/nope/libvulkan.so'],
        icdDirectories: <String>[icdDir.path],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.icds.first.libraryPath, 'libvulkan.so');
      expect(report.icds.first.libraryExists, isFalse);
      expect(report.hasDriverLibrary, isFalse);
      expect(
        report.notes.any(
          (String note) => note.contains('library_path 不是绝对路径'),
        ),
        isTrue,
      );
      // The declared api_version is still parsed, it is only a declaration.
      expect(report.apiVersion, '1.3.0');
      expect(report.apiVersionNumber, 1003000);
      expect(report.deviceVerified, isFalse);
    });

    test('an absolute library_path that is missing is reported', () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_f');
      addTearDown(() => dir.deleteSync(recursive: true));
      final Directory icdDir = Directory('${dir.path}/icd.d')..createSync();
      File('${icdDir.path}/gone.json').writeAsStringSync(
        '{"ICD":{"library_path":"${dir.path}/gone/libvulkan.so",'
        '"api_version":"1.1.0"}}',
      );

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: <String>['${dir.path}/nope/libvulkan.so'],
        icdDirectories: <String>[icdDir.path],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(report.icds.first.libraryExists, isFalse);
      expect(report.hasDriverLibrary, isFalse);
      expect(
        report.notes.any((String note) => note.contains('驱动库不存在')),
        isTrue,
      );
    });

    test('entries are sorted by json path and the highest api version wins',
        () {
      final Directory dir = Directory.systemTemp.createTempSync('vk_probe_g');
      addTearDown(() => dir.deleteSync(recursive: true));
      final Directory icdDir = Directory('${dir.path}/icd.d')..createSync();
      File('${icdDir.path}/b.json').writeAsStringSync(
        '{"ICD":{"library_path":"/nope/b.so","api_version":"1.3.0"}}',
      );
      File('${icdDir.path}/a.json').writeAsStringSync(
        '{"ICD":{"library_path":"/nope/a.so","api_version":"1.0.0"}}',
      );

      final FileSystemVulkanCapabilityProbe probe =
          FileSystemVulkanCapabilityProbe(
        loaderCandidates: const <String>[],
        icdDirectories: <String>[icdDir.path],
      );
      final VulkanCapabilityReport report = probe.probe();

      expect(
        <String>[for (final VulkanIcdEntry e in report.icds) e.shortName],
        <String>['a.json', 'b.json'],
      );
      expect(report.apiVersion, '1.3.0');
      expect(report.apiVersionNumber, 1003000);
    });
  });

  group('GraphicsRuleEngine', () {
    test('unset plane returns only the unset issue', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration: const GraphicsConfiguration(),
        report: _emptyReport,
        backend: GraphicsBackend.vulkan,
        strategy: VulkanStrategy.off,
      );
      expect(_codes(issues), <String>['plane.unset']);
      expect(issues.single.blocking, isTrue);
    });

    test('opengl plane only warns that it is unverified', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
        report: _emptyReport,
      );
      expect(_codes(issues), <String>['plane.opengl.unverified']);
      expect(issues.single.blocking, isFalse);
      expect(issues.single.message.contains('未创建 GL 上下文'), isTrue);
    });

    test('vulkan plane without a probe run reports the unknown driver', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        report: _emptyReport,
      );
      expect(
        _codes(issues),
        <String>['vulkan.driverMissing', 'vulkan.unverified'],
      );
      expect(issues.first.blocking, isTrue);
      expect(issues.first.message.contains('尚未运行 Vulkan 文件探测'), isTrue);
      expect(
        issues.last.message.contains('未调用 vkCreateInstance'),
        isTrue,
      );
    });

    test('vulkan plane with a located driver still stays unverified', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        report: _driverReport,
      );
      expect(_codes(issues), <String>['vulkan.unverified']);
      expect(issues.single.blocking, isFalse);
    });

    test('a too low declared api version is blocking', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        report: _lowApiReport,
      );
      expect(_codes(issues), <String>['vulkan.api.tooLow', 'vulkan.unverified']);
      expect(issues.first.blocking, isTrue);
      expect(issues.first.message.contains('1.0.0'), isTrue);
      expect(issues.first.message.contains('1.1.0'), isTrue);
    });

    test('translation plane needs a layer and is never native Vulkan', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.glToVulkan),
        report: _driverReport,
      );
      expect(
        _codes(issues),
        <String>[
          'vulkan.unverified',
          'plane.translation.layerMissing',
          'plane.translation.notNativeVulkan',
        ],
      );
      expect(
        issues
            .firstWhere((GraphicsIssue i) =>
                i.code == 'plane.translation.layerMissing')
            .blocking,
        isTrue,
      );
      expect(
        issues
            .firstWhere((GraphicsIssue i) =>
                i.code == 'plane.translation.notNativeVulkan')
            .blocking,
        isFalse,
      );
    });

    test('an unknown layer id is reported as unknown', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration: const GraphicsConfiguration(
          plane: GraphicsPlane.glToVulkan,
          translationLayerId: 'ghost',
        ),
        report: _driverReport,
        translationLayers: const <TranslationLayerEntry>[
          TranslationLayerEntry(id: 'zink', label: 'Zink'),
        ],
      );
      expect(
        _codes(issues).contains('plane.translation.layerUnknown'),
        isTrue,
      );
      expect(issues.any((GraphicsIssue i) => i.message.contains('ghost')), isTrue);
    });

    test('a registered but unavailable layer is blocking', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration: const GraphicsConfiguration(
          plane: GraphicsPlane.glToVulkan,
          translationLayerId: 'zink',
        ),
        report: _driverReport,
        translationLayers: const <TranslationLayerEntry>[
          TranslationLayerEntry(
            id: 'zink',
            label: 'Zink',
            source: '本地目录',
          ),
        ],
      );
      final GraphicsIssue unavailable = issues.firstWhere(
        (GraphicsIssue i) => i.code == 'plane.translation.layerUnavailable',
      );
      expect(unavailable.blocking, isTrue);
      expect(unavailable.message.contains('本地目录'), isTrue);
    });

    test('an available layer clears the layer issues', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration: const GraphicsConfiguration(
          plane: GraphicsPlane.glToVulkan,
          translationLayerId: 'zink',
        ),
        report: _driverReport,
        translationLayers: const <TranslationLayerEntry>[
          TranslationLayerEntry(id: 'zink', label: 'Zink', available: true),
        ],
      );
      expect(
        _codes(issues),
        <String>['vulkan.unverified', 'plane.translation.notNativeVulkan'],
      );
    });

    test('strategy off conflicts with a Vulkan plane', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        report: _driverReport,
        strategy: VulkanStrategy.off,
      );
      expect(_codes(issues).contains('strategy.conflict'), isTrue);
      expect(_codes(issues).contains('strategy.mismatch'), isFalse);
      expect(
        issues
            .firstWhere((GraphicsIssue i) => i.code == 'strategy.conflict')
            .blocking,
        isTrue,
      );
    });

    test('strategy off is fine for the OpenGL plane', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
        report: _emptyReport,
        strategy: VulkanStrategy.off,
      );
      expect(_codes(issues), <String>['plane.opengl.unverified']);
    });

    test('strategy translation mismatches the vulkan plane', () {
      final List<GraphicsIssue> issues = GraphicsRuleEngine.check(
        configuration:
            const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        report: _driverReport,
        strategy: VulkanStrategy.translation,
      );
      final GraphicsIssue mismatch = issues.firstWhere(
        (GraphicsIssue i) => i.code == 'strategy.mismatch',
      );
      expect(mismatch.blocking, isFalse);
      expect(mismatch.message.contains('不一致'), isTrue);
    });

    test('systemDriver fits both native planes', () {
      for (final GraphicsPlane plane in <GraphicsPlane>[
        GraphicsPlane.openglNative,
        GraphicsPlane.vulkanNative,
      ]) {
        final List<String> codes = _codes(
          GraphicsRuleEngine.check(
            configuration: GraphicsConfiguration(plane: plane),
            report: _driverReport,
            strategy: VulkanStrategy.systemDriver,
          ),
        );
        expect(codes.any((String c) => c.startsWith('strategy.')), isFalse);
      }
    });

    test('backend mismatch follows the plane', () {
      final List<String> openGlWithVulkan = _codes(
        GraphicsRuleEngine.check(
          configuration:
              const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
          report: _emptyReport,
          backend: GraphicsBackend.vulkan,
        ),
      );
      expect(openGlWithVulkan.contains('backend.mismatch'), isTrue);

      final List<String> vulkanWithGl = _codes(
        GraphicsRuleEngine.check(
          configuration:
              const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
          report: _driverReport,
          backend: GraphicsBackend.openglEs,
        ),
      );
      expect(vulkanWithGl.contains('backend.mismatch'), isTrue);

      // The translation plane accepts either mapping but is still not native
      // Vulkan.
      for (final GraphicsBackend backend in <GraphicsBackend>[
        GraphicsBackend.vulkan,
        GraphicsBackend.openglEs,
      ]) {
        final List<String> translation = _codes(
          GraphicsRuleEngine.check(
            configuration:
                const GraphicsConfiguration(plane: GraphicsPlane.glToVulkan),
            report: _driverReport,
            backend: backend,
          ),
        );
        expect(translation.contains('backend.mismatch'), isFalse);
        expect(
          translation.contains('plane.translation.notNativeVulkan'),
          isTrue,
        );
      }

      final List<String> matching = _codes(
        GraphicsRuleEngine.check(
          configuration:
              const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
          report: _driverReport,
          backend: GraphicsBackend.vulkan,
        ),
      );
      expect(matching.contains('backend.mismatch'), isFalse);
    });
  });

  group('GraphicsValidationResult', () {
    test('summaries', () {
      expect(
        const GraphicsValidationResult(<GraphicsIssue>[]).summary,
        '配置自洽，无规则问题（本机未验证）',
      );
      const GraphicsValidationResult hints = GraphicsValidationResult(
        <GraphicsIssue>[
          GraphicsIssue('a', 'a'),
          GraphicsIssue('b', 'b'),
        ],
      );
      expect(hints.summary, '有 2 项提示，无阻断问题');
      expect(hints.blockingCount, 0);

      const GraphicsValidationResult blocking = GraphicsValidationResult(
        <GraphicsIssue>[
          GraphicsIssue('a', 'a', blocking: true),
          GraphicsIssue('b', 'b'),
        ],
      );
      expect(blocking.hasBlocking, isTrue);
      expect(blocking.blockingCount, 1);
      expect(blocking.hintCount, 1);
      expect(blocking.summary, '存在 1 项阻断问题');
    });
  });

  group('GraphicsBackendStore', () {
    test('starts empty and unknown', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);

      expect(store.global, const GraphicsConfiguration());
      expect(store.backend, GraphicsBackend.unset);
      expect(store.strategy, VulkanStrategy.unset);
      expect(store.report.status, VulkanLoaderStatus.unknown);
      expect(store.report.deviceVerified, isFalse);
      expect(store.report.probeName, store.probe.probeName);
      expect(store.translationLayers, isEmpty);
      expect(store.hasTranslationLayers, isFalse);
      expect(store.lastError, isNull);
      expect(store.instanceIds, isEmpty);
    });

    test('setGlobal drops a layer id on non translation planes', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      int notifications = 0;
      store.addListener(() => notifications++);

      expect(
        store.setGlobal(
          const GraphicsConfiguration(
            plane: GraphicsPlane.vulkanNative,
            translationLayerId: 'zink',
          ),
        ),
        isTrue,
      );
      expect(store.global.plane, GraphicsPlane.vulkanNative);
      expect(store.global.translationLayerId, '');
      expect(notifications, 1);

      store.setGlobal(
        const GraphicsConfiguration(
          plane: GraphicsPlane.glToVulkan,
          translationLayerId: '  zink  ',
        ),
      );
      expect(store.global.translationLayerId, 'zink');
      expect(notifications, 2);
      expect(store.lastError, isNull);
    });

    test('instance overrides with fallback and empty id rejection', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      store.setGlobal(
        const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
      );

      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(
        store.configurationForInstance('inst-1'),
        const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
      );

      expect(
        store.setInstanceConfiguration(
          '   ',
          const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
        ),
        isFalse,
      );
      expect(store.lastError, '实例标识不能为空');
      expect(store.instanceIds, isEmpty);

      expect(
        store.setInstanceConfiguration(
          ' inst-1 ',
          const GraphicsConfiguration(
            plane: GraphicsPlane.glToVulkan,
            translationLayerId: 'zink',
          ),
        ),
        isTrue,
      );
      expect(store.lastError, isNull);
      expect(store.hasInstanceOverride('inst-1'), isTrue);
      expect(store.instanceIds, <String>['inst-1']);
      expect(
        store.configurationForInstance('inst-1').translationLayerId,
        'zink',
      );
      // The global default is untouched.
      expect(store.global.plane, GraphicsPlane.openglNative);

      // `null` clears the override.
      expect(store.setInstanceConfiguration('inst-1', null), isTrue);
      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(
        store.configurationForInstance('inst-1').plane,
        GraphicsPlane.openglNative,
      );
    });

    test('clearInstanceOverride only notifies when something was removed', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      store.setInstanceConfiguration(
        'inst-1',
        const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
      );
      int notifications = 0;
      store.addListener(() => notifications++);

      store.clearInstanceOverride('missing');
      expect(notifications, 0);
      expect(store.hasInstanceOverride('inst-1'), isTrue);

      store.clearInstanceOverride('inst-1');
      expect(notifications, 1);
      expect(store.hasInstanceOverride('inst-1'), isFalse);
    });

    test('resetGlobal goes back to unset', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      store.setGlobal(
        const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
      );
      store.resetGlobal();
      expect(store.global, const GraphicsConfiguration());
      expect(store.global.plane, GraphicsPlane.unset);
    });

    test('exposed maps and layers are unmodifiable', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      expect(
        () => store.translationLayers
            .add(const TranslationLayerEntry(id: 'x', label: 'x')),
        throwsUnsupportedError,
      );
      expect(
        () => store.instanceConfigurations['x'] = const GraphicsConfiguration(),
        throwsUnsupportedError,
      );
    });

    test('reprobe uses the injected probe result', () {
      final GraphicsBackendStore store =
          GraphicsBackendStore(probe: const _FakeProbe(_driverReport));
      addTearDown(store.dispose);
      expect(store.report.status, VulkanLoaderStatus.unknown);

      final VulkanCapabilityReport report = store.reprobe();
      expect(report.status, VulkanLoaderStatus.driverPresent);
      expect(store.report.status, VulkanLoaderStatus.driverPresent);
      expect(store.report.deviceVerified, isFalse);
      expect(store.lastError, isNull);
    });

    test('a throwing probe falls back to an empty report with a note', () {
      final GraphicsBackendStore store =
          GraphicsBackendStore(probe: const _ThrowingProbe());
      addTearDown(store.dispose);

      final VulkanCapabilityReport report = store.reprobe();
      expect(report.status, VulkanLoaderStatus.unknown);
      expect(report.deviceVerified, isFalse);
      expect(report.loaderPaths, isEmpty);
      expect(report.icds, isEmpty);
      expect(report.probeName, '会抛异常的探测');
      expect(report.notes, hasLength(1));
      expect(report.notes.first.contains('Vulkan 文件探测抛出异常'), isTrue);
      expect(store.lastError?.contains('Vulkan 文件探测失败'), isTrue);
      // The rules must not read a failed probe as a passing one.
      store.setGlobal(
        const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
      );
      expect(store.validateGlobal().hasBlocking, isTrue);
    });

    test('validate delegates to the rule engine', () {
      final GraphicsBackendStore store = GraphicsBackendStore(
        backend: GraphicsBackend.vulkan,
        strategy: VulkanStrategy.off,
      );
      addTearDown(store.dispose);

      final GraphicsValidationResult unset = store.validateGlobal();
      expect(_codes(unset.issues), <String>['plane.unset']);
      expect(unset.summary, '存在 1 项阻断问题');

      store.setGlobal(
        const GraphicsConfiguration(plane: GraphicsPlane.vulkanNative),
      );
      final GraphicsValidationResult vulkan = store.validateGlobal();
      expect(_codes(vulkan.issues).contains('strategy.conflict'), isTrue);
      expect(
        store.validateForInstance('missing').issues.length,
        vulkan.issues.length,
      );

      store.setInstanceConfiguration(
        'inst-1',
        const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
      );
      final GraphicsValidationResult instance = store.validateForInstance('inst-1');
      // 实例选择 OpenGL 原生平面，但 store 注入的 backend 仍是 vulkan，
      // 因此规则引擎同时给出 backend.mismatch 提示（非阻断）。
      expect(
        _codes(instance.issues),
        <String>['plane.opengl.unverified', 'backend.mismatch'],
      );
    });

    test('availabilityFor never returns a ready verdict', () {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);

      expect(store.availabilityFor(GraphicsPlane.unset),
          GraphicAvailability.unknown);
      expect(store.availabilityFor(GraphicsPlane.openglNative),
          GraphicAvailability.unverified);
      expect(store.availabilityFor(GraphicsPlane.vulkanNative),
          GraphicAvailability.unknown);
      expect(store.availabilityFor(GraphicsPlane.glToVulkan),
          GraphicAvailability.unsupported);
      expect(store.allAvailabilities, hasLength(4));
      expect(
        store.allAvailabilities
            .any((GraphicAvailability a) => a.name == 'ready'),
        isFalse,
      );
    });

    test('availability for the vulkan plane follows the probe report', () {
      final GraphicsBackendStore store = GraphicsBackendStore(
        probe: const _FakeProbe(_driverReport),
      );
      addTearDown(store.dispose);
      expect(store.availabilityFor(GraphicsPlane.vulkanNative),
          GraphicAvailability.unknown);

      store.reprobe();
      expect(store.availabilityFor(GraphicsPlane.vulkanNative),
          GraphicAvailability.unverified);

      final GraphicsBackendStore noDriver = GraphicsBackendStore(
        probe: const _FakeProbe(
          VulkanCapabilityReport(
            status: VulkanLoaderStatus.loaderOnly,
            loaderPaths: <String>['/system/lib64/libvulkan.so'],
            probeName: '测试探测',
          ),
        ),
      );
      addTearDown(noDriver.dispose);
      noDriver.reprobe();
      expect(noDriver.availabilityFor(GraphicsPlane.vulkanNative),
          GraphicAvailability.unsupported);
    });

    test('translation plane availability follows the layer catalog', () {
      final GraphicsBackendStore empty = GraphicsBackendStore();
      addTearDown(empty.dispose);
      expect(empty.availabilityFor(GraphicsPlane.glToVulkan),
          GraphicAvailability.unsupported);

      final GraphicsBackendStore registered = GraphicsBackendStore(
        translationLayers: const <TranslationLayerEntry>[
          TranslationLayerEntry(id: 'zink', label: 'Zink'),
        ],
      );
      addTearDown(registered.dispose);
      expect(registered.hasTranslationLayers, isTrue);
      expect(registered.availabilityFor(GraphicsPlane.glToVulkan),
          GraphicAvailability.unavailable);

      final GraphicsBackendStore verified = GraphicsBackendStore(
        translationLayers: const <TranslationLayerEntry>[
          TranslationLayerEntry(id: 'zink', label: 'Zink', available: true),
        ],
      );
      addTearDown(verified.dispose);
      expect(verified.availabilityFor(GraphicsPlane.glToVulkan),
          GraphicAvailability.unverified);
    });
  });

  group('GraphicsBackendPage', () {
    testWidgets('shows the three planes and never claims a working backend',
        (WidgetTester tester) async {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      expect(find.textContaining('三平面分离与只读文件探测'), findsOneWidget);
      expect(find.text('未接入图形后端切换'), findsOneWidget);
      expect(find.byKey(const Key('graphics-plane-unset')), findsOneWidget);
      expect(find.byKey(const Key('graphics-plane-openglNative')), findsOneWidget);
      expect(find.byKey(const Key('graphics-plane-vulkanNative')), findsOneWidget);
      expect(find.byKey(const Key('graphics-plane-glToVulkan')), findsOneWidget);
      // No instance list was passed, so no fake rows either.
      expect(find.byKey(const Key('graphics-target-select')), findsNothing);
      expect(find.textContaining('未传入实例列表'), findsOneWidget);
      expect(find.textContaining('本机没有注册任何可用转译层'), findsOneWidget);
      expect(find.textContaining('结论：存在 1 项阻断问题'), findsOneWidget);
      expect(find.textContaining('【阻断】尚未选择图形平面'), findsOneWidget);
      expect(find.textContaining('本机未验证'), findsWidgets);
    });

    testWidgets('selecting a plane writes the store and re-runs the rules',
        (WidgetTester tester) async {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      final Finder vulkan = find.byKey(const Key('graphics-plane-vulkanNative'));
      await tester.ensureVisible(vulkan);
      await tester.pumpAndSettle();
      await tester.tap(vulkan);
      await tester.pumpAndSettle();

      expect(store.global.plane, GraphicsPlane.vulkanNative);
      expect(find.textContaining('当前选择：Vulkan 原生直通'), findsOneWidget);
      expect(
        find.textContaining('【阻断】尚未运行 Vulkan 文件探测'),
        findsOneWidget,
      );

      final Finder translation = find.byKey(const Key('graphics-plane-glToVulkan'));
      await tester.ensureVisible(translation);
      await tester.pumpAndSettle();
      await tester.tap(translation);
      await tester.pumpAndSettle();

      expect(store.global.plane, GraphicsPlane.glToVulkan);
      expect(find.textContaining('当前转译层：未选择'), findsOneWidget);
      expect(find.textContaining('【阻断】未选择转译层'), findsOneWidget);

      final Finder openGl = find.byKey(const Key('graphics-plane-openglNative'));
      await tester.ensureVisible(openGl);
      await tester.pumpAndSettle();
      await tester.tap(openGl);
      await tester.pumpAndSettle();

      expect(store.global.plane, GraphicsPlane.openglNative);
      expect(store.global.translationLayerId, '');
      expect(find.textContaining('结论：有 1 项提示，无阻断问题'), findsOneWidget);
    });

    testWidgets('reprobe shows the first note and the reported status',
        (WidgetTester tester) async {
      const VulkanCapabilityReport report = VulkanCapabilityReport(
        loaderPaths: <String>['/system/lib64/libvulkan.so'],
        icds: <VulkanIcdEntry>[
          VulkanIcdEntry(
            jsonPath: '/vendor/etc/vulkan/icd.d/a.json',
            libraryPath: '/vendor/lib64/libvulkan.so',
            apiVersion: '1.1.6',
            libraryExists: true,
            readable: true,
          ),
        ],
        status: VulkanLoaderStatus.driverPresent,
        apiVersion: '1.1.6',
        apiVersionNumber: 1001006,
        notes: <String>['第一条备注'],
        probeName: '假探测',
      );
      final GraphicsBackendStore store =
          GraphicsBackendStore(probe: const _FakeProbe(report));
      addTearDown(store.dispose);
      await _pumpPage(tester, store);

      expect(find.textContaining('状态：尚未探测（本机未验证）'), findsOneWidget);

      final Finder reprobe = find.byKey(const Key('graphics-reprobe'));
      await tester.ensureVisible(reprobe);
      await tester.pumpAndSettle();
      await tester.tap(reprobe);
      await tester.pumpAndSettle();

      expect(store.report.status, VulkanLoaderStatus.driverPresent);
      expect(
        find.textContaining('状态：找到 loader 与驱动库（本机未验证）'),
        findsOneWidget,
      );
      expect(find.textContaining('提示：第一条备注'), findsOneWidget);
      expect(find.textContaining('驱动库存在不等于设备能创建 Vulkan 实例'),
          findsWidgets);
      expect(find.textContaining('ICD 声明的最高 API 版本：1.1.6'), findsOneWidget);
    });

    testWidgets('instance target inherits and can be overridden then cleared',
        (WidgetTester tester) async {
      final GraphicsBackendStore store = GraphicsBackendStore();
      addTearDown(store.dispose);
      store.setGlobal(
        const GraphicsConfiguration(plane: GraphicsPlane.openglNative),
      );
      await _pumpPage(
        tester,
        store,
        instances: const <MinecraftInstance>[_instance],
      );

      final Finder select = find.byKey(const Key('graphics-target-select'));
      expect(select, findsOneWidget);
      expect(find.textContaining('正在编辑全局默认'), findsOneWidget);

      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('My World').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('「My World」当前继承全局默认'), findsOneWidget);
      expect(find.byKey(const Key('graphics-clear-override')), findsNothing);

      final Finder vulkan = find.byKey(const Key('graphics-plane-vulkanNative'));
      await tester.ensureVisible(vulkan);
      await tester.pumpAndSettle();
      await tester.tap(vulkan);
      await tester.pumpAndSettle();

      expect(store.hasInstanceOverride('inst-1'), isTrue);
      expect(
        store.configurationForInstance('inst-1').plane,
        GraphicsPlane.vulkanNative,
      );
      expect(store.global.plane, GraphicsPlane.openglNative);
      expect(find.textContaining('「My World」已有独立覆盖'), findsOneWidget);

      final Finder clear = find.byKey(const Key('graphics-clear-override'));
      expect(clear, findsOneWidget);
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(find.textContaining('「My World」当前继承全局默认'), findsOneWidget);
      expect(find.textContaining('当前选择：OpenGL 原生直通'), findsOneWidget);
    });

    testWidgets('graphics category opens the dedicated page',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final GlobalSettingsStore settings = GlobalSettingsStore();
      addTearDown(settings.dispose);
      final GraphicsBackendStore graphicsStore = GraphicsBackendStore();
      addTearDown(graphicsStore.dispose);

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
              graphicsBackend: graphicsStore,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder tile =
          find.byKey(SettingsPage.categoryKey(GlobalSettingsCategory.graphics));
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.textContaining('图形平面：未选择图形平面'), findsOneWidget);
      expect(find.textContaining('转译层：0 个'), findsOneWidget);

      final Finder entry =
          find.byKey(const Key('settings-open-graphics-backend'));
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(GraphicsBackendPage), findsOneWidget);
      expect(find.textContaining('未接入图形后端切换'), findsWidgets);
      expect(find.byKey(const Key('graphics-plane-glToVulkan')), findsOneWidget);
    });
  });
}