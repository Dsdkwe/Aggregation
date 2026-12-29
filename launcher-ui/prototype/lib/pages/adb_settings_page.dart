import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../state/global_settings_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// ADB management page (ROUND3 stage 3).
///
/// The requirements insist ADB gets its own page instead of being stuffed into
/// the instance page. Real here: the switch round-trips through
/// [GlobalSettingsStore]. Not wired: no adbd connection, no adb command, no
/// permission probe — the status line is a constant 未接入 label.
class AdbSettingsPage extends StatelessWidget {
  const AdbSettingsPage({super.key, required this.store});

  final GlobalSettingsStore store;

  static Future<void> open(
    BuildContext context,
    GlobalSettingsStore store,
  ) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdbSettingsPage(store: store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) {
        return GlassFullPage(
          title: 'ADB 管理',
          subtitle: '独立页面；未接入 ADB 通道',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SettingsSectionTitle('ADB 管理'),
                  const UnwiredBadge(),
                  const SizedBox(height: GlassScale.s2),
                  const SettingsRowLabel('ADB 授权状态'),
                  const SizedBox(height: GlassScale.s1),
                  SettingsNote(store.adbStatusLabel),
                  const SizedBox(height: GlassScale.s4),
                  Row(
                    children: <Widget>[
                      const Expanded(child: Text('启用 ADB 能力（仅本地配置）')),
                      Switch(
                        value: store.value.adbEnabled,
                        onChanged: store.setAdbEnabled,
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s3),
                  const SettingsNote(
                    '开关只写入本地配置：本应用不连接 adbd、不执行任何 adb 命令，'
                    '也不会检测授权状态。',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
