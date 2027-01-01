import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/pages/index_report.dart';
import 'package:aggregation_ui_prototype/services/index_recovery.dart';

void main() {
  for (final height in [220.0, 300.0]) {
    testWidgets('report actions and long lists 800 x $height', (tester) async {
      await tester.binding.setSurfaceSize(Size(800, height));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('host'))));
      final context = tester.element(find.text('host'));
      final rows = List.generate(50, (i) => <String, dynamic>{'id': 'id$i', 'name': '世界$i'});
      Future<void> check(IndexReview plan, String action, bool expected) async {
        final answer = showIndexReport(context, plan, confirm: true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (plan.repairable) {
          await tester.scrollUntilVisible(find.textContaining('id49'), 240);
          expect(find.textContaining('id49'), findsOneWidget);
        } else {
          expect(find.text('确认追加'), findsNothing);
          expect(find.text('确认重建'), findsNothing);
        }
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(await answer, expected);
        expect(tester.takeException(), isNull);
      }
      await check(IndexReview(IndexCondition.normal, null, rows, 0), '取消', false);
      await check(IndexReview(IndexCondition.normal, null, rows, 0), '确认追加', true);
      await check(IndexReview(IndexCondition.damaged, null, rows, 0), '确认重建', true);
      await check(IndexReview(IndexCondition.normal, null, rows, 1, issues: const {'bad': '格式损坏'}), '关闭', false);
      await check(const IndexReview(IndexCondition.normal, null, [], 0), '关闭', false);
    });
  }
}
