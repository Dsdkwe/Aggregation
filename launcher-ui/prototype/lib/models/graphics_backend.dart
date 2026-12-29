import 'package:flutter/foundation.dart';

/// The three graphics planes of ROUND3 stage 4, module 3.
///
/// They are kept **separate** on purpose — they are not three names for the
/// same thing:
/// * [openglNative] — the JVM talks desktop OpenGL to the device GL driver.
/// * [vulkanNative] — the JVM / mods talk Vulkan to the system Vulkan driver.
/// * [glToVulkan] — desktop OpenGL calls are translated into Vulkan
///   (Zink-style). "Vulkan is present" does **not** make this path work, and
///   this path must never be reported as native Vulkan.
///
/// [unset] exists so the UI can start from "未选择" instead of pretending a
/// default this launcher cannot verify.
enum GraphicsPlane {
  unset('未选择', '尚未选择图形平面'),
  openglNative(
    'OpenGL 原生直通',
    'JVM 直接把桌面 OpenGL 交给设备图形驱动（Android 上通常还需要兼容层，本机未验证）',
  ),
  vulkanNative(
    'Vulkan 原生直通',
    'JVM / 模组直接调用系统 Vulkan 驱动（需要真实的 Vulkan 设备，本机未验证）',
  ),
  glToVulkan(
    'OpenGL → Vulkan 转译',
    '把桌面 OpenGL 调用翻译成 Vulkan（Zink 一类）；不等于原生 Vulkan，需要单独的转译层',
  );

  const GraphicsPlane(this.label, this.description);

  final String label;
  final String description;

  /// True for every plane that needs a real Vulkan device.
  bool get needsVulkan =>
      this == GraphicsPlane.vulkanNative || this == GraphicsPlane.glToVulkan;

  /// True only for the translation plane.
  bool get needsTranslationLayer => this == GraphicsPlane.glToVulkan;

  /// `true` only for [vulkanNative]; the translation plane must never be
  /// confused with native Vulkan anywhere in the UI or in the rules.
  bool get isNativeVulkan => this == GraphicsPlane.vulkanNative;

  /// False for [unset] — lets rows that were never chosen stay hidden.
  bool get isChosen => this != GraphicsPlane.unset;
}

/// Verdict for one plane on this device.
///
/// [ready] does not exist on purpose: no graphics backend is wired yet, so no
/// plane may ever claim to be usable.
enum GraphicAvailability {
  unknown('未知'),
  unverified('本机未验证'),
  unsupported('未支持'),
  unavailable('不可用');

  const GraphicAvailability(this.label);

  final String label;
}

/// Status of the Vulkan artifacts found on disk (parsed, never loaded).
enum VulkanLoaderStatus {
  unknown('尚未探测'),
  loaderMissing('未找到 libvulkan.so'),
  loaderOnly('只有 loader，没有驱动库'),
  driverPresent('找到 loader 与驱动库');

  const VulkanLoaderStatus(this.label);

  final String label;
}

/// One Vulkan ICD json (`/vendor/etc/vulkan/icd.d/*.json`) as read from disk.
@immutable
class VulkanIcdEntry {
  const VulkanIcdEntry({
    this.jsonPath = '',
    this.libraryPath = '',
    this.apiVersion = '',
    this.libraryExists = false,
    this.readable = false,
  });

  /// Absolute path of the json file that was read.
  final String jsonPath;

  /// `ICD.library_path` as declared in the json (may be empty).
  final String libraryPath;

  /// Raw `api_version` string (`1.1.6` style). Empty when the json has none.
  final String apiVersion;

  /// True only when [libraryPath] is absolute and the file exists on disk.
  final bool libraryExists;

  /// False when the json could not be read or parsed.
  final bool readable;

  String get shortName =>
      jsonPath.isEmpty ? '（未知 ICD）' : jsonPath.split('/').last;

  String get summary {
    final String lib = libraryPath.isEmpty ? '未声明 library_path' : libraryPath;
    final String api = apiVersion.isEmpty ? '未声明 api_version' : apiVersion;
    return '$lib · api_version=$api · 驱动库${libraryExists ? '存在' : '不存在'}';
  }
}

/// Everything [VulkanCapabilityProbe] could read off the file system.
///
/// This is a **file listing**, not a device capability: [deviceVerified] is
/// always false because nothing here calls `dlopen` / `vkCreateInstance` /
/// `vkEnumeratePhysicalDevices`.
@immutable
class VulkanCapabilityReport {
  const VulkanCapabilityReport({
    this.loaderPaths = const <String>[],
    this.icdDirectories = const <String>[],
    this.icds = const <VulkanIcdEntry>[],
    this.status = VulkanLoaderStatus.unknown,
    this.apiVersion = '',
    this.apiVersionNumber = 0,
    this.notes = const <String>[],
    this.deviceVerified = false,
    this.probeName = '',
  });

