import 'package:flutter/material.dart';
import '../glass/glass_widgets.dart';
import '../models/driver_management.dart';
import '../models/minecraft_instance.dart';
import '../state/driver_store.dart';
import '../services/driver_catalog.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';
import '../widgets/glass_full_page.dart';
import '../widgets/settings_widgets.dart';

/// Driver management page (ROUND3 stage 4, module 4).
///
/// Own page on purpose: the driver catalog, the license review state, the
/// read-only scan result, the per-instance binding and the rule findings do not
/// belong inside `settings_page.dart` (that page only carries an entry button).
///
/// Real here: the binding selection (global default + per-instance override)
/// and the read-only scan (`typeSync` / `existsSync` on the declared candidate
/// paths and `/sys/module/<name>`). Not wired: no driver is loaded, no kernel
/// module is inserted, no device node is opened, no ioctl is issued and no
/// system driver is replaced — so a binding only ever reads 「未加载，未生效」.
class DriverManagementPage extends StatefulWidget {
  const DriverManagementPage({
    super.key,
    required this.store,
    this.instances = const <MinecraftInstance>[],
  });

  final DriverStore store;

  /// Instances offered as per-instance override targets. Empty → the page
  /// edits the global default only (no fake rows).
  final List<MinecraftInstance> instances;

  static Future<void> open(
    BuildContext context,
    DriverStore store, {
    List<MinecraftInstance> instances = const <MinecraftInstance>[],
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DriverManagementPage(store: store, instances: instances),
      ),
    );
  }

  @override
  State<DriverManagementPage> createState() => _DriverManagementPageState();
}

class _DriverManagementPageState extends State<DriverManagementPage> {
  /// `null` = 全局默认；否则是实例 id（覆盖值）。
  String? _targetInstanceId;
  String? _localError;

  DriverStore get _store => widget.store;

  DriverBinding get _current => _targetInstanceId == null
      ? _store.global
      : _store.bindingForInstance(_targetInstanceId!);

  bool get _isInstanceTarget => _targetInstanceId != null;

  bool get _isInherited =>
      _isInstanceTarget && !_store.hasInstanceOverride(_targetInstanceId!);

  void _apply(DriverBinding next) {
    setState(() => _localError = null);
    if (_targetInstanceId == null) {
      _store.setGlobal(next);
    } else {
      _store.setInstanceBinding(_targetInstanceId!, next);
    }
  }

  void _rescan() {
    final DriverScanReport report = _store.rescan();
    setState(() {
      _localError = _store.lastError ??
          (report.notes.isEmpty ? null : report.notes.first);
    });
  }

