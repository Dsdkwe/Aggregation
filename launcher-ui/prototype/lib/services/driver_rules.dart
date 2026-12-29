import '../models/driver_management.dart';
import 'driver_catalog.dart';

/// Pure rule engine for the driver binding model (ROUND3 stage 4, module 4).
///
/// Rules only look at what is written down: the binding, the built-in catalog
/// and the read-only scan report. Nothing here loads a driver, replaces a
/// system driver or promotes a declaration into evidence: the last issue of
/// every non-system binding is always `driver.notApplied`, and the verdict can
/// never be anything beyond `unknown` / `unverified` / `unsupported` /
/// `unavailable`.
class DriverRuleEngine {
  const DriverRuleEngine();

  /// Issue codes emitted by [check], in the order they appear.
  static const String codeBindingSystem = 'binding.system';
  static const String codeDriverUnknown = 'driver.unknown';
  static const String codeLicenseUnreviewed = 'driver.license.unreviewed';
  static const String codeLicenseNotAcknowledged =
      'driver.license.notAcknowledged';
  static const String codeLicenseProprietary = 'driver.license.proprietary';
  static const String codeLicenseCopyleft = 'driver.license.copyleft';
  static const String codeScanMissing = 'scan.missing';
  static const String codeKernelUnknown = 'driver.kernel.unknown';
  static const String codeKernelUnsupported = 'driver.kernel.unsupported';
  static const String codeKernelSystemProvided = 'driver.kernel.systemProvided';
  static const String codeKernelNotFound = 'driver.kernel.notFound';
  static const String codeUserSpaceIncompatible = 'driver.userSpace.incompatible';
  static const String codeUserSpaceUnverified = 'driver.userSpace.unverified';
  static const String codeUserSpaceDeclared = 'driver.userSpace.declared';
  static const String codeUserSpaceNotFound = 'driver.userSpace.notFound';
  static const String codeNotApplied = 'driver.notApplied';

