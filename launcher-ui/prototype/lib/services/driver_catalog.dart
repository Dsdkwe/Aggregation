import '../models/driver_management.dart';

/// Built-in, purely declarative GPU driver catalog (ROUND3 stage 4, module 4).
///
/// Nothing here is detected: the entries write down what each driver family
/// *would* need (kernel interface, module name, candidate paths, ABI) so the
/// rules can be evaluated without touching the device. License review is a
/// human step — every entry ships with `licenseReviewed == false`, which makes
/// the rule engine block a binding until someone actually checked the license
/// text. The launcher never ships, loads or replaces a driver.
class DriverCatalog {
  const DriverCatalog._();

  /// Reserved id of the 「跟随系统驱动」 entry of [DriverBinding].
  static const String systemId = DriverBinding.systemId;

  static const List<DriverCatalogEntry> defaults = <DriverCatalogEntry>[
    DriverCatalogEntry(
      id: 'mali-kbase',
      name: 'ARM Mali（kbase 内核接口）',
      origin: DriverOrigin.vendor,
      kernelInterface: DriverKernelInterface.kbase,
      licenseKind: DriverLicenseKind.unreviewed,
      licenseNote: '内核侧通常是 GPL-2.0，用户空间 blob 为厂商专有；尚未逐项核查',
      userSpaceAbi: 'Android Bionic（aarch64）',
      userSpaceCompatibility: DriverCompatibility.unverified,
      kernelPathCandidates: <String>['/dev/mali0'],
      kernelModuleCandidates: <String>['mali_kbase', 'mali'],
      userSpacePathCandidates: <String>[
        '/vendor/lib64/egl/libGLES_mali.so',
        '/vendor/lib64/libGLES_mali.so',
        '/system/lib64/egl/libGLES_mali.so',
      ],
      notes: <String>[
        '内核侧由厂商内核提供，本启动器不加载任何内核模块。',
        '用户空间 blob 与 Bionic ABI 绑定，需与内核侧版本匹配（本机未验证）。',
      ],
    ),
    DriverCatalogEntry(
      id: 'adreno-kgsl',
      name: '高通 Adreno（KGSL 内核接口）',
      origin: DriverOrigin.vendor,
      kernelInterface: DriverKernelInterface.kgsl,
      licenseKind: DriverLicenseKind.unreviewed,
      licenseNote: '随厂商内核/固件发布，通常为专有许可；尚未核查',
      userSpaceAbi: 'Android Bionic（aarch64）',
      userSpaceCompatibility: DriverCompatibility.unverified,
      kernelPathCandidates: <String>['/dev/kgsl-3d0', '/dev/kgsl-2d0'],
      kernelModuleCandidates: <String>['kgsl'],
      userSpacePathCandidates: <String>[
        '/vendor/lib64/egl/libGLESv2_adreno.so',
        '/vendor/lib64/egl/libEGL_adreno.so',
        '/vendor/lib64/libvulkan_adreno.so',
      ],
      notes: <String>[
        'KGSL ioctl 与用户空间 blob 版本强绑定，本启动器不探测 ioctl 能力。',
      ],
    ),
    DriverCatalogEntry(
      id: 'mesa-panfrost',
      name: 'Mesa Panfrost / Panthor',
      origin: DriverOrigin.userSupplied,
      kernelInterface: DriverKernelInterface.panfrost,
      licenseKind: DriverLicenseKind.mit,
      licenseName: 'MIT',
      licenseReviewed: true,
      licenseNote: 'Mesa 用户空间为 MIT；内核侧 panfrost 为 GPL-2.0/MIT 双许可',
      userSpaceAbi: 'Android Bionic（aarch64）',
      userSpaceCompatibility: DriverCompatibility.unverified,
      kernelPathCandidates: <String>['/dev/dri/renderD128', '/dev/dri/card0'],
      kernelModuleCandidates: <String>['panfrost', 'panthor'],
      userSpacePathCandidates: <String>[
        '/vendor/lib64/libGLESv2.so',
        '/vendor/lib64/libEGL.so',
      ],
      notes: <String>[
        'Android 厂商内核通常不含 panfrost/panthor，需内核自带该驱动（本机未验证）。',
        '项目自身不分发任何 Mesa 二进制。',
      ],
    ),
  ];

  /// Looks up the entry with [driverId]; the reserved system id never matches.
  static DriverCatalogEntry? entryFor(
    List<DriverCatalogEntry> catalog,
    String driverId,
  ) {
    final String id = driverId.trim();
    if (id.isEmpty || id == systemId) {
      return null;
    }
    for (final DriverCatalogEntry entry in catalog) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }
}