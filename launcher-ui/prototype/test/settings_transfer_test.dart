import 'dart:convert';
import 'dart:io';

import 'package:aggregation_ui_prototype/services/settings_transfer.dart';
import 'package:aggregation_ui_prototype/services/storage_bootstrap.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/state/storage_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SettingsTransfer transfer;
  late File shared;
  late File local;
  late Directory tmp;
  String doc(int n) => jsonEncode({'schemaVersion': 1, 'ui': {}, 'global': {'memoryMb': n}});
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aggregation-transfer');
    addTearDown(() => tmp.deleteSync(recursive: true));
    shared = File('${tmp.path}/root/config/settings.json');
    local = File('${tmp.path}/settings.json');
    transfer = SettingsTransfer(shared, local);
  });
  test('missing, identical and public-only pairs require no action', () async {
    expect((await transfer.inspect()).needsChoice, isFalse);
    shared.parent.createSync(recursive: true);
    shared.writeAsStringSync(doc(1024));
    expect((await transfer.inspect()).needsChoice, isFalse);
    local.writeAsStringSync(doc(1024));
    expect((await transfer.inspect()).same, isTrue);
    expect((await transfer.inspect()).needsChoice, isFalse);
  });
  for (final useLocal in [true, false]) {
    test('explicit conflict choice local=$useLocal preserves both originals', () async {
      shared.parent.createSync(recursive: true);
      shared.writeAsStringSync(doc(1024));
      local.writeAsStringSync(doc(2048));
      await transfer.resolve(await transfer.inspect(), useLocal: useLocal, allowed: () => true);
      expect(shared.readAsStringSync(), doc(useLocal ? 2048 : 1024));
      expect(local.existsSync(), isFalse);
      final contents = tmp.listSync(recursive: true).whereType<File>().map((file) => file.readAsStringSync());
      expect(contents, containsAll([doc(1024), doc(2048)]));
    });
  }
  test('invalid public copy is backed up; invalid local cannot replace public', () async {
    shared.parent.createSync(recursive: true);
    shared.writeAsStringSync('broken');
    local.writeAsStringSync('broken');
    await expectLater(transfer.resolve(await transfer.inspect(), useLocal: true, allowed: () => true), throwsStateError);
    local.writeAsStringSync(doc(2048));
    await transfer.resolve(await transfer.inspect(), useLocal: true, allowed: () => true);
    expect(shared.readAsStringSync(), doc(2048));
    expect(tmp.listSync(recursive: true).whereType<File>().any((f) => f.readAsStringSync() == 'broken'), isTrue);
  });
  test('interruption before replacement and stale snapshot leave source intact', () async {
    local.writeAsStringSync(doc(1024));
    final pair = await transfer.inspect();
    int calls = 0;
    await expectLater(transfer.resolve(pair, useLocal: true, allowed: () => ++calls == 1), throwsStateError);
    expect(shared.existsSync(), isFalse);
    expect(local.readAsStringSync(), doc(1024));
    local.writeAsStringSync(doc(2048));
    await expectLater(transfer.resolve(pair, useLocal: true, allowed: () => true), throwsStateError);
    expect(shared.existsSync(), isFalse);
  });
  test('session pauses writes until migration and reload complete', () async {
    local.writeAsStringSync(doc(2048));
    final manager = StorageManager(provider: DirectPathStorageProvider(rootPath: '${tmp.path}/root'));
    final session = StorageSession(StorageBootstrap(manager), transfer: transfer);
    addTearDown(session.dispose);
    int loaded = 0;
    session.prepare = () async { loaded++; return true; };
    await session.refresh();
    expect(session.canSaveSettings, isFalse);
    await session.choose(useLocal: true);
    expect(session.error, isNull);
    expect(session.canSaveSettings, isTrue);
    expect(loaded, 1);
    expect(shared.readAsStringSync(), doc(2048));
  });
}
