import 'package:flutter/material.dart';
import '../services/index_recovery.dart';

Future<bool?> showIndexReport(BuildContext context, IndexReview review,
    {bool confirm = false}) {
  final apply = confirm && review.repairable;
  final rows = <String>[
    review.summary,
    if (apply) '索引记录：${review.change}',
    if (apply) review.merging ? '先备份，再追加。保留已有记录和选择。' : '仅用磁盘元数据重建，旧索引如存在会先备份。仅在旧索引中的配置无法恢复，选择将重置。',
    for (final id in review.registered) '已登记 · $id',
    for (final id in review.indexOnly) '仅索引 · $id（保留）',
    for (final row in review.entries) '候选 · ${row["name"]} · ${row["id"]}',
    for (final issue in review.issues.entries) '未识别 · ${issue.key}：${issue.value}',
    if (!review.blocked && review.existing == 0) '暂无实例',
  ];
  return showDialog<bool>(context: context, builder: (ctx) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: SizedBox(width: 540, height: 400, child: Column(children: [
      Expanded(child: ListView.builder(padding: const EdgeInsets.all(12),
        itemCount: rows.length, itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(bottom: 6), child: Text(rows[i])))),
      OverflowBar(children: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(apply ? '取消' : '关闭')),
        if (apply) FilledButton(onPressed: () => Navigator.pop(ctx, true),
          child: Text(review.merging ? '确认追加' : '确认重建')),
      ]),
    ])),
  ));
}
