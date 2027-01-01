import 'package:aggregation_ui_prototype/services/storage_layout.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/services/settings_transfer.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:aggregation_ui_prototype/services/storage_bootstrap.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/state/storage_session.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/services/settings_storage.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/settings_persistence.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

import 'support/fake_instance_storage.dart';

class _PendingStorage extends SettingsStorage {
  final Completer<SettingsSaveResult> result = Completer<SettingsSaveResult>();

  @override
  Future<SettingsSaveResult> write(String json) => result.future;
}

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

/// ROUND3 stage 1: the settings document really reaches a file, a failed write
/// is reported (never hidden) and the in-memory value is rolled back.
class _App {
  _App(this.dir, {String? primary, String? fallback})
      : storage = SettingsStorage(
          primaryPath: primary ?? '${dir.path}/config/settings.json',
          fallbackPath: fallback ?? '${dir.path}/private/settings.json',
        ),
        persistence = SettingsPersistence(
          storage: SettingsStorage(
            primaryPath: primary ?? '${dir.path}/config/settings.json',
            fallbackPath: fallback ?? '${dir.path}/private/settings.json',
          ),
        );

  final Directory dir;
  final SettingsStorage storage;
  final SettingsPersistence persistence;

  late UiSettings ui;
  late GlobalSettingsStore global;

  Future<void> boot() async {
    ui = UiSettings(quality: GlassQuality.values.first, persistence: persistence);
    global = GlobalSettingsStore(persistence: persistence);
    persistence.bind(
      uiSection: ui.toJson,
      globalSection: global.toJson,
      applyUi: ui.applyJson,
      applyGlobal: global.applyJson,
    );
    await persistence.load();
  }
}

Directory _tempDir() {
  final Directory dir = Directory.systemTemp.createTempSync('agg_settings_');
  addTearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });
  return dir;
}

