import 'package:flutter/foundation.dart';

/// Kernel interface a GPU driver family needs on Android
/// (ROUND3 stage 4, module 4).
///
/// A GPU driver is always two halves: the kernel half (ioctl interface, must
/// already be there — this launcher never loads a kernel module) and the user
/// space half (`libGLESv2.so` / `libvulkan.so` / `libmali.so` style blobs, ABI
/// bound to Bionic). The label is declarative metadata: nothing here probes
/// the running kernel.
enum DriverKernelInterface {
  unknown('未知内核接口', '尚未确定该驱动需要哪个内核接口'),
  kbase(
    'Mali kbase',
    'ARM Mali 内核驱动（/dev/mali0 + kbase ioctl），内核模块侧通常是 GPL-2.0',
  ),
  kgsl(
    'Adreno KGSL',
    '高通 Adreno 内核驱动（/dev/kgsl-3d0 + kgsl ioctl），随厂商内核发布',
  ),
  panfrost(
    'Panfrost / Panthor',
    'Mesa 主线内核驱动（/dev/dri/renderD128），Android 厂商内核通常不含',
  ),
  systemProvided(
    '随系统内核',
    '跟随内核已有的图形驱动，不声明额外接口要求；本启动器不替换、不加载',
  ),
  unsupported(
    '不支持的内核接口',
    '该驱动需要的内核接口在本启动器的支持范围内没有对应实现',
  );

  const DriverKernelInterface(this.label, this.description);

  final String label;
  final String description;

  /// Only the three interfaces the launcher actually knows how to talk about.
  /// [unknown] / [systemProvided] / [unsupported] never satisfy a binding.
  bool get isKnown =>
      this == DriverKernelInterface.kbase ||
      this == DriverKernelInterface.kgsl ||
      this == DriverKernelInterface.panfrost;
}

/// License verdict of a driver entry, as reviewed by a human, not by the app.
///
/// [unreviewed] is a real state: a driver whose license was never checked must
/// never be bindable.
enum DriverLicenseKind {
  gpl2('GPL-2.0'),
  mit('MIT'),
  apache2('Apache-2.0'),
  proprietary('厂商专有许可'),
  unreviewed('未核查');

  const DriverLicenseKind(this.label);

  final String label;

  /// Copyleft licenses need a separate look before any redistribution.
  bool get isCopyleft => this == DriverLicenseKind.gpl2;

  /// True when the launcher is not allowed to ship the binary itself.
  bool get isNonRedistributable =>
      this == DriverLicenseKind.proprietary ||
      this == DriverLicenseKind.unreviewed;
}

/// Where a driver binary came from.
enum DriverOrigin {
  system('系统自带'),
  vendor('厂商预装'),
  userSupplied('用户提供'),
  unknown('来源未知');

  const DriverOrigin(this.label);

  final String label;
}

/// Declared user-space compatibility. Nothing is loaded, so nothing is ever
/// promoted past [declaredCompatible] — there is no "verified working" value.
enum DriverCompatibility {
  unknown('未知'),
  unverified('本机未验证'),
  declaredCompatible('声明兼容（未验证）'),
  incompatible('不兼容');

  const DriverCompatibility(this.label);

  final String label;

  bool get isBlocking => this == DriverCompatibility.incompatible;

  /// True when the entry only claims compatibility without evidence.
  bool get isUnverified =>
      this == DriverCompatibility.unknown ||
      this == DriverCompatibility.unverified;
}

/// How far a driver can go on this device.
///
/// `active` / `applied` / `ready` do not exist on purpose: no driver is loaded,
/// no kernel module is inserted and no system driver is replaced, so nothing
/// may ever claim to be in effect.
enum DriverBindVerdict {
  unknown('未知'),
  unverified('本机未验证'),
  unsupported('未支持'),
  unavailable('不可用');

  const DriverBindVerdict(this.label);

  final String label;
}

