import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass/glass_engine.dart';
import 'glass/glass_quality.dart';
import 'pages/home_shell.dart';
import 'state/instance_store.dart';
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
  final settings = UiSettings(quality: pickGlassQuality(profile));

  // ROUND3: instance configuration store. A missing / unwritable file simply
  // leaves the app in memory-only mode, which the instance tab states.
  final FileInstanceStorage instanceStorage = FileInstanceStorage();
  // ROUND3: a pre-ROUND3 index living in the app-private directory is copied
  // into the shared root once; the legacy file is never written to or deleted.
  await instanceStorage.migrateLegacy();
  final store = InstanceStore.seeded(storage: instanceStorage);
  await store.restore();

  runApp(
    AggregationUiPrototype(settings: settings, profile: profile, store: store),
  );
}

class AggregationUiPrototype extends StatelessWidget {
  const AggregationUiPrototype({
    super.key,
    required this.settings,
    required this.profile,
    this.store,
  });

  final UiSettings settings;
  final DeviceProfile profile;
  final InstanceStore? store;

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
          home: HomeShell(settings: settings, profile: profile, store: store),
        );
      },
    );
  }
}