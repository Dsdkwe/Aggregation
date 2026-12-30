import 'dart:convert';
import 'dart:io';

import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/services/storage_layout.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeProvider implements StorageProvider {
  _FakeProvider(this.rootPath, {this.permission = StoragePermission.granted});

  final String rootPath;
  StoragePermission permission;

  @override
  Future<StoragePermission> current() async => permission;

  @override
  Future<StoragePermission> request() async => permission;

  @override
  String defaultRootPath() => rootPath;
}

/// Lets the fire-and-forget `_persist()` of [InstanceStore] land on disk.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 80));

void main() {
  late Directory tmpDir;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('agg_instance_storage_');
  });

  tearDown(() async {
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  group('S3 FileInstanceStorage 落点', () {
    test('默认路径在共享数据根内，不是会被卸载清空的 Android/data', () {
      expect(FileInstanceStorage.defaultPath,
          '${StorageLayout.defaultRootPath}/${StorageLayout.indexPath}');
      expect(
          FileInstanceStorage.defaultPath
              .startsWith(StorageLayout.defaultRootPath),
          isTrue);
      expect(FileInstanceStorage.defaultPath.contains('/Android/data'), isFalse);
      expect(FileInstanceStorage.defaultPath.contains('/Android/obb'), isFalse);
      expect(FileInstanceStorage.defaultLegacyPath.startsWith('/data/user/0/'),
          isTrue);
      expect(
          FileInstanceStorage.defaultLegacyPath ==
              FileInstanceStorage.defaultPath,
          isFalse);
    });

    test('读取优先新根；新根没数据才回落旧私有路径，写入只落新根', () async {
      final String newPath = '${tmpDir.path}/Aggregation/.aggregation/instances.json';
      final String legacy = '${tmpDir.path}/app_private/instances.json';
      await File(legacy).parent.create(recursive: true);
      await File(legacy).writeAsString('LEGACY');

      final FileInstanceStorage storage =
          FileInstanceStorage(path: newPath, legacyPath: legacy);
      expect(await storage.read(), 'LEGACY');

      expect(await storage.write('NEW'), isTrue);
      expect(await storage.read(), 'NEW');
      expect(await File(newPath).readAsString(), 'NEW');
      // 旧文件没被写过，仍在原地
      expect(await File(legacy).readAsString(), 'LEGACY');
    });

    test('legacyPath 为 null 或与 path 相同时不回落', () async {
      final String newPath = '${tmpDir.path}/Aggregation/.aggregation/instances.json';
      final FileInstanceStorage disabled =
          FileInstanceStorage(path: newPath, legacyPath: null);
      expect(await disabled.read(), isNull);
      expect(await disabled.migrateLegacy(), isFalse);

      final FileInstanceStorage same =
          FileInstanceStorage(path: newPath, legacyPath: newPath);
      expect(await same.read(), isNull);
      expect(await same.migrateLegacy(), isFalse);
      expect(await File(newPath).exists(), isFalse);
    });

    test('migrateLegacy 只复制一次：新根已有索引不覆盖，旧文件不删', () async {
      final String newPath = '${tmpDir.path}/Aggregation/.aggregation/instances.json';
      final String legacy = '${tmpDir.path}/app_private/instances.json';
      await File(legacy).parent.create(recursive: true);
      await File(legacy).writeAsString('{"schemaVersion":1,"instances":[]}');

      final FileInstanceStorage storage =
          FileInstanceStorage(path: newPath, legacyPath: legacy);
      expect(await storage.migrateLegacy(), isTrue);
      expect(await File(newPath).readAsString(),
          '{"schemaVersion":1,"instances":[]}');
      expect(await File(legacy).exists(), isTrue);

      // 旧文件随后变化：新根已经有自己的索引，不允许被旧数据盖回去
      await File(legacy).writeAsString('CHANGED');
      expect(await storage.migrateLegacy(), isTrue);
      expect(await File(newPath).readAsString(),
          '{"schemaVersion":1,"instances":[]}');
      expect(await File(legacy).readAsString(), 'CHANGED');
    });

    test('两边都没数据时 migrateLegacy 返回 false 且不凭空建文件', () async {
      final FileInstanceStorage storage = FileInstanceStorage(
        path: '${tmpDir.path}/Aggregation/.aggregation/instances.json',
        legacyPath: '${tmpDir.path}/app_private/instances.json',
      );
      expect(await storage.migrateLegacy(), isFalse);
      expect(
          await File('${tmpDir.path}/Aggregation/.aggregation/instances.json')
              .exists(),
          isFalse);
    });
  });

  group('S3 InstanceStore 接到新根', () {
    test('写入落在新根，重建对象（模拟重装）后能读回实例与选中项', () async {
      final String newPath = '${tmpDir.path}/Aggregation/.aggregation/instances.json';
      final FileInstanceStorage storage =
          FileInstanceStorage(path: newPath, legacyPath: null);

      final InstanceStore store = InstanceStore.seeded(storage: storage);
      await store.restore();
      final MinecraftInstance created =
          store.create(name: '整合包 A', minecraftVersion: '1.21.4');
      await _settle();

      final Map<String, dynamic> index =
          jsonDecode(await File(newPath).readAsString())
              as Map<String, dynamic>;
      expect(index['schemaVersion'], 1);
      expect(index['selectedId'], created.id);
      expect(
          (index['instances'] as List<Object?>).length, store.instances.length);

      // 全新的 store + 全新的 storage（卸载重装后只有磁盘还活着）
      final InstanceStore reinstalled = InstanceStore.seeded(
        storage: FileInstanceStorage(path: newPath, legacyPath: null),
      );
      await reinstalled.restore();
      expect(reinstalled.instances.map((MinecraftInstance i) => i.name),
          contains('整合包 A'));
      expect(reinstalled.selectedId, created.id);
      expect(reinstalled.persistenceAvailable, isTrue);
    });

    test('新根不可写时不静默，persistenceAvailable 变 false', () async {
      final FileInstanceStorage storage = FileInstanceStorage(
        path: '/proc/aggregation_no_such_dir/instances.json',
        legacyPath: null,
      );
      final InstanceStore store = InstanceStore.seeded(storage: storage);
      store.create(name: '写不进去');
      await _settle();
      expect(store.persistenceAvailable, isFalse);
      expect(store.instances.length, 2);
    });
  });

  group('S3 索引格式统一（StorageManager.recover ↔ InstanceStore）', () {
    test('recover 保留实例字段与选中项，也不丢掉只在索引里的实例', () async {
      final String root = '${tmpDir.path}/Aggregation';
      final StorageManager manager =
          StorageManager(provider: _FakeProvider(root), rootPath: root);
      await manager.ensureLayout();

      final String indexPath = '$root/${StorageLayout.indexPath}';
      final InstanceStore store = InstanceStore(
        initial: const <MinecraftInstance>[
          MinecraftInstance(
              id: 'inst-1', name: 'One', minecraftVersion: '1.21.4'),
          MinecraftInstance(id: 'inst-ghost', name: 'Ghost'),
        ],
        storage: FileInstanceStorage(path: indexPath, legacyPath: null),
      );
      store.rename('inst-ghost', 'Ghost Renamed');
      await _settle();

      // 磁盘上：inst-1（有 instance.json）与 inst-2（无 meta）
      await Directory('$root/instances/inst-1/minecraft').create(recursive: true);
      await File('$root/instances/inst-1/instance.json').writeAsString(
          jsonEncode(<String, Object?>{'id': 'inst-1', 'name': 'One'}));
      await Directory('$root/instances/inst-2').create(recursive: true);

      final RecoveryReport report = await manager.recover();
      expect(report.indexRebuilt, isTrue);
      expect(report.indexBackupPath, isNotNull);

      final Map<String, dynamic> index =
          jsonDecode(await File(indexPath).readAsString())
              as Map<String, dynamic>;
      final List<Map<String, dynamic>> records = (index['instances'] as List<Object?>)
          .map((Object? e) => Map<String, dynamic>.from(e! as Map))
          .toList();
      final List<String> ids =
          records.map((Map<String, dynamic> r) => r['id'] as String).toList();
      expect(ids.toSet(), <String>{'inst-1', 'inst-2', 'inst-ghost'});
      expect(index['selectedId'], 'inst-1');

      final Map<String, dynamic> first =
          records.firstWhere((Map<String, dynamic> r) => r['id'] == 'inst-1');
      expect(first['minecraftVersion'], '1.21.4');
      final Map<String, dynamic> ghost =
          records.firstWhere((Map<String, dynamic> r) => r['id'] == 'inst-ghost');
      expect(ghost['name'], 'Ghost Renamed');
      // 重建索引不会凭空建目录
      expect(await Directory('$root/instances/inst-ghost').exists(), isFalse);

      // 幂等：第二次恢复不再重写索引
      final RecoveryReport second = await manager.recover();
      expect(second.indexRebuilt, isFalse);
      expect(second.indexBackupPath, isNull);
    });

    test('recover 重建出来的索引能被 InstanceStore 读回', () async {
      final String root = '${tmpDir.path}/Aggregation';
      final StorageManager manager =
          StorageManager(provider: _FakeProvider(root), rootPath: root);
      await manager.ensureLayout();
      await Directory('$root/instances/inst-a/minecraft').create(recursive: true);
      await File('$root/instances/inst-a/instance.json').writeAsString(
          jsonEncode(<String, Object?>{'id': 'inst-a', 'name': 'A'}));

      await manager.recover();

      final InstanceStore store = InstanceStore.seeded(
        storage: FileInstanceStorage(
          path: '$root/${StorageLayout.indexPath}',
          legacyPath: null,
        ),
      );
      await store.restore();
      expect(store.instances.map((MinecraftInstance i) => i.id),
          contains('inst-a'));
      expect(store.selectedId, 'inst-a');
    });

    test('InstanceStore 写的索引与磁盘一致时 recover 不重建（不会来回抖动）', () async {
      final String root = '${tmpDir.path}/Aggregation';
      final StorageManager manager =
          StorageManager(provider: _FakeProvider(root), rootPath: root);
      await manager.ensureLayout();
      await Directory('$root/instances/inst-1/minecraft').create(recursive: true);
      await File('$root/instances/inst-1/instance.json').writeAsString(
          jsonEncode(<String, Object?>{'id': 'inst-1', 'name': 'One'}));

      final InstanceStore store = InstanceStore(
        storage: FileInstanceStorage(
          path: '$root/${StorageLayout.indexPath}',
          legacyPath: null,
        ),
        initial: const <MinecraftInstance>[
          MinecraftInstance(
              id: 'inst-1', name: 'One', minecraftVersion: '1.21.4'),
        ],
      );
      store.rename('inst-1', 'One');
      store.rename('inst-1', 'One');
      await _settle();

      final RecoveryReport report = await manager.recover();
      expect(report.indexRebuilt, isFalse);
      expect(report.indexBackupPath, isNull);
      expect(report.steps[3].detail, 'index already matches disk');
    });
  });
}
