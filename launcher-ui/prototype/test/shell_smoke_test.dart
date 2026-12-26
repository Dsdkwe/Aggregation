import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

Widget _buildApp(UiSettings settings, DeviceProfile profile) {
  return AnimatedBuilder(
    animation: settings,
    builder: (context, _) {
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
        home: HomeShell(settings: settings, profile: profile),
      );
    },
  );
}

void main() {
  const profile = DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

  Future<UiSettings> pumpLandscape(WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = UiSettings(quality: GlassQuality.lite);
    await tester.pumpWidget(_buildApp(settings, profile));
    await tester.pumpAndSettle();
    return settings;
  }

  testWidgets('landscape main screen exposes the required layout anchors',
      (tester) async {
    await pumpLandscape(tester);

    expect(find.text('开始游戏'), findsOneWidget);
    expect(find.textContaining('版本选择器'), findsOneWidget);
    expect(find.text('实例独立设置'), findsOneWidget);
    expect(find.text('全局设置'), findsOneWidget);
    expect(find.text('插件中心'), findsOneWidget);
    expect(find.text('下载管理'), findsOneWidget);
  });

  testWidgets('glass bottom navigation switches to the settings page',
      (tester) async {
    await pumpLandscape(tester);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    expect(find.text('主题模式'), findsOneWidget);
    expect(find.text('玻璃画质（低端降级验证）'), findsOneWidget);
  });

  testWidgets('quality can be lowered from the settings page', (tester) async {
    final settings = await pumpLandscape(tester);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(GlassQuality.off.label));
    await tester.pumpAndSettle();

    expect(settings.quality, GlassQuality.off);
    expect(find.textContaining('当前档位：${GlassQuality.off.label}'),
        findsOneWidget);
  });

  testWidgets('theme mode and accent can be changed without errors',
      (tester) async {
    final settings = await pumpLandscape(tester);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.dark);

    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.light);
  });

  testWidgets('the glass bottom nav renders every entry', (tester) async {
    await pumpLandscape(tester);

    expect(find.text('主界面'), findsOneWidget);
    expect(find.text('实例'), findsWidgets);
    expect(find.text('下载与插件'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });
}