  /// `/…/libvulkan.so` files that really exist.
  final List<String> loaderPaths;

  /// ICD directories that really exist and could be listed.
  final List<String> icdDirectories;

  final List<VulkanIcdEntry> icds;
  final VulkanLoaderStatus status;

  /// Highest `api_version` string declared by any ICD ('' when none).
  final String apiVersion;

  /// [apiVersion] encoded as `major * 1000000 + minor * 1000 + patch`.
  final int apiVersionNumber;

  final List<String> notes;

  /// Always false today — no Vulkan instance is ever created.
  final bool deviceVerified;

  /// Name of the probe that produced this report.
  final String probeName;

  /// Encoded `1.1.0` — the floor the rules assume for a Vulkan plane. This is
  /// a rule constant, never a measurement.
  static const int vulkan11Number = 1001000;

  bool get hasLoader => loaderPaths.isNotEmpty;

  /// Driver libraries referenced by an ICD json that really exist on disk.
  List<String> get driverLibraries => <String>[
        for (final VulkanIcdEntry entry in icds)
          if (entry.libraryExists && entry.libraryPath.isNotEmpty)
            entry.libraryPath,
      ];

  bool get hasDriverLibrary => driverLibraries.isNotEmpty;

  String get statusLabel =>
      deviceVerified ? '${status.label}（已真机验证）' : '${status.label}（本机未验证）';

  /// Encodes a `major.minor.patch` string; unparsable input → 0.
  static int encodeApiVersion(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) {
      return 0;
    }
    final List<String> parts = text.split('.');
    final int major = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0;
    final int minor =
        parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final int patch =
        parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
    if (major <= 0 || minor < 0 || patch < 0) {
      return 0;
    }
    return major * 1000000 + minor * 1000 + patch;
  }
}

/// A GL → Vulkan translation layer the launcher knows about.
///
/// The catalog is empty today: nothing is bundled, nothing is detected, so the
/// translation plane resolves to [GraphicAvailability.unsupported] instead of
/// being quietly presented as if it worked.
@immutable
class TranslationLayerEntry {
  const TranslationLayerEntry({
    required this.id,
    required this.label,
    this.source = '',
    this.available = false,
  });

  final String id;
  final String label;

  /// Where the entry came from (empty when unknown).
  final String source;

  /// True only when something really verified that the layer can be loaded.
  final bool available;
}

/// The graphics selection for the global default or one instance.
@immutable
class GraphicsConfiguration {
  const GraphicsConfiguration({
    this.plane = GraphicsPlane.unset,
    this.translationLayerId = '',
  });

  final GraphicsPlane plane;

  /// Only meaningful when [plane] is [GraphicsPlane.glToVulkan].
  final String translationLayerId;

  GraphicsConfiguration copyWith({
    GraphicsPlane? plane,
    String? translationLayerId,
  }) {
    return GraphicsConfiguration(
      plane: plane ?? this.plane,
      translationLayerId: translationLayerId ?? this.translationLayerId,
    );
  }

  /// One-line description; never claims anything is working.
  String get summary {
    if (!plane.isChosen) {
      return '未选择图形平面';
    }
    if (!plane.needsTranslationLayer) {
      return plane.label;
    }
    final String layer =
        translationLayerId.isEmpty ? '未选择转译层' : translationLayerId;
    return '${plane.label}（转译层：$layer）';
  }

  @override
  bool operator ==(Object other) =>
      other is GraphicsConfiguration &&
      other.plane == plane &&
      other.translationLayerId == translationLayerId;

  @override
  int get hashCode => Object.hash(plane, translationLayerId);

  @override
  String toString() =>
      'GraphicsConfiguration(plane: ${plane.name}, translationLayer: '
      '${translationLayerId.isEmpty ? '-' : translationLayerId})';
}

/// One finding of [GraphicsRuleEngine]; [code] is stable for the tests.
@immutable
class GraphicsIssue {
  const GraphicsIssue(this.code, this.message, {this.blocking = false});

  final String code;
  final String message;

  /// True only when the selection cannot work as configured.
  final bool blocking;
}

/// Outcome of the graphics rules.
@immutable
class GraphicsValidationResult {
  const GraphicsValidationResult(this.issues);

  final List<GraphicsIssue> issues;

  bool get hasIssues => issues.isNotEmpty;

  bool get hasBlocking => issues.any((GraphicsIssue i) => i.blocking);

  int get blockingCount =>
      issues.where((GraphicsIssue i) => i.blocking).length;

  int get hintCount => issues.where((GraphicsIssue i) => !i.blocking).length;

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
