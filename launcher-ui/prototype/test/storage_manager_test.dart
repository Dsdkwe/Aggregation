import 'dart:convert';
import 'dart:io';

import 'package:aggregation_ui_prototype/services/storage_layout.dart';
import 'package:aggregation_ui_prototype/services/storage_manager.dart';
import 'package:aggregation_ui_prototype/services/storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// 可切换授权状态的伪 provider：不碰 Android 通道，只驱动 `StorageManager`。
class _FakeProvider implements StorageProvider {
  _FakeProvider(this.rootPath, {this.permission = StoragePermission.granted});

  final String rootPath;
  StoragePermission permission;
  StoragePermission requestResult = StoragePermission.granted;
  int requestCount = 0;

  @override
  Future<StoragePermission> current() async => permission;

  @override
  Future<StoragePermission> request() async {
    requestCount++;
    permission = requestResult;
    return permission;
  }

  @override
  String defaultRootPath() => rootPath;
}

void main() {
  late Directory tmpDir;
  late String root;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('agg_storage_test_');
    root = '${tmpDir.path}/Aggregation';
  });

  tearDown(() async {
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  StorageManager managerWith(_FakeProvider provider) =>
      StorageManager(provider: provider, rootPath: root);

  Future<File> writeRaw(String relativePath, String content) async {
    final File file = File('$root/$relativePath');
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return file;
  }

  // ── 场景 1：新建目录 ────────────────────────────────────────────────────
  group('场景 1 新建目录', () {
    test('未初始化：init 报 uninitialized，ensureLayout 追加式建目录并写标记', () async {
      final _FakeProvider provider = _FakeProvider(root);
      final StorageManager manager = managerWith(provider);

      final StorageStatus before = await manager.init();
      expect(before.exists, isFalse);
      expect(before.readable, isFalse);
      expect(before.writable, isFalse);
      expect(before.schemaVersion, 0);
      expect(before.health, StorageHealth.uninitialized);
      expect(before.canWrite, isFalse);
      // init 只探测，不建目录
      expect(await Directory(root).exists(), isFalse);

      final LayoutResult layout = await manager.ensureLayout();
      expect(layout.ok, isTrue);
      expect(layout.error, isNull);
      expect(layout.markerWritten, isTrue);
      expect(layout.markerSkipped, isFalse);
      for (final String rel in StorageLayout.directories) {
        expect(await Directory('$root/$rel').exists(), isTrue, reason: rel);
        expect(layout.created, contains(rel), reason: rel);
      }

      final StorageStatus after = await manager.init();
      expect(after.exists, isTrue);
      expect(after.readable, isTrue);
      expect(after.writable, isTrue);
      expect(after.schemaVersion, StorageLayout.currentSchemaVersion);
      expect(after.health, StorageHealth.ok);
      expect(after.canWrite, isTrue);
      expect(after.needsUpgrade, isFalse);
      expect(after.needsAppUpgrade, isFalse);
    });

    test('ensureLayout 幂等：已存在的目录与标记不被重建或覆盖', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await writeRaw('config/keep.txt', 'keep');

      final LayoutResult again = await manager.ensureLayout();
      expect(again.ok, isTrue);
      expect(again.created, isEmpty);
      expect(again.existing, contains(StorageLayout.instancesDir));
      expect(again.markerWritten, isFalse);
      expect(again.markerSkipped, isFalse);
      expect(await File('$root/config/keep.txt').readAsString(), 'keep');
    });

    test('默认根路径指向公共存储，且守卫拒绝会被卸载清空的路径', () {
      expect(StorageLayout.defaultRootPath, '/storage/emulated/0/Aggregation');
      expect(isUninstallWipedPath('/storage/emulated/0/Android/data/x'), isTrue);
      expect(isUninstallWipedPath('/storage/emulated/0/Android/obb/x'), isTrue);
      expect(isUninstallWipedPath('/storage/emulated/0/Aggregation'), isFalse);
      expect(isAppPrivatePath('/data/user/0/com.dsdkwe.aggregation/files'),
          isTrue);
      expect(isAppPrivatePath('/storage/emulated/0/Aggregation'), isFalse);
    });
  });

  // ── 场景 2：写入读取 ────────────────────────────────────────────────────
  group('场景 2 写入读取', () {
    test('原子写：tmp 文件不残留，缺失文件返回 null，JSON 往返一致', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();

      expect(await manager.readString('config/absent.json'), isNull);

      expect(await manager.writeString('config/a.txt', 'hello'), isTrue);
      expect(await manager.readString('config/a.txt'), 'hello');
      expect(await File('${manager.absolute('config/a.txt')}.tmp').exists(),
          isFalse);

      final Map<String, Object?> payload = <String, Object?>{
        'schemaVersion': 1,
        'instances': <Map<String, Object?>>[
          <String, Object?>{'id': 'inst-1', 'name': 'Inst One'},
        ],
      };
      expect(await manager.writeJson('config/nested/deep.json', payload), isTrue);
      final String? raw = await manager.readString('config/nested/deep.json');
      expect(raw, isNotNull);
      expect(jsonDecode(raw!), payload);

      expect(await manager.writeString('', 'x'), isFalse,
          reason: '空相对路径必须拒绝而不是写到根目录本身');
    });

    test('verifyIntegrity：骨架、标记、索引齐备才算 ok，缺目录会列出来', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();

      // 只有标记、没有索引 → 不算完整
      IntegrityReport report = await manager.verifyIntegrity();
      expect(report.markerPresent, isTrue);
      expect(report.markerValid, isTrue);
      expect(report.indexPresent, isFalse);
      expect(report.indexValid, isFalse);
      expect(report.ok, isFalse);

      await manager.writeJson(StorageLayout.indexPath, <String, Object?>{
        'schemaVersion': 1,
        'instances': <Object?>[],
      });
      report = await manager.verifyIntegrity();
      expect(report.missingDirectories, isEmpty);
      expect(report.ok, isTrue);

      await Directory('$root/${StorageLayout.pluginsDir}').delete(recursive: true);
      report = await manager.verifyIntegrity();
      expect(report.missingDirectories, contains(StorageLayout.pluginsDir));
      expect(report.ok, isFalse);
    });
  });

  // ── 场景 3：进程被杀后重启 ──────────────────────────────────────────────
  group('场景 3 被杀后重启', () {
    test('新进程只用磁盘状态即可恢复：健康态正常、数据完整、半写残留不误判', () async {
      final StorageManager first = managerWith(_FakeProvider(root));
      await first.ensureLayout();
      await first.ensureInstanceDir('inst-1');
      await first.writeString(
          StorageLayout.instanceMetaPath('inst-1'),
          jsonEncode(<String, Object?>{
            'id': 'inst-1',
            'name': 'Survivor',
            'minecraftVersion': '1.20.4',
          }));
      await first.writeString('instances/inst-1/minecraft/level.dat', 'WORLD');

      // 进程被 kill 时可能留下的半写临时文件
      await writeRaw('instances/inst-1/minecraft/level.dat.tmp', 'HALF');

      // 全新 StorageManager = 全新进程：所有状态必须来自磁盘
      final StorageManager second = managerWith(_FakeProvider(root));
      final StorageStatus status = await second.init();
      expect(status.health, StorageHealth.ok);
      expect(status.exists, isTrue);
      expect(status.readable, isTrue);
      expect(status.writable, isTrue);
      expect(status.schemaVersion, StorageLayout.currentSchemaVersion);

      expect(await second.readString('instances/inst-1/minecraft/level.dat'),
          'WORLD');
      final String? meta =
          await second.readString(StorageLayout.instanceMetaPath('inst-1'));
      expect(jsonDecode(meta!)['name'], 'Survivor');
    });

    test('标记文件损坏时不会被当成有效标记：视为无标记且不自动覆盖', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await writeRaw('instances/inst-1/minecraft/level.dat', 'WORLD');
      await writeRaw(StorageLayout.markerPath, '{ this is not json');

      final StorageStatus status = await manager.init();
      expect(status.schemaVersion, 0);
      expect(status.health, StorageHealth.needsUserConfirmation);

      final LayoutResult layout = await manager.ensureLayout();
      expect(layout.markerSkipped, isTrue);
      expect(layout.markerWritten, isFalse);
      expect(await File('$root/${StorageLayout.markerPath}').readAsString(),
          '{ this is not json');
    });
  });

  // ── 场景 4：授权撤销 ────────────────────────────────────────────────────
  group('场景 4 授权撤销', () {
    test('撤销授权后降为 needsPermission，不静默降级为内存模式；重新授权可复原', () async {
      final _FakeProvider provider = _FakeProvider(root);
      final StorageManager manager = managerWith(provider);
      await manager.ensureLayout();
      await manager.writeString('config/keep.txt', 'keep');

      provider.permission = StoragePermission.denied;
      final StorageStatus revoked = await manager.init();
      expect(revoked.permission, StoragePermission.denied);
      expect(revoked.health, StorageHealth.needsPermission);
      expect(revoked.writable, isFalse);
      expect(revoked.canWrite, isFalse);
      // 磁盘上的数据不受授权状态影响，一个字节都没被删
      expect(await File('$root/config/keep.txt').readAsString(), 'keep');

      provider.requestResult = StoragePermission.granted;
      final StoragePermission requested = await manager.requestPermission();
      expect(requested, StoragePermission.granted);
      expect(provider.requestCount, 1);

      final StorageStatus restored = await manager.init();
      expect(restored.health, StorageHealth.ok);
      expect(restored.canWrite, isTrue);
      expect(await manager.readString('config/keep.txt'), 'keep');
    });

    test('通道未接线（unknown）也算未授权，但不会抛异常', () async {
      final _FakeProvider provider =
          _FakeProvider(root, permission: StoragePermission.unknown);
      final StorageManager manager = managerWith(provider);
      final StorageStatus status = await manager.init();
      expect(status.health, StorageHealth.needsPermission);
      expect(status.canWrite, isFalse);

      // 真实 Android 通道在这个测试环境里没有实现 → MissingPluginException
      // 必须被映射成 unknown，而不是崩溃。
      TestWidgetsFlutterBinding.ensureInitialized();
      const AndroidStorageProvider real = AndroidStorageProvider();
      expect(await real.current(), StoragePermission.unknown);
      expect(await real.request(), StoragePermission.unknown);
      expect(real.defaultRootPath(), StorageLayout.defaultRootPath);
    });

    test('拒绝授权且用户不重试时，request 结果保持 denied', () async {
      final _FakeProvider provider = _FakeProvider(root);
      provider.requestResult = StoragePermission.denied;
      final StorageManager manager = managerWith(provider);
      expect(await manager.requestPermission(), StoragePermission.denied);
      expect((await manager.init()).health, StorageHealth.needsPermission);
    });
  });

  // ── 场景 5：目录丢失 ────────────────────────────────────────────────────
  group('场景 5 目录丢失', () {
    test('根目录被删：init 回 uninitialized，recover 显式 skipped 且不自动重建', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await manager.ensureInstanceDir('inst-1');
      await manager.writeString('instances/inst-1/minecraft/level.dat', 'WORLD');

      await Directory(root).delete(recursive: true);

      final StorageStatus status = await manager.init();
      expect(status.exists, isFalse);
      expect(status.health, StorageHealth.uninitialized);
      expect(status.canWrite, isFalse);

      final RecoveryReport report = await manager.recover();
      expect(report.steps, hasLength(6));
      expect(report.steps[0].name, 'detect-existing-directory');
      expect(report.steps[0].ok, isFalse);
      expect(report.steps[1].ok, isFalse);
      expect(report.steps[2].detail, contains('skipped'));
      expect(report.scannedInstanceIds, isEmpty);
      expect(report.indexRebuilt, isFalse);
      expect(report.indexBackupPath, isNull);
      expect(report.configFileCount, 0);
      expect(report.credentialsRequireRelogin, isTrue);
      // 关键：没有因为「找不到目录」而偷偷创建或写入任何东西
      expect(await Directory(root).exists(), isFalse);
    });

    test('只丢了部分目录：verifyIntegrity 报出来，ensureLayout 只补缺不删数据', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await manager.writeString('config/keep.txt', 'keep');
      await Directory('$root/${StorageLayout.pluginsDir}').delete(recursive: true);
      await Directory('$root/${StorageLayout.downloadsDir}')
          .delete(recursive: true);

      final IntegrityReport broken = await manager.verifyIntegrity();
      expect(broken.missingDirectories,
          containsAll(<String>[StorageLayout.pluginsDir, StorageLayout.downloadsDir]));

      final LayoutResult repaired = await manager.ensureLayout();
      expect(repaired.created,
          containsAll(<String>[StorageLayout.pluginsDir, StorageLayout.downloadsDir]));
      expect(await File('$root/config/keep.txt').readAsString(), 'keep');
      expect((await manager.verifyIntegrity()).missingDirectories, isEmpty);
    });
  });

  // ── 场景 6：已有数据重新识别 ────────────────────────────────────────────
  group('场景 6 已有数据重新识别', () {
    test('有数据无标记：needsUserConfirmation，未确认时不写标记、不动数据', () async {
      // 手工造一个「旧版本 / 别的启动器」遗留的目录
      await writeRaw('instances/legacy-1/minecraft/instance.json',
          jsonEncode(<String, Object?>{'id': 'legacy-1', 'name': 'Legacy World'}));
      await writeRaw('instances/legacy-1/minecraft/level.dat', 'WORLD');

      final StorageManager manager = managerWith(_FakeProvider(root));
      final StorageStatus status = await manager.init();
      expect(status.exists, isTrue);
      expect(status.writable, isTrue);
      expect(status.schemaVersion, 0);
      expect(status.health, StorageHealth.needsUserConfirmation);
      expect(status.canWrite, isFalse);

      final LayoutResult refused = await manager.ensureLayout();
      expect(refused.ok, isTrue);
      expect(refused.markerSkipped, isTrue);
      expect(refused.markerWritten, isFalse);
      expect(await File('$root/${StorageLayout.markerPath}').exists(), isFalse);
      expect(await File('$root/instances/legacy-1/minecraft/level.dat')
          .readAsString(), 'WORLD');

      // 用户确认接管后才会写标记，并记录 adoptedExisting
      final LayoutResult adopted = await manager.ensureLayout(adoptExisting: true);
      expect(adopted.markerWritten, isTrue);
      expect(adopted.markerSkipped, isFalse);
      final String marker =
          await File('$root/${StorageLayout.markerPath}').readAsString();
      expect(jsonDecode(marker)['adoptedExisting'], true);
      expect(jsonDecode(marker)['schemaVersion'],
          StorageLayout.currentSchemaVersion);

      final StorageStatus after = await manager.init();
      expect(after.health, StorageHealth.ok);
      expect(after.canWrite, isTrue);
      expect(await File('$root/instances/legacy-1/minecraft/level.dat')
          .readAsString(), 'WORLD');
    });

    test('有标记但版本更新：拒绝降级，只读并提示升级应用', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await writeRaw(
          StorageLayout.markerPath,
          jsonEncode(<String, Object?>{
            'schemaVersion': StorageLayout.currentSchemaVersion + 1,
          }));

      final StorageStatus status = await manager.init();
      expect(status.health, StorageHealth.needsAppUpgrade);
      expect(status.needsAppUpgrade, isTrue);
      expect(status.canWrite, isFalse);

      final SchemaUpgradeResult result = await manager.upgradeSchema();
      expect(result.ok, isFalse);
      expect(result.upgraded, isFalse);
      expect(result.error, contains('newer than this build'));
      final String marker =
          await File('$root/${StorageLayout.markerPath}').readAsString();
      expect(jsonDecode(marker)['schemaVersion'],
          StorageLayout.currentSchemaVersion + 1);
    });

    test('无标记时 upgradeSchema 明确失败，不凭空创建标记', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await File('$root/${StorageLayout.markerPath}').delete();

      final SchemaUpgradeResult result = await manager.upgradeSchema();
      expect(result.ok, isFalse);
      expect(result.upgraded, isFalse);
      expect(result.error, 'no marker');
      expect(await File('$root/${StorageLayout.markerPath}').exists(), isFalse);
    });
  });

  // ── 场景 7：模拟卸载重装 ────────────────────────────────────────────────
  group('场景 7 模拟卸载重装', () {
    test('重装首启：检测目录 → 扫实例 → 重建索引 → 非敏感配置 → 提示重新登录', () async {
      final StorageManager installed = managerWith(_FakeProvider(root));
      await installed.ensureLayout();
      await installed.ensureInstanceDir('inst-1');
      await installed.writeString(
          StorageLayout.instanceMetaPath('inst-1'),
          jsonEncode(<String, Object?>{'id': 'inst-1', 'name': 'Inst One'}));
      await installed.writeString('instances/inst-1/minecraft/level.dat', 'WORLD');
      await Directory('$root/instances/orphan-2').create(recursive: true);
      await installed.writeString('config/settings.json', '{"theme":"dark"}');
      // 旧索引与磁盘不一致（少了一个实例）
      await installed.writeJson(StorageLayout.indexPath, <String, Object?>{
        'schemaVersion': 1,
        'instances': <Map<String, Object?>>[
          <String, Object?>{'id': 'inst-1', 'name': 'Inst One'},
        ],
      });

      // 卸载会删掉应用私有目录，但根目录保留；重装后是全新的 StorageManager，
      // 没有任何内存状态。这里只验证磁盘契约，真机卸载仍需实机验证。
      final StorageManager reinstalled = managerWith(_FakeProvider(root));
      expect((await reinstalled.init()).health, StorageHealth.ok);

      final RecoveryReport report = await reinstalled.recover();
      expect(report.steps, hasLength(6));
      expect(report.steps.map((RecoveryStep s) => s.name).toList(),
          <String>[
            'detect-existing-directory',
            'check-storage-marker',
            'scan-instances',
            'rebuild-instance-index',
            'restore-non-sensitive-config',
            'credentials-relogin',
          ]);
      expect(report.scannedInstanceIds, <String>['inst-1', 'orphan-2']);
      expect(report.candidateDirectoryIds, <String>['orphan-2']);
      expect(report.indexRebuilt, isTrue);
      expect(report.indexBackupPath, isNotNull);
      expect(await File(report.indexBackupPath!).exists(), isTrue);
      expect(report.configFileCount, 1);
      expect(report.needsUserConfirmation, isFalse);
      expect(report.credentialsRequireRelogin, isTrue);

      // 索引被按磁盘重建（含两个实例），且实例数据一个都没少
      final String index =
          await File('$root/${StorageLayout.indexPath}').readAsString();
      final List<Object?> ids = (jsonDecode(index)['instances'] as List<Object?>)
          .map<String>((Object? e) => (e! as Map<Object?, Object?>)['id'] as String)
          .toList();
      expect(ids, <String>['inst-1', 'orphan-2']);
      expect(await File('$root/instances/inst-1/minecraft/level.dat')
          .readAsString(), 'WORLD');
      expect(await Directory('$root/instances/orphan-2').exists(), isTrue);

      // 第二次恢复：索引已与磁盘一致，不再重写
      final RecoveryReport second = await reinstalled.recover();
      expect(second.indexRebuilt, isFalse);
      expect(second.indexBackupPath, isNull);
    });

    test('末次重装索引一致时不重写索引，也不产生备份垃圾', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      await manager.ensureInstanceDir('inst-1');
      await manager.writeJson(StorageLayout.indexPath, <String, Object?>{
        'schemaVersion': 1,
        'instances': <Map<String, Object?>>[
          <String, Object?>{'id': 'inst-1', 'name': 'inst-1'},
        ],
      });

      final RecoveryReport report = await manager.recover();
      expect(report.indexRebuilt, isFalse);
      expect(report.indexBackupPath, isNull);
      expect(await File('$root/${StorageLayout.indexPath}.bak').exists(), isFalse);
      expect(report.steps[3].detail, 'index already matches disk');
    });

    test('没有实例目录时恢复流程仍跑完，且不创建索引', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();

      final RecoveryReport report = await manager.recover();
      expect(report.scannedInstanceIds, isEmpty);
      expect(report.indexRebuilt, isFalse);
      expect(report.steps[3].ok, isTrue);
      expect(report.steps[3].detail, 'no instances to index');
      expect(await File('$root/${StorageLayout.indexPath}').exists(), isFalse);
      expect(report.credentialsRequireRelogin, isTrue);
    });
  });

  // ── 实例目录隔离 ────────────────────────────────────────────────────────
  group('实例目录管理', () {
    test('每个实例一套独立游戏目录，模组/存档互不污染', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      expect(await manager.ensureInstanceDir('inst-a'), isTrue);
      expect(await manager.ensureInstanceDir('inst-b'), isTrue);

      for (final String id in <String>['inst-a', 'inst-b']) {
        expect(await Directory('$root/${StorageLayout.instanceDir(id)}').exists(),
            isTrue);
        for (final String sub in StorageLayout.instanceGameSubdirs) {
          expect(
              await Directory('$root/${StorageLayout.instanceGameDir(id)}/$sub')
                  .exists(),
              isTrue,
              reason: '$id/$sub');
        }
      }
      expect(await manager.ensureInstanceDir('inst-a'), isTrue,
          reason: '重复调用应当幂等');

      await manager.writeString('instances/inst-a/minecraft/mods/a.jar', 'A');
      expect(await File('$root/instances/inst-b/minecraft/mods/a.jar').exists(),
          isFalse);
    });

    test('非法实例 id 被拒绝，不能逃出 instances 目录', () async {
      final StorageManager manager = managerWith(_FakeProvider(root));
      await manager.ensureLayout();
      for (final String bad in <String>['', '.', '..', '../evil', 'a/b', 'a\\\\b']) {
        expect(await manager.ensureInstanceDir(bad), isFalse, reason: bad);
      }
      expect(await Directory('$tmpDir.path/evil').exists(), isFalse);
    });
  });
}
