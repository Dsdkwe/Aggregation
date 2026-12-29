import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/pages/adb_settings_page.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/pages/root_settings_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

import 'support/fake_instance_storage.dart';

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

Future<void> _pumpShell(WidgetTester tester, GlobalSettingsStore store) async {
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
          home: HomeShell(
            settings: settings,
            profile: _profile,
            store: InstanceStore.seeded(storage: FakeInstanceStorage()),
            globalSettings: store,
          ),
        );
      },
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('设置'));
  await tester.pumpAndSettle();
}

Future<void> _tapCategory(
  WidgetTester tester,
  GlobalSettingsCategory category,
) async {
  final Finder tile = find.byKey(SettingsPage.categoryKey(category));
  expect(tile, findsOneWidget);
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _tapButton(WidgetTester tester, String label) async {
  final Finder button = find.widgetWithText(GlassButton, label);
  expect(button, findsOneWidget, reason: 'button "$label" not found');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  group('GlobalSettingsStore (local configuration only)', () {
    test('defaults are honest about what is not wired', () {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);

      expect(store.wired, isFalse);
      expect(store.adbStatusLabel, contains('未接入'));
      expect(store.rootStatusLabel, contains('未接入'));
      expect(store.value, const GlobalSettings());
      expect(store.value.javaMajor, 0);
      expect(store.value.memoryMb, 0);
      expect(store.value.envVars, isEmpty);
      expect(store.errorMessage, isNull);
    });

    test('setters notify once and ignore identical values', () {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);

      int notifications = 0;
      store.addListener(() => notifications++);

      store.setGraphicsBackend(GraphicsBackend.vulkan);
      expect(notifications, 1);
      expect(store.value.graphicsBackend, GraphicsBackend.vulkan);

      // Same value again: no rebuild (== early-return in _set).
      store.setGraphicsBackend(GraphicsBackend.vulkan);
      expect(notifications, 1);

      store.setVulkanStrategy(VulkanStrategy.nativePassthrough);
      store.setDriverChoice(DriverChoice.custom);
      store.setUpscalingMode(ScaleMode.modeA);
      store.setFrameGenerationMode(ScaleMode.modeB);
      store.setPerformancePolicy(PerformancePolicy.extreme);
      store.setMouseTouchPreset(MouseTouchPreset.standard);
      store.setConfirmBeforeLaunch(false);
      store.setJavaMajor(21);
      store.setMemoryMb(4096);
      store.setAdbEnabled(true);
      store.setRootEnabled(true);
      expect(notifications, 12);

      expect(store.value.vulkanStrategy, VulkanStrategy.nativePassthrough);
      expect(store.value.driverChoice, DriverChoice.custom);
      expect(store.value.upscalingMode, ScaleMode.modeA);
      expect(store.value.frameGenerationMode, ScaleMode.modeB);
      expect(store.value.performancePolicy, PerformancePolicy.extreme);
      expect(store.value.mouseTouchPreset, MouseTouchPreset.standard);
      expect(store.value.confirmBeforeLaunch, isFalse);
      expect(store.value.javaMajor, 21);
      expect(store.value.memoryMb, 4096);
      expect(store.value.adbEnabled, isTrue);
      expect(store.value.rootEnabled, isTrue);
    });

    test('JVM arguments are trimmed', () {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);

      store.setJvmArgs('  -XX:+UseG1GC -Xmx2G  ');
      expect(store.value.jvmArgs, '-XX:+UseG1GC -Xmx2G');
    });

    test('environment variable names are validated, values never exported', () {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);

      expect(GlobalEnvVar.isValidName('JAVA_HOME'), isTrue);
      expect(GlobalEnvVar.isValidName('_a1'), isTrue);
      expect(GlobalEnvVar.isValidName('1BAD'), isFalse);
      expect(GlobalEnvVar.isValidName('BAD-NAME'), isFalse);
      expect(GlobalEnvVar.isValidName(''), isFalse);

      expect(store.addEnvVar('1BAD', 'x'), isFalse);
      expect(store.errorMessage, contains('环境变量名无效'));

      expect(store.addEnvVar('A', 'line1\nline2'), isFalse);
      expect(store.errorMessage, contains('不能换行'));

      expect(store.addEnvVar('JAVA_HOME', '/opt/java'), isTrue);
      expect(store.errorMessage, isNull);
      expect(store.value.envVars.length, 1);
      expect(store.value.envVars.single.display, 'JAVA_HOME=/opt/java');

      // Re-adding the same name replaces instead of duplicating.
      expect(store.addEnvVar('JAVA_HOME', '/opt/jdk17'), isTrue);
      expect(store.value.envVars.length, 1);
      expect(store.value.envVars.single.value, '/opt/jdk17');

      expect(store.removeEnvVar('MISSING'), isFalse);
      expect(store.removeEnvVar('JAVA_HOME'), isTrue);
      expect(store.value.envVars, isEmpty);
    });

    test('resetToDefaults clears values and the last error', () {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);

      store.setPerformancePolicy(PerformancePolicy.performance);
      store.addEnvVar('1BAD', 'x');
      expect(store.errorMessage, isNotNull);

      store.resetToDefaults();
      expect(store.value, const GlobalSettings());
      expect(store.errorMessage, isNull);
    });

    test('GlobalSettings equality compares the environment list by value', () {
      const GlobalSettings a = GlobalSettings(
        envVars: <GlobalEnvVar>[GlobalEnvVar('A', '1')],
      );
      const GlobalSettings b = GlobalSettings(
        envVars: <GlobalEnvVar>[GlobalEnvVar('A', '1')],
      );
      const GlobalSettings c = GlobalSettings(
        envVars: <GlobalEnvVar>[GlobalEnvVar('A', '2')],
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
      expect(a.copyWith(javaMajor: 17).javaMajor, 17);
      expect(a.copyWith(javaMajor: 17) == a, isFalse);
    });
  });

  group('global settings UI', () {
    testWidgets('a chip selection round-trips through the local store',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.performance);

      final Finder chip = find.widgetWithText(ChoiceChip, '破坏神');
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();

      expect(store.value.performancePolicy, PerformancePolicy.extreme);
      expect(tester.takeException(), isNull);
    });

    testWidgets('JVM arguments are stored trimmed from the text field',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.jvmDefaults);

      final Finder field = find.byType(TextField);
      expect(field, findsOneWidget);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, '  -XX:+UseG1GC  ');
      await tester.pumpAndSettle();

      await _tapButton(tester, '保存参数');
      expect(store.value.jvmArgs, '-XX:+UseG1GC');
      expect(tester.takeException(), isNull);
    });

    testWidgets('environment variables can be added and rejected from the UI',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.environment);

      expect(find.text('尚未配置任何环境变量。'), findsOneWidget);

      // Invalid name: the prompt returns and the store reports the failure.
      await _tapButton(tester, '添加环境变量');
      await tester.enterText(find.byType(TextField), '1BAD=x');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, '确定'));
      await tester.pumpAndSettle();
      expect(store.value.envVars, isEmpty);
      expect(find.textContaining('校验失败'), findsOneWidget);

      // Valid NAME=VALUE: split on the first '=' and listed in place.
      await _tapButton(tester, '添加环境变量');
      await tester.enterText(find.byType(TextField), 'JAVA_HOME=/opt/java');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, '确定'));
      await tester.pumpAndSettle();
      expect(store.value.envVars.single.display, 'JAVA_HOME=/opt/java');
      expect(find.text('JAVA_HOME=/opt/java'), findsOneWidget);
      expect(find.textContaining('校验失败'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ADB gets its own page and a real local switch',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.adb);

      expect(find.textContaining(store.adbStatusLabel), findsOneWidget);
      expect(find.byType(AdbSettingsPage), findsNothing);

      await _tapButton(tester, '打开 ADB 管理页');
      expect(find.byType(AdbSettingsPage), findsOneWidget);
      expect(find.textContaining('独立页面'), findsOneWidget);
      expect(find.text(store.adbStatusLabel), findsOneWidget);

      final Finder toggle = find.descendant(
        of: find.byType(AdbSettingsPage),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(store.value.adbEnabled, isTrue);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Root gets its own page and a real local switch',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.root);

      expect(find.textContaining(store.rootStatusLabel), findsOneWidget);
      expect(find.byType(RootSettingsPage), findsNothing);

      await _tapButton(tester, '打开 Root 管理页');
      expect(find.byType(RootSettingsPage), findsOneWidget);
      expect(find.textContaining('独立页面'), findsOneWidget);
      expect(find.text(store.rootStatusLabel), findsOneWidget);

      final Finder toggle = find.descendant(
        of: find.byType(RootSettingsPage),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(store.value.rootEnabled, isTrue);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the plugin import button is disabled (no plugin host)',
        (tester) async {
      final GlobalSettingsStore store = GlobalSettingsStore();
      addTearDown(store.dispose);
      await _pumpShell(tester, store);
      await _openSettings(tester);
      await _tapCategory(tester, GlobalSettingsCategory.plugins);

      expect(find.textContaining('插件宿主未接入'), findsOneWidget);
      final GlassButton importButton =
          tester.widget<GlassButton>(find.widgetWithText(GlassButton, '导入插件'));
      expect(importButton.onTap, isNull,
          reason: 'no plugin host exists, the button must stay disabled');
    });
  });
}