import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../state/global_settings_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// Root management page (ROUND3 stage 3).
///
/// Same contract as [AdbSettingsPage]: its own page, a real local switch, and a
/// constant 未接入 status label — no `su` call, no KernelSU / Magisk probe.
class RootSettingsPage extends StatelessWidget {
  const RootSettingsPage({super.key, required this.store});

  final GlobalSettingsStore store;

  static Future<void> open(
    BuildContext context,
    GlobalSettingsStore store,
  ) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RootSettingsPage(store: store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) {
        return GlassFullPage(
          title: 'Root 管理',
          subtitle: '独立页面；未接入 Root 通道',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SettingsSectionTitle('Root 管理'),
                  const UnwiredBadge(),
                  const SizedBox(height: GlassScale.s2),
                  const SettingsRowLabel('Root 授权状态'),
                  const SizedBox(height: GlassScale.s1),
                  SettingsNote(store.rootStatusLabel),
                  const SizedBox(height: GlassScale.s4),
                  Row(
                    children: <Widget>[
                      const Expanded(child: Text('启用 Root 能力（仅本地配置）')),
                      Switch(
                        value: store.value.rootEnabled,
                        onChanged: store.setRootEnabled,
                      ),
                    ],
                  ),
                  const SizedBox(height: GlassScale.s3),
                  const SettingsNote(
                    '开关只写入本地配置：本应用不调用 su、不探测 KernelSU / Magisk，'
                    '也不会伪造授权状态。',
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
