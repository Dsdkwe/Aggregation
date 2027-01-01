import 'package:aggregation_ui_prototype/pages/storage_controls.dart';
import 'dart:async';
import 'dart:convert';
import 'package:aggregation_ui_prototype/services/settings_transfer.dart';

import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/pages/storage_guide.dart';
import 'package:aggregation_ui_prototype/services/storage_bootstrap.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/state/storage_session.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Check extends StorageBootstrap {
  _Check() : super(StorageManager());
  final pending = Completer<StorageStatus>();
  @override
  Future<StorageStatus> check({bool requestAccess = false, bool adopt = false}) async {
    if (requestAccess) return pending.future;
    return const StorageStatus(rootPath: '/test', permission: StoragePermission.denied,
      exists: false, readable: false, writable: false, schemaVersion: 0,
      health: StorageHealth.needsPermission);
  }
}

void main() {
  for (final height in <double>[220, 300]) {
    testWidgets('conflict options and corrupt copy protection at $height', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(800, height);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = StorageSession(_Check());
      addTearDown(session.dispose);
      final bytes = utf8.encode(jsonEncode({'schemaVersion': 1, 'ui': {}, 'global': {}}));
      Future<void> render(SettingsPair pair) async {
        session.pair = pair;
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
          child: SizedBox(width: 380, child: StorageControls(key: UniqueKey(), session: session)),
        ))));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await render(const SettingsPair(null, null));
      expect(find.text('没有待迁移的设置'), findsOneWidget);
      await render(SettingsPair(bytes, [...bytes, 32]));
      expect(find.text('两份设置不同，请选择保留哪份'), findsOneWidget);
      expect(find.text('保留公共设置并归档私有设置'), findsOneWidget);
      final replace = find.text('用私有设置替换公共设置');
      await tester.ensureVisible(replace);
      await tester.pumpAndSettle();
      expect(replace.hitTestable(), findsOneWidget);
      await render(SettingsPair(bytes, [1]));
      expect(replace, findsNothing);
      expect(find.text('私有设置损坏或版本不兼容'), findsOneWidget);
      await render(SettingsPair(null, bytes));
      expect(find.text('迁移私有设置'), findsOneWidget);
    });
  }

  storageControlsTests();
  for (final double height in <double>[220, 300]) {
    testWidgets('storage guide denial, pending, failure and skip at $height', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(800, height);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final check = _Check();
      final session = StorageSession(check);
      addTearDown(session.dispose);
      await session.refresh();
      await tester.pumpWidget(MaterialApp(
        theme: buildAggregationTheme(brightness: Brightness.dark,
          accent: const Color(0xFFFF7A45), quality: GlassQuality.lite),
        home: StorageGate(session: session, child: const Text('shell')),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(GlassPanel), findsOneWidget);
      expect(find.textContaining('卸载后会丢失'), findsOneWidget);
      final action = find.byKey(const Key('storage-guide-action'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pump();
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      expect(find.text('检查中'), findsOneWidget);
      check.pending.completeError(StateError('probe failed'));
      await tester.pumpAndSettle();
      expect(find.textContaining('probe failed'), findsOneWidget);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      final skip = find.text('暂不授权');
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();
      expect(session.privateSelected, isTrue);
      expect(find.text('shell'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

void storageControlsTests() {
  for (final height in <double>[220, 300]) {
    testWidgets('storage controls report and retry access at $height', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(800, height);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final check = _Check();
      final session = StorageSession(check);
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: SizedBox(width: 420, child: StorageControls(session: session)),
      ))));
      expect(find.text('所有文件权限：未知'), findsOneWidget);
      final retry = find.byKey(const Key('storage-recheck'));
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('所有文件权限：未授权'), findsOneWidget);
      final request = find.text('前往授权');
      await tester.ensureVisible(request);
      await tester.tap(request);
      await tester.pump();
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      expect(find.text('正在检查存储…'), findsOneWidget);
      check.pending.completeError(StateError('access failure'));
      await tester.pumpAndSettle();
      expect(find.textContaining('access failure'), findsOneWidget);
      session.privateSelected = true;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('设置写入：应用私有目录'), findsOneWidget);
      expect(find.textContaining('卸载后会丢失'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
