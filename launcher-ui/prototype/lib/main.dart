import 'package:flutter/material.dart';

import 'glass/glass_engine.dart';
import 'glass/glass_quality.dart';
import 'pages/home_shell.dart';
import 'state/ui_settings.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Optional: preload the compiled shader so the first frame already refracts.
  await GlassEngine.instance.warmup();

  final profile = await DeviceProbe.probe();
  final settings = UiSettings(quality: pickGlassQuality(profile));

  runApp(AggregationUiPrototype(settings: settings, profile: profile));
}

class AggregationUiPrototype extends StatelessWidget {
  const AggregationUiPrototype({
    super.key,
    required this.settings,
    required this.profile,
  });

  final UiSettings settings;
  final DeviceProfile profile;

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
          home: HomeShell(settings: settings, profile: profile),
        );
      },
    );
  }
}