  static List<DriverIssue> check({
    required DriverBinding binding,
    required DriverScanReport report,
    List<DriverCatalogEntry> catalog = DriverCatalog.defaults,
  }) {
    final List<DriverIssue> issues = <DriverIssue>[];

    if (binding.isSystem) {
      issues.add(const DriverIssue(
        code: codeBindingSystem,
        message: '当前跟随系统驱动：本启动器不替换系统驱动、不加载任何驱动模块',
      ));
      return issues;
    }

    final DriverCatalogEntry? entry =
        DriverCatalog.entryFor(catalog, binding.driverId);
    if (entry == null) {
      issues.add(DriverIssue(
        code: codeDriverUnknown,
        message: '驱动清单中没有 id 为「${binding.driverId}」的条目',
        blocking: true,
      ));
      return issues;
    }

    // ── 许可证核查 ────────────────────────────────────────────────────────
    if (entry.licenseBlocked) {
      issues.add(DriverIssue(
        code: codeLicenseUnreviewed,
        message: '「${entry.name}」的许可证尚未核查（${entry.licenseLabel}）：未核查的驱动不得绑定',
        blocking: true,
      ));
    } else if (entry.licenseKind == DriverLicenseKind.proprietary) {
      issues.add(DriverIssue(
        code: codeLicenseProprietary,
        message: '「${entry.name}」为厂商专有许可：本启动器不分发该二进制，来源需用户自行确认',
      ));
    } else if (entry.licenseKind.isCopyleft) {
      issues.add(DriverIssue(
        code: codeLicenseCopyleft,
        message: '「${entry.name}」为 ${entry.licenseKind.label}：仅作声明，本启动器不分发也不链接该二进制',
      ));
    }
    if (!binding.licenseAcknowledged) {
      issues.add(DriverIssue(
        code: codeLicenseNotAcknowledged,
        message: '需要先确认已阅读「${entry.name}」的许可证说明',
        blocking: true,
      ));
    }

    // ── 内核侧接口 ────────────────────────────────────────────────────────
    switch (entry.kernelInterface) {
      case DriverKernelInterface.unknown:
        issues.add(DriverIssue(
          code: codeKernelUnknown,
          message: '「${entry.name}」未声明内核接口：无法判断内核侧是否兼容',
          blocking: true,
        ));
        break;
      case DriverKernelInterface.unsupported:
        issues.add(DriverIssue(
          code: codeKernelUnsupported,
          message: '「${entry.name}」需要的内核接口在本启动器的支持范围内没有对应实现',
          blocking: true,
        ));
        break;
      case DriverKernelInterface.systemProvided:
        issues.add(DriverIssue(
          code: codeKernelSystemProvided,
          message: '「${entry.name}」随系统内核提供：本启动器不替换、不加载',
        ));
        break;
      case DriverKernelInterface.kbase:
      case DriverKernelInterface.kgsl:
      case DriverKernelInterface.panfrost:
        break;
    }

    // ── 扫描结果 ──────────────────────────────────────────────────────────
    if (!report.hasScanned) {
      issues.add(const DriverIssue(
        code: codeScanMissing,
        message: '尚未执行驱动扫描：是否找到内核侧 / 用户空间文件均未知',
      ));
    } else {
      final DriverScanEntry? scanEntry = report.entryFor(entry.id);
      if (entry.kernelInterface.isKnown &&
          (scanEntry == null || !scanEntry.hasKernel)) {
        issues.add(DriverIssue(
          code: codeKernelNotFound,
          message: '只读扫描未找到内核侧文件或模块（${entry.kernelSummary}）',
          blocking: true,
        ));
      }
      if (scanEntry == null || !scanEntry.hasUserSpace) {
        issues.add(DriverIssue(
          code: codeUserSpaceNotFound,
          message: '只读扫描未找到用户空间库文件（${entry.userSpaceSummary}）',
        ));
      }
    }

    // ── 用户空间兼容性 ────────────────────────────────────────────────────
    final DriverCompatibility compatibility = entry.userSpaceCompatibility;
    if (compatibility.isBlocking) {
      issues.add(DriverIssue(
        code: codeUserSpaceIncompatible,
        message: '「${entry.name}」的用户空间兼容性为「${compatibility.label}」',
        blocking: true,
      ));
    } else if (compatibility.isUnverified) {
      issues.add(DriverIssue(
        code: codeUserSpaceUnverified,
        message: '「${entry.name}」的用户空间兼容性为「${compatibility.label}」：本机未验证',
      ));
    } else {
      issues.add(DriverIssue(
        code: codeUserSpaceDeclared,
        message: '「${entry.name}」的用户空间兼容性为「${compatibility.label}」：仅为声明，本机未验证',
      ));
    }

    // ── 结尾声明：绝不宣称已生效 ──────────────────────────────────────────
    issues.add(const DriverIssue(
      code: codeNotApplied,
      message: '本启动器不加载该驱动、不替换系统驱动、不写入系统分区：绑定仅为本地记录，不声明已生效',
    ));

    return issues;
  }

  /// Verdict for one binding. Never returns an "active" / "ready" value —
  /// those values do not exist on [DriverBindVerdict].
  static DriverBindVerdict verdictFor({
    required DriverBinding binding,
    required DriverScanReport report,
    List<DriverCatalogEntry> catalog = DriverCatalog.defaults,
  }) {
    if (binding.isSystem) {
      return DriverBindVerdict.unverified;
    }
    final DriverCatalogEntry? entry =
        DriverCatalog.entryFor(catalog, binding.driverId);
    if (entry == null) {
      return DriverBindVerdict.unavailable;
    }
    if (entry.kernelInterface == DriverKernelInterface.unsupported) {
      return DriverBindVerdict.unsupported;
    }
    final List<DriverIssue> issues = check(
      binding: binding,
      report: report,
      catalog: catalog,
    );
    if (issues.any((DriverIssue issue) => issue.blocking)) {
      return DriverBindVerdict.unavailable;
    }
    // Even a clean binding is only "not verified on this device".
    return DriverBindVerdict.unverified;
  }
}