import 'dart:async';
import 'package:aggregation_ui_prototype/pages/permissions.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final height in [220.0, 300.0]) {
    testWidgets('permission guide serial order and optional denial $height', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(800, height);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final messenger = tester.binding.defaultBinaryMessenger;
      const storage = MethodChannel('com.dsdkwe.aggregation/storage');
      final calls = <String>[];
      final returned = Completer<bool>();
      bool granted = false;
      String mic = 'unasked';
      bool? skipped;
      messenger.setMockMethodCallHandler(storage, (call) async {
        if (call.method == 'requestManageAllFiles') {
          calls.add('files');
          granted = await returned.future;
        }
        return granted;
      });
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'finish') { calls.add('finish'); return null; }
        if (call.method == 'request') { calls.add('mic'); mic = 'denied'; }
        return mic;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(storage, null);
        messenger.setMockMethodCallHandler(permissionChannel, null);
      });
      await tester.pumpWidget(MaterialApp(theme: buildAggregationTheme(
        brightness: Brightness.dark, accent: const Color(0xFFFF7A45), quality: GlassQuality.lite),
        home: PermissionPanel(start: (skip) async { skipped = skip; })));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      Future<void> press(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      await press('一键授权');
      expect(calls, ['files']);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      returned.complete(true);
      await tester.pumpAndSettle();
      expect(calls, ['files', 'mic']);
      expect(find.textContaining('已拒绝'), findsOneWidget);
      await press('继续');
      expect(skipped, isFalse);
      expect(calls.last, 'finish');
      expect(tester.takeException(), isNull);
    });
  }
}
