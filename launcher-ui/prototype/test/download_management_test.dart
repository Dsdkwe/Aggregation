import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aggregation_ui_prototype/glass/glass_quality.dart';
import 'package:aggregation_ui_prototype/glass/glass_widgets.dart';
import 'package:aggregation_ui_prototype/models/download_task.dart';
import 'package:aggregation_ui_prototype/models/minecraft_instance.dart';
import 'package:aggregation_ui_prototype/pages/download_manager_page.dart';
import 'package:aggregation_ui_prototype/pages/download_task_detail_page.dart';
import 'package:aggregation_ui_prototype/state/download_manager_store.dart';
import 'package:aggregation_ui_prototype/state/instance_store.dart';
import 'package:aggregation_ui_prototype/state/ui_settings.dart';
import 'package:aggregation_ui_prototype/theme/app_theme.dart';
import 'support/fake_instance_storage.dart';

/// A fake engine that **accepts** every call. It exists to prove two things:
/// the store really calls the engine, and a status only moves once the engine
/// accepted it (never before).
class _AcceptingEngine implements DownloadEngine {
  final List<String> calls = <String>[];
  bool refuseNext = false;

  @override
  bool get wired => true;

  @override
  Future<void> enqueue(DownloadRequest request) async {
    calls.add('enqueue:${request.label}');
    if (refuseNext) {
      refuseNext = false;
      throw StateError('engine refused');
    }
  }

  Future<void> _control(String name, String taskId) async {
    calls.add('$name:$taskId');
    if (refuseNext) {
      refuseNext = false;
      throw StateError('engine refused');
    }
  }

  @override
  Future<void> pause(String taskId) => _control('pause', taskId);

  @override
  Future<void> resume(String taskId) => _control('resume', taskId);

  @override
  Future<void> cancel(String taskId) => _control('cancel', taskId);

  @override
  Future<void> retry(String taskId) => _control('retry', taskId);
}

