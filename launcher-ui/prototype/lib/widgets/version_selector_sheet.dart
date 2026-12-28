import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/minecraft_instance.dart';
import '../models/version_catalog.dart';
import '../state/instance_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';

/// Opens the version selector for one instance.
///
/// ROUND3 stage 1: this edits the **local configuration only**. It picks a
/// Minecraft version / loader / loader version out of [VersionCatalog] (built-in
/// candidates). Fetching the real version manifest and downloading artifacts is
/// stage 2 work, and the sheet says so explicitly.
Future<void> showVersionSelectorSheet(
  BuildContext context, {
  required InstanceStore store,
  required String instanceId,
}) async {
  final MinecraftInstance? instance = store.byId(instanceId);
  if (instance == null) {
    return;
  }

  final _VersionSelection? selection = await showModalBottomSheet<_VersionSelection>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) =>
        _VersionSelectorSheet(instance: instance),
  );

  if (selection == null) {
    return;
  }
  final MinecraftInstance? current = store.byId(instanceId);
  if (current == null) {
    return;
  }
  store.update(
    current.copyWith(
      minecraftVersion: selection.minecraftVersion,
      loader: selection.loader,
      loaderVersion: selection.loaderVersion,
    ),
  );
}

@immutable
class _VersionSelection {
  const _VersionSelection({
    required this.minecraftVersion,
    required this.loader,
    required this.loaderVersion,
  });

  final String minecraftVersion;
  final LoaderKind loader;
  final String loaderVersion;
}

class _VersionSelectorSheet extends StatefulWidget {
  const _VersionSelectorSheet({required this.instance});

  final MinecraftInstance instance;

  @override
  State<_VersionSelectorSheet> createState() => _VersionSelectorSheetState();
}

class _VersionSelectorSheetState extends State<_VersionSelectorSheet> {
  late String _minecraftVersion = widget.instance.minecraftVersion;
  late LoaderKind _loader = widget.instance.loader;
  late String _loaderVersion = widget.instance.loaderVersion;

  List<String> get _loaderCandidates {
    final List<String> base =
        VersionCatalog.loaderVersions[_loader] ?? const <String>[];
    if (_loaderVersion.trim().isEmpty || base.contains(_loaderVersion)) {
      return base;
    }
    return <String>[...base, _loaderVersion];
  }

  void _pickLoader(LoaderKind kind) {
    setState(() {
      _loader = kind;
      final List<String> candidates =
          VersionCatalog.loaderVersions[kind] ?? const <String>[];
      if (candidates.isEmpty) {
        _loaderVersion = '';
      } else if (!candidates.contains(_loaderVersion)) {
        _loaderVersion = candidates.first;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final double maxHeight = MediaQuery.of(context).size.height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: GlassPanel(
        role: GlassRole.solid,
        radius: GlassScale.rLg,
        padding: const EdgeInsets.all(GlassScale.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '版本选择器 · ${widget.instance.name}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                GlassButton(
                  label: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: GlassScale.s2),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const _FieldLabel('Minecraft 版本'),
                    Wrap(
                      spacing: GlassScale.s2,
                      runSpacing: GlassScale.s2,
                      children: <Widget>[
                        for (final String version
                            in VersionCatalog.minecraftVersions)
                          ChoiceChip(
                            label: Text(version),
                            selected: _minecraftVersion == version,
                            onSelected: (_) =>
                                setState(() => _minecraftVersion = version),
                          ),
                      ],
                    ),
                    const SizedBox(height: GlassScale.s3),
                    const _FieldLabel('加载器'),
                    Wrap(
                      spacing: GlassScale.s2,
                      runSpacing: GlassScale.s2,
                      children: <Widget>[
                        for (final LoaderKind kind in LoaderKind.values)
                          ChoiceChip(
                            label: Text(kind.label),
                            selected: _loader == kind,
                            onSelected: (_) => _pickLoader(kind),
                          ),
                      ],
                    ),
                    if (_loader.hasVersion) ...<Widget>[
                      const SizedBox(height: GlassScale.s3),
                      const _FieldLabel('加载器版本'),
                      Wrap(
                        spacing: GlassScale.s2,
                        runSpacing: GlassScale.s2,
                        children: <Widget>[
                          for (final String version in _loaderCandidates)
                            ChoiceChip(
                              label: Text(version),
                              selected: _loaderVersion == version,
                              onSelected: (_) => setState(
                                () => _loaderVersion = version,
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: GlassScale.s3),
                    Text(
                      '以上为内置候选条目：仅用于填写实例配置。'
                      '真实版本清单与下载尚未接入（阶段 2）。',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: GlassScale.s3),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                GlassButton(
                  label: '取消',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: GlassScale.s2),
                GlassButton(
                  label: '应用',
                  primary: true,
                  onTap: () => Navigator.of(context).pop(
                    _VersionSelection(
                      minecraftVersion: _minecraftVersion,
                      loader: _loader,
                      loaderVersion: _loaderVersion,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: GlassScale.s2),
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}