  String _targetLabel() {
    if (_targetInstanceId == null) {
      return '全局默认';
    }
    for (final MinecraftInstance instance in widget.instances) {
      if (instance.id == _targetInstanceId) {
        return instance.name.isEmpty ? instance.id : instance.name;
      }
    }
    return _targetInstanceId!;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (BuildContext context, _) {
        return GlassFullPage(
          title: '驱动管理',
          subtitle: '驱动清单与许可证、内核接口、只读扫描与实例绑定；不加载、不替换驱动',
          child: GlassPanel(
            role: GlassRole.panel,
            padding: const EdgeInsets.all(GlassScale.cardPad),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _header(context),
                  const SizedBox(height: GlassScale.s4),
                  _targetSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _bindingSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _catalogSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _scanSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _rulesSection(context),
                  const SizedBox(height: GlassScale.s5),
                  _footerSection(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final DriverScanReport report = _store.report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('驱动管理'),
        const UnwiredBadge(label: '未接入驱动加载与替换'),
        const SizedBox(height: GlassScale.s2),
        SettingsNote(
          '驱动扫描：${report.probeName.isEmpty ? '未扫描' : report.probeName} · '
          '设备级探测能力：${_store.probe.canProbeDevice ? '有' : '无'}',
        ),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('当前绑定：${_current.summary}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote('绑定判定：${_store.verdictFor(_current).label}'),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '本页不加载任何驱动、不插入内核模块、不打开设备节点、不替换系统驱动；'
          '扫描只回答「文件在不在」，配置只存在内存里。',
        ),
        if (_localError != null) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          SettingsNote('提示：$_localError'),
        ],
      ],
    );
  }

  Widget _targetSection(BuildContext context) {
    if (widget.instances.isEmpty) {
      return const SettingsNote('未传入实例列表：本页只编辑全局默认绑定。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('编辑目标'),
        DropdownButton<String>(
          key: const Key('driver-target-select'),
          value: _targetInstanceId ?? '',
          isExpanded: true,
          items: <DropdownMenuItem<String>>[
            const DropdownMenuItem<String>(
              value: '',
              child: Text('全局默认'),
            ),
            for (final MinecraftInstance instance in widget.instances)
              DropdownMenuItem<String>(
                value: instance.id,
                child: Text(
                  instance.name.isEmpty ? instance.id : instance.name,
                ),
              ),
          ],
          onChanged: (String? value) {
            setState(() {
              _targetInstanceId =
                  (value == null || value.isEmpty) ? null : value;
              _localError = null;
            });
          },
        ),
        const SizedBox(height: GlassScale.s2),
        SettingsNote(
          _isInstanceTarget
              ? (_isInherited
                  ? '「${_targetLabel()}」当前继承全局默认；任何修改都会为它建立独立覆盖。'
                  : '「${_targetLabel()}」已有独立覆盖，不再跟随全局默认。')
              : '正在编辑全局默认；没有独立覆盖的实例都会继承它。',
        ),
        if (_isInstanceTarget && !_isInherited) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          GlassButton(
            key: const Key('driver-clear-override'),
            label: '恢复继承全局',
            icon: Icons.undo,
            onTap: () => _store.clearInstanceOverride(_targetInstanceId!),
          ),
        ],
      ],
    );
  }

  Widget _bindingSection(BuildContext context) {
    final DriverBinding current = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('实例驱动绑定'),
        const SettingsNote(
          '「跟随系统驱动」是默认值：本启动器不替换系统驱动，也不加载额外驱动。'
          '绑定只是本地记录，不代表驱动已加载或已生效。',
        ),
        const SizedBox(height: GlassScale.s3),
        Wrap(
          spacing: GlassScale.s2,
          runSpacing: GlassScale.s2,
          children: <Widget>[
            ChoiceChip(
              key: const Key('driver-choice-system'),
              label: const Text('跟随系统驱动（不替换）'),
              selected: current.isSystem,
              onSelected: (_) => _apply(
                DriverBinding(
                  driverId: DriverCatalog.systemId,
                  licenseAcknowledged: current.licenseAcknowledged,
                ),
              ),
            ),
            for (final DriverCatalogEntry entry in _store.catalog)
              ChoiceChip(
                key: Key('driver-choice-${entry.id}'),
                label: Text(entry.name),
                selected: current.driverId == entry.id,
                onSelected: (_) => _apply(
                  current.copyWith(driverId: entry.id),
                ),
              ),
          ],
        ),
        const SizedBox(height: GlassScale.s3),
        SettingsNote('当前绑定：${current.summary}'),
        if (!current.isSystem) ...<Widget>[
          const SizedBox(height: GlassScale.s2),
          // Own transparent Material ancestor: the glass panel paints through
          // a colored DecoratedBox, which would hide ListTile ink splashes.
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              key: const Key('driver-license-ack'),
              value: current.licenseAcknowledged,
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('我已阅读该驱动的许可证与来源说明'),
              onChanged: (bool? value) => _apply(
                current.copyWith(licenseAcknowledged: value ?? false),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _catalogSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('驱动清单与许可证核查（声明式，未检测）'),
        const SettingsNote(
          '清单是写死的声明：名称、许可证、内核接口、ABI 与候选路径都来自清单本身，'
          '不来自设备检测。许可证未核查的条目一律被规则阻断。',
        ),
        const SizedBox(height: GlassScale.s3),
        for (final DriverCatalogEntry entry in _store.catalog) ...<Widget>[
          SettingsNote('· ${entry.summary}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote(
            '  许可证：${entry.licenseLabel}'
            '${entry.licenseBlocked ? '（未核查 → 阻断绑定）' : '（已核查）'}'
            '${entry.licenseNote.isEmpty ? '' : ' — ${entry.licenseNote}'}',
          ),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('  内核侧：${entry.kernelSummary}'),
          const SizedBox(height: GlassScale.s1),
          SettingsNote('  用户空间：${entry.userSpaceSummary}'),
          const SizedBox(height: GlassScale.s1),
          for (final String note in entry.notes) ...<Widget>[
            SettingsNote('  - $note'),
            const SizedBox(height: GlassScale.s1),
          ],
          const SizedBox(height: GlassScale.s2),
        ],
      ],
    );
  }

