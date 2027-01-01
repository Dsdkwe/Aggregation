import 'services/index_recovery.dart';
import 'services/storage_layout.dart';
import 'pages/permissions.dart';
import 'dart:io';
import 'services/settings_transfer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass/glass_engine.dart';
import 'glass/glass_quality.dart';
import 'pages/home_shell.dart';
import 'pages/storage_guide.dart';
import 'services/settings_storage.dart';
import 'services/storage_bootstrap.dart';
import 'services/storage_manager.dart';
import 'state/storage_session.dart';
import 'state/global_settings_store.dart';
import 'state/instance_store.dart';
import 'state/settings_persistence.dart';
import 'state/ui_settings.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 强行锁横屏：即使系统开了「强制竖屏 / 自动旋转关闭」，Activity 仍以横屏呈现。
  // Dart 侧锁 + CI 里对生成的 AndroidManifest.xml 追加 screenOrientation=sensorLandscape
  // 是双保险（见 .github/workflows/flutter-prototype-ci.yml）。
  await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  // Optional: preload the compiled shader so the first frame already refracts.
  await GlassEngine.instance.warmup();

  final profile = await DeviceProbe.probe();
  if (await needsPermissionGuide()) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAggregationTheme(brightness: Brightness.dark,
          accent: const Color(0xFFFF7A45), quality: pickGlassQuality(profile)),
      home: PermissionPanel(start: (skip) => startLauncher(profile, skip)),
    ));
    return;
  }
  await startLauncher(profile, false);
}

Future<void> startLauncher(DeviceProfile profile, bool skipStorage) async {

  // ROUND3 stage 1: one settings document (`<root>/config/settings.json`).
  // Reading happens before the first frame so the UI never flashes defaults
  // the user already changed; a failed read / write is reported, never hidden.
  final session = StorageSession(StorageBootstrap(StorageManager()),
      recovery: IndexRecovery(StorageLayout.defaultRootPath),
      preference: File('${SettingsStorage.defaultFallbackPath}.mode'),
      transfer: SettingsTransfer(File(SettingsStorage.defaultPrimaryPath),
          File(SettingsStorage.defaultFallbackPath)));
  await session.refresh();
  if (skipStorage) await session.selectPrivate();
  final SettingsPersistence persistence = SettingsPersistence(
    storage: SettingsStorage(
      usePrivate: () => session.privateSelected && !session.checking && session.pair == null,
      canReadPublic: () => session.readable,
      canWritePublic: () => session.canSaveSettings,
    ),
  );
  final settings = UiSettings(
    quality: pickGlassQuality(profile),
    persistence: persistence,
  );
  final GlobalSettingsStore globalSettings =
      GlobalSettingsStore(persistence: persistence);
  persistence.bind(
    uiSection: settings.toJson,
    globalSection: globalSettings.toJson,
    applyUi: settings.applyJson,
    applyGlobal: globalSettings.applyJson,
  );
  await persistence.load();

  // ROUND3: instance configuration store. A missing / unwritable file simply
  // leaves the app in memory-only mode, which the instance tab states.
  final FileInstanceStorage instanceStorage = FileInstanceStorage(
    canReadPublic: () => session.readable,
    canWritePublic: () => session.indexWritable,
  );
  // ROUND3: a pre-ROUND3 index living in the app-private directory is copied
  // into the shared root once; the legacy file is never written to or deleted.
  if (session.indexWritable) await instanceStorage.migrateLegacy();
  final store = InstanceStore.seeded(storage: instanceStorage);
  await store.restore();
  session.flush = persistence.flush;
  session.dirtyInstances = () => store.hasUnsavedChanges;
  session.reloadIndex = () async {
    final expected = session.review!.entries;
    await store.restore();
    return !store.hasUnsavedChanges && store.instances.length == expected.length &&
        expected.every((row) => store.instances.any((i) => i.id == row['id'] && i.name == row['name']));
  };
  session.prepare = () async {
    await persistence.flush();
    if (store.hasUnsavedChanges) return false;
    await persistence.load();
    await store.restore();
    return !store.hasUnsavedChanges && !persistence.failed;
  };
  void syncAccess() => store.setStorageAccessible(session.indexWritable);
  syncAccess();
  session.addListener(syncAccess);
  session.attach();

  runApp(
    AggregationUiPrototype(
      storageSession: session,
      settings: settings,
      profile: profile,
      store: store,
      globalSettings: globalSettings,
      persistence: persistence,
    ),
  );
}

class AggregationUiPrototype extends StatelessWidget {
  const AggregationUiPrototype({
    super.key,
    required this.settings,
    required this.profile,
    this.storageSession,
    this.store,
    this.globalSettings,
    this.persistence,
  });

  final UiSettings settings;
  final DeviceProfile profile;
  final StorageSession? storageSession;
  final InstanceStore? store;
  final GlobalSettingsStore? globalSettings;
  final SettingsPersistence? persistence;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return MaterialApp(
          title: 'Aggregation UI Prototype',
          debugShowCheckedModeBanner: false,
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
          home: StorageGate(
            session: storageSession,
            child: HomeShell(
              storageSession: storageSession,
              settings: settings,
              profile: profile,
              store: store,
              globalSettings: globalSettings,
              persistence: persistence,
            ),
          ),
        );
      },
    );
  }
}