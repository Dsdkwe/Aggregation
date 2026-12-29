import '../models/global_settings.dart';
import '../models/graphics_backend.dart';

/// Pure rule engine for the graphics plane selection (ROUND3 stage 4,
/// module 3).
///
/// Rules only look at what is known: the selected plane, the parsed Vulkan
/// artifacts ([VulkanCapabilityReport]), the translation-layer catalog and
/// (optionally) the stage-3 global selections. Nothing here can turn "the
/// driver file exists" into "Minecraft will run": every verdict keeps
/// `deviceVerified == false`, and the translation plane stays distinct from
/// native Vulkan.
class GraphicsRuleEngine {
  const GraphicsRuleEngine();

  static List<GraphicsIssue> check({
    required GraphicsConfiguration configuration,
    required VulkanCapabilityReport report,
    List<TranslationLayerEntry> translationLayers =
        const <TranslationLayerEntry>[],
    GraphicsBackend backend = GraphicsBackend.unset,
    VulkanStrategy strategy = VulkanStrategy.unset,
  }) {
    final List<GraphicsIssue> issues = <GraphicsIssue>[];
    final GraphicsPlane plane = configuration.plane;

    if (!plane.isChosen) {
      issues.add(
        const GraphicsIssue('plane.unset', '尚未选择图形平面', blocking: true),
      );
      return issues;
    }

    if (plane == GraphicsPlane.openglNative) {
      issues.add(
        const GraphicsIssue(
          'plane.opengl.unverified',
          'OpenGL 原生直通未在本机验证：未创建 GL 上下文，也没有读取设备 GL 版本',
        ),
      );
    }

    if (plane.needsVulkan) {
      if (!report.hasDriverLibrary) {
        issues.add(
          GraphicsIssue(
            'vulkan.driverMissing',
            report.status == VulkanLoaderStatus.unknown
                ? '尚未运行 Vulkan 文件探测：无法确认系统 Vulkan 驱动库是否存在'
                : '未找到可用的 Vulkan 驱动库（${report.status.label}）',
            blocking: true,
          ),
        );
      }
      if (report.apiVersionNumber > 0 &&
          report.apiVersionNumber < VulkanCapabilityReport.vulkan11Number) {
        issues.add(
          GraphicsIssue(
            'vulkan.api.tooLow',
            'ICD 声明的 Vulkan API 版本 ${report.apiVersion} 低于 1.1.0，规则上不足以支撑该平面',
            blocking: true,
          ),
        );
      }
      issues.add(
        const GraphicsIssue(
          'vulkan.unverified',
          '驱动库存在不等于设备能创建 Vulkan 实例：本机未验证（未调用 vkCreateInstance）',
        ),
      );
    }

    if (plane.needsTranslationLayer) {
      final TranslationLayerEntry? chosen =
          _findLayer(translationLayers, configuration.translationLayerId);
      if (configuration.translationLayerId.isEmpty) {
        issues.add(
          const GraphicsIssue(
            'plane.translation.layerMissing',
            '未选择转译层：本机没有注册任何可用的 GL → Vulkan 转译层',
            blocking: true,
          ),
        );
      } else if (chosen == null) {
        issues.add(
          GraphicsIssue(
            'plane.translation.layerUnknown',
            '所选转译层「${configuration.translationLayerId}」不在已注册列表里',
            blocking: true,
          ),
        );
      } else if (!chosen.available) {
        final String source =
            chosen.source.isEmpty ? '' : '（来源：${chosen.source}）';
        issues.add(
          GraphicsIssue(
            'plane.translation.layerUnavailable',
            '转译层「${chosen.label}」标记为不可用$source',
            blocking: true,
          ),
        );
      }
      issues.add(
        const GraphicsIssue(
          'plane.translation.notNativeVulkan',
          '转译路径不等于 Vulkan 原生直通：Minecraft 走的是 GL → VK 翻译，兼容性与性能不能按原生 Vulkan 预期',
        ),
      );
    }

    if (strategy != VulkanStrategy.unset) {
      if (plane.needsVulkan && strategy == VulkanStrategy.off) {
        issues.add(
          const GraphicsIssue(
            'strategy.conflict',
            '全局 Vulkan 策略为「关闭」，与需要 Vulkan 的图形平面冲突',
            blocking: true,
          ),
        );
      } else if (!_strategyFits(plane, strategy)) {
        issues.add(
          GraphicsIssue(
            'strategy.mismatch',
            '全局 Vulkan 策略为「${strategy.label}」，与所选「${plane.label}」平面不一致',
          ),
        );
      }
    }

    if (backend != GraphicsBackend.unset) {
      if (!_backendFits(plane, backend)) {
        issues.add(
          GraphicsIssue(
            'backend.mismatch',
            '全局图形后端为「${backend.label}」，与所选「${plane.label}」平面不一致',
          ),
        );
      }
    }

    return issues;
  }

  static TranslationLayerEntry? _findLayer(
    List<TranslationLayerEntry> layers,
    String id,
  ) {
    for (final TranslationLayerEntry layer in layers) {
      if (layer.id == id) {
        return layer;
      }
    }
    return null;
  }

  /// Which stage-3 Vulkan strategy is consistent with a plane.
  static bool _strategyFits(GraphicsPlane plane, VulkanStrategy strategy) {
    switch (plane) {
      case GraphicsPlane.openglNative:
        return strategy == VulkanStrategy.off ||
            strategy == VulkanStrategy.systemDriver;
      case GraphicsPlane.vulkanNative:
        return strategy == VulkanStrategy.nativePassthrough ||
            strategy == VulkanStrategy.systemDriver;
      case GraphicsPlane.glToVulkan:
        return strategy == VulkanStrategy.translation;
      case GraphicsPlane.unset:
        return true;
    }
  }

  /// Which stage-3 graphics backend is consistent with a plane.
  static bool _backendFits(GraphicsPlane plane, GraphicsBackend backend) {
    switch (plane) {
      case GraphicsPlane.unset:
        return true;
      case GraphicsPlane.openglNative:
        return backend == GraphicsBackend.openglEs;
      case GraphicsPlane.vulkanNative:
        return backend == GraphicsBackend.vulkan;
      case GraphicsPlane.glToVulkan:
        // Vulkan-backed underneath, but what Minecraft sees is OpenGL ES, so
        // either stage-3 backend mapping is accepted here instead of claiming
        // the translation path is native Vulkan.
        return backend == GraphicsBackend.vulkan ||
            backend == GraphicsBackend.openglEs;
    }
  }
}