  Widget _scanSection(BuildContext context) {
    final DriverScanReport report = _store.report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('驱动扫描（只读）'),
        SettingsNote('状态：${report.statusLabel}'),
        const SizedBox(height: GlassScale.s1),
        SettingsNote(
          '设备级验证：${report.deviceVerified ? '已由真实探测验证' : '未验证（只读文件检查）'}',
        ),
        const SizedBox(height: GlassScale.s1),
        if (!report.hasScanned)
          const SettingsNote('尚未扫描：点下方按钮执行一次只读文件检查。')
        else
          for (final DriverScanEntry entry in report.entries) ...<Widget>[
            SettingsNote(
              '· ${entry.driverId}：${entry.summary}'
              '${entry.foundAny ? '' : '（未找到）'}',
            ),
            const SizedBox(height: GlassScale.s1),
            SettingsNote(
              '  已检查：内核［'
              '${entry.kernelPathsChecked.isEmpty ? '无' : entry.kernelPathsChecked.join(' / ')}'
              '］· 用户空间［'
              '${entry.userSpacePathsChecked.isEmpty ? '无' : entry.userSpacePathsChecked.join(' / ')}'
              '］',
            ),
            const SizedBox(height: GlassScale.s1),
          ],
        const SizedBox(height: GlassScale.s3),
        GlassButton(
          key: const Key('driver-rescan'),
          label: '重新扫描（只读）',
          icon: Icons.refresh,
          onTap: _rescan,
        ),
        const SizedBox(height: GlassScale.s3),
        for (final String note in report.notes) ...<Widget>[
          SettingsNote('  - $note'),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _rulesSection(BuildContext context) {
    final DriverValidationResult result = _store.validate(_current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('规则校验'),
        SettingsNote('结论：${result.summary}'),
        if (result.hasIssues) const SizedBox(height: GlassScale.s2),
        for (final DriverIssue issue in result.issues) ...<Widget>[
          SettingsNote(
            '· ${issue.blocking ? '【阻断】' : '【提示】'}${issue.message}',
          ),
          const SizedBox(height: GlassScale.s1),
        ],
      ],
    );
  }

  Widget _footerSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SettingsSectionTitle('本页真实接入与未接入'),
        const SettingsNote(
          '已接入：驱动清单与许可证核查状态、内核接口与用户空间兼容性声明、'
          '只读驱动扫描（候选路径与 /sys/module/<name> 存在性）、'
          '全局默认 + 实例覆盖的绑定记录与规则校验。',
        ),
        const SizedBox(height: GlassScale.s1),
        const SettingsNote(
          '未接入：驱动包安装、内核模块插入（insmod）、设备节点打开、ioctl 能力探测、'
          'dlopen 用户空间驱动库、替换系统驱动与任何「已生效」判定。'
          '文件存在不等于驱动可用，本机未验证。',
        ),
      ],
    );
  }
}