void main() {
  test('ROUND3 S4: fresh app restores public settings and index without rewriting game data', () async {
    final tmp = Directory.systemTemp.createTempSync('agg-reinstall-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final shared = Directory('${tmp.path}/Aggregation');
    final private = Directory('${tmp.path}/app-files')..createSync();
    final local = File('${private.path}/settings.json');
    final settings = File('${shared.path}/config/settings.json');
    final index = File('${shared.path}/${StorageLayout.indexPath}');
    final marker = File('${shared.path}/${StorageLayout.markerPath}');
    final flag = File('${local.path}.mode');
    StorageSession session() => StorageSession(StorageBootstrap(StorageManager(
      provider: DirectPathStorageProvider(rootPath: shared.path))),
      preference: flag, transfer: SettingsTransfer(settings, local));
    final initial = session();
    await initial.refresh();
    expect(initial.writable, isTrue);
    final first = _App(shared, fallback: local.path);
    await first.boot();
    first.global.setMemoryMb(4096);
    first.ui.setThemeMode(ThemeMode.dark);
    await first.persistence.flush();
    expect(first.persistence.failed, isFalse);
    final records = InstanceStore.seeded();
    final created = records.create(name: '卸载保留测试');
    records.select(created.id);
    final source = FileInstanceStorage(path: index.path, legacyPath: null);
    expect(await source.write(records.encode()), isTrue);
    final world = File('${shared.path}/instances/${created.id}/saves/world/level.dat');
    world.parent.createSync(recursive: true);
    world.writeAsBytesSync([1, 4, 9, 16]);
    final snapshot = {for (final f in [settings, index, marker, world]) f.path: f.readAsBytesSync()};
    initial.dispose();
    records.dispose();
    local.writeAsStringSync('private-only');
    flag.writeAsStringSync('private');
    private.deleteSync(recursive: true);
    expect(local.existsSync(), isFalse);
    final next = session();
    addTearDown(next.dispose);
    await next.refresh();
    expect(next.writable, isTrue);
    expect(next.privateSelected, isFalse);
    final second = _App(shared, fallback: local.path);
    await second.boot();
    expect(second.global.value.memoryMb, 4096);
    expect(second.ui.themeMode, ThemeMode.dark);
    final restored = InstanceStore.seeded(storage: FileInstanceStorage(
      path: index.path, legacyPath: '${private.path}/instances.json',
      canReadPublic: () => next.readable, canWritePublic: () => next.writable));
    addTearDown(restored.dispose);
    await restored.restore();
    expect(restored.selectedId, created.id);
    expect(restored.selected?.name, '卸载保留测试');
    for (final entry in snapshot.entries) {
      expect(File(entry.key).readAsBytesSync(), entry.value, reason: entry.key);
    }
  });

  test('writes the document to the public root and reads it back', () async {
    final Directory dir = _tempDir();
    final _App first = _App(dir);
    await first.boot();
    first.ui.setThemeMode(ThemeMode.dark);
    first.ui.setAccent(const Color(0xFF00B894));
    first.global.setMemoryMb(4096);
    expect(first.global.addEnvVar('JAVA_HOME', '/opt/java'), isTrue);
    await first.persistence.flush();

    final File file = File('${dir.path}/config/settings.json');
    expect(file.existsSync(), isTrue, reason: '设置必须真的落盘');
    expect(first.persistence.failed, isFalse);
    expect(first.persistence.location, SettingsLocation.publicRoot);
    expect(first.persistence.lastSavedPath, file.path);
    expect(File('${dir.path}/config/settings.json.tmp').existsSync(), isFalse,
        reason: '原子写不应留下 .tmp');

    final Map<String, Object?> decoded =
        jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    expect(decoded['schemaVersion'], SettingsPersistence.schemaVersion);
    expect((decoded['ui']! as Map<String, Object?>)['themeMode'], 'dark');
    expect(
      (decoded['global']! as Map<String, Object?>)['memoryMb'],
      4096,
    );

    // A second process-equivalent: fresh objects reading the same file.
    final _App second = _App(dir);
    await second.boot();
    expect(second.ui.themeMode, ThemeMode.dark);
    expect(second.ui.accent, const Color(0xFF00B894));
    expect(second.global.value.memoryMb, 4096);
    expect(second.global.value.envVars.map((GlobalEnvVar e) => e.display),
        <String>['JAVA_HOME=/opt/java']);
    expect(second.persistence.loadedFromDisk, isTrue);
    expect(second.persistence.message, isNull);
  });

  test('falls back to the private dir and says so when the public root fails',
      () async {
    final Directory dir = _tempDir();
    // A *file* where the config directory would go → the public write throws.
    File('${dir.path}/blocked').writeAsStringSync('not a directory');
    final _App app = _App(
      dir,
      primary: '${dir.path}/blocked/config/settings.json',
      fallback: '${dir.path}/private/settings.json',
    );
    await app.boot();
    app.global.setJavaMajor(21);
    await app.persistence.flush();

    expect(app.persistence.failed, isFalse);
    expect(app.persistence.degraded, isTrue,
        reason: '写到私有目录属于降级，不是正常保存');
    expect(app.persistence.location, SettingsLocation.appPrivateFallback);
    expect(app.persistence.message, isNotNull);
    expect(app.persistence.message!, contains('卸载后会丢失'));
    expect(File('${dir.path}/private/settings.json').existsSync(), isTrue);
  });

  test('reports a real failure and rolls the memory value back', () async {
    final Directory dir = _tempDir();
    File('${dir.path}/blockedA').writeAsStringSync('x');
    File('${dir.path}/blockedB').writeAsStringSync('x');
    final _App app = _App(
      dir,
      primary: '${dir.path}/blockedA/settings.json',
      fallback: '${dir.path}/blockedB/settings.json',
    );
    await app.boot();
    app.global.setMemoryMb(8192);
    expect(app.global.value.memoryMb, 8192, reason: '内存先改，等待落盘');
    await app.persistence.flush();

    expect(app.persistence.failed, isTrue);
    expect(app.persistence.degraded, isFalse);
    expect(app.persistence.location, SettingsLocation.none);
    expect(app.persistence.lastSavedPath, isNull);
    expect(app.persistence.message, isNotNull);
    expect(app.persistence.message!, contains('设置保存失败'));
    // 不能假装保存成功：内存回到最后一次真正落盘的值（此刻是默认值）。
    expect(app.global.value.memoryMb, 0);

    app.ui.setThemeMode(ThemeMode.dark);
    await app.persistence.flush();
    expect(app.ui.themeMode, ThemeMode.system);
  });

  test('a corrupt document is reported and leaves the defaults intact',
      () async {
    final Directory dir = _tempDir();
    final File file = File('${dir.path}/config/settings.json');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{ not json at all');
    final _App app = _App(dir);
    await app.boot();

    expect(app.persistence.loadedFromDisk, isFalse);
    expect(app.persistence.failed, isTrue);
    expect(app.persistence.message, contains('解析失败'));
    expect(app.ui.themeMode, ThemeMode.system);
    expect(app.global.value.javaMajor, 0);
  });

  test('an empty file is treated as "no settings", not as a failure', () async {
    final Directory dir = _tempDir();
    final File file = File('${dir.path}/config/settings.json');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('   \n');
    final _App app = _App(dir);
    await app.boot();

    expect(app.persistence.failed, isFalse);
    expect(app.persistence.message, isNull);
    expect(app.ui.themeMode, ThemeMode.system);
  });

  test('UiSettings round-trips without saving on the apply path', () async {
    final UiSettings source = UiSettings(quality: GlassQuality.values.last);
    source.setThemeMode(ThemeMode.light);
    source.setAccent(const Color(0xFFFF7A45));
    final UiSettings target =
        UiSettings(quality: GlassQuality.values.first);
    int notifications = 0;
    target.addListener(() => notifications++);
    target.applyJson(source.toJson());

    expect(target.quality, GlassQuality.values.last);
    expect(target.themeMode, ThemeMode.light);
    expect(target.accent, const Color(0xFFFF7A45));
    expect(notifications, greaterThan(0));

    final int before = notifications;
    target.applyJson(source.toJson());
    expect(notifications, before, reason: '重复 apply 必须是幂等的');
  });

  test('GlobalSettings round-trips and tolerates unknown enum names', () {
    const GlobalSettings source = GlobalSettings(
      confirmBeforeLaunch: false,
      javaMajor: 21,
      memoryMb: 3072,
      jvmArgs: '-XX:+UseG1GC',
      envVars: <GlobalEnvVar>[GlobalEnvVar('MESA_GL_VERSION', '4.6')],
      graphicsBackend: GraphicsBackend.vulkan,
      vulkanStrategy: VulkanStrategy.nativePassthrough,
      driverChoice: DriverChoice.system,
      upscalingMode: ScaleMode.modeA,
      frameGenerationMode: ScaleMode.modeB,
      performancePolicy: PerformancePolicy.performance,
      mouseTouchPreset: MouseTouchPreset.standard,
      adbEnabled: true,
      rootEnabled: true,
    );
    expect(GlobalSettings.fromJson(source.toJson()), source);

    final GlobalSettings loose = GlobalSettings.fromJson(
      <String, Object?>{
        'graphicsBackend': 'somethingElse',
        'memoryMb': 'not an int',
        'envVars': <Object?>[
          <String, Object?>{'name': '1BAD', 'value': 'x'},
          <String, Object?>{'name': 'GOOD', 'value': 'y'},
        ],
      },
    );
    expect(loose.graphicsBackend, GraphicsBackend.unset);
    expect(loose.memoryMb, 0);
    expect(loose.envVars.map((GlobalEnvVar e) => e.name), <String>['GOOD']);
  });

  test('aborts the save when no location is writable at all', () async {
    final Directory dir = _tempDir();
    final SettingsStorage storage = SettingsStorage(
      primaryPath: '${dir.path}/x/y/settings.json',
      fallbackPath: null,
    );
    final SettingsSaveResult result = await storage.write('{}');
    expect(result.saved, isTrue);
    expect(result.location, SettingsLocation.publicRoot);

    final SettingsStorage broken = SettingsStorage(
      primaryPath: '/proc/nope/settings.json',
      fallbackPath: null,
    );
    final SettingsSaveResult failed = await broken.write('{}');
    expect(failed.saved, isFalse);
    expect(failed.location, SettingsLocation.none);
    expect(failed.message, contains('设置保存失败'));
  });

  testWidgets('storage management through actual launcher settings',
      (WidgetTester tester) async {
    final session = StorageSession(StorageBootstrap(StorageManager()));
    addTearDown(session.dispose);
    final _PendingStorage storage = _PendingStorage();
    final SettingsPersistence persistence = SettingsPersistence(storage: storage);
    final UiSettings settings =
        UiSettings(quality: GlassQuality.lite, persistence: persistence);
    final GlobalSettingsStore global = GlobalSettingsStore(persistence: persistence);
    persistence.bind(
      uiSection: settings.toJson,
      globalSection: global.toJson,
      applyUi: settings.applyJson,
      applyGlobal: global.applyJson,
    );
    tester.view.physicalSize = const Size(800, 220) * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
            home: HomeShell(
              storageSession: session,
              settings: settings,
              profile: _profile,
              store: InstanceStore.seeded(storage: FakeInstanceStorage()),
              globalSettings: global,
              persistence: persistence,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    final launcher = find.text('启动器').first;
    await tester.ensureVisible(launcher);
    await tester.tap(launcher);
    await tester.pumpAndSettle();
    for (final height in <double>[220, 300]) {
      tester.view.physicalSize = Size(800, height) * 2.0;
      await tester.pumpAndSettle();
      expect(find.text('存储管理'), findsOneWidget);
      final retry = find.byKey(const Key('storage-recheck'));
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('pending settings write disables dismissal until completion',
      (WidgetTester tester) async {
    final _PendingStorage storage = _PendingStorage();
    final SettingsPersistence persistence = SettingsPersistence(storage: storage);
    final UiSettings settings =
        UiSettings(quality: GlassQuality.lite, persistence: persistence);
    final GlobalSettingsStore global = GlobalSettingsStore(persistence: persistence);
    persistence.bind(
      uiSection: settings.toJson,
      globalSection: global.toJson,
      applyUi: settings.applyJson,
      applyGlobal: global.applyJson,
    );
    tester.view.physicalSize = const Size(800, 220) * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
            home: HomeShell(
              settings: settings,
              profile: _profile,
              store: InstanceStore.seeded(storage: FakeInstanceStorage()),
              globalSettings: global,
              persistence: persistence,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    final Finder banner = find.byKey(const Key('settings-storage-banner'));
    expect(banner, findsNothing);
    global.setMemoryMb(4096);
    for (final double height in <double>[220, 300]) {
      tester.view.physicalSize = Size(800, height) * 2.0;
      await tester.pumpAndSettle();
      expect(persistence.saving, isTrue);
      expect(find.text('正在保存设置…'), findsOneWidget);
      final Finder button = find.descendant(of: banner, matching: find.byType(TextButton));
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      expect(tester.takeException(), isNull);
    }
    storage.result.complete(const SettingsSaveResult(
      saved: true,
      location: SettingsLocation.publicRoot,
      path: '/test/settings.json',
    ));
    await tester.pumpAndSettle();
    expect(persistence.saving, isFalse);
    expect(banner, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the settings page shows the storage banner on a failed write',
      (WidgetTester tester) async {
    final Directory dir = _tempDir();
    File('${dir.path}/blockedA').writeAsStringSync('x');
    late SettingsPersistence persistence;
    late UiSettings settings;
    late GlobalSettingsStore global;
    await tester.runAsync<void>(() async {
      persistence = SettingsPersistence(
        storage: SettingsStorage(
          primaryPath: '${dir.path}/blockedA/settings.json',
          fallbackPath: null,
        ),
      );
      settings =
          UiSettings(quality: GlassQuality.lite, persistence: persistence);
      global = GlobalSettingsStore(
        persistence: persistence,
      );
      persistence.bind(
        uiSection: settings.toJson,
        globalSection: global.toJson,
        applyUi: settings.applyJson,
        applyGlobal: global.applyJson,
      );
      await persistence.load();
      global.setMemoryMb(4096);
      await persistence.flush().timeout(const Duration(seconds: 10));
    });
    expect(persistence.failed, isTrue, reason: '写入必须真的失败才算失败态');

    tester.view.physicalSize = const Size(800, 220) * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
            home: HomeShell(
              settings: settings,
              profile: _profile,
              store: InstanceStore.seeded(storage: FakeInstanceStorage()),
              globalSettings: global,
              persistence: persistence,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-storage-banner')), findsOneWidget);
    expect(find.textContaining('设置保存失败'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '800×220 有横幅也不能溢出');
    tester.view.physicalSize = const Size(800, 300) * 2.0;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-storage-banner')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-storage-banner')), findsNothing);
  });
}