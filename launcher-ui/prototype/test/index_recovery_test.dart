import 'dart:convert';
import 'dart:io';

import 'package:aggregation_ui_prototype/services/index_recovery.dart';
import 'package:aggregation_ui_prototype/services/storage_bootstrap.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/storage_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  late IndexRecovery recovery;
  late StorageSession session;
  late File meta;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('index-repair-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/data';
    recovery = IndexRecovery(path);
    session = StorageSession(StorageBootstrap(StorageManager(
      provider: DirectPathStorageProvider(rootPath: path))), recovery: recovery);
    addTearDown(session.dispose);
    await session.refresh();
    expect(session.indexWritable, isTrue);
    meta = File('$path/instances/fabric/instance.json');
    meta.parent.createSync(recursive: true);
    meta.writeAsStringSync(jsonEncode({'name': '旅行', 'minecraftVersion': '1.20.1'}));
  });
  test('missing index stays absent until explicit confirmation', () async {
    await session.refresh();
    expect(session.review?.state, IndexCondition.missing);
    expect(session.indexWritable, isFalse);
    expect(session.canSaveSettings, isTrue);
    expect(recovery.index.existsSync(), isFalse);
    final store = InstanceStore.seeded(storage: FileInstanceStorage(
      path: recovery.index.path, legacyPath: null));
    addTearDown(store.dispose);
    session.reloadIndex = () async {
      await store.restore();
      return store.selected?.id == 'fabric';
    };
    await session.repairIndex(session.review!);
    expect(session.indexWritable, isTrue);
    expect(store.selected?.name, '旅行');
    expect(store.selected?.minecraftVersion, '1.20.1');
  });
  test('corrupt binary index preserved byte-for-byte before replacement', () async {
    final raw = [255, 0, 128];
    recovery.index.writeAsBytesSync(raw);
    final plan = await recovery.inspect();
    expect(plan.state, IndexCondition.damaged);
    expect(recovery.index.readAsBytesSync(), raw);
    final backup = await recovery.rebuild(plan, () => true);
    expect(File(backup!).readAsBytesSync(), raw);
    expect((await recovery.inspect()).state, IndexCondition.normal);
  });
  test('unsupported version and links are never repaired', () async {
    recovery.index.writeAsStringSync(jsonEncode({'schemaVersion': 99}));
    expect((await recovery.inspect()).state, IndexCondition.unsupported);
    recovery.index.deleteSync();
    Link(recovery.index.path).createSync(meta.path);
    expect((await recovery.inspect()).state, IndexCondition.unreadable);
  });
  test('partial candidates, stale metadata and dirty memory block replacement', () async {
    final plan = await recovery.inspect();
    meta.writeAsStringSync(jsonEncode({'name': 'changed'}));
    await expectLater(recovery.rebuild(plan, () => true), throwsStateError);
    await session.refresh();
    session.dirtyInstances = () => true;
    await session.repairIndex(session.review!);
    expect(session.repairReport, contains('未完成'));
    meta.writeAsStringSync(jsonEncode({'id': 'wrong', 'name': 'bad'}));
    expect((await recovery.inspect()).repairable, isFalse);
    expect(recovery.index.existsSync(), isFalse);
  });
  test('duplicate IDs are invalid; valid index-only records remain untouched', () async {
    final entry = {'id': 'virtual', 'name': '保留'};
    recovery.index.writeAsStringSync(jsonEncode({'instances': [entry, entry]}));
    expect((await recovery.inspect()).state, IndexCondition.damaged);
    final raw = jsonEncode({'instances': [entry]});
    recovery.index.writeAsStringSync(raw);
    expect((await recovery.inspect()).state, IndexCondition.normal);
    expect(recovery.index.readAsStringSync(), raw);
  });
  test('append only after approval, preserve order, selection and unknown fields', () async {
    final old = {'id': 'virtual', 'name': '保留', 'custom': 123};
    final raw = jsonEncode({'schemaVersion': 1, 'selectedId': 'virtual', 'custom': 'unknown', 'instances': [old]});
    recovery.index.writeAsStringSync(raw);
    await session.refresh();
    final plan = session.review!;
    expect(session.indexWritable, isFalse);
    expect(plan.merging, isTrue);
    expect(plan.indexOnly, ['virtual']);
    expect(recovery.index.readAsStringSync(), raw);
    final backup = await recovery.rebuild(plan, () => true);
    expect(File(backup!).readAsStringSync(), raw);
    final doc = jsonDecode(recovery.index.readAsStringSync());
    expect(doc['selectedId'], 'virtual');
    expect(doc['custom'], 'unknown');
    expect(doc['instances'][0], old);
    expect(doc['instances'][1]['id'], 'fabric');
    final after = await recovery.inspect();
    expect(after.blocked, isFalse);
    expect(after.indexOnly, ['virtual']);
    expect(after.entries, isEmpty);
  });
  test('unreadable or partial directory list cannot drive an append', () async {
    final raw = jsonEncode({'instances': []});
    recovery.index.writeAsStringSync(raw);
    final ready = await recovery.inspect();
    Directory('${meta.parent.parent.path}/partial').createSync();
    final partial = await recovery.inspect();
    expect(partial.skipped, 1);
    expect(partial.repairable, isFalse);
    expect(partial.blocked, isTrue);
    await expectLater(recovery.rebuild(ready, () => true), throwsStateError);
    expect(recovery.index.readAsStringSync(), raw);
  });
  test('registered folder does not require metadata, unsafe ids rejected', () async {
    recovery.index.writeAsStringSync(jsonEncode({'instances': [{'id': 'fabric'}]}));
    meta.deleteSync();
    expect((await recovery.inspect()).blocked, isFalse);
    expect(IndexRecovery.classify(utf8.encode(jsonEncode({'instances': [{'id': 'some/path'}]}))), IndexCondition.damaged);
  });
  test('last permission check aborts replacement and preserves world', () async {
    final world = File('${meta.parent.path}/level.dat')..writeAsBytesSync([1, 2, 3]);
    final before = meta.readAsBytesSync();
    recovery.index.writeAsStringSync('broken');
    final plan = await recovery.inspect();
    var checks = 0;
    await expectLater(recovery.rebuild(plan, () => ++checks < 3), throwsStateError);
    expect(checks, 3);
    expect(recovery.index.readAsStringSync(), 'broken');
    expect(meta.readAsBytesSync(), before);
    expect(world.readAsBytesSync(), [1, 2, 3]);
  });
  test('external index change invalidates pending confirmation', () async {
    final plan = await recovery.inspect();
    const newer = '{"instances":[],"custom":42}';
    recovery.index.writeAsStringSync(newer);
    await expectLater(recovery.rebuild(plan, () => true), throwsStateError);
    expect(recovery.index.readAsStringSync(), newer);
  });
  test('linked instances root cannot become a recovery source', () async {
    final plan = await recovery.inspect();
    final dir = meta.parent.parent;
    final old = dir.renameSync('${tmp.path}/other');
    await Link(dir.path).create(old.path);
    final scan = await recovery.inspect();
    expect(scan.state, IndexCondition.unreadable);
    expect(scan.entries, isEmpty);
    await expectLater(recovery.rebuild(plan, () => true), throwsStateError);
    expect(recovery.index.existsSync(), isFalse);
  });
  test('report separates existing, index-only, candidate and malformed metadata', () async {
    final dir = meta.parent.parent.path;
    Directory('$dir/old').createSync();
    Directory('$dir/bad').createSync();
    File('$dir/bad/instance.json').writeAsStringSync('{');
    recovery.index.writeAsStringSync(jsonEncode({'instances': [{'id': 'old'}, {'id': 'virtual'}]}));
    final scan = await recovery.inspect();
    expect(scan.registered, ['old']);
    expect(scan.indexOnly, ['virtual']);
    expect(scan.entries.single['id'], 'fabric');
    expect(scan.issues['bad'], contains('格式损坏'));
    expect(scan.repairable, isFalse);
  });
}
