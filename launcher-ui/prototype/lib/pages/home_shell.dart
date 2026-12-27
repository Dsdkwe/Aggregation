import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import '../glass/glass_widgets.dart';
import '../state/ui_settings.dart';
import '../theme/glass_role.dart';
import '../theme/layout_metrics.dart';
import 'main_page.dart';
import 'settings_page.dart';

/// Landscape shell: background + page stack + glass bottom navigation.
///
/// L1: the old hard-coded `EdgeInsets.fromLTRB(16, 16, 16, 92)` is gone. All
/// insets now come from [LayoutMetrics], which reads `MediaQuery.viewPadding`
/// (not `SafeArea`) so the layout does not jump when the gesture bar is
/// transiently shown in immersive mode.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.settings,
    required this.profile,
  });

  final UiSettings settings;
  final DeviceProfile profile;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const List<GlassNavItem> _items = <GlassNavItem>[
    GlassNavItem(icon: Icons.sports_esports_outlined, label: '主界面'),
    GlassNavItem(icon: Icons.view_in_ar_outlined, label: '实例'),
    GlassNavItem(icon: Icons.download_outlined, label: '下载与插件'),
    GlassNavItem(icon: Icons.settings_outlined, label: '设置'),
  ];

  @override
  Widget build(BuildContext context) {
    final LayoutMetrics metrics = LayoutMetrics.of(context);

    final pages = <Widget>[
      MainPage(onOpenSettings: () => setState(() => _index = 3)),
      const _PlaceholderPage(
        title: '实例',
        note: '原型占位：实例列表与实例独立设置由业务层注入 ViewState。',
      ),
      const _PlaceholderPage(
        title: '下载与插件',
        note: '原型占位：下载管理与插件中心入口。',
      ),
      SettingsPage(settings: widget.settings, profile: widget.profile),
    ];

    return Scaffold(
      body: Stack(
        children: <Widget>[
          const Positioned.fill(child: _GlassBackground()),
          Positioned.fill(
            child: Padding(
              padding: metrics.contentPadding,
              child: IndexedStack(index: _index, children: pages),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: metrics.navBottom,
            child: Center(
              child: GlassBottomNav(
                items: _items,
                index: _index,
                onSelected: (value) => setState(() => _index = value),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Decorative gradient so the glass has something to refract/blur.
///
/// C8: background noise reduction — softer blobs, lower accent mix, plus a
/// flattening layer between the gradient and the blobs (dark `black@0.25`,
/// light `white@0.35`).
class _GlassBackground extends StatelessWidget {
  const _GlassBackground();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? <Color>[
                  const Color(0xFF05070A),
                  Color.alphaBlend(
                    accent.withValues(alpha: 0.14),
                    const Color(0xFF0A1018),
                  ),
                  const Color(0xFF07131B),
                ]
              : <Color>[
                  const Color(0xFFF2F6FC),
                  Color.alphaBlend(
                    accent.withValues(alpha: 0.12),
                    const Color(0xFFE8EFF8),
                  ),
                  const Color(0xFFEFF5F1),
                ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(
            color: dark
                ? Colors.black.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.35),
          ),
          const CustomPaint(painter: _BlobPainter()),
        ],
      ),
    );
  }
}

/// A few soft blobs: they make refraction and blur visible without any asset.
class _BlobPainter extends CustomPainter {
  const _BlobPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void blob(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final w = size.width;
    final h = size.height;
    // C8: alpha 0x55/0x44/0x44 → 0x33/0x2A/0x2A, radius 0.22/0.18/0.26 →
    // 0.26/0.22/0.30 (larger and softer, so refraction has no dirty edges).
    blob(Offset(w * 0.18, h * 0.22), w * 0.26, const Color(0x333D7BFF));
    blob(Offset(w * 0.82, h * 0.30), w * 0.22, const Color(0x2A00D0A0));
    blob(Offset(w * 0.62, h * 0.86), w * 0.30, const Color(0x2AFF7A45));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: GlassPanel(
        role: GlassRole.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(note),
          ],
        ),
      ),
    );
  }
}