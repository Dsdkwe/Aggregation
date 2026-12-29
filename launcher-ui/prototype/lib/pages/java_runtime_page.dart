import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../models/java_runtime.dart';
import '../models/minecraft_instance.dart';
import '../services/java_compatibility.dart';
import '../state/java_runtime_store.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_feedback.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// Java runtime manager page (ROUND3 stage 4, module 1).
///
/// Its own page on purpose — the JDK list, the import box, the per-instance
/// binding and the compatibility rules do not belong inside
/// `settings_page.dart`.
///
/// Real here: the runtime list, versions, architectures, paths, digests and
/// health states come from [JavaRuntimeStore], which reads real files
/// (`release` + `libjvm.so` ELF header + SHA-256). The host architecture comes
/// from Dart's own ABI, and the compatibility verdict from
/// [JavaCompatibilityChecker]'s pure rules. Not wired: nothing launches a JVM,
/// no `java -version` / GC probe runs, nothing is downloaded, and the
/// default / per-instance selection is memory-only (no persistence file).
class JavaRuntimePage extends StatefulWidget {
  const JavaRuntimePage({
    super.key,
    required this.store,
    this.instances = const <MinecraftInstance>[],
  });

  final JavaRuntimeStore store;

  /// Instances offered for per-instance runtime binding. Empty when the page
  /// was opened without an instance list — the section is then hidden instead
  /// of showing fake rows.
  final List<MinecraftInstance> instances;

  static Future<void> open(
    BuildContext context,
    JavaRuntimeStore store, {
    List<MinecraftInstance> instances = const <MinecraftInstance>[],
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JavaRuntimePage(store: store, instances: instances),
      ),
    );
  }

  @override
  State<JavaRuntimePage> createState() => _JavaRuntimePageState();
}

class _JavaRuntimePageState extends State<JavaRuntimePage> {
  final TextEditingController _mcController = TextEditingController();
  LoaderKind _loader = LoaderKind.vanilla;

  @override
  void initState() {
    super.initState();
    if (!widget.store.hasScanned) {
      widget.store.scan();
    }
  }

  @override
  void dispose() {
    _mcController.dispose();
    super.dispose();
  }

  Future<void> _importDialog() async {
    final String? path = await showGlassTextPrompt(
      context,
      title: '导入 Java 运行时目录',
      hintText: '/sdcard/Aggregation/java/jre17',
      subtitle: '只读取该目录里的 release / libjvm.so / bin/java，不会下载也不会执行',
      confirmLabel: '导入',
    );
    if (path == null) {
      return;
    }
    widget.store.importRuntime(path);
  }

