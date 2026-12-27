import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../perf/frame_stats.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';

/// Collapsible performance observation panel (D4).
///
/// Every number comes from `SchedulerBinding`'s frame timings — nothing is
/// simulated. Power draw is **not** measured inside the app; [FrameStats.powerHint]
/// is shown verbatim at the bottom.
class PerfPanel extends StatefulWidget {
  const PerfPanel({super.key});

  @override
  State<PerfPanel> createState() => _PerfPanelState();
}

class _PerfPanelState extends State<PerfPanel> {
  final FrameStats _stats = FrameStats.instance;

  bool _expanded = false;
  String? _savedLabel;
  Map<String, double>? _saved;

  @override
  void initState() {
    super.initState();
    _stats.start();
  }

  @override
  void dispose() {
    _stats.stop();
    super.dispose();
  }

  void _save() {
    setState(() {
      _saved = _stats.snapshot();
      _savedLabel = GlassTokens.of(context).quality.label;
    });
  }

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      role: GlassRole.card,
      padding: const EdgeInsets.all(GlassScale.cardPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.speed_outlined, size: 18),
              const SizedBox(width: GlassScale.s2),
              const Expanded(
                child: Text(
                  '性能观测面板（默认折叠）',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? '收起' : '展开'),
              ),
            ],
          ),
          if (_expanded) _expandedContent(context),
        ],
      ),
    );
  }

  Widget _expandedContent(BuildContext context) {
    return AnimatedBuilder(
      animation: _stats,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: GlassScale.s2),
            Text(
              '采样帧数：${_stats.sampleCount} / ${FrameStats.windowSize}'
              '（jank 阈值 ${FrameStats.jankThresholdMs} ms）',
            ),
            const SizedBox(height: GlassScale.s1),
            Text('build 平均 ${_fmt(_stats.averageBuildMs)} ms · '
                'p95 ${_fmt(_stats.p95BuildMs)} ms · '
                'max ${_fmt(_stats.maxBuildMs)} ms'),
            const SizedBox(height: GlassScale.s1),
            Text('raster 平均 ${_fmt(_stats.averageRasterMs)} ms · '
                'p95 ${_fmt(_stats.p95RasterMs)} ms · '
                'max ${_fmt(_stats.maxRasterMs)} ms'),
            const SizedBox(height: GlassScale.s1),
            Text('jank 帧数：${_stats.jankCount}'),
            if (_saved != null) ...<Widget>[
              const SizedBox(height: GlassScale.s2),
              Text(
                '已记录快照（档位 ${_savedLabel ?? '?'}）：'
                'raster 平均 ${_fmt(_saved!['rasterAvg'] ?? 0)} ms，'
                'p95 ${_fmt(_saved!['rasterP95'] ?? 0)} ms，'
                'jank ${(_saved!['jank'] ?? 0).toInt()}',
              ),
            ],
            const SizedBox(height: GlassScale.s2),
            Row(
              children: <Widget>[
                TextButton(
                  onPressed: _stats.reset,
                  child: const Text('重置'),
                ),
                const SizedBox(width: GlassScale.s2),
                TextButton(
                  onPressed: _save,
                  child: const Text('记录当前档位'),
                ),
              ],
            ),
            const SizedBox(height: GlassScale.s2),
            const Text(
              FrameStats.powerHint,
              style: TextStyle(fontSize: 12),
            ),
          ],
        );
      },
    );
  }

  static String _fmt(double v) => v.toStringAsFixed(2);
}