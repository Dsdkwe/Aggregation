import 'package:flutter/foundation.dart';
import '../models/global_settings.dart';
import '../models/graphics_backend.dart';
import '../services/graphics_rules.dart';
import '../services/vulkan_capability.dart';

/// Holds the graphics plane selection and the Vulkan file-probe result
/// (ROUND3 stage 4, module 3).
///
/// Global default + optional per-instance override, same shape as
/// [JvmArgumentsStore]: an instance without an override inherits the global
/// value and [hasInstanceOverride] tells the UI whether the row is inherited
/// or its own.
///
/// Memory only: no file is written, no graphics backend is switched, no GL
/// context is created and libvulkan is never loaded. [report] can only ever
/// come from a read-only [VulkanCapabilityProbe], so `deviceVerified` stays
/// false and no plane is ever reported as usable.
class GraphicsBackendStore extends ChangeNotifier {
  GraphicsBackendStore({
    GraphicsConfiguration global = const GraphicsConfiguration(),
    GraphicsBackend backend = GraphicsBackend.unset,
    VulkanStrategy strategy = VulkanStrategy.unset,
    VulkanCapabilityProbe probe = const FileSystemVulkanCapabilityProbe(),
    List<TranslationLayerEntry> translationLayers =
        const <TranslationLayerEntry>[],
  })  : _global = global,
        _backend = backend,
        _strategy = strategy,
        _probe = probe,
        _translationLayers =
            List<TranslationLayerEntry>.unmodifiable(translationLayers),
        _report = VulkanCapabilityReport(probeName: probe.probeName);

  GraphicsConfiguration _global;
  final Map<String, GraphicsConfiguration> _instanceConfigurations =
      <String, GraphicsConfiguration>{};
  GraphicsBackend _backend;
  VulkanStrategy _strategy;
  final VulkanCapabilityProbe _probe;
  final List<TranslationLayerEntry> _translationLayers;
  VulkanCapabilityReport _report;
  String? _lastError;

  GraphicsConfiguration get global => _global;

  /// Stage-3 global backend selection, used only to flag mismatches.
  GraphicsBackend get backend => _backend;

  /// Stage-3 global Vulkan strategy, used only to flag mismatches.
  VulkanStrategy get strategy => _strategy;

  VulkanCapabilityProbe get probe => _probe;

  /// Result of the last [reprobe]; starts empty (`status == unknown`).
  VulkanCapabilityReport get report => _report;

  /// Registered GL → Vulkan translation layers. Empty today: nothing is
  /// bundled and nothing is detected.
  List<TranslationLayerEntry> get translationLayers => _translationLayers;

  bool get hasTranslationLayers => _translationLayers.isNotEmpty;

  /// Reason of the last rejected operation; cleared by any successful one.
  String? get lastError => _lastError;

  Map<String, GraphicsConfiguration> get instanceConfigurations =>
      Map<String, GraphicsConfiguration>.unmodifiable(_instanceConfigurations);

  List<String> get instanceIds =>
      _instanceConfigurations.keys.toList(growable: false);

  bool hasInstanceOverride(String instanceId) =>
      _instanceConfigurations.containsKey(instanceId.trim());

  /// Per-instance value, or the global default when there is no override.
  GraphicsConfiguration configurationForInstance(String instanceId) {
    final String id = instanceId.trim();
    return _instanceConfigurations[id] ?? _global;
  }

  /// Replaces the global default. A translation layer id is only kept for the
  /// translation plane; on the other planes it is dropped instead of being
  /// silently carried around.
  bool setGlobal(GraphicsConfiguration next) {
    _global = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// Sets (or with `null` clears) one instance override.
  bool setInstanceConfiguration(
    String instanceId,
    GraphicsConfiguration? next,
  ) {
    final String id = instanceId.trim();
    if (id.isEmpty) {
      _lastError = '实例标识不能为空';
      notifyListeners();
      return false;
    }
    if (next == null) {
      _instanceConfigurations.remove(id);
      _lastError = null;
      notifyListeners();
      return true;
    }
    _instanceConfigurations[id] = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  void clearInstanceOverride(String instanceId) {
    final String id = instanceId.trim();
    if (_instanceConfigurations.remove(id) != null) {
      _lastError = null;
      notifyListeners();
    }
  }

  void resetGlobal() {
    _global = const GraphicsConfiguration();
    _lastError = null;
    notifyListeners();
  }

  // ── 派生：文件探测与规则校验 ─────────────────────────────────────────────
  /// Runs the read-only file probe again. An injected probe that throws is
  /// caught: the report falls back to an empty one carrying the error note,
  /// never to a "looks fine" report.
  VulkanCapabilityReport reprobe() {
    try {
      final VulkanCapabilityReport next = _probe.probe();
      _report = next;
      _lastError = null;
      notifyListeners();
      return _report;
    } catch (error) {
      _report = VulkanCapabilityReport(
        probeName: _probe.probeName,
        notes: <String>['Vulkan 文件探测抛出异常，已忽略：$error'],
      );
      _lastError = 'Vulkan 文件探测失败：$error';
      notifyListeners();
      return _report;
    }
  }

  GraphicsValidationResult validate(GraphicsConfiguration configuration) =>
      GraphicsValidationResult(
        GraphicsRuleEngine.check(
          configuration: configuration,
          report: _report,
          translationLayers: _translationLayers,
          backend: _backend,
          strategy: _strategy,
        ),
      );

  GraphicsValidationResult validateGlobal() => validate(_global);

  GraphicsValidationResult validateForInstance(String instanceId) =>
      validate(configurationForInstance(instanceId));

  /// Per-plane verdict. Never returns `ready` — that value does not exist.
  GraphicAvailability availabilityFor(GraphicsPlane plane) {
    switch (plane) {
      case GraphicsPlane.unset:
        return GraphicAvailability.unknown;
      case GraphicsPlane.openglNative:
        // No GL context is created and the device GL version is never read.
        return GraphicAvailability.unverified;
      case GraphicsPlane.vulkanNative:
        if (_report.status == VulkanLoaderStatus.unknown) {
          return GraphicAvailability.unknown;
        }
        if (!_report.hasLoader || !_report.hasDriverLibrary) {
          return GraphicAvailability.unsupported;
        }
        return GraphicAvailability.unverified;
      case GraphicsPlane.glToVulkan:
        if (_translationLayers.isEmpty) {
          return GraphicAvailability.unsupported;
        }
        if (!_translationLayers.any((TranslationLayerEntry e) => e.available)) {
          return GraphicAvailability.unavailable;
        }
        return GraphicAvailability.unverified;
    }
  }

  List<GraphicAvailability> get allAvailabilities => <GraphicAvailability>[
        for (final GraphicsPlane plane in GraphicsPlane.values)
          availabilityFor(plane),
      ];

  GraphicsConfiguration _normalize(GraphicsConfiguration configuration) {
    final String layerId = configuration.plane.needsTranslationLayer
        ? configuration.translationLayerId.trim()
        : '';
    return GraphicsConfiguration(
      plane: configuration.plane,
      translationLayerId: layerId,
    );
  }
}
