import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/minecraft_instance.dart';
import 'storage_layout.dart';

enum IndexCondition { normal, missing, damaged, unsupported, unreadable }

class IndexReview {
  const IndexReview(this.state, this.original, this.entries, this.skipped,
      {this.indexOnly = const [], this.registered = const [], this.issues = const {}});
  final List<String> indexOnly;
  final List<String> registered;
  final Map<String, String> issues;
  int get existing => registered.length + indexOnly.length;
  String get change => merging ? '$existing → ${existing + entries.length}' : '原数量未知 → ${entries.length}';
  bool get merging => state == IndexCondition.normal && entries.isNotEmpty;
  bool get showReport => blocked || merging || indexOnly.isNotEmpty;
  final IndexCondition state;
  final List<int>? original;
  final List<Map<String, dynamic>> entries;
  final int skipped;
  bool get blocked => state != IndexCondition.normal || skipped != 0 || merging;
  bool get repairable => entries.isNotEmpty && skipped == 0 &&
      (merging || state == IndexCondition.missing || state == IndexCondition.damaged);
  String get summary => switch (state) {
    IndexCondition.normal => skipped != 0 ? '目录未完整识别，已暂停实例写入' : merging ? '发现未登记的实例，已暂停实例写入' : '实例索引正常',
    IndexCondition.missing => '发现实例目录，但缺少索引',
    IndexCondition.damaged => '实例索引损坏，已暂停实例写入',
    IndexCondition.unsupported => '实例索引版本不兼容，未修改原件',
    IndexCondition.unreadable => '无法安全读取实例目录或索引，请检查权限和路径',
  };
}

class IndexRecovery {
  IndexRecovery(this.root);
  final String root;
  File get index => File('$root/${StorageLayout.indexPath}');
  static bool _id(Object? id) => id is String && id.trim().isNotEmpty &&
      !id.contains('/') && !id.startsWith('.') && !id.contains(String.fromCharCode(92));

  static IndexCondition classify(List<int>? bytes) {
    if (bytes == null) return IndexCondition.missing;
    try {
      final doc = jsonDecode(utf8.decode(bytes));
      if (doc is! Map) return IndexCondition.damaged;
      if (doc.containsKey('schemaVersion') && doc['schemaVersion'] != 1) {
        return IndexCondition.unsupported;
      }
      final entries = doc['instances'];
      if (entries is! List) return IndexCondition.damaged;
      final ids = <String>{};
      for (final row in entries) {
        if (row is! Map<String, dynamic> || !_id(row['id']) ||
            !ids.add(row['id'] as String)) return IndexCondition.damaged;
        MinecraftInstance.fromJson(row);
      }
      return IndexCondition.normal;
    } catch (_) {
      return IndexCondition.damaged;
    }
  }

  Future<IndexReview> inspect() async {
    const unsafe = IndexReview(IndexCondition.unreadable, null, [], 0);
    try {
      for (final path in [root, index.parent.path]) {
        if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.directory) return unsafe;
      }
      final kind = await FileSystemEntity.type(index.path, followLinks: false);
      if (kind != FileSystemEntityType.file && kind != FileSystemEntityType.notFound) return unsafe;
      final raw = kind == FileSystemEntityType.file ? await index.readAsBytes() : null;
      final state = classify(raw);
      if (state == IndexCondition.unsupported) {
        return IndexReview(state, raw, const [], 0);
      }
      final remaining = <String>{};
      if (state == IndexCondition.normal) {
        final doc = jsonDecode(utf8.decode(raw!)) as Map;
        for (final row in doc['instances'] as List) {
          remaining.add(row['id'] as String);
        }
      }
      final dir = Directory('$root/${StorageLayout.instancesDir}');
      if (await FileSystemEntity.type(dir.path, followLinks: false) != FileSystemEntityType.directory) return unsafe;
      final entries = <Map<String, dynamic>>[];
      int skipped = 0;
      final registered = <String>[];
      final issues = <String, String>{};
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is Link) { issues[entity.path.split('/').last] = '符号链接，未跟随'; skipped++; continue; }
        if (entity is! Directory) continue;
        final id = entity.path.split('/').last;
        if (remaining.remove(id)) { registered.add(id); continue; }
        final meta = File('${entity.path}/instance.json');
        if (!_id(id) || await FileSystemEntity.type(meta.path, followLinks: false) != FileSystemEntityType.file) {
          issues[id] = !_id(id) ? '目录名无效' : '缺少普通文件 instance.json';
          skipped++;
          continue;
        }
        try {
          final row = jsonDecode(await meta.readAsString());
          if (row is! Map<String, dynamic> || (row.containsKey('id') && row['id'] != id) ||
              (row.containsKey('schemaVersion') && row['schemaVersion'] != 1) ||
              row['name'] is! String || (row['name'] as String).trim().isEmpty) {
            issues[id] = '元数据 ID、版本或名称无效';
            skipped++;
            continue;
          }
          row['id'] = id;
          MinecraftInstance.fromJson(row);
          entries.add(row);
        } on FormatException {
          issues[id] = '元数据格式损坏';
          skipped++;
        }
      }
      entries.sort((a,b) => (a['id'] as String).compareTo(b['id'] as String));
      if (state == IndexCondition.missing && entries.isEmpty && skipped == 0) {
        return const IndexReview(IndexCondition.normal, null, [], 0);
      }
      return IndexReview(state, raw, entries, skipped, registered: registered..sort(), issues: issues, indexOnly: remaining.toList()..sort());
    } catch (_) {
      return unsafe;
    }
  }

  Future<String?> rebuild(IndexReview plan, bool Function() allowed) async {
    if (!plan.repairable || !allowed()) throw StateError('恢复条件不足');
    Future<void> verify() async {
      final now = await inspect();
      if (!now.repairable || !listEquals(now.indexOnly, plan.indexOnly) || !listEquals(now.original, plan.original) ||
          jsonEncode(now.entries) != jsonEncode(plan.entries) || !allowed()) {
        throw StateError('目录或权限已变化，请重新检测');
      }
    }
    await verify();
    final work = await index.parent.createTemp('index-recovery-');
    final original = plan.original;
    String? backup;
    if (original != null) {
      final file = File('${work.path}/original.json');
      await file.writeAsBytes(original, flush: true);
      if (!listEquals(original, await file.readAsBytes())) throw StateError('备份校验失败');
      backup = file.path;
    }
    final document = plan.merging
        ? jsonDecode(utf8.decode(original!)) as Map<String, dynamic>
        : <String, dynamic>{'schemaVersion': 1, 'selectedId': plan.entries.first['id'], 'instances': []};
    (document['instances'] as List).addAll(plan.entries);
    final bytes = utf8.encode(jsonEncode(document));
    if (classify(bytes) != IndexCondition.normal) throw StateError('合并结果无效');
    final temp = File('${work.path}/new.json');
    await temp.writeAsBytes(bytes, flush: true);
    if (!listEquals(bytes, await temp.readAsBytes())) throw StateError('索引校验失败');
    await verify();
    await temp.rename(index.path);
    if (!listEquals(bytes, await index.readAsBytes())) throw StateError('索引回读失败');
    return backup;
  }
}
