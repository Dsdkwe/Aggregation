import 'dart:io';

import '../models/driver_management.dart';

/// Read-only driver scan probe (ROUND3 stage 4, module 4).
///
/// Same discipline as module 3's [FileSystemVulkanCapabilityProbe]: "the file
/// exists" is **not** "the driver works". [FileSystemDriverProbe] only calls
/// `typeSync` / `existsSync` / `listSync`. It never opens a device node, never
/// issues an ioctl, never `dlopen`s a driver library and never runs `insmod`,
/// so `deviceVerified` stays false and no driver is ever reported as in effect.
/// A future probe that really talks to the kernel extends this class and may
/// flip that flag for what it actually verified.
abstract class DriverProbe {
  const DriverProbe();

  /// Human readable name, shown in the UI so the user knows what was read.
  String get probeName;

  /// True only when this probe really talks to the kernel driver. Everything
  /// shipped today returns false.
  bool get canProbeDevice;

  /// Reads the current state. Must not throw; the store also guards it.
  DriverScanReport scan(List<DriverCatalogEntry> catalog);
}

/// Checks the declared candidate paths of every catalog entry on disk.
class FileSystemDriverProbe extends DriverProbe {
  const FileSystemDriverProbe({
    this.moduleRoot = defaultModuleRoot,
    this.maxNotes = 24,
  });

  /// Standard Android location of loaded kernel modules (read-only listing).
  static const String defaultModuleRoot = '/sys/module';

  /// Directory that holds the kernel module directories. Injectable so tests
  /// can point at a temporary directory.
  final String moduleRoot;

  /// Upper bound of diagnostic notes kept in the report.
  final int maxNotes;

  @override
  String get probeName =>
      '文件系统驱动文件探测（只读 existsSync / listSync，不打开设备节点、不 ioctl、不 dlopen、不 insmod）';

  @override
  bool get canProbeDevice => false;

  @override
  DriverScanReport scan(List<DriverCatalogEntry> catalog) {
    final List<String> notes = <String>[];
    final List<DriverScanEntry> entries = <DriverScanEntry>[];

    for (final DriverCatalogEntry entry in catalog) {
      final List<String> kernelPathsChecked = <String>[];
      final List<String> kernelPathsFound = <String>[];
      for (final String path in entry.kernelPathCandidates) {
        final String trimmed = path.trim();
        if (trimmed.isEmpty) {
          continue;
        }
        kernelPathsChecked.add(trimmed);
        if (_exists(trimmed)) {
          kernelPathsFound.add(trimmed);
        }
      }

      final List<String> kernelModulesFound = <String>[];
      for (final String module in entry.kernelModuleCandidates) {
        final String trimmed = module.trim();
        if (trimmed.isEmpty) {
          continue;
        }
        final String full = _modulePath(trimmed);
        if (_exists(full)) {
          kernelModulesFound.add(trimmed);
        } else if (notes.length < maxNotes) {
          notes.add('未找到内核模块目录：$full');
        }
      }

      final List<String> userSpacePathsChecked = <String>[];
      final List<String> userSpacePathsFound = <String>[];
      for (final String path in entry.userSpacePathCandidates) {
        final String trimmed = path.trim();
        if (trimmed.isEmpty) {
          continue;
        }
        userSpacePathsChecked.add(trimmed);
        if (_exists(trimmed)) {
          userSpacePathsFound.add(trimmed);
        }
      }

      entries.add(DriverScanEntry(
        driverId: entry.id,
        kernelPathsFound: List<String>.unmodifiable(kernelPathsFound),
        kernelModulesFound: List<String>.unmodifiable(kernelModulesFound),
        userSpacePathsFound: List<String>.unmodifiable(userSpacePathsFound),
        kernelPathsChecked: List<String>.unmodifiable(kernelPathsChecked),
        userSpacePathsChecked: List<String>.unmodifiable(userSpacePathsChecked),
      ));
    }

    if (notes.length < maxNotes) {
      notes.add('扫描只回答「文件在不在」，不回答「驱动能不能用」：本机未验证。');
    }

    return DriverScanReport(
      entries: List<DriverScanEntry>.unmodifiable(entries),
      probeName: probeName,
      notes: List<String>.unmodifiable(notes),
      // Never flipped: this probe cannot load or exercise a driver.
      deviceVerified: false,
    );
  }

  String _modulePath(String module) {
    final String root = moduleRoot.endsWith('/')
        ? moduleRoot.substring(0, moduleRoot.length - 1)
        : moduleRoot;
    final String clean = module.startsWith('/') ? module.substring(1) : module;
    return root.isEmpty ? '/$clean' : '$root/$clean';
  }

  /// Read-only existence check that also covers device nodes. Errors (for
  /// example a path that is not readable by this process) count as missing.
  bool _exists(String path) {
    try {
      return FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.notFound;
    } catch (_) {
      return false;
    }
  }
}
