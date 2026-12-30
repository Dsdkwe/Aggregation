import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/models/download_access.dart';
import 'package:aggregation_ui_prototype/models/download_center.dart';
import 'package:aggregation_ui_prototype/models/download_source_config.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/state/account_store.dart';
import 'package:aggregation_ui_prototype/state/download_center_store.dart';
import 'package:aggregation_ui_prototype/state/download_source_store.dart';

class _FakeRegionProbe implements RegionProbe {
  _FakeRegionProbe(this.code);

  final String? code;
  bool shouldThrow = false;
  int calls = 0;

  @override
  String get name => '测试用地区检测';

  @override
  Future<String?> detectRegionCode() async {
    calls += 1;
    if (shouldThrow) {
      throw StateError('probe failed');
    }
    return code;
  }
}

void main() {
  group('分类与动态筛选', () {
    test('每个分类都有中文标签，wireName 等于枚举名', () {
      expect(DownloadCategoryKind.version.label, '版本');
      expect(DownloadCategoryKind.modpack.label, '整合包');
      expect(DownloadCategoryKind.mod.label, '模组');
      expect(DownloadCategoryKind.save.label, '存档');
      expect(DownloadCategoryKind.resourcePack.label, '材质');
      expect(DownloadCategoryKind.datapack.label, '数据包');
      for (final DownloadCategoryKind kind in DownloadCategoryKind.values) {
        expect(kind.wireName, kind.name);
      }
    });

    test('能力开关：只有整合包与模组带加载器筛选，只有版本没有关键词', () {
      expect(DownloadCategoryKind.version.usesKeywordSearch, isFalse);
      expect(DownloadCategoryKind.version.usesGameVersionFilter, isFalse);
      expect(DownloadCategoryKind.version.usesLoaderFilter, isFalse);
      for (final DownloadCategoryKind kind in DownloadCategoryKind.values) {
        if (kind == DownloadCategoryKind.version) {
          continue;
        }
        expect(kind.usesKeywordSearch, isTrue, reason: '$kind 应支持关键词');
        expect(kind.usesGameVersionFilter, isTrue, reason: '$kind 应支持版本');
        final bool loader = kind == DownloadCategoryKind.modpack ||
            kind == DownloadCategoryKind.mod;
        expect(kind.usesLoaderFilter, loader, reason: '$kind 加载器筛选');
      }
    });

    test('类型筛选表按分类各不相同，且首项恒为「全部」', () {
      expect(DownloadCategoryKind.version.typeFilters, isEmpty);
      expect(DownloadCategoryKind.mod.typeFilters.first, DownloadTypeFilter.any);
      expect(DownloadCategoryKind.modpack.typeFilters.first,
          DownloadTypeFilter.any);
      expect(DownloadCategoryKind.save.typeFilters.first, DownloadTypeFilter.any);
      expect(DownloadCategoryKind.resourcePack.typeFilters.first,
          DownloadTypeFilter.any);
      expect(DownloadCategoryKind.datapack.typeFilters.first,
          DownloadTypeFilter.any);

      List<String> ids(DownloadCategoryKind kind) =>
          kind.typeFilters.map((DownloadTypeFilter f) => f.id).toList();

      // 各分类表内容必须不同（动态筛选的依据）。
      expect(ids(DownloadCategoryKind.mod), contains('tech'));
      expect(ids(DownloadCategoryKind.modpack), contains('skyblock'));
      expect(ids(DownloadCategoryKind.modpack), isNot(contains('tech-oops')));
      expect(ids(DownloadCategoryKind.save), contains('survival'));
      expect(ids(DownloadCategoryKind.save), isNot(contains('skyblock')));
      expect(ids(DownloadCategoryKind.resourcePack), contains('highres'));
      expect(ids(DownloadCategoryKind.resourcePack),
          isNot(contains('survival')));
      expect(ids(DownloadCategoryKind.datapack), contains('gameplay'));
      // 同一分类内 id 不重复。
      for (final DownloadCategoryKind kind in DownloadCategoryKind.values) {
        final List<String> list = ids(kind);
        expect(list.toSet().length, list.length, reason: '$kind 有重复 id');
      }
    });

    test('adaptedTo 把用不到的条件清空', () {
      const DownloadQuery modQuery = DownloadQuery(
        keyword: 'jei',
        gameVersion: '1.21.4',
        loader: LoaderKind.fabric,
        typeId: 'tech',
      );

      // 模组 → 存档：加载器条件必须消失；tech 在存档表里没有 → 回落 any。
      final DownloadQuery save = modQuery.adaptedTo(DownloadCategoryKind.save);
      expect(save.loader, isNull);
      expect(save.keyword, 'jei');
      expect(save.gameVersion, '1.21.4');
      expect(save.typeId, 'any');

      // 模组 → 版本：关键词 / 版本 / 加载器 / 类型全部清空。
      final DownloadQuery version =
          modQuery.adaptedTo(DownloadCategoryKind.version);
      expect(version.keyword, '');
      expect(version.gameVersion, isNull);
      expect(version.loader, isNull);
      expect(version.typeId, 'any');

      // 模组 → 材质：加载器清空，但 highres 在材质表里 → 保留。
      const DownloadQuery packQuery = DownloadQuery(
        keyword: 'pbr',
        gameVersion: '1.21.4',
        loader: LoaderKind.forge,
        typeId: 'highres',
      );
      final DownloadQuery pack =
          packQuery.adaptedTo(DownloadCategoryKind.resourcePack);
      expect(pack.loader, isNull);
      expect(pack.typeId, 'highres');

      // 整合包 → 模组：加载器是合法条件 → 保留。
      final DownloadQuery modpack = modQuery.adaptedTo(DownloadCategoryKind.modpack);
      expect(modpack.loader, LoaderKind.fabric);
      expect(modpack.typeId, 'tech');
    });

    test('copyWith 的 clear 标记能真正清空字段', () {
      const DownloadQuery q = DownloadQuery(
        keyword: 'a',
        gameVersion: '1.20.1',
        loader: LoaderKind.quilt,
        typeId: 'magic',
      );
      expect(q.copyWith(clearGameVersion: true).gameVersion, isNull);
      expect(q.copyWith(clearLoader: true).loader, isNull);
      expect(q.copyWith(keyword: 'b').keyword, 'b');
      expect(q.copyWith().gameVersion, '1.20.1');
      expect(q.copyWith(typeId: 'magic'), q);
    });

    test('DownloadResourceItem 的空地址不算可下载', () {
      const DownloadResourceItem noUrl = DownloadResourceItem(
        id: 'x',
        category: DownloadCategoryKind.mod,
        name: 'X',
        sourceId: 'official',
      );
      const DownloadResourceItem blankUrl = DownloadResourceItem(
        id: 'y',
        category: DownloadCategoryKind.mod,
        name: 'Y',
        sourceId: 'official',
        downloadUrl: '   ',
      );
      const DownloadResourceItem withUrl = DownloadResourceItem(
        id: 'z',
        category: DownloadCategoryKind.mod,
        name: 'Z',
        sourceId: 'official',
        downloadUrl: 'https://example.com/z.jar',
      );
      expect(noUrl.hasDownloadUrl, isFalse);
      expect(blankUrl.hasDownloadUrl, isFalse);
      expect(withUrl.hasDownloadUrl, isTrue);
      expect(noUrl.typeId, 'any');
    });
  });

  group('下载源配置', () {
    test('默认三个来源：只有版本分类的官方源预填了地址', () {
      final List<DownloadSourceConfig> sources = DownloadSourceConfig.defaults();
      expect(sources.length, 3);
      expect(sources.map((DownloadSourceConfig s) => s.id).toList(),
          <String>['official', 'official-mirror', 'github-mirror']);
      expect(sources[0].kind, DownloadSourceKind.official);
      expect(sources[1].kind, DownloadSourceKind.officialMirror);
      expect(sources[2].kind, DownloadSourceKind.githubMirror);
      expect(sources[0].priority, lessThan(sources[1].priority));
      expect(sources[1].priority, lessThan(sources[2].priority));

      expect(sources[0].endpointFor(DownloadCategoryKind.version),
          'https://piston-meta.mojang.com');
      expect(sources[0].isUsableFor(DownloadCategoryKind.version), isTrue);
      // 其余分类 / 其余源一律「尚未配置」，绝不编造地址。
      for (final DownloadCategoryKind kind in DownloadCategoryKind.values) {
        if (kind != DownloadCategoryKind.version) {
          expect(sources[0].endpointFor(kind), isNull);
          expect(sources[0].isConfiguredFor(kind), isFalse);
          expect(sources[0].isUsableFor(kind), isFalse);
        }
        expect(sources[1].endpointFor(kind), isNull);
        expect(sources[2].endpointFor(kind), isNull);
      }
    });

    test('kind 标签与 wireName', () {
      expect(DownloadSourceKind.official.label, '官方源');
      expect(DownloadSourceKind.officialMirror.label, '官方镜像源');
      expect(DownloadSourceKind.githubMirror.label, 'GitHub 镜像源');
      expect(DownloadSourceKind.official.wireName, 'official');
    });

    test('空白地址按未配置处理', () {
      const DownloadSourceConfig source = DownloadSourceConfig(
        id: 's',
        kind: DownloadSourceKind.official,
        label: 'S',
        endpoints: <DownloadCategoryKind, String>{
          DownloadCategoryKind.mod: '   ',
        },
      );
      expect(source.endpointFor(DownloadCategoryKind.mod), isNull);
      expect(source.isConfiguredFor(DownloadCategoryKind.mod), isFalse);
    });

    test('isValidEndpoint 只做形状校验', () {
      expect(DownloadSourceConfig.isValidEndpoint('https://a.example.com/x'),
          isTrue);
      expect(DownloadSourceConfig.isValidEndpoint('http://a.example.com'), isTrue);
      expect(DownloadSourceConfig.isValidEndpoint('  https://a.example.com '),
          isTrue);
      expect(DownloadSourceConfig.isValidEndpoint(''), isFalse);
      expect(DownloadSourceConfig.isValidEndpoint('ftp://a.example.com'),
          isFalse);
      expect(DownloadSourceConfig.isValidEndpoint('a.example.com'), isFalse);
      expect(DownloadSourceConfig.isValidEndpoint('https://'), isFalse);
      expect(DownloadSourceConfig.isValidEndpoint('not a url'), isFalse);
    });

    test('copyWith 能改 enabled / priority / endpoints 并保持相等语义', () {
      const DownloadSourceConfig base = DownloadSourceConfig(
        id: 's',
        kind: DownloadSourceKind.officialMirror,
        label: 'S',
        priority: 5,
      );
      final DownloadSourceConfig next = base.copyWith(
        enabled: false,
        priority: 7,
        endpoints: <DownloadCategoryKind, String>{
          DownloadCategoryKind.mod: 'https://m.example.com',
        },
      );
      expect(next.enabled, isFalse);
      expect(next.priority, 7);
      expect(next.isUsableFor(DownloadCategoryKind.mod), isFalse);
      expect(next.copyWith(enabled: true).isUsableFor(DownloadCategoryKind.mod),
          isTrue);
      expect(base == base.copyWith(), isTrue);
      expect(base == next, isFalse);
      expect(base.hashCode, base.copyWith().hashCode);
    });
  });

  group('DownloadSourceStore', () {
    test('sources 按优先级升序返回', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.sources.map((DownloadSourceConfig s) => s.id).toList(),
          <String>['official', 'official-mirror', 'github-mirror']);
      expect(store.setPriority('github-mirror', 0), isTrue);
      expect(store.sources.first.id, 'official');
      expect(store.sources[1].id, 'github-mirror');
    });

    test('setEndpoint 合法地址生效，非法地址被拒绝并留下原因', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.setEndpoint('official-mirror', DownloadCategoryKind.mod,
          'https://m.example.com/mod'), isTrue);
      expect(
          store
              .byId('official-mirror')!
              .endpointFor(DownloadCategoryKind.mod),
          'https://m.example.com/mod');
      expect(store.lastError, isNull);

      expect(
          store.setEndpoint(
              'official-mirror', DownloadCategoryKind.modpack, 'ftp://x'),
          isFalse);
      expect(store.lastError, contains('地址无效'));
      expect(store.byId('official-mirror')!.endpointFor(DownloadCategoryKind.modpack),
          isNull);
    });

    test('空字符串等于清除地址，回到尚未配置', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(
          store.setEndpoint('official-mirror', DownloadCategoryKind.mod, '  '),
          isTrue);
      expect(store.byId('official-mirror')!.isConfiguredFor(DownloadCategoryKind.mod),
          isFalse);
      expect(store.hasUsableSource(DownloadCategoryKind.mod), isFalse);
    });

    test('setPriority 拒绝负数并保留原因', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.setPriority('official', -1), isFalse);
      expect(store.lastError, '优先级不能小于 0');
      expect(store.byId('official')!.priority, 0);
    });

    test('不存在的源统一返回失败并说明原因', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.byId('nope'), isNull);
      expect(store.setEnabled('nope', true), isFalse);
      expect(store.lastError, '没有这个下载源：nope');
      expect(store.setEndpoint('nope', DownloadCategoryKind.mod, 'https://a.com'),
          isFalse);
      expect(store.clearEndpoint('nope', DownloadCategoryKind.mod), isFalse);
    });

    test('禁用源后立即从可用链里消失，地址不丢', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.setEnabled('official', false), isTrue);
      expect(store.hasUsableSource(DownloadCategoryKind.version), isFalse);
      expect(store.chainFor(DownloadCategoryKind.version), isEmpty);
      expect(store.setEnabled('official', true), isTrue);
      expect(store.byId('official')!.endpointFor(DownloadCategoryKind.version),
          'https://piston-meta.mojang.com');
    });

    test('chainFor 按优先级排序，最近失败的源降到链尾并可恢复', () {
      final DownloadSourceStore store = DownloadSourceStore();
      store.setEndpoint('official-mirror', DownloadCategoryKind.version,
          'https://m.example.com/meta');
      store.setEndpoint('github-mirror', DownloadCategoryKind.version,
          'https://gh.example.com/meta');

      expect(
          store
              .chainFor(DownloadCategoryKind.version)
              .map((DownloadSourceConfig s) => s.id)
              .toList(),
          <String>['official', 'official-mirror', 'github-mirror']);

      store.recordFailure(DownloadCategoryKind.version, 'official', 'timeout');
      expect(store.failureFor(DownloadCategoryKind.version, 'official'), 'timeout');
      expect(
          store
              .chainFor(DownloadCategoryKind.version)
              .map((DownloadSourceConfig s) => s.id)
              .toList(),
          <String>['official-mirror', 'github-mirror', 'official']);

      // 失败记录只影响所属分类。
      expect(store.chainFor(DownloadCategoryKind.mod), isEmpty);

      store.recordSuccess(DownloadCategoryKind.version, 'official');
      expect(store.failureFor(DownloadCategoryKind.version, 'official'), isNull);
      expect(store.chainFor(DownloadCategoryKind.version).first.id, 'official');

      store.recordFailure(DownloadCategoryKind.version, 'official', 'timeout');
      expect(store.failuresFor(DownloadCategoryKind.version).length, 1);
      store.clearFailures(DownloadCategoryKind.version);
      expect(store.failuresFor(DownloadCategoryKind.version), isEmpty);
      expect(store.chainFor(DownloadCategoryKind.version).first.id, 'official');
    });

    test('hasUsableSource 只在启用 + 已配置时为 true', () {
      final DownloadSourceStore store = DownloadSourceStore();
      expect(store.hasUsableSource(DownloadCategoryKind.mod), isFalse);
      store.setEndpoint(
          'github-mirror', DownloadCategoryKind.mod, 'https://gh.example.com/mod');
      expect(store.hasUsableSource(DownloadCategoryKind.mod), isTrue);
      store.setEnabled('github-mirror', false);
      expect(store.hasUsableSource(DownloadCategoryKind.mod), isFalse);
    });
  });

  group('下载权限策略', () {
    const DownloadAccessPolicy policy = DownloadAccessPolicy();

    test('没有激活账号 → 禁止', () {
      final DownloadAccessDecision decision = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: true,
          activeKind: AccountActiveKind.none,
          microsoftAuthenticated: true,
          regionCode: 'US',
        ),
      );
      expect(decision.allowed, isFalse);
      expect(decision.reason, DownloadAccessReason.noActiveAccount);
      expect(decision.stateLabel, '禁止下载');
      expect(decision.message, contains('当前没有激活账号'));
    });

    test('微软账号激活：先看账号在不在，再看是否已认证', () {
      final DownloadAccessDecision missing = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: false,
          hasOfflineAccount: false,
          activeKind: AccountActiveKind.microsoft,
          microsoftAuthenticated: false,
          regionCode: 'US',
        ),
      );
      expect(missing.allowed, isFalse);
      expect(missing.reason, DownloadAccessReason.activeAccountMissing);

      final DownloadAccessDecision unauth = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: false,
          activeKind: AccountActiveKind.microsoft,
          microsoftAuthenticated: false,
          regionCode: 'US',
        ),
      );
      expect(unauth.allowed, isFalse);
      expect(unauth.reason, DownloadAccessReason.microsoftNotAuthenticated);
      expect(unauth.message, contains('OAuth'));
    });

    test('微软账号已认证 → 允许，且不受地区限制影响', () {
      final DownloadAccessDecision decision = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: false,
          activeKind: AccountActiveKind.microsoft,
          microsoftAuthenticated: true,
          regionCode: null,
        ),
      );
      expect(decision.allowed, isTrue);
      expect(decision.reason, DownloadAccessReason.microsoftAccountActive);
      expect(decision.stateLabel, '允许下载');
    });

    test('离线账号激活但没有离线账号 → 禁止', () {
      final DownloadAccessDecision decision = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: false,
          activeKind: AccountActiveKind.offline,
          microsoftAuthenticated: true,
          regionCode: 'US',
        ),
      );
      expect(decision.allowed, isFalse);
      expect(decision.reason, DownloadAccessReason.activeAccountMissing);
    });

    test('离线激活 + 已认证微软账号 → 继承下载能力（先于 IP 判断）', () {
      final DownloadAccessDecision decision = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: true,
          activeKind: AccountActiveKind.offline,
          microsoftAuthenticated: true,
          regionCode: null,
        ),
      );
      expect(decision.allowed, isTrue);
      expect(decision.reason, DownloadAccessReason.inheritedFromMicrosoftAccount);
    });

    test('微软账号存在但未认证时不继承，回到地区判断', () {
      final DownloadAccessDecision undetected = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: true,
          activeKind: AccountActiveKind.offline,
          microsoftAuthenticated: false,
          regionCode: null,
        ),
      );
      expect(undetected.allowed, isFalse);
      expect(undetected.reason, DownloadAccessReason.regionNotDetected);

      final DownloadAccessDecision blocked = policy.evaluate(
        const AccountSnapshot(
          hasMicrosoftAccount: true,
          hasOfflineAccount: true,
          activeKind: AccountActiveKind.offline,
          microsoftAuthenticated: false,
          regionCode: 'CN',
        ),
      );
      expect(blocked.allowed, isFalse);
      expect(blocked.reason, DownloadAccessReason.regionNotAllowed);
      expect(blocked.message, contains('CN'));
    });

    test('离线账号 + 真实地区：null / 空白 → 未检测；US → 允许；CN → 禁止', () {
      const AccountSnapshot base = AccountSnapshot(
        hasMicrosoftAccount: false,
        hasOfflineAccount: true,
        activeKind: AccountActiveKind.offline,
      );
      expect(policy.evaluate(base).reason, DownloadAccessReason.regionNotDetected);
      expect(policy.evaluate(base.copyWith(regionCode: '   ')).reason,
          DownloadAccessReason.regionNotDetected);

      final DownloadAccessDecision us =
          policy.evaluate(base.copyWith(regionCode: 'us'));
      expect(us.allowed, isTrue);
      expect(us.reason, DownloadAccessReason.offlineRegionAllowed);
      expect(us.message, contains('US'));

      final DownloadAccessDecision cn = policy.evaluate(base.copyWith(regionCode: 'CN'));
      expect(cn.allowed, isFalse);
      expect(cn.reason, DownloadAccessReason.regionNotAllowed);

      // clearRegion 能把地区退回「未检测」。
      expect(base.copyWith(regionCode: 'US').copyWith(clearRegion: true).regionCode,
          isNull);
    });

    test('isOutsideMainlandChina 的定义', () {
      expect(DownloadAccessPolicy.isOutsideMainlandChina(null), isFalse);
      expect(DownloadAccessPolicy.isOutsideMainlandChina(''), isFalse);
      expect(DownloadAccessPolicy.isOutsideMainlandChina('   '), isFalse);
      expect(DownloadAccessPolicy.isOutsideMainlandChina('CN'), isFalse);
      expect(DownloadAccessPolicy.isOutsideMainlandChina(' cn '), isFalse);
      expect(DownloadAccessPolicy.isOutsideMainlandChina('US'), isTrue);
      expect(DownloadAccessPolicy.isOutsideMainlandChina('jp'), isTrue);
      expect(DownloadAccessPolicy.isOutsideMainlandChina('HK'), isTrue);
    });
  });

  group('AccountStore', () {
    test('初始状态：无账号、无激活、地区未检测', () {
      final AccountStore store = AccountStore();
      expect(store.activeKind, AccountActiveKind.none);
      expect(store.hasMicrosoftAccount, isFalse);
      expect(store.hasOfflineAccount, isFalse);
      expect(store.microsoftAuthenticated, isFalse);
      expect(store.regionCode, isNull);
      expect(store.probe.name, '地区检测未接入');
      expect(store.snapshot.activeKind, AccountActiveKind.none);
    });

    test('切到本地不存在的账号被拒绝并说明原因', () {
      final AccountStore store = AccountStore();
      expect(store.setActive(AccountActiveKind.microsoft), isFalse);
      expect(store.lastError, '本地没有已登录的微软账号，无法切换');
      expect(store.activeKind, AccountActiveKind.none);
      expect(store.setActive(AccountActiveKind.offline), isFalse);
      expect(store.lastError, '本地没有离线账号，无法切换');
      expect(store.activeKind, AccountActiveKind.none);
    });

    test('只有真实 OAuth 结果写入后才存在微软账号', () {
      final AccountStore store = AccountStore();
      store.applyMicrosoftAuthResult(authenticated: true);
      expect(store.hasMicrosoftAccount, isTrue);
      expect(store.microsoftAuthenticated, isTrue);
      expect(store.setActive(AccountActiveKind.microsoft), isTrue);
      expect(store.activeKind, AccountActiveKind.microsoft);

      // 认证被撤销 → 账号与前程一起清掉，激活账号回落 none。
      store.applyMicrosoftAuthResult(authenticated: false);
      expect(store.hasMicrosoftAccount, isFalse);
      expect(store.microsoftAuthenticated, isFalse);
      expect(store.activeKind, AccountActiveKind.none);
    });

    test('离线账号可创建可删除，删除时激活账号回落 none', () {
      final AccountStore store = AccountStore();
      store.setOfflineAccount(exists: true);
      expect(store.hasOfflineAccount, isTrue);
      expect(store.setActive(AccountActiveKind.offline), isTrue);
      store.setOfflineAccount(exists: false);
      expect(store.hasOfflineAccount, isFalse);
      expect(store.activeKind, AccountActiveKind.none);
    });

    test('默认地区检测未接入：结果保持未检测并给出原因', () async {
      final AccountStore store = AccountStore();
      final String? code = await store.detectRegion();
      expect(code, isNull);
      expect(store.regionCode, isNull);
      expect(store.regionError, contains('地区检测未接入'));
      expect(store.detectingRegion, isFalse);
    });

    test('真实探针返回地区后写入 regionCode（大写归一）', () async {
      final _FakeRegionProbe probe = _FakeRegionProbe('us');
      final AccountStore store = AccountStore(probe: probe);
      expect(await store.detectRegion(), 'US');
      expect(store.regionCode, 'US');
      expect(store.regionError, isNull);
      expect(probe.calls, 1);
      expect(store.snapshot.regionCode, 'US');
    });

    test('探针抛异常时保持未检测并记录失败原因', () async {
      final _FakeRegionProbe probe = _FakeRegionProbe('US')..shouldThrow = true;
      final AccountStore store =
          AccountStore(probe: probe, regionCode: 'US');
      expect(await store.detectRegion(), isNull);
      expect(store.regionCode, isNull);
      expect(store.regionError, contains('地区检测失败'));
    });
  });

  group('DownloadCenterStore', () {
    test('默认停在版本分类：结果未接入、不显示任何条目', () {
      final DownloadCenterStore store = DownloadCenterStore();
      expect(store.category, DownloadCategoryKind.version);
      expect(store.feedStatus, DownloadFeedStatus.notWired);
      expect(store.results, isEmpty);
      expect(store.feedMessage, contains('尚未接入'));
      expect(store.typeFilters, isEmpty);
      expect(store.loaderOptions, isEmpty);
      expect(store.feedStatus.label, '尚未接入');
    });

    test('切分类各自独立保存条件，且不会把加载器条件带过去', () {
      final DownloadCenterStore store = DownloadCenterStore();
      store.selectCategory(DownloadCategoryKind.mod);
      store.setKeyword('jei');
      store.setGameVersion('1.21.4');
      store.setLoader(LoaderKind.fabric);
      store.setTypeId('tech');
      expect(store.query.loader, LoaderKind.fabric);
      expect(store.loaderOptions, LoaderKind.values);

      // 存档有自己独立的一份条件：默认空，不会继承模组的关键词 / 加载器。
      store.selectCategory(DownloadCategoryKind.save);
      expect(store.query.loader, isNull);
      expect(store.query.keyword, '');
      expect(store.query.typeId, 'any');
      expect(store.loaderOptions, isEmpty);

      store.setTypeId('survival');
      expect(store.query.typeId, 'survival');

      // 切回模组 → 恢复模组自己的条件；再切回存档 → 恢复存档自己的条件。
      store.selectCategory(DownloadCategoryKind.mod);
      expect(store.query.loader, LoaderKind.fabric);
      expect(store.query.keyword, 'jei');
      expect(store.query.typeId, 'tech');
      store.selectCategory(DownloadCategoryKind.save);
      expect(store.query.typeId, 'survival');
      store.selectCategory(DownloadCategoryKind.mod);
      expect(store.query.loader, LoaderKind.fabric);
      expect(store.query.typeId, 'tech');

      store.selectCategory(DownloadCategoryKind.version);
      expect(store.query.keyword, '');
      expect(store.query.gameVersion, isNull);
      expect(store.query.loader, isNull);
      expect(store.query.typeId, 'any');
      expect(store.typeFilters, isEmpty);
    });

    test('非法类型筛选回落 any，resetQuery 清空当前分类', () {
      final DownloadCenterStore store = DownloadCenterStore();
      store.selectCategory(DownloadCategoryKind.mod);
      store.setTypeId('不存在的类型');
      expect(store.query.typeId, 'any');
      store.setTypeId('magic');
      expect(store.query.typeId, 'magic');
      store.setKeyword('x');
      store.resetQuery();
      expect(store.query, const DownloadQuery());
      expect(store.feedStatus, DownloadFeedStatus.notWired);
    });

    test('未接入不支持关键词的分类时关键词被清空', () {
      final DownloadCenterStore store = DownloadCenterStore();
      store.setKeyword('x');
      expect(store.query.keyword, '');
      store.setGameVersion('1.21.4');
      expect(store.query.gameVersion, isNull);
      store.setLoader(LoaderKind.fabric);
      expect(store.query.loader, isNull);
    });

    test('applyResults 才出现结果；空列表 = 无匹配而不是未接入', () {
      final DownloadCenterStore store = DownloadCenterStore();
      store.applyResults(DownloadCategoryKind.mod, const <DownloadResourceItem>[]);
      expect(store.feedStatus, DownloadFeedStatus.notWired); // 当前还是版本分类
      store.selectCategory(DownloadCategoryKind.mod);
      expect(store.feedStatus, DownloadFeedStatus.empty);
      expect(store.feedMessage, contains('没有匹配'));

      store.applyResults(DownloadCategoryKind.mod, <DownloadResourceItem>[
        const DownloadResourceItem(
          id: 'a',
          category: DownloadCategoryKind.mod,
          name: 'A',
          sourceId: 'official',
          downloadUrl: 'https://example.com/a.jar',
        ),
      ]);
      expect(store.feedStatus, DownloadFeedStatus.ready);
      expect(store.results.length, 1);
      expect(store.feedMessage, contains('共 1 条'));

      store.markFeedNotWired(DownloadCategoryKind.mod);
      expect(store.feedStatus, DownloadFeedStatus.notWired);
      expect(store.results, isEmpty);
    });

    test('canDownload 需要地址 + 权限 + 可用源三者同时成立', () {
      final DownloadSourceStore sources = DownloadSourceStore();
      final AccountStore accounts = AccountStore();
      final DownloadCenterStore store =
          DownloadCenterStore(sources: sources, accounts: accounts);

      const DownloadResourceItem item = DownloadResourceItem(
        id: 'a',
        category: DownloadCategoryKind.mod,
        name: 'A',
        sourceId: 'official-mirror',
        downloadUrl: 'https://example.com/a.jar',
      );

      // 没有激活账号 + 模组没有可用源 → 不可下载。
      expect(store.canDownload(item), isFalse);
      expect(store.access.reason, DownloadAccessReason.noActiveAccount);

      // 账号与源都就绪后才可下载。
      accounts.applyMicrosoftAuthResult(authenticated: true);
      accounts.setActive(AccountActiveKind.microsoft);
      sources.setEndpoint('official-mirror', DownloadCategoryKind.mod,
          'https://m.example.com/mod');
      expect(store.access.allowed, isTrue);
      // 当前分类是版本，官方源已预填地址 → 该分类本身有可用源。
      expect(store.hasUsableSource, isTrue);
      expect(store.canDownload(item), isTrue);

      // 无地址的条目永远不可下载。
      const DownloadResourceItem noUrl = DownloadResourceItem(
        id: 'b',
        category: DownloadCategoryKind.mod,
        name: 'B',
        sourceId: 'official-mirror',
      );
      expect(store.canDownload(noUrl), isFalse);

      // 源被禁用 → 立即不可下载。
      sources.setEnabled('official-mirror', false);
      expect(store.canDownload(item), isFalse);
    });

    test('sourceChain 跟随当前分类与失败记录', () {
      final DownloadSourceStore sources = DownloadSourceStore();
      final DownloadCenterStore store = DownloadCenterStore(sources: sources);
      expect(store.sourceChain.map((DownloadSourceConfig s) => s.id).toList(),
          <String>['official']);
      sources.setEndpoint('official-mirror', DownloadCategoryKind.version,
          'https://m.example.com/meta');
      sources.recordFailure(DownloadCategoryKind.version, 'official', 'timeout');
      expect(store.sourceChain.map((DownloadSourceConfig s) => s.id).toList(),
          <String>['official-mirror', 'official']);

      store.selectCategory(DownloadCategoryKind.mod);
      expect(store.sourceChain, isEmpty);
    });
  });
}