  Future<void> _removeRuntime(JavaRuntime runtime) async {
    final bool ok = await showGlassConfirm(
      context,
      title: '从列表移除',
      message: '只会把它从列表里移除，不会删除磁盘上的任何文件：\n${runtime.homePath}',
      confirmLabel: '移除',
    );
    if (!ok) {
      return;
    }
    widget.store.removeRuntime(runtime.id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (BuildContext context, _) {
        return GlassFullPage(
          title: 'Java 运行时',
          subtitle: '本地扫描与检测；未接入 JVM 启动',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _header(context),
                  const SizedBox(height: GlassScale.s4),
                  _scanSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _runtimeList(context),
                  if (widget.instances.isNotEmpty) ...<Widget>[
                    const SizedBox(height: GlassScale.s5),
                    _bindingSection(context),
                  ],
                  const SizedBox(height: GlassScale.s5),
                  _manualCheckSection(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('Java 运行时管理'),
        const UnwiredBadge(label: '未接入 JVM 启动'),
        const SizedBox(height: GlassScale.s2),
        SettingsNote('本机架构（来自 Dart ABI）：${widget.store.hostArch.label}'),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '列表里的版本、架构、路径与摘要值都是从磁盘上的 release / libjvm.so '
          '读出来的；本页不执行 java、不下载运行时，默认运行时与实例绑定只存在内存里。',
        ),
      ],
    );
  }

  Widget _scanSection(BuildContext context) {
    final JavaRuntimeStore store = widget.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('扫描与导入'),
        SettingsNote('扫描根目录：${store.scanRoots.join(' 、 ')}'),
        const SizedBox(height: GlassScale.s3),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            GlassButton(
              key: const Key('java-runtime-scan'),
              label: '扫描运行时目录',
              icon: Icons.refresh,
              primary: true,
              onTap: store.scan,
            ),
            GlassButton(
              key: const Key('java-runtime-import'),
              label: '导入目录',
              icon: Icons.folder_open_outlined,
              onTap: _importDialog,
            ),
          ],
        ),
        if (store.scanNotes.isNotEmpty) ...<Widget>[
          const SizedBox(height: GlassScale.s3),
          for (final String note in store.scanNotes) ...<Widget>[
            SettingsNote('· $note'),
            const SizedBox(height: GlassScale.s1),
          ],
        ],
        if (store.lastError != null) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          SettingsNote('操作未完成：${store.lastError}'),
        ],
      ],
    );
  }

  Widget _runtimeList(BuildContext context) {
    final JavaRuntimeStore store = widget.store;
    final List<JavaRuntime> runtimes = store.runtimes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsSectionTitle('已发现的运行时（${runtimes.length}）'),
        if (!store.hasScanned)
          const SettingsNote('尚未扫描。')
        else if (runtimes.isEmpty)
          const SettingsNote('没有找到任何运行时目录。可以先扫描，或手动导入一个目录。')
        else
          for (final JavaRuntime runtime in runtimes) ...<Widget>[
            _RuntimeCard(
              key: Key('java-runtime-${runtime.id}'),
              runtime: runtime,
              isDefault: store.defaultRuntimeId == runtime.id,
              onSetDefault: runtime.usable && store.defaultRuntimeId != runtime.id
                  ? () => store.setDefaultRuntime(runtime.id)
                  : null,
              onRemove: () => _removeRuntime(runtime),
            ),
            const SizedBox(height: GlassScale.s3),
          ],
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          '默认运行时：'
          '${store.defaultRuntime == null ? '未设置' : store.defaultRuntime!.summary}',
        ),
      ],
    );
  }

  Widget _bindingSection(BuildContext context) {
    final JavaRuntimeStore store = widget.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('实例独立运行时'),
        const SettingsNote('每个实例可以单独绑定运行时；不绑定就跟随全局默认。'),
        const SizedBox(height: GlassScale.s2),
        for (final MinecraftInstance instance in widget.instances) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: GlassScale.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SettingsRowLabel('${instance.name}（${instance.versionLabel}）'),
                const SizedBox(height: GlassScale.s1),
                DropdownButton<String>(
                  key: Key('java-binding-${instance.id}'),
                  value: store.instanceRuntimeId(instance.id) ?? '',
                  isExpanded: true,
                  items: <DropdownMenuItem<String>>[
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('跟随全局默认'),
                    ),
                    for (final JavaRuntime runtime in store.usableRuntimes)
                      DropdownMenuItem<String>(
                        value: runtime.id,
                        child: Text(runtime.summary),
                      ),
                  ],
                  onChanged: (String? value) => store.setInstanceRuntime(
                    instance.id,
                    (value == null || value.isEmpty) ? null : value,
                  ),
                ),
                const SizedBox(height: GlassScale.s1),
                SettingsNote(
                  '兼容性：${store.checkForInstance(instance).label}'
                  '${_issuesSuffix(store.checkForInstance(instance))}',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _manualCheckSection(BuildContext context) {
    final JavaRuntimeStore store = widget.store;
    final JavaRuntime? runtime = store.defaultRuntime;
    final JavaCompatibilityResult result = store.check(
      minecraftVersion: _mcController.text,
      loader: _loader,
      javaMajor: runtime?.major ?? 0,
      runtimeArch: runtime?.arch ?? JavaArch.unknown,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('兼容性检查（规则判定）'),
        const SettingsNote(
          '按 Java × Minecraft × Loader 的规则判定，用默认运行时的实测版本与架构；'
          '判定为「兼容」只代表规则没有冲突，不代表已在这台设备上验证过。',
        ),
        const SizedBox(height: GlassScale.s3),
        TextField(
          key: const Key('java-compat-mc-version'),
          controller: _mcController,
          decoration: const InputDecoration(
            labelText: 'Minecraft 版本',
            hintText: '1.21.4',
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: GlassScale.s3),
        SettingsChipGroup<LoaderKind>(
          values: LoaderKind.values,
          selected: _loader,
          labelOf: (LoaderKind kind) => kind.label,
          onSelected: (LoaderKind kind) => setState(() => _loader = kind),
        ),
        const SizedBox(height: GlassScale.s3),
        SettingsNote(
          '所需 Java：${result.requiredMajor == null ? '无法判定' : 'Java ${result.requiredMajor}'}',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          '判定结果：${result.label}'
          '${runtime == null ? '（未设置默认运行时，版本未知）' : '（${runtime.summary}）'}',
        ),
        for (final CompatibilityIssue issue in result.issues) ...<Widget>[
          const SizedBox(height: GlassScale.s1),
          SettingsNote('· ${issue.message}${issue.blocking ? '（阻断）' : ''}'),
        ],
      ],
    );
  }

  static String _issuesSuffix(JavaCompatibilityResult result) {
    if (result.issues.isEmpty) {
      return '';
    }
    return '（${result.issues.map((CompatibilityIssue i) => i.message).join('；')}）';
  }
}

/// One runtime row: measured facts plus the default / remove entries.
class _RuntimeCard extends StatelessWidget {
  const _RuntimeCard({
    super.key,
    required this.runtime,
    required this.isDefault,
    required this.onSetDefault,
    required this.onRemove,
  });

  final JavaRuntime runtime;
  final bool isDefault;
  final VoidCallback? onSetDefault;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return GlassPanel(
      role: GlassRole.inner,
      padding: const EdgeInsets.all(GlassScale.cardPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  runtime.summary,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isDefault)
                _Tag(label: '默认', color: scheme.primaryContainer)
              else
                const SizedBox.shrink(),
              const SizedBox(width: GlassScale.s2),
              _Tag(
                label: runtime.status.label,
                color: runtime.usable
                    ? scheme.secondaryContainer
                    : scheme.errorContainer,
              ),
            ],
          ),
          const SizedBox(height: GlassScale.s2),
          SettingsNote('版本：${runtime.versionLabel}'
              '${runtime.vendor.isEmpty ? '' : ' · ${runtime.vendor}'}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('架构：${runtime.arch.label}（来自 libjvm.so ELF 头）'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('目录：${runtime.homePath}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('libjvm.so：${runtime.jvmLibraryPath ?? '未找到'}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('SHA-256：${runtime.shortSha}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('来源：${runtime.source.label} · ${runtime.statusDetail}'),
          const SizedBox(height: GlassScale.s3),
          Wrap(
            spacing: GlassScale.s2,
            runSpacing: GlassScale.s2,
            children: <Widget>[
              GlassButton(
                label: isDefault ? '已是默认' : '设为默认',
                icon: Icons.star_outline,
                onTap: onSetDefault,
              ),
              GlassButton(
                label: '移除',
                icon: Icons.delete_outline,
                onTap: onRemove,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GlassScale.s2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(GlassScale.rXs),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}
