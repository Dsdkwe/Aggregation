import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import 'package:flutter/foundation.dart';

/// One frame's engine-reported timings (milliseconds).
@immutable
class FrameSample {
  const FrameSample({required this.buildMs, required this.rasterMs});

  final double buildMs;
  final double rasterMs;
}

/// Rolling frame-time statistics taken from `SchedulerBinding` timings.
///
/// Everything here is real engine data (`FrameTiming.buildDuration` /
/// `rasterDuration`); nothing is simulated. Power draw is **not** measured —
/// an Android app cannot read whole-device power accurately — see
/// [powerHint].
class FrameStats extends ChangeNotifier {
  FrameStats._();

  static final FrameStats instance = FrameStats._();

  /// Rolling window size (frames).
  static const int windowSize = 300;

  /// A frame whose raster time exceeds this is counted as jank (60 Hz budget).
  static const double jankThresholdMs = 16.7;

  static const String powerHint =
      '功耗需外部采样：adb shell dumpsys batterystats --reset 后使用数分钟再 '
      '--charged 对比，或读 /sys/class/power_supply/*/current_now';

  final List<FrameSample> _samples = <FrameSample>[];
  bool _listening = false;
  int _lastNotifyMs = 0;

  bool get listening => _listening;
  int get sampleCount => _samples.length;

  /// Starts collecting timings. Safe to call repeatedly.
  void start() {
    if (_listening) {
      return;
    }
    _listening = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_listening) {
      return;
    }
    _listening = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void reset() {
    _samples.clear();
    notifyListeners();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming timing in timings) {
      _samples.add(
        FrameSample(
          buildMs: timing.buildDuration.inMicroseconds / 1000.0,
          rasterMs: timing.rasterDuration.inMicroseconds / 1000.0,
        ),
      );
    }
    if (_samples.length > windowSize) {
      _samples.removeRange(0, _samples.length - windowSize);
    }

    // Throttle rebuilds: at most one notification every 500 ms.
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastNotifyMs >= 500) {
      _lastNotifyMs = nowMs;
      notifyListeners();
    }
  }

  double get averageBuildMs => _average((FrameSample s) => s.buildMs);
  double get averageRasterMs => _average((FrameSample s) => s.rasterMs);

  double get p95RasterMs => _percentile((FrameSample s) => s.rasterMs, 0.95);
  double get p95BuildMs => _percentile((FrameSample s) => s.buildMs, 0.95);

  double get maxRasterMs => _maxOf((FrameSample s) => s.rasterMs);
  double get maxBuildMs => _maxOf((FrameSample s) => s.buildMs);

  int get jankCount =>
      _samples.where((FrameSample s) => s.rasterMs > jankThresholdMs).length;

  double _average(double Function(FrameSample) pick) {
    if (_samples.isEmpty) {
      return 0;
    }
    double sum = 0;
    for (final FrameSample s in _samples) {
      sum += pick(s);
    }
    return sum / _samples.length;
  }

  double _maxOf(double Function(FrameSample) pick) {
    double best = 0;
    for (final FrameSample s in _samples) {
      best = math.max(best, pick(s));
    }
    return best;
  }

  double _percentile(double Function(FrameSample) pick, double q) {
    if (_samples.isEmpty) {
      return 0;
    }
    final List<double> values =
        _samples.map(pick).toList(growable: false)..sort();
    final int index =
        ((values.length - 1) * q).round().clamp(0, values.length - 1);
    return values[index];
  }

  /// Immutable snapshot of the current numbers (for tier A/B comparison).
  Map<String, double> snapshot() => <String, double>{
        'samples': sampleCount.toDouble(),
        'buildAvg': averageBuildMs,
        'buildP95': p95BuildMs,
        'buildMax': maxBuildMs,
        'rasterAvg': averageRasterMs,
        'rasterP95': p95RasterMs,
        'rasterMax': maxRasterMs,
        'jank': jankCount.toDouble(),
      };
}