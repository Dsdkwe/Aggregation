import 'package:flutter/foundation.dart';
import 'minecraft_instance.dart';

/// What a download task is fetching (ROUND3 stage 2).
enum DownloadKind { minecraftCore, loader }

extension DownloadKindX on DownloadKind {
  String get label => switch (this) {
        DownloadKind.minecraftCore => 'Minecraft 核心',
        DownloadKind.loader => '加载器',
      };
}

/// Lifecycle of one task.
///
/// Every transition below is only ever applied after a [DownloadEngine]
/// confirmed it. In ROUND3 stage 2 **no engine is wired**, so no task can be
/// created at all — the UI shows 未接入 instead of a progress bar.
enum DownloadTaskStatus {
  queued,
  running,
  paused,
  verifying,
  done,
  failed,
  cancelled,
}

extension DownloadTaskStatusX on DownloadTaskStatus {
  String get label => switch (this) {
        DownloadTaskStatus.queued => '排队中',
        DownloadTaskStatus.running => '下载中',
        DownloadTaskStatus.paused => '已暂停',
        DownloadTaskStatus.verifying => '校验中',
        DownloadTaskStatus.done => '已完成',
        DownloadTaskStatus.failed => '失败',
        DownloadTaskStatus.cancelled => '已取消',
      };

  bool get isTerminal =>
      this == DownloadTaskStatus.done || this == DownloadTaskStatus.cancelled;

  bool get canPause =>
      this == DownloadTaskStatus.queued || this == DownloadTaskStatus.running;

  bool get canResume => this == DownloadTaskStatus.paused;

  bool get canCancel =>
      this == DownloadTaskStatus.queued ||
      this == DownloadTaskStatus.running ||
      this == DownloadTaskStatus.paused;

  bool get canRetry => this == DownloadTaskStatus.failed;
}

/// Byte counters as reported by a real engine.
///
/// Both numbers are **required**: the UI is not allowed to invent a total just
/// to draw a progress bar, so a task without engine reports simply has no
/// [DownloadProgress] at all.
@immutable
class DownloadProgress {
  const DownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    this.bytesPerSecond,
  });

  final int receivedBytes;
  final int totalBytes;

  /// Null when the engine has not reported a speed yet.
  final int? bytesPerSecond;

  /// 0..1; 0 when the total is unknown.
  double get fraction {
    if (totalBytes <= 0) {
      return 0;
    }
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  /// Bytes still missing; 0 when the total is unknown.
  int get remainingBytes {
    if (totalBytes <= 0) {
      return 0;
    }
    return (totalBytes - receivedBytes).clamp(0, totalBytes);
  }

  /// Null when the speed is unknown or zero — never a fake estimate.
  Duration? get eta {
    final int? speed = bytesPerSecond;
    if (speed == null || speed <= 0 || totalBytes <= 0) {
      return null;
    }
    return Duration(seconds: (remainingBytes / speed).ceil());
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadProgress &&
          other.receivedBytes == receivedBytes &&
          other.totalBytes == totalBytes &&
          other.bytesPerSecond == bytesPerSecond;

  @override
  int get hashCode => Object.hash(receivedBytes, totalBytes, bytesPerSecond);

  @override
  String toString() => 'DownloadProgress($receivedBytes/$totalBytes)';
}

/// One download task.
///
/// Keeps the three concepts apart: [minecraftVersion] is a *Minecraft* version,
/// [loader]/[loaderVersion] are a *loader* version, and the task itself is a
/// queue entry — none of them is an instance.
@immutable
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.kind,
    required this.label,
    required this.minecraftVersion,
    this.loader,
    this.loaderVersion,
    this.status = DownloadTaskStatus.queued,
    this.progress,
    this.failureReason,
  });

  final String id;
  final DownloadKind kind;
  final String label;
  final String minecraftVersion;
  final LoaderKind? loader;
  final String? loaderVersion;
  final DownloadTaskStatus status;

  /// Null until a real engine reports bytes — the UI then says 未接入.
  final DownloadProgress? progress;
  final String? failureReason;

  DownloadTask copyWith({
    DownloadTaskStatus? status,
    DownloadProgress? progress,
    String? failureReason,
    bool clearFailure = false,
  }) {
    return DownloadTask(
      id: id,
      kind: kind,
      label: label,
      minecraftVersion: minecraftVersion,
      loader: loader,
      loaderVersion: loaderVersion,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      failureReason: clearFailure ? null : (failureReason ?? this.failureReason),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadTask &&
          other.id == id &&
          other.status == status &&
          other.progress == progress &&
          other.failureReason == failureReason;

  @override
  int get hashCode => Object.hash(id, status, progress, failureReason);
}
