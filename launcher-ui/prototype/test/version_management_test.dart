import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/models/mc_version.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/models/version_catalog.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/pages/version_detail_page.dart';
import 'package:aggregation_ui_prototype/pages/version_management_page.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/state/version_manager_store.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'support/fake_instance_storage.dart';

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

/// A manifest source that really returns data — proves the store does not
/// hard-code "always fail": the unwired path is a property of the default
/// source, not of the UI.
class _FakeManifestSource implements VersionManifestSource {
  _FakeManifestSource(this.entries);

  final List<McVersionEntry> entries;
  int calls = 0;

  @override
  Future<List<McVersionEntry>> fetch() async {
    calls++;
    return entries;
  }
}

/// A source that fails with a plain error (not an unwired capability).
class _FailingManifestSource implements VersionManifestSource {
  @override
  Future<List<McVersionEntry>> fetch() async {
    throw StateError('boom');
  }
}

Future<void> _pumpShell(WidgetTester tester, InstanceStore store) async {
  tester.view.physicalSize = const Size(1200, 540) * 2.0;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final UiSettings settings = UiSettings(quality: GlassQuality.lite);
  await tester.pumpWidget(
    AnimatedBuilder(
      animation: settings,
      builder: (BuildContext context, _) {
        return MaterialApp(
          themeMode: settings.themeMode,
          theme: buildAggregationTheme(
            brightness: Brightness.light,
            accent: settings.accent,
            quality: settings.quality,
          ),
          darkTheme: buildAggregationTheme(
            brightness: Brightness.dark,
            accent: settings.accent,
            quality: settings.quality,
          ),
          home: HomeShell(settings: settings, profile: _profile, store: store),
        );
      },
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openVersionPage(WidgetTester tester) async {
  await tester.tap(find.text('实例'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(GlassButton, '版本管理'));
  await tester.pumpAndSettle();
}

void main() {
  group('VersionCatalog entries', () {
    test('release entries mirror the stage-1 candidates 1:1', () {
      final List<String> releaseIds = VersionCatalog.versionEntries
          .where((McVersionEntry e) => e.type == McVersionType.release)
          .map((McVersionEntry e) => e.id)
          .toList();
      expect(releaseIds, VersionCatalog.minecraftVersions);
    });

    test('snapshot and legacy candidates exist and are filterable', () {
      expect(
        VersionCatalog.entriesOfType(McVersionType.snapshot).isNotEmpty,
        isTrue,
      );
      expect(
        VersionCatalog.entriesOfType(McVersionType.legacy).isNotEmpty,
        isTrue,
      );
      expect(
        VersionCatalog.entriesOfType(McVersionType.snapshot)
            .every((McVersionEntry e) => e.type == McVersionType.snapshot),
        isTrue,
      );
      expect(
        VersionCatalog.entriesOfType(null).length,
        VersionCatalog.versionEntries.length,
      );
    });

    test('entryById finds a candidate and returns null for unknown ids', () {
      expect(VersionCatalog.entryById('1.21.4')?.type, McVersionType.release);
      expect(VersionCatalog.entryById('24w33a')?.type, McVersionType.snapshot);
      expect(VersionCatalog.entryById('does-not-exist'), isNull);
    });

    test('mcVersionTypeFromWire parses the manifest type strings', () {
      expect(mcVersionTypeFromWire('release'), McVersionType.release);
      expect(mcVersionTypeFromWire('snapshot'), McVersionType.snapshot);
      expect(mcVersionTypeFromWire('old_beta'), McVersionType.release);
      expect(mcVersionTypeFromWire(null), McVersionType.release);
    });
  });

  group('VersionManagerStore', () {
    test('starts from built-in candidates and filters by type', () {
      final VersionManagerStore store =
          VersionManagerStore(instances: InstanceStore());
      expect(store.status, VersionListStatus.ready);
      expect(store.listSource, VersionListSource.builtInCandidates);
      expect(store.entries.length, VersionCatalog.versionEntries.length);
      expect(store.filter, isNull);

      int notifications = 0;
      store.addListener(() => notifications++);

      store.setFilter(McVersionType.snapshot);
      expect(store.filter, McVersionType.snapshot);
      expect(
        store.visibleEntries.every((McVersionEntry e) =>
            e.type == McVersionType.snapshot),
        isTrue,
      );
      expect(notifications, 1);
      // Same filter again must not notify.
      store.setFilter(McVersionType.snapshot);
      expect(notifications, 1);

      store.setFilter(null);
      expect(store.visibleEntries.length, store.entries.length);
    });

    test('default manifest source is unwired and keeps the candidates',
        () async {
      final VersionManagerStore store =
          VersionManagerStore(instances: InstanceStore());
      final List<VersionListStatus> seen = <VersionListStatus>[];
      store.addListener(() => seen.add(store.status));

      final Future<void> pending = store.refreshManifest();
      expect(store.status, VersionListStatus.loading);
      expect(store.errorMessage, isNull);
      await pending;

      expect(store.status, VersionListStatus.error);
      expect(store.errorMessage, isNotNull);
      expect(store.errorMessage!, contains('未接入版本清单'));
      expect(store.listSource, VersionListSource.builtInCandidates);
      expect(store.manifestWired, isFalse);
      expect(store.entries.length, VersionCatalog.versionEntries.length);
      expect(seen, contains(VersionListStatus.loading));
      expect(seen.last, VersionListStatus.error);
    });

    test('a real manifest source replaces the candidate list', () async {
      final _FakeManifestSource source = _FakeManifestSource(
        const <McVersionEntry>[McVersionEntry('1.99', McVersionType.release)],
      );
      final VersionManagerStore store =
          VersionManagerStore(instances: InstanceStore(), source: source);
      await store.refreshManifest();
      expect(source.calls, 1);
      expect(store.status, VersionListStatus.ready);
      expect(store.listSource, VersionListSource.manifest);
      expect(store.manifestWired, isTrue);
      expect(store.entries.single.id, '1.99');
      expect(store.errorMessage, isNull);
    });

    test('an empty manifest is an error, not an empty success', () async {
      final VersionManagerStore store = VersionManagerStore(
        instances: InstanceStore(),
        source: _FakeManifestSource(const <McVersionEntry>[]),
      );
      await store.refreshManifest();
      expect(store.status, VersionListStatus.error);
      expect(store.errorMessage, contains('版本清单为空'));
      expect(store.listSource, VersionListSource.builtInCandidates);
    });

    test('a generic failure is reported verbatim', () async {
      final VersionManagerStore store = VersionManagerStore(
        instances: InstanceStore(),
        source: _FailingManifestSource(),
      );
      await store.refreshManifest();
      expect(store.status, VersionListStatus.error);
      expect(store.errorMessage, contains('版本清单获取失败'));
    });

    test('instance association reads the local configuration only', () {
      final InstanceStore instances =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      instances.update(
        instances.selected!.copyWith(
          minecraftVersion: '1.21.4',
          loader: LoaderKind.fabric,
          loaderVersion: '0.16.10',
        ),
      );
      final MinecraftInstance second =
          instances.create(name: '生存', minecraftVersion: '1.21.4');
      expect(second.minecraftVersion, '1.21.4');
      final VersionManagerStore store =
          VersionManagerStore(instances: instances);

      expect(store.instancesUsingVersion('1.21.4').length, 2);
      expect(store.instancesUsingVersion('1.20.1'), isEmpty);
      expect(store.instancesUsingLoader(LoaderKind.fabric).length, 1);
      expect(store.configuredInstances.length, 2);
    });

    test('selected version lookup survives an unknown id', () {
      final VersionManagerStore store =
          VersionManagerStore(instances: InstanceStore());
      store.selectVersion('1.21.4');
      expect(store.selectedEntry?.id, '1.21.4');
      store.selectVersion('nope');
      expect(store.selectedEntry, isNull);
    });
  });

  group('version management UI', () {
    testWidgets('page lists candidates, filters by type and marks what is '
        'unwired', (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openVersionPage(tester);

      expect(find.byType(VersionManagementPage), findsOneWidget);
      expect(find.text('版本清单'), findsOneWidget);
      expect(find.textContaining('未接入真实清单'), findsOneWidget);
      expect(find.textContaining('未接入加载器元数据'), findsOneWidget);
      expect(find.textContaining('未扫描磁盘'), findsOneWidget);
      // Release + snapshot candidates are both listed before filtering.
      expect(find.text('1.21.4'), findsOneWidget);
      expect(find.text('24w33a'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '快照版'));
      await tester.pumpAndSettle();
      expect(find.text('1.21.4'), findsNothing);
      expect(find.text('24w33a'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '旧版本'));
      await tester.pumpAndSettle();
      expect(find.text('1.8.9'), findsOneWidget);
      expect(find.text('24w33a'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
      await tester.pumpAndSettle();
      expect(find.text('1.21.4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh shows a real error banner and keeps the candidates',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openVersionPage(tester);

      expect(find.textContaining('未接入版本清单'), findsNothing);
      await tester.tap(find.widgetWithText(GlassButton, '刷新清单'));
      await tester.pumpAndSettle();

      expect(find.textContaining('未接入版本清单'), findsOneWidget);
      expect(find.text('1.21.4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail page applies the version to the selected instance',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openVersionPage(tester);

      await tester.tap(find.widgetWithText(GlassButton, '详情').first);
      await tester.pumpAndSettle();

      expect(find.byType(VersionDetailPage), findsOneWidget);
      expect(find.text('版本详情 · 1.21.4'), findsOneWidget);
      expect(find.textContaining('没有实例使用该版本'), findsOneWidget);
      expect(find.textContaining('未接入运行时'), findsOneWidget);

      final Finder apply = find.widgetWithText(GlassButton, '应用到当前实例');
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();

      expect(find.text('已写入本地配置'), findsOneWidget);
      await tester.tap(find.widgetWithText(GlassButton, '知道了'));
      await tester.pumpAndSettle();

      expect(store.selected!.minecraftVersion, '1.21.4');
      expect(find.textContaining('默认实例 · 1.21.4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}