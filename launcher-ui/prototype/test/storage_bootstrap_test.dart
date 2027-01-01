import 'dart:io';

import 'package:aggregation_ui_prototype/services/storage_bootstrap.dart';
import 'package:aggregation_ui_prototype/services/storage_layout.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/services/settings_storage.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/storage_session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Access implements StorageProvider {
  _Access(this.path);
  final String path;
  StoragePermission permission = StoragePermission.unknown;
  int requests = 0;
  @override
  String defaultRootPath() => path;
  @override
  Future<StoragePermission> current() async => permission;
  @override
  Future<StoragePermission> request() async {
    requests++;
    return StoragePermission.granted;
  }
}

void main() {
  late Directory root;
  late _Access access;
  late StorageBootstrap bootstrap;
  setUp(() {
    final Directory tmp = Directory.systemTemp.createTempSync('agg_boot_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    root = Directory('${tmp.path}/Aggregation');
    access = _Access(root.path);
    bootstrap = StorageBootstrap(StorageManager(provider: access));
  });

  test('unknown and denied access never create the root or trust a stale grant', () async {
    expect(StorageBootstrap.canUsePublicRoot(await bootstrap.check()), isFalse);
    expect(access.requests, 0);
    access.permission = StoragePermission.denied;
    final StorageStatus status = await bootstrap.check(requestAccess: true);
    expect(status.permission, StoragePermission.denied);
    expect(access.requests, 1);
    expect(root.existsSync(), isFalse);
  });

  test('concurrent checks initialize once and recheck after revocation', () async {
    access.permission = StoragePermission.granted;
    final List<StorageStatus> states = await Future.wait(<Future<StorageStatus>>[
      bootstrap.check(), bootstrap.check(),
    ]);
    expect(states.every(StorageBootstrap.canUsePublicRoot), isTrue);
    expect(File('${root.path}/${StorageLayout.markerPath}').existsSync(), isTrue);
    access.permission = StoragePermission.denied;
    expect(StorageBootstrap.canUsePublicRoot(await bootstrap.check()), isFalse);
  });

  test('unmarked settings and pre-existing probe file survive probing', () async {
    access.permission = StoragePermission.granted;
    final File settings = File('${root.path}/config/settings.json');
    settings.parent.createSync(recursive: true);
    settings.writeAsStringSync('{}');
    final File sentinel = File('${root.path}/.aggregation_write_probe');
    sentinel.writeAsStringSync('keep');
    expect((await bootstrap.check()).health, StorageHealth.needsUserConfirmation);
    expect(sentinel.readAsStringSync(), 'keep');
    expect(settings.readAsStringSync(), '{}');
    expect(root.listSync(), hasLength(2));
  });

  test('resume revokes both public writers without touching existing files', () async {
    final session = StorageSession(bootstrap);
    addTearDown(session.dispose);
    access.permission = StoragePermission.granted;
    await session.refresh();
    final settings = SettingsStorage(
      primaryPath: '${root.path}/config/settings.json',
      fallbackPath: null,
      canReadPublic: () => session.readable,
      canWritePublic: () => session.writable,
    );
    final instances = FileInstanceStorage(
      path: '${root.path}/${StorageLayout.indexPath}',
      legacyPath: null,
      canReadPublic: () => session.readable,
      canWritePublic: () => session.writable,
    );
    expect((await settings.write('{}')).saved, isTrue);
    expect(await instances.write('[]'), isTrue);
    access.permission = StoragePermission.denied;
    session.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(session.writable, isFalse);
    await bootstrap.check();
    expect(session.status?.permission, StoragePermission.denied);
    expect((await settings.write('changed')).saved, isFalse);
    expect(await instances.write('changed'), isFalse);
    expect(await instances.read(), isNull);
    expect((await settings.read()).hasData, isFalse);
    expect(File(settings.primaryPath).readAsStringSync(), '{}');
    expect(File(instances.path).readAsStringSync(), '[]');
    expect(access.requests, 0);
  });

  test('a grant cannot bypass restore or unsynced instance changes', () async {
    final session = StorageSession(bootstrap);
    addTearDown(session.dispose);
    await session.refresh();
    access.permission = StoragePermission.granted;
    session.prepare = () async => false;
    await session.refresh(requestAccess: true);
    expect(session.writable, isFalse);
    expect(session.error, isNotNull);
    session.prepare = () async => true;
    await session.refresh();
    expect(session.writable, isTrue);
    expect(access.requests, 1);
  });
  test('explicit adoption preserves existing settings and rechecks the root', () async {
    access.permission = StoragePermission.granted;
    final File old = File('${root.path}/config/settings.json');
    old.parent.createSync(recursive: true);
    old.writeAsStringSync('original');
    expect((await bootstrap.check()).health, StorageHealth.needsUserConfirmation);
    expect(StorageBootstrap.canUsePublicRoot(await bootstrap.check(adopt: true)), isTrue);
    expect(old.readAsStringSync(), 'original');
  });

  test('explicit private mode does not create public settings', () async {
    final File local = File('${root.parent.path}/private/settings.json');
    final storage = SettingsStorage(
      primaryPath: '${root.path}/config/settings.json',
      fallbackPath: local.path,
      canWritePublic: () => false,
      usePrivate: () => true,
    );
    final result = await storage.write('{}');
    expect(result.location, SettingsLocation.appPrivateFallback);
    expect(result.message, contains('卸载后会丢失'));
    expect(local.readAsStringSync(), '{}');
    expect(root.existsSync(), isFalse);
  });
  test('explicit private choice survives restart only while denied', () async {
    final flag = File('${root.parent.path}/mode');
    access.permission = StoragePermission.denied;
    final first = StorageSession(bootstrap, preference: flag);
    await first.refresh();
    expect(first.privateSelected, isFalse);
    await first.selectPrivate();
    first.dispose();
    final second = StorageSession(bootstrap, preference: flag);
    addTearDown(second.dispose);
    await second.refresh();
    expect(second.privateSelected, isTrue);
    access.permission = StoragePermission.granted;
    await second.refresh();
    expect(second.privateSelected, isFalse);
    expect(flag.existsSync(), isFalse);
  });
}