Future<void> _pumpManager(
  WidgetTester tester, {
  required InstanceStore instances,
  required DownloadManagerStore manager,
  Size size = const Size(1200, 540),
}) async {
  tester.view.physicalSize = size * 2.0;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final UiSettings settings = UiSettings(quality: GlassQuality.lite);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAggregationTheme(
        brightness: Brightness.light,
        accent: settings.accent,
        quality: settings.quality,
      ),
      home: Scaffold(
        body: DownloadManagerPage(instances: instances, manager: manager),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('DownloadProgress', () {
    test('fraction, remaining bytes and eta come from engine numbers', () {
      const DownloadProgress progress = DownloadProgress(
        receivedBytes: 25,
        totalBytes: 100,
        bytesPerSecond: 10,
      );
      expect(progress.fraction, closeTo(0.25, 1e-9));
      expect(progress.remainingBytes, 75);
      expect(progress.eta, const Duration(seconds: 8));
    });

    test('an unknown total yields no fraction, no remaining and no eta', () {
      const DownloadProgress progress = DownloadProgress(
        receivedBytes: 25,
        totalBytes: 0,
        bytesPerSecond: 10,
      );
      expect(progress.fraction, 0);
      expect(progress.remainingBytes, 0);
      expect(progress.eta, isNull);
    });

    test('an unknown or zero speed never fabricates an eta', () {
      expect(
        const DownloadProgress(receivedBytes: 1, totalBytes: 100).eta,
        isNull,
      );
      expect(
        const DownloadProgress(
          receivedBytes: 1,
          totalBytes: 100,
          bytesPerSecond: 0,
        ).eta,
        isNull,
      );
    });

    test('progress is compared by value', () {
      expect(
        const DownloadProgress(receivedBytes: 1, totalBytes: 2),
        const DownloadProgress(receivedBytes: 1, totalBytes: 2),
      );
      expect(
        const DownloadProgress(receivedBytes: 1, totalBytes: 2),
        isNot(const DownloadProgress(receivedBytes: 1, totalBytes: 3)),
      );
    });
  });

  group('DownloadTaskStatusX', () {
    test('status flags gate pause / resume / cancel / retry', () {
      expect(DownloadTaskStatus.queued.canPause, isTrue);
      expect(DownloadTaskStatus.running.canPause, isTrue);
      expect(DownloadTaskStatus.paused.canPause, isFalse);
      expect(DownloadTaskStatus.paused.canResume, isTrue);
      expect(DownloadTaskStatus.running.canResume, isFalse);
      expect(DownloadTaskStatus.queued.canCancel, isTrue);
      expect(DownloadTaskStatus.paused.canCancel, isTrue);
      expect(DownloadTaskStatus.verifying.canCancel, isFalse);
      expect(DownloadTaskStatus.done.canCancel, isFalse);
      expect(DownloadTaskStatus.cancelled.canCancel, isFalse);
      expect(DownloadTaskStatus.failed.canRetry, isTrue);
      expect(DownloadTaskStatus.running.canRetry, isFalse);
    });

    test('terminal statuses are only done and cancelled', () {
      for (final DownloadTaskStatus status in DownloadTaskStatus.values) {
        expect(
          status.isTerminal,
          status == DownloadTaskStatus.done ||
              status == DownloadTaskStatus.cancelled,
          reason: '$status',
        );
      }
    });
  });

  group('DownloadTask', () {
    const DownloadTask base = DownloadTask(
      id: 't1',
      kind: DownloadKind.minecraftCore,
      label: 'Minecraft 1.21.4 核心',
      minecraftVersion: '1.21.4',
      failureReason: '校验失败',
    );

    test('copyWith clears the failure reason on purpose only', () {
      final DownloadTask paused =
          base.copyWith(status: DownloadTaskStatus.paused, clearFailure: true);
      expect(paused.status, DownloadTaskStatus.paused);
      expect(paused.failureReason, isNull);
      expect(base.failureReason, '校验失败');
    });

    test('equality follows id, status, progress and failure reason', () {
      expect(base, base.copyWith());
      expect(base, isNot(base.copyWith(status: DownloadTaskStatus.running)));
    });
  });

  group('DownloadManagerStore', () {
    test('the default engine is unwired, the queue empty, sources candidates',
        () {
      final DownloadManagerStore store = DownloadManagerStore();
      expect(store.engineWired, isFalse);
      expect(store.tasks, isEmpty);
      expect(store.sources.length, 2);
      expect(store.selectedSource.id, 'official');
      expect(store.selectedSource.note, contains('未验证可达性'));
      expect(store.errorMessage, isNull);
      store.dispose();
    });

    test('requestDownload reports 未接入 and creates no task', () async {
      final DownloadManagerStore store = DownloadManagerStore();
      final bool accepted = await store.requestDownload(
        const DownloadRequest(
          kind: DownloadKind.minecraftCore,
          minecraftVersion: '1.21.4',
        ),
      );
      expect(accepted, isFalse);
      expect(store.tasks, isEmpty);
      expect(store.errorMessage, contains('未接入下载引擎'));
      store.dispose();
    });

    test('pause / resume / cancel / retry fail and keep the status', () async {
      const DownloadTask task = DownloadTask(
        id: 't1',
        kind: DownloadKind.minecraftCore,
        label: 'Minecraft 1.21.4 核心',
        minecraftVersion: '1.21.4',
      );
      final DownloadManagerStore store =
          DownloadManagerStore(initialTasks: <DownloadTask>[task]);
      expect(await store.pause('t1'), isFalse);
      expect(store.taskById('t1')!.status, DownloadTaskStatus.queued);
      expect(await store.resume('t1'), isFalse);
      expect(await store.cancel('t1'), isFalse);
      expect(await store.retry('t1'), isFalse);
      expect(store.taskById('t1')!.status, DownloadTaskStatus.queued);
      expect(store.errorMessage, contains('未接入下载引擎'));
      store.dispose();
    });

    test('an accepting engine receives the call and the status moves', () async {
      final _AcceptingEngine engine = _AcceptingEngine();
      const DownloadTask task = DownloadTask(
        id: 't1',
        kind: DownloadKind.loader,
        label: 'Fabric 0.16.10',
        minecraftVersion: '1.21.4',
        loader: LoaderKind.fabric,
        loaderVersion: '0.16.10',
        status: DownloadTaskStatus.running,
      );
      final DownloadManagerStore store = DownloadManagerStore(
        engine: engine,
        initialTasks: const <DownloadTask>[task],
      );
      expect(await store.pause('t1'), isTrue);
      expect(engine.calls, contains('pause:t1'));
      expect(store.taskById('t1')!.status, DownloadTaskStatus.paused);
      expect(store.errorMessage, isNull);
      expect(
        await store.requestDownload(
          const DownloadRequest(
            kind: DownloadKind.minecraftCore,
            minecraftVersion: '1.21.4',
          ),
        ),
        isTrue,
      );
      expect(engine.calls.last, 'enqueue:Minecraft 1.21.4 核心');
      store.dispose();
    });

    test('a refused engine call leaves the local status untouched', () async {
      final _AcceptingEngine engine = _AcceptingEngine()..refuseNext = true;
      const DownloadTask task = DownloadTask(
        id: 't1',
        kind: DownloadKind.minecraftCore,
        label: 'Minecraft 1.21.4 核心',
        minecraftVersion: '1.21.4',
        status: DownloadTaskStatus.running,
      );
      final DownloadManagerStore store = DownloadManagerStore(
        engine: engine,
        initialTasks: const <DownloadTask>[task],
      );
      expect(await store.pause('t1'), isFalse);
      expect(store.taskById('t1')!.status, DownloadTaskStatus.running);
      expect(store.errorMessage, contains('下载操作失败'));
      store.dispose();
    });

    test('importSource validates the shape and only stores it locally', () {
      final DownloadManagerStore store = DownloadManagerStore();
      expect(store.importSource('   '), isFalse);
      expect(store.errorMessage, '请输入下载源地址（http/https）');
      expect(store.importSource('ftp://example.com'), isFalse);
      expect(store.errorMessage, contains('下载源地址无效'));
      expect(store.sources.length, 2);
      expect(store.importSource('https://maven.example.com/repo'), isTrue);
      expect(store.sources.length, 3);
      expect(store.selectedSource.label, 'maven.example.com');
      expect(store.selectedSource.note, contains('未验证可达性'));
      expect(store.errorMessage, isNull);
      store.dispose();
    });

    test('selecting the current source does not notify, a new one does', () {
      final DownloadManagerStore store = DownloadManagerStore();
      int notifications = 0;
      store.addListener(() => notifications++);
      store.selectSource('official');
      expect(notifications, 0);
      store.selectSource('mirror');
      expect(notifications, 1);
      expect(store.selectedSource.id, 'mirror');
      store.dispose();
    });

    test('clearError notifies once and empties the message', () async {
      final DownloadManagerStore store = DownloadManagerStore();
      await store.requestDownload(
        const DownloadRequest(
          kind: DownloadKind.minecraftCore,
          minecraftVersion: '1.21.4',
        ),
      );
      expect(store.errorMessage, isNotNull);
      int notifications = 0;
      store.addListener(() => notifications++);
      store.clearError();
      expect(store.errorMessage, isNull);
      expect(notifications, 1);
      store.clearError();
      expect(notifications, 1);
      store.dispose();
    });
  });

  group('download management UI', () {
    testWidgets('the page states the engine is unwired and shows the entries',
        (tester) async {
      final InstanceStore instances =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      final DownloadManagerStore manager = DownloadManagerStore();
      await _pumpManager(tester, instances: instances, manager: manager);

      expect(find.text('下载管理'), findsOneWidget);
      expect(find.textContaining('下载引擎未接入：不显示任何伪造的进度'), findsOneWidget);
      expect(find.text('下载入口（未接入下载引擎）'), findsOneWidget);
      expect(find.textContaining('还没有下载任务'), findsOneWidget);
      expect(find.text('下载源'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Mojang 官方'), findsOneWidget);

      await tester.tap(find.widgetWithText(GlassButton, 'Minecraft 核心 1.21.4'));
      await tester.pumpAndSettle();
      expect(find.text('未接入下载引擎'), findsOneWidget);
      expect(find.textContaining('未接入下载引擎：'), findsWidgets);
      await tester.tap(find.widgetWithText(GlassButton, '知道了'));
      await tester.pumpAndSettle();

      // The request created nothing: the list is still empty, no percentage.
      expect(manager.tasks, isEmpty);
      expect(find.textContaining('还没有下载任务'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(tester.takeException(), isNull);
      manager.dispose();
    });

    testWidgets('importing a source validates then stores it locally',
        (tester) async {
      final InstanceStore instances =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      final DownloadManagerStore manager = DownloadManagerStore();
      await _pumpManager(tester, instances: instances, manager: manager);

      await tester.tap(find.widgetWithText(GlassButton, '导入下载源'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ftp://example.com');
      await tester.tap(find.widgetWithText(GlassButton, '保存'));
      await tester.pumpAndSettle();

      expect(manager.selectedSource.id, 'official');
      expect(find.textContaining('下载源地址无效'), findsOneWidget);

      await tester.tap(find.widgetWithText(GlassButton, '导入下载源'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'https://maven.example.com/repo',
      );
      await tester.tap(find.widgetWithText(GlassButton, '保存'));
      await tester.pumpAndSettle();

      expect(find.text('已保存本地下载源'), findsOneWidget);
      await tester.tap(find.widgetWithText(GlassButton, '知道了'));
      await tester.pumpAndSettle();

      expect(manager.selectedSource.label, 'maven.example.com');
      expect(find.textContaining('未验证可达性'), findsWidgets);
      expect(find.textContaining('下载源地址无效'), findsNothing);
      expect(tester.takeException(), isNull);
      manager.dispose();
    });

    testWidgets('task detail shows the failure reason and gates the buttons',
        (tester) async {
      final InstanceStore instances =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      const DownloadTask failed = DownloadTask(
        id: 't1',
        kind: DownloadKind.minecraftCore,
        label: 'Minecraft 1.21.4 核心',
        minecraftVersion: '1.21.4',
        status: DownloadTaskStatus.failed,
        failureReason: '校验失败（测试数据）',
      );
      final DownloadManagerStore manager =
          DownloadManagerStore(initialTasks: const <DownloadTask>[failed]);
      await _pumpManager(tester, instances: instances, manager: manager);

      expect(find.text('Minecraft 1.21.4 核心'), findsOneWidget);
      await tester.tap(find.widgetWithText(GlassButton, '详情'));
      await tester.pumpAndSettle();

      expect(find.byType(DownloadTaskDetailPage), findsOneWidget);
      expect(find.textContaining('未接入：没有收到任何下载进度回报'), findsOneWidget);
      expect(find.text('失败原因：校验失败（测试数据）'), findsOneWidget);

      final GlassButton retry =
          tester.widget(find.widgetWithText(GlassButton, '重试'));
      expect(retry.onTap, isNotNull);
      final GlassButton pause =
          tester.widget(find.widgetWithText(GlassButton, '暂停'));
      expect(pause.onTap, isNull);

      await tester.ensureVisible(find.widgetWithText(GlassButton, '重试'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassButton, '重试'));
      await tester.pumpAndSettle();
      expect(find.text('重试未生效'), findsOneWidget);
      await tester.tap(find.widgetWithText(GlassButton, '知道了'));
      await tester.pumpAndSettle();

      expect(manager.taskById('t1')!.status, DownloadTaskStatus.failed);
      expect(find.textContaining('下载引擎未接入'), findsWidgets);
      expect(tester.takeException(), isNull);
      manager.dispose();
    });

    testWidgets('progress is only rendered when the engine reported it',
        (tester) async {
      final InstanceStore instances =
          InstanceStore.seeded(storage: FakeInstanceStorage());
      const DownloadTask running = DownloadTask(
        id: 't2',
        kind: DownloadKind.loader,
        label: 'Fabric 0.16.10',
        minecraftVersion: '1.21.4',
        loader: LoaderKind.fabric,
        loaderVersion: '0.16.10',
        status: DownloadTaskStatus.running,
        progress: DownloadProgress(
          receivedBytes: 1024 * 1024,
          totalBytes: 4 * 1024 * 1024,
          bytesPerSecond: 512 * 1024,
        ),
      );
      final DownloadManagerStore manager =
          DownloadManagerStore(initialTasks: const <DownloadTask>[running]);
      await _pumpManager(tester, instances: instances, manager: manager);
      await tester.tap(find.widgetWithText(GlassButton, '详情'));
      await tester.pumpAndSettle();

      expect(find.textContaining('25.0%'), findsOneWidget);
      expect(find.textContaining('512.0 KB/s'), findsOneWidget);
      expect(find.text('加载器：Fabric 0.16.10'), findsOneWidget);
      expect(find.textContaining('预计剩余时间：6 秒'), findsOneWidget);
      final GlassButton pause =
          tester.widget(find.widgetWithText(GlassButton, '暂停'));
      expect(pause.onTap, isNotNull);
      expect(tester.takeException(), isNull);
      manager.dispose();
    });
  });

  group('download pages at four sizes', () {
    const List<Size> sizes = <Size>[
      Size(800, 360),
      Size(800, 300),
      Size(800, 220),
      Size(1280, 800),
    ];
    for (final Size size in sizes) {
      testWidgets(
          'download pages at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        final InstanceStore instances =
            InstanceStore.seeded(storage: FakeInstanceStorage());
        const DownloadTask task = DownloadTask(
          id: 't1',
          kind: DownloadKind.minecraftCore,
          label: '一个非常非常长的下载任务名称用于验证省略号与按钮布局',
          minecraftVersion: '1.21.4',
          status: DownloadTaskStatus.failed,
          failureReason: '一个非常非常长的失败原因用于验证换行与滚动布局',
        );
        final DownloadManagerStore manager =
            DownloadManagerStore(initialTasks: const <DownloadTask>[task]);
        await _pumpManager(
          tester,
          instances: instances,
          manager: manager,
          size: size,
        );
        expect(tester.takeException(), isNull,
            reason: 'download list at ${size.width}x${size.height}');

        final Finder detailButton =
            find.widgetWithText(GlassButton, '详情').first;
        await tester.ensureVisible(detailButton);
        await tester.pumpAndSettle();
        await tester.tap(detailButton);
        await tester.pumpAndSettle();
        expect(find.byType(DownloadTaskDetailPage), findsOneWidget);
        expect(tester.takeException(), isNull,
            reason: 'download detail at ${size.width}x${size.height}');
        manager.dispose();
      });
    }
  });
}