/// One entry of the built-in driver catalog.
///
/// The catalog is **declarative**: names, licenses, kernel interface, ABI and
/// path candidates are written down here so the rules can be checked without
/// touching the device. Whether a file really exists is answered by
/// `DriverScanReport`, and even then only "the file exists", never "the driver
/// works".
@immutable
class DriverCatalogEntry {
  const DriverCatalogEntry({
    required this.id,
    required this.name,
    this.origin = DriverOrigin.unknown,
    this.kernelInterface = DriverKernelInterface.unknown,
    this.licenseKind = DriverLicenseKind.unreviewed,
    this.licenseName = '',
    this.licenseReviewed = false,
    this.licenseNote = '',
    this.userSpaceAbi = '',
    this.userSpaceCompatibility = DriverCompatibility.unknown,
    this.kernelPathCandidates = const <String>[],
    this.kernelModuleCandidates = const <String>[],
    this.userSpacePathCandidates = const <String>[],
    this.notes = const <String>[],
  });

  /// Stable id used by bindings (`system` is reserved for "follow the system").
  final String id;
  final String name;
  final DriverOrigin origin;
  final DriverKernelInterface kernelInterface;
  final DriverLicenseKind licenseKind;

  /// License text as written in the driver's own files (may be empty).
  final String licenseName;

  /// True only when a human already reviewed the license.
  final bool licenseReviewed;

  /// Free-form license remark shown in the UI.
  final String licenseNote;

  /// User-space ABI requirement, e.g. 「Android Bionic（aarch64）」.
  final String userSpaceAbi;

  final DriverCompatibility userSpaceCompatibility;

  /// Read-only path candidates of the kernel half (`/dev/mali0` style).
  final List<String> kernelPathCandidates;

  /// Module names checked under `/sys/module/<name>` (read-only).
  final List<String> kernelModuleCandidates;

  /// Read-only path candidates of the user-space half.
  final List<String> userSpacePathCandidates;

  final List<String> notes;

  /// True when the license was never reviewed — binding it is blocking.
  bool get licenseBlocked =>
      !licenseReviewed || licenseKind == DriverLicenseKind.unreviewed;

  bool get isSystemDriver => origin == DriverOrigin.system;

  String get licenseLabel =>
      licenseName.isEmpty ? licenseKind.label : '${licenseKind.label}（$licenseName）';

  String get kernelSummary {
    final String modules = kernelModuleCandidates.isEmpty
        ? '未声明内核模块名'
        : kernelModuleCandidates.join(' / ');
    final String paths = kernelPathCandidates.isEmpty
        ? '未声明内核设备路径'
        : kernelPathCandidates.join(' / ');
    return '${kernelInterface.label} · $modules · $paths';
  }

  String get userSpaceSummary {
    final String abi = userSpaceAbi.isEmpty ? '未声明 ABI' : userSpaceAbi;
    final String paths = userSpacePathCandidates.isEmpty
        ? '未声明用户空间路径'
        : userSpacePathCandidates.join(' / ');
    return '$abi · ${userSpaceCompatibility.label} · $paths';
  }

  /// One-line summary; never claims the driver is active.
  String get summary =>
      '$name · ${origin.label} · 许可证：$licenseLabel'
      '${licenseReviewed ? '' : '（未核查）'} · 内核：${kernelInterface.label}';
}

/// What the scan found on disk for one catalog entry. Read-only.
@immutable
class DriverScanEntry {
  const DriverScanEntry({
    this.driverId = '',
    this.kernelPathsFound = const <String>[],
    this.kernelModulesFound = const <String>[],
    this.userSpacePathsFound = const <String>[],
    this.kernelPathsChecked = const <String>[],
    this.userSpacePathsChecked = const <String>[],
  });

  /// Matches [DriverCatalogEntry.id].
  final String driverId;
  final List<String> kernelPathsFound;

  /// Module names that exist under `/sys/module` (still only a directory check).
  final List<String> kernelModulesFound;
  final List<String> userSpacePathsFound;
  final List<String> kernelPathsChecked;
  final List<String> userSpacePathsChecked;

  bool get hasKernel =>
      kernelPathsFound.isNotEmpty || kernelModulesFound.isNotEmpty;

  bool get hasUserSpace => userSpacePathsFound.isNotEmpty;

  bool get foundAny => hasKernel || hasUserSpace;

  String get summary {
    final String kernel = hasKernel
        ? <String>[...kernelPathsFound, ...kernelModulesFound].join(' / ')
        : '未找到';
    final String userSpace =
        hasUserSpace ? userSpacePathsFound.join(' / ') : '未找到';
    return '内核：$kernel · 用户空间：$userSpace';
  }
}

