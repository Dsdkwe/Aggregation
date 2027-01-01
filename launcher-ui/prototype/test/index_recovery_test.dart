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
}
