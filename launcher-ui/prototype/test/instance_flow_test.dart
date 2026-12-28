import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/home_shell.dart';
import 'package:aggregation_ui_prototype/pages/instance_list_page.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';

import 'support/fake_instance_storage.dart';

const DeviceProfile _profile =
    DeviceProfile(cores: 8, ramMb: 12000, source: 'test');

Future<void> _pumpShell(
  WidgetTester tester,
  InstanceStore store, {
  Size size = const Size(1200, 540),
}) async {
  tester.view.physicalSize = size * 2.0;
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

Future<void> _openInstanceTab(WidgetTester tester) async {
  await tester.tap(find.text('实例'));
  await tester.pumpAndSettle();
}

void main() {
  group('InstanceStore', () {
    test('create / rename / select / delete round-trip through storage',
        () async {
      final FakeInstanceStorage storage = FakeInstanceStorage();
      final InstanceStore store = InstanceStore(storage: storage);

      expect(store.isEmpty, isTrue);
      expect(store.selected, isNull);

      final MinecraftInstance first = store.create(name: '生存');
      expect(store.selectedId, first.id);
      expect(store.rename(first.id, '生存 1.21'), isTrue);
      expect(store.byId(first.id)!.name, '生存 1.21');

      final MinecraftInstance second = store.create(name: '整合包');
      expect(store.selectedId, second.id);
      store.select(first.id);
      expect(store.selected!.id, first.id);

      // A fresh store must read the same list back.
      final InstanceStore restored = InstanceStore(storage: storage);
      await restored.restore();
      expect(restored.instances.length, 2);
      expect(restored.byId(first.id)!.name, '生存 1.21');
      expect(restored.selectedId, first.id);

      expect(store.delete(first.id), isTrue);
      expect(store.instances.length, 1);
      // The selection falls back to the first remaining instance.
      expect(store.selectedId, second.id);
      expect(store.delete('does-not-exist'), isFalse);
    });

    test('empty names are rejected', () {
      final InstanceStore store = InstanceStore();
      final MinecraftInstance instance = store.create(name: '  ');
      expect(instance.name, '新实例');
      expect(store.rename(instance.id, '   '), isFalse);
      expect(store.byId(instance.id)!.name, '新实例');
    });

    test('corrupt json leaves the in-memory state untouched', () async {
      final FakeInstanceStorage storage =
          FakeInstanceStorage(data: '{not valid json');
      final InstanceStore store = InstanceStore.seeded(storage: storage);
      await store.restore();
      expect(store.instances.length, 1);
      expect(store.instances.first.name, '默认实例');
    });

    test('a failing write flips the store into memory-only mode', () async {
      final FakeInstanceStorage storage =
          FakeInstanceStorage(failWrites: true);
      final InstanceStore store = InstanceStore.seeded(storage: storage);
      expect(store.persistenceAvailable, isTrue);

      store.create(name: '写不进去');
      await Future<void>.delayed(Duration.zero);
      expect(storage.writeCount, 1);
      expect(store.persistenceAvailable, isFalse);
    });

    test('loader + java + memory travel through JSON', () async {
      final FakeInstanceStorage storage = FakeInstanceStorage();
      final InstanceStore store = InstanceStore(storage: storage);
      final MinecraftInstance created = store.create(name: 'Fabric 实例');
      store.update(
        created.copyWith(
          minecraftVersion: '1.21.4',
          loader: LoaderKind.fabric,
          loaderVersion: '0.16.10',
          javaMajor: 21,
          memoryMb: 4096,
          jvmArgs: '-XX:+UseG1GC',
        ),
      );

      final InstanceStore restored = InstanceStore(storage: storage);
      await restored.restore();
      final MinecraftInstance? loaded = restored.byId(created.id);
      expect(loaded, isNotNull);
      expect(loaded!.versionLabel, '1.21.4 · Fabric 0.16.10');
      expect(loaded.javaLabel, 'Java 21');
      expect(loaded.memoryLabel, '4096 MB');
      expect(loaded.jvmArgs, '-XX:+UseG1GC');
    });
  });

  group('instance UI', () {
    testWidgets('creating an instance through the prompt adds a row',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openInstanceTab(tester);

      await tester.tap(find.widgetWithText(GlassButton, '新建实例'));
      await tester.pumpAndSettle();
      expect(find.text('新建实例'), findsWidgets);

      await tester.enterText(find.byType(TextField), '1.21 生存');
      await tester.tap(find.widgetWithText(GlassButton, '创建'));
      await tester.pumpAndSettle();

      expect(store.instances.length, 2);
      expect(
        find.descendant(
          of: find.byType(InstanceListPage),
          matching: find.text('1.21 生存'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('deleting the last instance leaves an explicit empty state',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openInstanceTab(tester);

      final Finder rowDelete = find
          .descendant(
            of: find.byType(InstanceListPage),
            matching: find.widgetWithText(GlassButton, '删除'),
          )
          .first;
      await tester.tap(rowDelete);
      await tester.pumpAndSettle();
      expect(find.text('删除实例'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.widgetWithText(GlassButton, '删除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(store.isEmpty, isTrue);
      expect(find.text('还没有实例配置。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('start game states that launching is not wired', (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);

      await tester.tap(find.widgetWithText(GlassButton, '开始游戏'));
      await tester.pumpAndSettle();

      expect(find.text('开始游戏（未接入）'), findsOneWidget);
      expect(find.textContaining('不会拉起任何进程'), findsOneWidget);

      await tester.tap(find.widgetWithText(GlassButton, '知道了'));
      await tester.pumpAndSettle();
      expect(find.text('开始游戏（未接入）'), findsNothing);
    });

    testWidgets('the version selector writes the picked version to the store',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);

      expect(find.text('版本选择器 未选择版本'), findsOneWidget);

      await tester.tap(find.textContaining('版本选择器'));
      await tester.pumpAndSettle();
      expect(find.textContaining('版本选择器 · 默认实例'), findsOneWidget);

      // The chip sits inside the sheet's own scroll view: bring it on screen so
      // the tap really hits it on every window height.
      final Finder versionChip = find.text('1.21.4');
      await tester.ensureVisible(versionChip);
      await tester.pumpAndSettle();
      await tester.tap(versionChip);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, '应用'));
      await tester.pumpAndSettle();

      expect(store.selected!.minecraftVersion, '1.21.4');
      expect(find.text('版本选择器 1.21.4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('instance settings edit java / memory / jvm args',
        (tester) async {
      final InstanceStore store =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      await _pumpShell(tester, store);
      await _openInstanceTab(tester);

      await tester.tap(
        find
            .descendant(
              of: find.byType(InstanceListPage),
              matching: find.widgetWithText(GlassButton, '设置'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('实例设置 · 默认实例'), findsOneWidget);

      // The page body scrolls, so every row is scrolled into view first: a tap
      // that lands outside the viewport would silently miss.
      Future<void> tapVisible(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tapVisible(find.text('Java 17'));
      expect(store.selected!.javaMajor, 17);

      await tapVisible(find.text('4096 MB'));
      expect(store.selected!.memoryMb, 4096);

      final Finder jvmField = find.byType(TextField);
      await tester.ensureVisible(jvmField);
      await tester.pumpAndSettle();
      await tester.enterText(jvmField, '-XX:+UseG1GC');
      await tapVisible(find.widgetWithText(GlassButton, '保存参数'));
      expect(store.selected!.jvmArgs, '-XX:+UseG1GC');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the memory-only notice appears when the write fails',
        (tester) async {
      final FakeInstanceStorage storage =
          FakeInstanceStorage(failWrites: true);
      final InstanceStore store = InstanceStore.seeded(storage: storage);
      await _pumpShell(tester, store);

      store.create(name: '触发写入');
      await tester.pumpAndSettle();
      await _openInstanceTab(tester);

      expect(find.textContaining('仅内存模式'), findsOneWidget);
      expect(find.text('触发写入'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}