/// Result of one read-only driver scan.
///
/// [deviceVerified] is always false: the scan only calls `existsSync` /
/// `listSync`. It never opens a device node, never calls an ioctl, never
/// `dlopen`s a driver and never runs `insmod`.
@immutable
class DriverScanReport {
  const DriverScanReport({
    this.entries = const <DriverScanEntry>[],
    this.probeName = '',
    this.notes = const <String>[],
    this.deviceVerified = false,
  });

  final List<DriverScanEntry> entries;
  final String probeName;
  final List<String> notes;
  final bool deviceVerified;

  bool get hasScanned => entries.isNotEmpty;

  List<DriverScanEntry> get foundEntries => <DriverScanEntry>[
        for (final DriverScanEntry entry in entries)
          if (entry.foundAny) entry,
      ];

  DriverScanEntry? entryFor(String driverId) {
    final String id = driverId.trim();
    if (id.isEmpty) {
      return null;
    }
    for (final DriverScanEntry entry in entries) {
      if (entry.driverId == id) {
        return entry;
      }
    }
    return null;
  }

  bool get hasAnyDriver => foundEntries.isNotEmpty;

  String get statusLabel {
    if (!hasScanned) {
      return '尚未扫描';
    }
    if (!hasAnyDriver) {
      return '未找到任何驱动文件（本机未验证）';
    }
    return '找到 ${foundEntries.length} 项驱动文件（本机未验证）';
  }
}

/// Per-instance (or global default) driver binding.
///
/// An empty [driverId] means 「跟随系统驱动」: the launcher replaces nothing.
/// [licenseAcknowledged] is a local acknowledgement the user must tick before a
/// driver can pass the rules — the launcher itself still loads nothing.
@immutable
class DriverBinding {
  const DriverBinding({
    this.driverId = '',
    this.licenseAcknowledged = false,
  });

  final String driverId;

  /// Reserved id of "follow the system driver".
  static const String systemId = 'system';

  final bool licenseAcknowledged;

  bool get isSystem => driverId.isEmpty || driverId == systemId;

  String get summary =>
      isSystem ? '跟随系统驱动（不替换）' : '绑定 $driverId（未加载，未生效）';

  DriverBinding copyWith({String? driverId, bool? licenseAcknowledged}) =>
      DriverBinding(
        driverId: driverId ?? this.driverId,
        licenseAcknowledged: licenseAcknowledged ?? this.licenseAcknowledged,
      );

  @override
  bool operator ==(Object other) =>
      other is DriverBinding &&
      other.driverId == driverId &&
      other.licenseAcknowledged == licenseAcknowledged;

  @override
  int get hashCode => Object.hash(driverId, licenseAcknowledged);

  @override
  String toString() =>
      'DriverBinding(driverId: $driverId, licenseAcknowledged: '
      '$licenseAcknowledged)';
}

/// One rule finding. [blocking] findings must be solved before a binding is
/// considered self-consistent.
@immutable
class DriverIssue {
  const DriverIssue({
    required this.code,
    required this.message,
    this.blocking = false,
  });

  final String code;
  final String message;
  final bool blocking;

  @override
  bool operator ==(Object other) =>
      other is DriverIssue &&
      other.code == code &&
      other.message == message &&
      other.blocking == blocking;

  @override
  int get hashCode => Object.hash(code, message, blocking);

  @override
  String toString() =>
      'DriverIssue($code, blocking: $blocking, message: $message)';
}

/// Rule engine output for one binding.
@immutable
class DriverValidationResult {
  const DriverValidationResult(this.issues);

  final List<DriverIssue> issues;

  bool get hasIssues => issues.isNotEmpty;

  bool get hasBlocking => blockingCount > 0;

  int get blockingCount =>
      issues.where((DriverIssue issue) => issue.blocking).length;

  int get hintCount => issues.where((DriverIssue issue) => !issue.blocking).length;

  /// Never says a driver is in effect — the wording stays "未验证".
  String get summary {
    if (issues.isEmpty) {
      return '配置自洽，无规则问题（本机未验证）';
    }
    if (hasBlocking) {
      return '存在 $blockingCount 项阻断问题';
    }
    return '有 $hintCount 项提示，无阻断问题';
  }
}