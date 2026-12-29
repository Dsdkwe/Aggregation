import 'dart:io';

import '../models/graphics_backend.dart';

/// Capability probe for Vulkan (ROUND3 stage 4, module 3).
///
/// Same discipline as module 2's GC probe: "the file exists" is not "Vulkan
/// works". [FileSystemVulkanCapabilityProbe] only reads paths — the loader
/// `libvulkan.so`, `/vendor/etc/vulkan/icd.d/*.json` and the driver library
/// each json points at. It never `dlopen`s the loader and never calls
/// `vkCreateInstance` / `vkEnumeratePhysicalDevices`, so `deviceVerified` is
/// always false. A future probe that creates a real instance extends this
/// class and can flip that flag for the device it actually verified.
abstract class VulkanCapabilityProbe {
  const VulkanCapabilityProbe();

  /// Human readable name, shown in the UI so the user knows what was read.
  String get probeName;

  /// True only when this probe can really talk to libvulkan. Everything
  /// shipped today returns false.
  bool get canProbeDevice;

  /// Reads the current state. Must not throw; the store also guards it.
  VulkanCapabilityReport probe();
}

/// Reads loader / ICD files off the file system. Read-only, never loads.
class FileSystemVulkanCapabilityProbe extends VulkanCapabilityProbe {
  const FileSystemVulkanCapabilityProbe({
    this.loaderCandidates = defaultLoaderCandidates,
    this.icdDirectories = defaultIcdDirectories,
  });

  /// Standard Android locations of the Vulkan loader.
  static const List<String> defaultLoaderCandidates = <String>[
    '/system/lib64/libvulkan.so',
    '/system/lib/libvulkan.so',
    '/vendor/lib64/libvulkan.so',
    '/vendor/lib/libvulkan.so',
    '/product/lib64/libvulkan.so',
    '/product/lib/libvulkan.so',
  ];

  /// Standard Android locations of Vulkan ICD manifests.
  static const List<String> defaultIcdDirectories = <String>[
    '/vendor/etc/vulkan/icd.d',
    '/system/etc/vulkan/icd.d',
    '/product/etc/vulkan/icd.d',
    '/odm/etc/vulkan/icd.d',
  ];

  final List<String> loaderCandidates;
  final List<String> icdDirectories;

  @override
  String get probeName => '文件系统 Vulkan 文件探测（只读 loader / ICD，不加载 libvulkan）';

  @override
  bool get canProbeDevice => false;

  @override
  VulkanCapabilityReport probe() {
    final List<String> notes = <String>[];
    final List<String> foundLoaders = <String>[];

    for (final String path in loaderCandidates) {
      if (_fileExists(path)) {
        foundLoaders.add(path);
      } else {
        notes.add('未找到 loader：$path');
      }
    }

    final List<String> existingDirectories = <String>[];
    final List<VulkanIcdEntry> entries = <VulkanIcdEntry>[];

    for (final String directoryPath in icdDirectories) {
      final Directory directory = Directory(directoryPath);
      bool exists = false;
      try {
        exists = directory.existsSync();
      } catch (_) {
        exists = false;
      }
      if (!exists) {
        notes.add('ICD 目录不存在或不可读：$directoryPath');
        continue;
      }
      List<FileSystemEntity> children;
      try {
        children = directory.listSync(followLinks: false);
      } catch (_) {
        notes.add('ICD 目录无法列出：$directoryPath');
        continue;
      }
      existingDirectories.add(directoryPath);

      final List<String> jsonPaths = <String>[
        for (final FileSystemEntity entity in children)
          if (entity is File && entity.path.endsWith('.json')) entity.path,
      ]..sort();
      for (final String jsonPath in jsonPaths) {
        entries.add(_readIcd(jsonPath, notes));
      }
    }

    entries.sort(
      (VulkanIcdEntry a, VulkanIcdEntry b) => a.jsonPath.compareTo(b.jsonPath),
    );

    int bestNumber = 0;
    String bestRaw = '';
    for (final VulkanIcdEntry entry in entries) {
      final int number = VulkanCapabilityReport.encodeApiVersion(entry.apiVersion);
      if (number > bestNumber) {
        bestNumber = number;
        bestRaw = entry.apiVersion;
      }
    }

    final bool hasDriverLibrary = entries.any(
      (VulkanIcdEntry entry) => entry.libraryExists && entry.libraryPath.isNotEmpty,
    );
    final VulkanLoaderStatus status;
    if (foundLoaders.isNotEmpty && hasDriverLibrary) {
      status = VulkanLoaderStatus.driverPresent;
    } else if (foundLoaders.isNotEmpty || entries.isNotEmpty) {
      status = VulkanLoaderStatus.loaderOnly;
    } else {
      status = VulkanLoaderStatus.loaderMissing;
    }
    if (status == VulkanLoaderStatus.loaderOnly) {
      notes.add('找到部分 Vulkan 文件，但没有可用的 loader + 驱动库组合');
    }
    if (status == VulkanLoaderStatus.driverPresent) {
      notes.add('驱动库存在不等于设备能创建 Vulkan 实例：未调用 vkCreateInstance');
    }

    return VulkanCapabilityReport(
      loaderPaths: List<String>.unmodifiable(foundLoaders),
      icdDirectories: List<String>.unmodifiable(existingDirectories),
      icds: List<VulkanIcdEntry>.unmodifiable(entries),
      status: status,
      apiVersion: bestRaw,
      apiVersionNumber: bestNumber,
      notes: List<String>.unmodifiable(notes),
      deviceVerified: false,
      probeName: probeName,
    );
  }

  VulkanIcdEntry _readIcd(String path, List<String> notes) {
    String text;
    try {
      text = File(path).readAsStringSync();
    } catch (_) {
      notes.add('ICD 文件不可读：$path');
      return VulkanIcdEntry(jsonPath: path, readable: false);
    }
    final String libraryPath = _jsonString(text, 'library_path') ?? '';
    final String apiVersion = _jsonString(text, 'api_version') ?? '';
    bool libraryExists = false;
    if (libraryPath.isEmpty) {
      notes.add('ICD 缺少 library_path：$path');
    } else if (!libraryPath.startsWith('/')) {
      notes.add('ICD 的 library_path 不是绝对路径，跳过存在性检查：$libraryPath');
    } else {
      libraryExists = _fileExists(libraryPath);
      if (!libraryExists) {
        notes.add('ICD 指向的驱动库不存在：$libraryPath');
      }
    }
    return VulkanIcdEntry(
      jsonPath: path,
      libraryPath: libraryPath,
      apiVersion: apiVersion,
      libraryExists: libraryExists,
      readable: true,
    );
  }

  /// Tolerant `"key": "value"` reader — enough for ICD manifests, and it never
  /// throws on a malformed json (a broken manifest is reported as missing
  /// fields instead of being treated as a valid driver).
  static String? _jsonString(String text, String key) {
    final RegExp pattern = RegExp('"$key"\\s*:\\s*"([^"]*)"');
    final Match? match = pattern.firstMatch(text);
    return match?.group(1);
  }

  static bool _fileExists(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}