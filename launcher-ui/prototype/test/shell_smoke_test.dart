import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/models/global_settings.dart';
import 'package:aggregation_ui_prototype/pages/download_manager_page.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/pages/instance_list_page.dart';
import 'package:aggregation_ui_prototype/pages/settings_page.dart';
import 'package:aggregation_ui_prototype/pages/version_management_page.dart';
import 'package:aggregation_ui_prototype/state/global_settings_store.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'package:aggregation_ui_prototype/widgets/settings_widgets.dart';

import 'support/fake_instance_storage.dart';

Widget _buildApp(
  UiSettings settings,
  DeviceProfile profile,
  InstanceStore store, {
  GlobalSettingsStore? globalSettings,
}) {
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
        home: HomeShell(
          settings: settings,
          profile: profile,
          store: store,
          globalSettings: globalSettings,
        ),
      );
    },
  );
}

void main() {
  const profile = DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

  /// Pumps the shell at a given **logical** size (dpr is pinned to 2.0).
  Future<UiSettings> pumpAt(
    WidgetTester tester,
    Size logicalSize, {
    InstanceStore? store,
    GlobalSettingsStore? globalSettings,
  }) async {
    tester.view.physicalSize = logicalSize * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = UiSettings(quality: GlassQuality.lite);
    // Layout failures (RenderFlex overflow) are reported through
    // `FlutterError.onError`. Mirror every detail into the test log so the CI
    // output names the offending widget chain, then hand it to the framework
    // so `takeException()` still fails the test.
    final void Function(FlutterErrorDetails)? previousOnError =
        FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      debugPrint('LAYOUT-DIAG($logicalSize) >>> $details');
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);
    await tester.pumpWidget(
      _buildApp(
        settings,
        profile,
        store ?? InstanceStore.seeded(storage: FakeInstanceStorage()),
        globalSettings: globalSettings,
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  Future<UiSettings> pumpLandscape(WidgetTester tester) =>
      pumpAt(tester, const Size(1200, 540));

  /// Opens the settings page (D6: left category column + right content).
  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
  }

  /// Taps one of the 13 left-column categories by its stable key. In the tight
  /// tiers the tile can sit below the fold, so scroll it into view first.
  Future<void> tapCategory(
    WidgetTester tester,
    GlobalSettingsCategory category,
  ) async {
    final Finder tile = find.byKey(SettingsPage.categoryKey(category));
    expect(tile, findsOneWidget, reason: '缺少分类 ' + category.label);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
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

  testWidgets('roomy tier still pins the bottom cluster to the bottom edge',
      (tester) async {
    // 1200x540 with no system insets: the content box ends at 540 - (52 nav +
    // 8 gap + 8 above) = 472. The start button must sit on that edge, i.e. the
    // minHeight box really does stretch the column instead of stacking both
    // clusters at the top.
    await pumpLandscape(tester);
    final Rect button = tester.getRect(
      find.widgetWithText(GlassButton, '开始游戏'),
    );
    expect(button.bottom, closeTo(472, 6));
  });

  // ROUND3 stage 3: the settings page now lists the 13 required categories.
  testWidgets('settings page exposes all 13 categories (D6 two-column)',
      (tester) async {
    await pumpLandscape(tester);
    await openSettings(tester);

    expect(GlobalSettingsCategory.values.length, 13);
    for (final GlobalSettingsCategory category
        in GlobalSettingsCategory.values) {
      expect(
        find.byKey(SettingsPage.categoryKey(category)),
        findsOneWidget,
        reason: 'left column is missing ' + category.label,
      );
    }

    // Right column starts on the appearance category (the only wired one).
    expect(find.text('主题模式'), findsOneWidget);
    expect(
      find.text('玻璃画质（低端降级验证）'),
      findsOneWidget,
    );
    expect(find.textContaining('玻璃层数'), findsOneWidget);

    // Switching the category swaps the right column.
    await tapCategory(tester, GlobalSettingsCategory.graphics);
    expect(
      find.textContaining('未接入任何图形后端切换'),
      findsOneWidget,
    );
    expect(find.text('主题模式'), findsNothing);
  });

  // ROUND3 stage 3: only 外观与主题 is wired; the other 12 groups are
  // local configuration only and must say 未接入 out loud.
  testWidgets('every unwired category carries the badge', (tester) async {
    await pumpLandscape(tester);
    await openSettings(tester);

    for (final GlobalSettingsCategory category
        in GlobalSettingsCategory.values) {
      await tapCategory(tester, category);
      final int badges = tester.widgetList(find.byType(UnwiredBadge)).length;
      if (category.wired) {
        expect(badges, 0,
            reason: category.label + ' is wired, no badge expected');
      } else {
        expect(badges, greaterThanOrEqualTo(1),
            reason: category.label + ' must be labelled 未接入');
      }
    }
  });

  testWidgets('quality can be lowered from the settings page', (tester) async {
    final settings = await pumpLandscape(tester);
    await openSettings(tester);

    final Finder lowChip =
        find.widgetWithText(ChoiceChip, GlassQuality.off.label);
    await tester.ensureVisible(lowChip);
    await tester.pumpAndSettle();
    await tester.tap(lowChip);
    await tester.pumpAndSettle();

    expect(settings.quality, GlassQuality.off);
    expect(find.textContaining('当前档位：${GlassQuality.off.label}'),
        findsOneWidget);
  });

  testWidgets('theme mode and accent can be changed without errors',
      (tester) async {
    final settings = await pumpLandscape(tester);
    await openSettings(tester);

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

  // ROUND3: the instance tab is no longer a placeholder — it lists the store
  // contents and states that nothing is scanned or launched yet.
  testWidgets('instance tab lists the local store and marks what is unwired',
      (tester) async {
    await pumpLandscape(tester);
    await tester.tap(find.text('实例'));
    await tester.pumpAndSettle();

    final Finder page = find.byType(InstanceListPage);
    expect(page, findsOneWidget);
    expect(
      find.descendant(of: page, matching: find.text('实例列表')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: page,
        matching: find.textContaining('未扫描磁盘'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: page, matching: find.text('默认实例')),
      findsOneWidget,
    );
  });

  // L-group: the layout must survive the real 360 dp-tall landscape window and
  // the tighter tiers below it. A RenderFlex overflow is reported through
  // `FlutterError.onError`, so `takeException()` really does catch it.
  group('no layout overflow', () {
    const List<Size> sizes = <Size>[
      Size(800, 360), // target device, landscape
      Size(800, 300), // regular tier
      Size(800, 220), // compact tier (content height < 152 dp)
      Size(1280, 800), // roomy
    ];

    for (final Size size in sizes) {
      testWidgets('main page at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        await pumpAt(tester, size);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'settings page at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        await pumpAt(tester, size);
        await openSettings(tester);
        expect(tester.takeException(), isNull);

        // Every one of the 13 categories must render without overflowing.
        for (final GlobalSettingsCategory category
            in GlobalSettingsCategory.values) {
          await tapCategory(tester, category);
          expect(tester.takeException(), isNull,
              reason: 'category "' +
                  category.label +
                  '" at ${size.width}x${size.height}');
        }
      });

      // ROUND3: the instance tab (store-backed, 4 action buttons per row) and
      // the per-instance settings page must also survive the tight tiers.
      testWidgets(
          'instance pages at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        final InstanceStore store =
            InstanceStore.seeded(storage: FakeInstanceStorage());
        store.create(name: '生存存档');
        store.create(name: '一个非常非常长的实例名称用于验证省略号与按钮布局');
        await pumpAt(tester, size, store: store);
        await tester.tap(find.text('实例'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'instance list at ${size.width}x${size.height}');

        final Finder openButton = find
            .descendant(
              of: find.byType(InstanceListPage),
              matching: find.widgetWithText(GlassButton, '设置'),
            )
            .first;
        // In the compact tier the first row can sit below the fold: scroll it
        // into view before tapping (the list owns a SingleChildScrollView).
        await tester.ensureVisible(openButton);
        await tester.pumpAndSettle();
        await tester.tap(openButton);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'instance settings at ${size.width}x${size.height}');
      });
      // ROUND3 stage 2: the version management page (type chips + candidate
      // rows + loader block) and the version detail page must also survive.
      testWidgets(
          'version pages at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        await pumpAt(tester, size);
        await tester.tap(find.text('实例'));
        await tester.pumpAndSettle();
        final Finder openVersions = find
            .descendant(
              of: find.byType(InstanceListPage),
              matching: find.widgetWithText(GlassButton, '版本管理'),
            )
            .first;
        await tester.ensureVisible(openVersions);
        await tester.pumpAndSettle();
        await tester.tap(openVersions);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'version list at ${size.width}x${size.height}');
        final Finder detailButton = find
            .descendant(
              of: find.byType(VersionManagementPage),
              matching: find.widgetWithText(GlassButton, '详情'),
            )
            .first;
        await tester.ensureVisible(detailButton);
        await tester.pumpAndSettle();
        await tester.tap(detailButton);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: 'version detail at ${size.width}x${size.height}');
      });
    }
  });

  group('download tab at four sizes', () {
    const List<Size> sizes = <Size>[
      Size(800, 360),
      Size(800, 300),
      Size(800, 220),
      Size(1280, 800),
    ];
    for (final Size size in sizes) {
      testWidgets(
          'download tab at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        await pumpAt(tester, size);
        await tester.tap(find.text('下载与插件'));
        await tester.pumpAndSettle();
        expect(find.byType(DownloadManagerPage), findsOneWidget);
        expect(tester.takeException(), isNull,
            reason: 'download tab at ${size.width}x${size.height}');
        final Finder openEntry = find
            .descendant(
              of: find.byType(DownloadManagerPage),
              matching: find.widgetWithText(GlassButton, 'Minecraft 核心 1.21.4'),
            )
            .first;
        await tester.ensureVisible(openEntry);
        await tester.pumpAndSettle();
        await tester.tap(openEntry);
        await tester.pumpAndSettle();
        expect(find.text('未接入下载引擎'), findsOneWidget);
        expect(tester.takeException(), isNull,
            reason: 'download dialog at ${size.width}x${size.height}');
        final Finder dismiss =
            find.widgetWithText(GlassButton, '知道了');
        await tester.ensureVisible(dismiss);
        await tester.pumpAndSettle();
        await tester.tap(dismiss);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
