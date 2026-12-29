import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/models/driver_management.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/driver_management_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/services/driver_catalog.dart';
import 'package:aggregation_ui_prototype/services/driver_rules.dart';
import 'package:aggregation_ui_prototype/services/driver_scan.dart';
import 'package:aggregation_ui_prototype/state/driver_store.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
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

// ── 测试用清单条目（全部声明式，不来自设备检测） ────────────────────────────
const DriverCatalogEntry _cleanEntry = DriverCatalogEntry(
  id: 'clean',
  name: '干净条目',
  kernelInterface: DriverKernelInterface.kbase,
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _orderEntry = DriverCatalogEntry(
  id: 'order',
  name: '顺序条目',
  kernelInterface: DriverKernelInterface.kbase,
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.incompatible,
);
const DriverCatalogEntry _proprietaryEntry = DriverCatalogEntry(
  id: 'vendor-blob',
  name: '厂商专有驱动',
  origin: DriverOrigin.vendor,
  kernelInterface: DriverKernelInterface.kbase,
  licenseKind: DriverLicenseKind.proprietary,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _copyleftEntry = DriverCatalogEntry(
  id: 'gpl-driver',
  name: 'GPL 驱动',
  kernelInterface: DriverKernelInterface.kgsl,
  licenseKind: DriverLicenseKind.gpl2,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _unknownKernelEntry = DriverCatalogEntry(
  id: 'unknown-kernel',
  name: '未声明内核接口驱动',
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _unsupportedKernelEntry = DriverCatalogEntry(
  id: 'unsupported-kernel',
  name: '不支持内核接口驱动',
  kernelInterface: DriverKernelInterface.unsupported,
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _systemProvidedEntry = DriverCatalogEntry(
  id: 'system-provided',
  name: '随系统内核驱动',
  origin: DriverOrigin.system,
  kernelInterface: DriverKernelInterface.systemProvided,
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.declaredCompatible,
);
const DriverCatalogEntry _incompatibleEntry = DriverCatalogEntry(
  id: 'incompatible',
  name: '不兼容驱动',
  kernelInterface: DriverKernelInterface.kgsl,
  licenseKind: DriverLicenseKind.mit,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.incompatible,
);
const DriverCatalogEntry _unverifiedEntry = DriverCatalogEntry(
  id: 'unverified',
  name: '未验证驱动',
  kernelInterface: DriverKernelInterface.panfrost,
  licenseKind: DriverLicenseKind.apache2,
  licenseReviewed: true,
  userSpaceCompatibility: DriverCompatibility.unverified,
);
const DriverCatalogEntry _unreviewedEntry = DriverCatalogEntry(
  id: 'unreviewed',
  name: '未核查许可证驱动',
  kernelInterface: DriverKernelInterface.kbase,
  licenseKind: DriverLicenseKind.unreviewed,
);
const DriverCatalogEntry _unreviewedReviewedEntry = DriverCatalogEntry(
  id: 'unreviewed-reviewed',
  name: '声称已核查但仍未核查',
  licenseKind: DriverLicenseKind.unreviewed,
  licenseReviewed: true,
);
const DriverCatalogEntry _emptyEntry =
    DriverCatalogEntry(id: 'empty', name: '空条目');

const List<DriverCatalogEntry> _testCatalog = <DriverCatalogEntry>[
  _cleanEntry,
  _orderEntry,
  _proprietaryEntry,
  _copyleftEntry,
  _unknownKernelEntry,
  _unsupportedKernelEntry,
  _systemProvidedEntry,
  _incompatibleEntry,
  _unverifiedEntry,
  _unreviewedEntry,
  _unreviewedReviewedEntry,
];

/// 扫描报告：`clean` 的内核侧与用户空间都「找到了文件」。
const DriverScanReport _cleanReport = DriverScanReport(
  entries: <DriverScanEntry>[
    DriverScanEntry(
      driverId: 'clean',
      kernelPathsFound: <String>['/dev/mali0'],
      kernelPathsChecked: <String>['/dev/mali0'],
      userSpacePathsFound: <String>['/vendor/lib64/libGLES_mali.so'],
      userSpacePathsChecked: <String>['/vendor/lib64/libGLES_mali.so'],
    ),
  ],
  probeName: '测试扫描',
);

/// 扫描报告：唯一一条记录什么都没找到。
const DriverScanReport _nothingFoundReport = DriverScanReport(
  entries: <DriverScanEntry>[
    DriverScanEntry(
      driverId: 'order',
      kernelPathsChecked: <String>['/dev/mali0'],
      userSpacePathsChecked: <String>['/vendor/lib64/libGLES_mali.so'],
    ),
  ],
  probeName: '测试扫描',
);

/// 扫描报告：只找到内核侧，没有用户空间库。
const DriverScanReport _kernelOnlyReport = DriverScanReport(
  entries: <DriverScanEntry>[
    DriverScanEntry(
      driverId: 'clean',
      kernelPathsFound: <String>['/dev/mali0'],
      kernelPathsChecked: <String>['/dev/mali0'],
      userSpacePathsChecked: <String>['/vendor/lib64/libGLES_mali.so'],
    ),
  ],
  probeName: '测试扫描',
);

class _FakeProbe extends DriverProbe {
  const _FakeProbe(this.report);

  final DriverScanReport report;

  @override
  String get probeName => '假驱动探测';

  @override
  bool get canProbeDevice => false;

  @override
  DriverScanReport scan(List<DriverCatalogEntry> catalog) => report;
}

class _ThrowingProbe extends DriverProbe {
  const _ThrowingProbe();

  @override
  String get probeName => '会抛异常的驱动探测';

  @override
  bool get canProbeDevice => false;

  @override
  DriverScanReport scan(List<DriverCatalogEntry> catalog) =>
      throw StateError('探测失败');
}

Future<void> _pumpPage(
  WidgetTester tester,
  DriverStore store, {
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
      home: DriverManagementPage(store: store, instances: instances),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _codes(List<DriverIssue> issues) => <String>[
      for (final DriverIssue issue in issues) issue.code,
    ];

void main() {
  group('DriverKernelInterface', () {
    test('keeps exactly six interfaces', () {
      expect(
        DriverKernelInterface.values
            .map((DriverKernelInterface e) => e.name)
            .toSet(),
        <String>{
          'unknown',
          'kbase',
          'kgsl',
          'panfrost',
          'systemProvided',
          'unsupported',
        },
      );
    });

    test('isKnown only accepts the three interfaces the launcher knows', () {
      const Map<DriverKernelInterface, bool> expected =
          <DriverKernelInterface, bool>{
        DriverKernelInterface.unknown: false,
        DriverKernelInterface.kbase: true,
        DriverKernelInterface.kgsl: true,
        DriverKernelInterface.panfrost: true,
        DriverKernelInterface.systemProvided: false,
        DriverKernelInterface.unsupported: false,
      };
      expected.forEach((DriverKernelInterface key, bool value) {
        expect(key.isKnown, value, reason: key.name);
      });
    });

    test('every interface carries a label and a description', () {
      for (final DriverKernelInterface value in DriverKernelInterface.values) {
        expect(value.label.trim().isEmpty, isFalse, reason: value.name);
        expect(value.description.trim().isEmpty, isFalse, reason: value.name);
      }
    });
  });

  group('DriverLicenseKind', () {
    test('keeps exactly five license kinds', () {
      expect(
        DriverLicenseKind.values.map((DriverLicenseKind e) => e.name).toSet(),
        <String>{'gpl2', 'mit', 'apache2', 'proprietary', 'unreviewed'},
      );
    });

    test('only GPL-2.0 is treated as copyleft', () {
      expect(DriverLicenseKind.gpl2.isCopyleft, isTrue);
      expect(DriverLicenseKind.mit.isCopyleft, isFalse);
      expect(DriverLicenseKind.apache2.isCopyleft, isFalse);
      expect(DriverLicenseKind.proprietary.isCopyleft, isFalse);
      expect(DriverLicenseKind.unreviewed.isCopyleft, isFalse);
    });

    test('proprietary and unreviewed are not redistributable', () {
      expect(DriverLicenseKind.proprietary.isNonRedistributable, isTrue);
      expect(DriverLicenseKind.unreviewed.isNonRedistributable, isTrue);
      expect(DriverLicenseKind.mit.isNonRedistributable, isFalse);
      expect(DriverLicenseKind.apache2.isNonRedistributable, isFalse);
      expect(DriverLicenseKind.gpl2.isNonRedistributable, isFalse);
    });
  });

  group('DriverCompatibility', () {
    test('has no verified value', () {
      expect(
        DriverCompatibility.values
            .map((DriverCompatibility e) => e.name)
            .toSet(),
        <String>{
          'unknown',
          'unverified',
          'declaredCompatible',
          'incompatible',
        },
      );
    });

    test('only incompatible blocks; unknown and unverified stay unverified',
        () {
      expect(DriverCompatibility.incompatible.isBlocking, isTrue);
      expect(DriverCompatibility.unknown.isBlocking, isFalse);
      expect(DriverCompatibility.unverified.isBlocking, isFalse);
      expect(DriverCompatibility.declaredCompatible.isBlocking, isFalse);
      expect(DriverCompatibility.unknown.isUnverified, isTrue);
      expect(DriverCompatibility.unverified.isUnverified, isTrue);
      expect(DriverCompatibility.declaredCompatible.isUnverified, isFalse);
      expect(DriverCompatibility.incompatible.isUnverified, isFalse);
    });
  });

  group('DriverBindVerdict', () {
    test('has no active, applied or ready value', () {
      expect(
        DriverBindVerdict.values.map((DriverBindVerdict e) => e.name).toSet(),
        <String>{'unknown', 'unverified', 'unsupported', 'unavailable'},
      );
    });

    test('no verdict label claims the driver is in effect', () {
      for (final DriverBindVerdict value in DriverBindVerdict.values) {
        expect(value.label.contains('生效'), isFalse, reason: value.name);
      }
    });
  });

  group('DriverCatalogEntry', () {
    test('an unreviewed license always blocks, even when marked reviewed', () {
      expect(_unreviewedEntry.licenseBlocked, isTrue);
      expect(_unreviewedReviewedEntry.licenseBlocked, isTrue);
      expect(_cleanEntry.licenseBlocked, isFalse);
      expect(DriverCatalog.defaults[0].licenseBlocked, isTrue);
      expect(DriverCatalog.defaults[1].licenseBlocked, isTrue);
      expect(DriverCatalog.defaults[2].licenseBlocked, isFalse);
    });

    test('licenseLabel falls back to the kind label', () {
      expect(_cleanEntry.licenseLabel, 'MIT');
      const DriverCatalogEntry named = DriverCatalogEntry(
        id: 'x',
        name: 'x',
        licenseKind: DriverLicenseKind.mit,
        licenseName: 'MIT License',
        licenseReviewed: true,
      );
      expect(named.licenseLabel, 'MIT（MIT License）');
    });

    test('isSystemDriver follows the origin', () {
      expect(_systemProvidedEntry.isSystemDriver, isTrue);
      expect(_cleanEntry.isSystemDriver, isFalse);
    });

    test('summaries say what is missing instead of guessing', () {
      expect(
        _emptyEntry.kernelSummary,
        '未知内核接口 · 未声明内核模块名 · 未声明内核设备路径',
      );
      expect(
        _emptyEntry.userSpaceSummary,
        '未声明 ABI · 未知 · 未声明用户空间路径',
      );
    });

    test('summary never claims the driver is loaded or in effect', () {
      expect(
        _cleanEntry.summary,
        '干净条目 · 来源未知 · 许可证：MIT · 内核：Mali kbase',
      );
      expect(_unreviewedEntry.summary.contains('（未核查）'), isTrue);
      for (final DriverCatalogEntry entry in _testCatalog) {
        expect(entry.summary.contains('已生效'), isFalse, reason: entry.id);
        expect(entry.summary.contains('已加载'), isFalse, reason: entry.id);
      }
    });
  });

  group('DriverScanEntry and DriverScanReport', () {
    test('scan entry separates kernel and user space findings', () {
      const DriverScanEntry kernelOnly = DriverScanEntry(
        driverId: 'a',
        kernelPathsFound: <String>['/dev/mali0'],
        userSpacePathsChecked: <String>['/vendor/lib64/libGLES_mali.so'],
      );
      expect(kernelOnly.hasKernel, isTrue);
      expect(kernelOnly.hasUserSpace, isFalse);
      expect(kernelOnly.foundAny, isTrue);
      expect(kernelOnly.summary, '内核：/dev/mali0 · 用户空间：未找到');

      const DriverScanEntry moduleOnly = DriverScanEntry(
        driverId: 'b',
        kernelModulesFound: <String>['kgsl'],
      );
      expect(moduleOnly.hasKernel, isTrue);
      expect(moduleOnly.summary, '内核：kgsl · 用户空间：未找到');

      const DriverScanEntry nothing = DriverScanEntry(driverId: 'c');
      expect(nothing.hasKernel, isFalse);
      expect(nothing.hasUserSpace, isFalse);
      expect(nothing.foundAny, isFalse);
      expect(nothing.summary, '内核：未找到 · 用户空间：未找到');
    });

    test('report statusLabel has three states and never verifies the device',
        () {
      expect(const DriverScanReport().hasScanned, isFalse);
      expect(const DriverScanReport().statusLabel, '尚未扫描');
      expect(const DriverScanReport().deviceVerified, isFalse);

      expect(_nothingFoundReport.hasScanned, isTrue);
      expect(_nothingFoundReport.hasAnyDriver, isFalse);
      expect(_nothingFoundReport.statusLabel, '未找到任何驱动文件（本机未验证）');

      expect(_cleanReport.hasAnyDriver, isTrue);
      expect(_cleanReport.foundEntries.length, 1);
      expect(_cleanReport.statusLabel, '找到 1 项驱动文件（本机未验证）');
      expect(_cleanReport.deviceVerified, isFalse);
    });

    test('entryFor trims and ignores blank ids', () {
      expect(_cleanReport.entryFor('clean'), isNotNull);
      expect(_cleanReport.entryFor(' clean '), isNotNull);
      expect(_cleanReport.entryFor(''), isNull);
      expect(_cleanReport.entryFor('   '), isNull);
      expect(_cleanReport.entryFor('missing'), isNull);
    });
  });

  group('DriverBinding', () {
    test('empty id and the reserved system id both mean follow the system',
        () {
      expect(const DriverBinding().isSystem, isTrue);
      expect(
        const DriverBinding(driverId: DriverBinding.systemId).isSystem,
        isTrue,
      );
      expect(const DriverBinding(driverId: 'system').isSystem, isTrue);
      expect(const DriverBinding(driverId: 'mesa-panfrost').isSystem, isFalse);
    });

    test('summary always says 未加载，未生效 for a real driver', () {
      expect(const DriverBinding().summary, '跟随系统驱动（不替换）');
      expect(
        const DriverBinding(driverId: 'mesa-panfrost').summary,
        '绑定 mesa-panfrost（未加载，未生效）',
      );
    });

    test('copyWith keeps the other field and == compares both', () {
      const DriverBinding base = DriverBinding(driverId: 'a');
      const DriverBinding acked =
          DriverBinding(driverId: 'a', licenseAcknowledged: true);
      expect(base.copyWith(licenseAcknowledged: true), acked);
      expect(acked.copyWith(driverId: 'b').driverId, 'b');
      expect(acked.copyWith(driverId: 'b').licenseAcknowledged, isTrue);
      expect(base == base.copyWith(), isTrue);
      expect(base.hashCode, base.copyWith().hashCode);
      expect(base == acked, isFalse);
      expect(base == const DriverBinding(driverId: 'b'), isFalse);
    });
  });

  group('DriverValidationResult', () {
    test('counts blocking and hint issues and never claims success', () {
      const DriverValidationResult clean =
          DriverValidationResult(<DriverIssue>[]);
      expect(clean.hasIssues, isFalse);
      expect(clean.blockingCount, 0);
      expect(clean.summary, '配置自洽，无规则问题（本机未验证）');

      const DriverValidationResult blocking =
          DriverValidationResult(<DriverIssue>[
        DriverIssue(code: 'a', message: 'm', blocking: true),
        DriverIssue(code: 'b', message: 'm'),
      ]);
      expect(blocking.hasBlocking, isTrue);
      expect(blocking.blockingCount, 1);
      expect(blocking.hintCount, 1);
      expect(blocking.summary, '存在 1 项阻断问题');

      const DriverValidationResult hints = DriverValidationResult(<DriverIssue>[
        DriverIssue(code: 'a', message: 'm'),
        DriverIssue(code: 'b', message: 'm'),
      ]);
      expect(hints.hasBlocking, isFalse);
      expect(hints.hintCount, 2);
      expect(hints.summary, '有 2 项提示，无阻断问题');
    });
  });
  group('FileSystemDriverProbe', () {
    test('reads file existence only and never verifies the device', () {
      final Directory root = Directory.systemTemp.createTempSync('driver_probe');
      addTearDown(() => root.deleteSync(recursive: true));
      final Directory modules = Directory('${root.path}/sys_module')..createSync();
      Directory('${modules.path}/mali_kbase').createSync();
      final String devPath = '${root.path}/dev_mali0';
      File(devPath).writeAsStringSync('');

      final DriverCatalogEntry entry = DriverCatalogEntry(
        id: 'probe-entry',
        name: '探测条目',
        kernelInterface: DriverKernelInterface.kbase,
        kernelPathCandidates: <String>[devPath, '   ', '${root.path}/missing'],
        kernelModuleCandidates: <String>['mali_kbase', 'kgsl'],
        userSpacePathCandidates: <String>['${root.path}/libGLES_mali.so'],
      );
      final FileSystemDriverProbe probe =
          FileSystemDriverProbe(moduleRoot: modules.path);

      expect(probe.canProbeDevice, isFalse);
      expect(probe.probeName.contains('只读'), isTrue);

      final DriverScanReport report = probe.scan(<DriverCatalogEntry>[entry]);
      expect(report.deviceVerified, isFalse);
      expect(report.hasScanned, isTrue);
      expect(report.entries.length, 1);

      final DriverScanEntry scan = report.entries.single;
      expect(scan.driverId, 'probe-entry');
      expect(scan.kernelPathsFound, <String>[devPath]);
      expect(
        scan.kernelPathsChecked,
        <String>[devPath, '${root.path}/missing'],
      );
      expect(scan.kernelModulesFound, <String>['mali_kbase']);
      expect(scan.hasKernel, isTrue);
      expect(scan.userSpacePathsFound, isEmpty);
      expect(
        scan.userSpacePathsChecked,
        <String>['${root.path}/libGLES_mali.so'],
      );
      expect(scan.hasUserSpace, isFalse);
      expect(
        report.notes.contains('未找到内核模块目录：${modules.path}/kgsl'),
        isTrue,
      );
      expect(
        report.notes.last,
        '扫描只回答「文件在不在」，不回答「驱动能不能用」：本机未验证。',
      );
    });

    test('notes stay bounded by maxNotes', () {
      final Directory root =
          Directory.systemTemp.createTempSync('driver_probe_max');
      addTearDown(() => root.deleteSync(recursive: true));
      const DriverCatalogEntry entry = DriverCatalogEntry(
        id: 'two-modules',
        name: '双模块条目',
        kernelModuleCandidates: <String>['kgsl', 'mali'],
      );
      final FileSystemDriverProbe probe = FileSystemDriverProbe(
        moduleRoot: '${root.path}/sys_module',
        maxNotes: 1,
      );
      final DriverScanReport report = probe.scan(<DriverCatalogEntry>[entry]);
      expect(report.notes.length, 1);
      expect(
        report.notes.single,
        '未找到内核模块目录：${root.path}/sys_module/kgsl',
      );
      expect(report.deviceVerified, isFalse);
    });

    test('the default probe scans the built-in catalog safely', () {
      const FileSystemDriverProbe probe = FileSystemDriverProbe();
      final DriverScanReport report = probe.scan(DriverCatalog.defaults);
      expect(report.entries.length, 3);
      for (final DriverScanEntry entry in report.entries) {
        expect(entry.driverId.trim().isEmpty, isFalse);
      }
      expect(report.deviceVerified, isFalse);
      expect(report.probeName, probe.probeName);
      expect(report.statusLabel.endsWith('（本机未验证）'), isTrue);
    });
  });

  group('DriverCatalog', () {
    test('ships three declarative entries with stable ids', () {
      expect(DriverCatalog.defaults.length, 3);
      expect(
        DriverCatalog.defaults
            .map((DriverCatalogEntry e) => e.id)
            .toList(),
        <String>['mali-kbase', 'adreno-kgsl', 'mesa-panfrost'],
      );
    });

    test('entryFor never matches the reserved system id', () {
      expect(DriverCatalog.entryFor(DriverCatalog.defaults, 'system'), isNull);
      expect(DriverCatalog.entryFor(DriverCatalog.defaults, ''), isNull);
      expect(DriverCatalog.entryFor(DriverCatalog.defaults, '  '), isNull);
      expect(DriverCatalog.entryFor(DriverCatalog.defaults, 'ghost'), isNull);
      expect(
        DriverCatalog.entryFor(DriverCatalog.defaults, ' mesa-panfrost '),
        isNotNull,
      );
      expect(DriverCatalog.systemId, DriverBinding.systemId);
    });

    test('only the reviewed Mesa entry passes the license gate', () {
      final DriverCatalogEntry mesa =
          DriverCatalog.entryFor(DriverCatalog.defaults, 'mesa-panfrost')!;
      expect(mesa.licenseReviewed, isTrue);
      expect(mesa.licenseBlocked, isFalse);
      expect(mesa.notes.any((String note) => note.contains('不分发')), isTrue);
    });
  });

  group('DriverRuleEngine', () {
    test('the system binding emits a single hint and no verdict is active',
        () {
      final List<DriverIssue> issues = DriverRuleEngine.check(
        binding: const DriverBinding(),
        report: _cleanReport,
      );
      expect(_codes(issues), <String>[DriverRuleEngine.codeBindingSystem]);
      expect(issues.single.blocking, isFalse);
      expect(
        DriverRuleEngine.verdictFor(
          binding: const DriverBinding(),
          report: _cleanReport,
        ),
        DriverBindVerdict.unverified,
      );
    });

    test('an unknown driver id blocks and is unavailable', () {
      final List<DriverIssue> issues = DriverRuleEngine.check(
        binding: const DriverBinding(driverId: 'ghost'),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(_codes(issues), <String>[DriverRuleEngine.codeDriverUnknown]);
      expect(issues.single.blocking, isTrue);
      expect(
        DriverRuleEngine.verdictFor(
          binding: const DriverBinding(driverId: 'ghost'),
          report: _cleanReport,
          catalog: _testCatalog,
        ),
        DriverBindVerdict.unavailable,
      );
    });

    test('an unreviewed license blocks even when acknowledged', () {
      final List<DriverIssue> issues = DriverRuleEngine.check(
        binding:
            const DriverBinding(driverId: 'unreviewed', licenseAcknowledged: true),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        issues.any((DriverIssue i) =>
            i.code == DriverRuleEngine.codeLicenseUnreviewed && i.blocking),
        isTrue,
      );
    });

    test('proprietary and copyleft licenses are hints, not blocks', () {
      final List<DriverIssue> proprietary = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'vendor-blob',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        proprietary
            .firstWhere(
                (DriverIssue i) => i.code == DriverRuleEngine.codeLicenseProprietary)
            .blocking,
        isFalse,
      );

      final List<DriverIssue> copyleft = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'gpl-driver',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        copyleft
            .firstWhere(
                (DriverIssue i) => i.code == DriverRuleEngine.codeLicenseCopyleft)
            .blocking,
        isFalse,
      );
    });

    test('kernel interface rules map to block, hint or nothing', () {
      final List<DriverIssue> unknownKernel = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'unknown-kernel',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        unknownKernel
            .firstWhere(
                (DriverIssue i) => i.code == DriverRuleEngine.codeKernelUnknown)
            .blocking,
        isTrue,
      );

      final List<DriverIssue> unsupported = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'unsupported-kernel',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        unsupported
            .firstWhere((DriverIssue i) =>
                i.code == DriverRuleEngine.codeKernelUnsupported)
            .blocking,
        isTrue,
      );
      expect(
        DriverRuleEngine.verdictFor(
          binding: const DriverBinding(
            driverId: 'unsupported-kernel',
            licenseAcknowledged: true,
          ),
          report: _cleanReport,
          catalog: _testCatalog,
        ),
        DriverBindVerdict.unsupported,
      );

      final List<DriverIssue> systemProvided = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'system-provided',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        systemProvided.any((DriverIssue i) =>
            i.code == DriverRuleEngine.codeKernelSystemProvided && !i.blocking),
        isTrue,
      );
      expect(
        systemProvided
            .any((DriverIssue i) => i.code == DriverRuleEngine.codeKernelNotFound),
        isFalse,
      );
    });

    test('scan rules: missing scan, missing kernel, missing user space', () {
      final List<DriverIssue> noScan = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'clean',
          licenseAcknowledged: true,
        ),
        report: const DriverScanReport(),
        catalog: _testCatalog,
      );
      expect(
        _codes(noScan),
        <String>[
          DriverRuleEngine.codeScanMissing,
          DriverRuleEngine.codeUserSpaceDeclared,
          DriverRuleEngine.codeNotApplied,
        ],
      );

      final List<DriverIssue> kernelOnly = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'clean',
          licenseAcknowledged: true,
        ),
        report: _kernelOnlyReport,
        catalog: _testCatalog,
      );
      expect(
        _codes(kernelOnly),
        <String>[
          DriverRuleEngine.codeUserSpaceNotFound,
          DriverRuleEngine.codeUserSpaceDeclared,
          DriverRuleEngine.codeNotApplied,
        ],
      );
    });

    test('issue order stays stable', () {
      final List<DriverIssue> issues = DriverRuleEngine.check(
        binding: const DriverBinding(driverId: 'order'),
        report: _nothingFoundReport,
        catalog: _testCatalog,
      );
      expect(
        _codes(issues),
        <String>[
          DriverRuleEngine.codeLicenseNotAcknowledged,
          DriverRuleEngine.codeKernelNotFound,
          DriverRuleEngine.codeUserSpaceNotFound,
          DriverRuleEngine.codeUserSpaceIncompatible,
          DriverRuleEngine.codeNotApplied,
        ],
      );
      expect(issues.last.code, DriverRuleEngine.codeNotApplied);
      expect(
        DriverRuleEngine.verdictFor(
          binding: const DriverBinding(driverId: 'order'),
          report: _nothingFoundReport,
          catalog: _testCatalog,
        ),
        DriverBindVerdict.unavailable,
      );
    });

    test('a clean binding still ends with notApplied and stays unverified', () {
      final List<DriverIssue> issues = DriverRuleEngine.check(
        binding: const DriverBinding(
          driverId: 'clean',
          licenseAcknowledged: true,
        ),
        report: _cleanReport,
        catalog: _testCatalog,
      );
      expect(
        _codes(issues),
        <String>[
          DriverRuleEngine.codeUserSpaceDeclared,
          DriverRuleEngine.codeNotApplied,
        ],
      );
      expect(issues.where((DriverIssue i) => i.blocking), isEmpty);
      expect(
        DriverRuleEngine.verdictFor(
          binding: const DriverBinding(
            driverId: 'clean',
            licenseAcknowledged: true,
          ),
          report: _cleanReport,
          catalog: _testCatalog,
        ),
        DriverBindVerdict.unverified,
      );
    });

    test('produces exactly the sixteen documented codes', () {
      final Set<String> seen = <String>{};
      void collect(DriverBinding binding, DriverScanReport report) {
        seen.addAll(_codes(DriverRuleEngine.check(
          binding: binding,
          report: report,
          catalog: _testCatalog,
        )));
      }

      collect(const DriverBinding(), _cleanReport);
      collect(const DriverBinding(driverId: 'ghost'), _cleanReport);
      collect(
        const DriverBinding(driverId: 'unreviewed', licenseAcknowledged: true),
        _cleanReport,
      );
      collect(const DriverBinding(driverId: 'clean'), _cleanReport);
      collect(
        const DriverBinding(driverId: 'vendor-blob', licenseAcknowledged: true),
        _cleanReport,
      );
      collect(
        const DriverBinding(driverId: 'gpl-driver', licenseAcknowledged: true),
        _cleanReport,
      );
      collect(
        const DriverBinding(
          driverId: 'unknown-kernel',
          licenseAcknowledged: true,
        ),
        _cleanReport,
      );
      collect(
        const DriverBinding(
          driverId: 'unsupported-kernel',
          licenseAcknowledged: true,
        ),
        _cleanReport,
      );
      collect(
        const DriverBinding(
          driverId: 'system-provided',
          licenseAcknowledged: true,
        ),
        _cleanReport,
      );
      collect(
        const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
        const DriverScanReport(),
      );
      collect(
        const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
        _nothingFoundReport,
      );
      collect(
        const DriverBinding(
          driverId: 'incompatible',
          licenseAcknowledged: true,
        ),
        _cleanReport,
      );
      collect(
        const DriverBinding(driverId: 'unverified', licenseAcknowledged: true),
        _cleanReport,
      );
      collect(
        const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
        _cleanReport,
      );
      collect(
        const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
        _kernelOnlyReport,
      );

      expect(seen, <String>{
        DriverRuleEngine.codeBindingSystem,
        DriverRuleEngine.codeDriverUnknown,
        DriverRuleEngine.codeLicenseUnreviewed,
        DriverRuleEngine.codeLicenseNotAcknowledged,
        DriverRuleEngine.codeLicenseProprietary,
        DriverRuleEngine.codeLicenseCopyleft,
        DriverRuleEngine.codeScanMissing,
        DriverRuleEngine.codeKernelUnknown,
        DriverRuleEngine.codeKernelUnsupported,
        DriverRuleEngine.codeKernelSystemProvided,
        DriverRuleEngine.codeKernelNotFound,
        DriverRuleEngine.codeUserSpaceIncompatible,
        DriverRuleEngine.codeUserSpaceUnverified,
        DriverRuleEngine.codeUserSpaceDeclared,
        DriverRuleEngine.codeUserSpaceNotFound,
        DriverRuleEngine.codeNotApplied,
      });
    });
  });

  group('DriverStore', () {
    test('starts from the declarative catalog, system default, unscanned', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      expect(store.catalog.length, _testCatalog.length);
      expect(store.global.isSystem, isTrue);
      expect(store.global.summary, '跟随系统驱动（不替换）');
      expect(store.report.hasScanned, isFalse);
      expect(store.report.probeName, '假驱动探测');
      expect(store.report.deviceVerified, isFalse);
      expect(store.lastError, isNull);
      expect(store.instanceIds, isEmpty);
      expect(store.probe.canProbeDevice, isFalse);
    });

    test('setGlobal trims the id and clears lastError', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      expect(store.setInstanceBinding('', const DriverBinding()), isFalse);
      expect(store.lastError, '实例标识不能为空');
      expect(store.setGlobal(const DriverBinding(driverId: ' clean ')), isTrue);
      expect(store.lastError, isNull);
      expect(store.global.driverId, 'clean');
      expect(store.global.isSystem, isFalse);
    });

    test('setInstanceBinding rejects an empty instance id', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      expect(store.setInstanceBinding('   ', null), isFalse);
      expect(store.lastError, '实例标识不能为空');
      expect(store.instanceIds, isEmpty);
    });

    test('setInstanceBinding null clears the override and notifies', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      int notifications = 0;
      store.addListener(() => notifications++);
      expect(
        store.setInstanceBinding('inst-1', const DriverBinding(driverId: 'clean')),
        isTrue,
      );
      expect(store.hasInstanceOverride('inst-1'), isTrue);
      expect(store.instanceBindings['inst-1']!.driverId, 'clean');
      expect(store.setInstanceBinding('inst-1', null), isTrue);
      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(store.lastError, isNull);
      expect(notifications, 2);
    });

    test('an instance without override inherits the global default', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      store.setGlobal(const DriverBinding(driverId: 'order'));
      expect(store.bindingForInstance('inst-1').driverId, 'order');
      expect(store.validateForInstance('inst-1').issues.map((DriverIssue i) => i.code),
          containsAll(_codes(store.validateGlobal().issues)));
      expect(store.verdictForInstance('inst-1'), store.verdictGlobal());
      store.setInstanceBinding('inst-1', const DriverBinding(driverId: 'clean'));
      expect(store.bindingForInstance('inst-1').driverId, 'clean');
      expect(store.bindingForInstance('inst-2').driverId, 'order');
      expect(store.instanceIds, <String>['inst-1']);
    });

    test('clearInstanceOverride is a no-op when there is no override', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      int notifications = 0;
      store.addListener(() => notifications++);
      store.clearInstanceOverride('ghost');
      expect(notifications, 0);
      expect(store.hasInstanceOverride('ghost'), isFalse);
      store.setInstanceBinding('inst-1', const DriverBinding(driverId: 'clean'));
      store.clearInstanceOverride(' inst-1 ');
      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(store.bindingForInstance('inst-1').isSystem, isTrue);
    });

    test('resetGlobal returns to the system default', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      store.setGlobal(
        const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
      );
      store.resetGlobal();
      expect(store.global.isSystem, isTrue);
      expect(store.global.licenseAcknowledged, isFalse);
      expect(store.lastError, isNull);
    });

    test('entryFor resolves catalog entries and rejects the system id', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      expect(store.entryFor('clean')!.name, '干净条目');
      expect(store.entryFor(' clean '), isNotNull);
      expect(store.entryFor('ghost'), isNull);
      expect(store.entryFor(DriverCatalog.systemId), isNull);
      expect(store.entryFor(''), isNull);
    });

    test('instanceBindings is unmodifiable', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      store.setInstanceBinding('inst-1', const DriverBinding(driverId: 'clean'));
      expect(() {
        store.instanceBindings['inst-2'] = const DriverBinding();
      }, throwsUnsupportedError);
    });

    test('rescan stores the probe report and clears lastError', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      store.setInstanceBinding('', const DriverBinding());
      expect(store.lastError, isNotNull);
      final DriverScanReport report = store.rescan();
      expect(report.hasScanned, isTrue);
      expect(report.entries.single.driverId, 'clean');
      expect(store.report, report);
      expect(store.lastError, isNull);
      expect(report.deviceVerified, isFalse);
    });

    test('rescan tolerates a throwing probe without faking a clean report', () {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _ThrowingProbe());
      addTearDown(store.dispose);
      final DriverScanReport report = store.rescan();
      expect(report.hasScanned, isFalse);
      expect(report.entries, isEmpty);
      expect(report.deviceVerified, isFalse);
      expect(report.notes.single, contains('驱动扫描抛出异常，已忽略：'));
      expect(report.notes.single, contains('探测失败'));
      expect(store.lastError, startsWith('驱动扫描失败：'));
      expect(store.verdictGlobal(), DriverBindVerdict.unverified);
      // Default global binding is 「跟随系统驱动」, so the rule engine stops at
      // the system-binding branch and reports nothing else.
      expect(store.validateGlobal().issues.map((DriverIssue i) => i.code),
          <String>[DriverRuleEngine.codeBindingSystem]);
      // Once a driver is actually bound, the missing scan result does surface.
      store.setGlobal(const DriverBinding(
        driverId: 'clean',
        licenseAcknowledged: true,
      ));
      expect(store.validateGlobal().issues.map((DriverIssue i) => i.code),
          contains(DriverRuleEngine.codeScanMissing));
    });

    test('validate and verdict never return an active/ready value', () {
      final DriverStore store = DriverStore(
        catalog: _testCatalog,
        probe: const _FakeProbe(_cleanReport),
        global: const DriverBinding(driverId: 'clean', licenseAcknowledged: true),
      );
      addTearDown(store.dispose);
      store.rescan();
      final DriverValidationResult fresh = store.validateGlobal();
      expect(fresh.blockingCount, 0);
      expect(fresh.hasBlocking, isFalse);
      expect(fresh.issues.map((DriverIssue i) => i.code), <String>[
        DriverRuleEngine.codeUserSpaceDeclared,
        DriverRuleEngine.codeNotApplied,
      ]);
      expect(store.verdictGlobal(), DriverBindVerdict.unverified);
      expect(DriverBindVerdict.values,
          <DriverBindVerdict>[
            DriverBindVerdict.unknown,
            DriverBindVerdict.unverified,
            DriverBindVerdict.unsupported,
            DriverBindVerdict.unavailable,
          ]);
    });
  });

  group('DriverManagementPage', () {
    testWidgets('shows the unwired badge and no active-driver claim',
        (WidgetTester tester) async {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      await _pumpPage(tester, store);
      expect(find.text('未接入驱动加载与替换'), findsOneWidget);
      expect(find.textContaining('设备级探测能力：无'), findsOneWidget);
      // Shown twice on purpose: header summary and the binding section.
      expect(find.textContaining('当前绑定：跟随系统驱动（不替换）'), findsNWidgets(2));
      expect(find.textContaining('绑定判定：'), findsOneWidget);
      expect(find.textContaining('未加载，未生效'), findsNothing);
      expect(find.textContaining('未传入实例列表'), findsOneWidget);
      expect(find.byKey(const Key('driver-target-select')), findsNothing);
      expect(find.byKey(const Key('driver-license-ack')), findsNothing);
      expect(find.textContaining('尚未扫描：点下方按钮执行一次只读文件检查。'), findsOneWidget);
      expect(find.textContaining('未接入：驱动包安装'), findsOneWidget);
      // Exact match: the footer note also mentions 「规则校验」.
      expect(find.text('规则校验'), findsOneWidget);
    });

    testWidgets('editing an instance creates an override and clearing restores inheritance',
        (WidgetTester tester) async {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      await _pumpPage(tester, store, instances: const <MinecraftInstance>[_instance]);
      expect(find.byKey(const Key('driver-target-select')), findsOneWidget);
      expect(find.textContaining('正在编辑全局默认'), findsOneWidget);
      await tester.tap(find.byKey(const Key('driver-target-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My World').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('「My World」当前继承全局默认'), findsOneWidget);
      final Finder choice = find.byKey(const Key('driver-choice-clean'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(store.hasInstanceOverride('inst-1'), isTrue);
      expect(store.global.isSystem, isTrue);
      expect(store.bindingForInstance('inst-1').driverId, 'clean');
      expect(find.textContaining('「My World」已有独立覆盖'), findsOneWidget);
      expect(find.textContaining('未加载，未生效'), findsWidgets);
      final Finder clear = find.byKey(const Key('driver-clear-override'));
      expect(clear, findsOneWidget);
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(store.hasInstanceOverride('inst-1'), isFalse);
      expect(find.textContaining('「My World」当前继承全局默认'), findsOneWidget);
    });

    testWidgets('license acknowledgement appears only for a non-system binding',
        (WidgetTester tester) async {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      await _pumpPage(tester, store);
      expect(find.byKey(const Key('driver-license-ack')), findsNothing);
      final Finder choice = find.byKey(const Key('driver-choice-clean'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(store.global.driverId, 'clean');
      final Finder ack = find.byKey(const Key('driver-license-ack'));
      expect(ack, findsOneWidget);
      await tester.ensureVisible(ack);
      await tester.pumpAndSettle();
      await tester.tap(ack);
      await tester.pumpAndSettle();
      expect(store.global.licenseAcknowledged, isTrue);
      final Finder system = find.byKey(const Key('driver-choice-system'));
      await tester.ensureVisible(system);
      await tester.pumpAndSettle();
      await tester.tap(system);
      await tester.pumpAndSettle();
      expect(store.global.isSystem, isTrue);
      expect(find.byKey(const Key('driver-license-ack')), findsNothing);
    });

    testWidgets('rescan runs the read-only probe and shows its result',
        (WidgetTester tester) async {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _FakeProbe(_cleanReport));
      addTearDown(store.dispose);
      await _pumpPage(tester, store);
      expect(find.textContaining('状态：尚未扫描'), findsOneWidget);
      expect(find.textContaining('未验证（只读文件检查）'), findsOneWidget);
      final Finder rescan = find.byKey(const Key('driver-rescan'));
      await tester.ensureVisible(rescan);
      await tester.pumpAndSettle();
      await tester.tap(rescan);
      await tester.pumpAndSettle();
      expect(store.report.hasScanned, isTrue);
      expect(store.report.deviceVerified, isFalse);
      expect(find.textContaining('状态：找到 1 项驱动文件（本机未验证）'), findsOneWidget);
      expect(find.textContaining('· clean：内核：/dev/mali0'), findsOneWidget);
      expect(find.textContaining('尚未扫描：点下方按钮执行一次只读文件检查。'), findsNothing);
    });

    testWidgets('a failing rescan surfaces the note and stays unscanned',
        (WidgetTester tester) async {
      final DriverStore store =
          DriverStore(catalog: _testCatalog, probe: const _ThrowingProbe());
      addTearDown(store.dispose);
      await _pumpPage(tester, store);
      final Finder rescan = find.byKey(const Key('driver-rescan'));
      await tester.ensureVisible(rescan);
      await tester.pumpAndSettle();
      await tester.tap(rescan);
      await tester.pumpAndSettle();
      expect(store.report.hasScanned, isFalse);
      expect(store.report.entries, isEmpty);
      expect(find.textContaining('提示：驱动扫描失败：'), findsOneWidget);
      expect(find.textContaining('驱动扫描抛出异常，已忽略：'), findsOneWidget);
      expect(find.textContaining('状态：尚未扫描'), findsOneWidget);
      expect(find.textContaining('未接入驱动加载与替换'), findsOneWidget);
    });
  });

  group('SettingsPage driver entry', () {
    testWidgets('driver category opens the dedicated page',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 540) * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final GlobalSettingsStore settings = GlobalSettingsStore();
      addTearDown(settings.dispose);
      final DriverStore driverStore = DriverStore();
      addTearDown(driverStore.dispose);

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
              drivers: driverStore,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Finder tile =
          find.byKey(SettingsPage.categoryKey(GlobalSettingsCategory.driverDefaults));
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('全局绑定：跟随系统驱动（不替换）'), findsOneWidget);
      expect(find.textContaining('扫描：尚未扫描'), findsOneWidget);

      final Finder entry =
          find.byKey(const Key('settings-open-driver-management'));
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(DriverManagementPage), findsOneWidget);
      expect(find.textContaining('未接入驱动加载与替换'), findsWidgets);
      expect(find.byKey(const Key('driver-choice-system')), findsOneWidget);
    });
  });
}