import 'package:flutter/foundation.dart';

import '../models/driver_management.dart';
import '../services/driver_catalog.dart';
import '../services/driver_rules.dart';
import '../services/driver_scan.dart';

/// Holds the driver binding model and the read-only scan result
/// (ROUND3 stage 4, module 4).
///
/// Global default + optional per-instance override, same shape as
/// `GraphicsBackendStore`: an instance without an override inherits the global
/// value and [hasInstanceOverride] tells the UI whether the row is inherited
/// or its own.
///
/// Memory only: no file is written, no system driver is replaced, no kernel
/// module is inserted and no driver library is `dlopen`ed. [report] can only
/// come from a read-only [DriverProbe], so `deviceVerified` stays false and no
/// binding is ever reported as in effect.
class DriverStore extends ChangeNotifier {
  DriverStore({
    List<DriverCatalogEntry> catalog = DriverCatalog.defaults,
    DriverBinding global = const DriverBinding(),
    DriverProbe probe = const FileSystemDriverProbe(),
  })  : _catalog = List<DriverCatalogEntry>.unmodifiable(catalog),
        _global = global,
        _probe = probe,
        _report = DriverScanReport(probeName: probe.probeName);

  final List<DriverCatalogEntry> _catalog;
  final DriverProbe _probe;
  final Map<String, DriverBinding> _instanceBindings = <String, DriverBinding>{};
  DriverBinding _global;
  DriverScanReport _report;
  String? _lastError;

  /// Declarative driver catalog (never detected from the device).
  List<DriverCatalogEntry> get catalog => _catalog;

  DriverBinding get global => _global;

  DriverProbe get probe => _probe;

  /// Result of the last [rescan]; starts empty (`hasScanned == false`).
  DriverScanReport get report => _report;

  /// Reason of the last rejected operation; cleared by any successful one.
  String? get lastError => _lastError;

  Map<String, DriverBinding> get instanceBindings =>
      Map<String, DriverBinding>.unmodifiable(_instanceBindings);

  List<String> get instanceIds =>
      _instanceBindings.keys.toList(growable: false);

  DriverCatalogEntry? entryFor(String driverId) =>
      DriverCatalog.entryFor(_catalog, driverId);

  bool hasInstanceOverride(String instanceId) =>
      _instanceBindings.containsKey(instanceId.trim());

  /// Per-instance value, or the global default when there is no override.
  DriverBinding bindingForInstance(String instanceId) {
    final String id = instanceId.trim();
    return _instanceBindings[id] ?? _global;
  }

  /// Replaces the global default. Only records the choice: nothing is loaded.
  bool setGlobal(DriverBinding next) {
    _global = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  /// Sets (or with `null` clears) one instance override.
  bool setInstanceBinding(String instanceId, DriverBinding? next) {
    final String id = instanceId.trim();
    if (id.isEmpty) {
      _lastError = '实例标识不能为空';
      notifyListeners();
      return false;
    }
    if (next == null) {
      _instanceBindings.remove(id);
      _lastError = null;
      notifyListeners();
      return true;
    }
    _instanceBindings[id] = _normalize(next);
    _lastError = null;
    notifyListeners();
    return true;
  }

  void clearInstanceOverride(String instanceId) {
    final String id = instanceId.trim();
    if (_instanceBindings.remove(id) != null) {
      _lastError = null;
      notifyListeners();
    }
  }

  void resetGlobal() {
    _global = const DriverBinding();
    _lastError = null;
    notifyListeners();
  }

  // ── 派生：只读扫描与规则校验 ─────────────────────────────────────────────
  /// Runs the read-only driver scan again. An injected probe that throws is
  /// caught: the report falls back to an empty one carrying the error note,
  /// never to a "looks fine" report.
  DriverScanReport rescan() {
    try {
      final DriverScanReport next = _probe.scan(_catalog);
      _report = next;
      _lastError = null;
      notifyListeners();
      return _report;
    } catch (error) {
      _report = DriverScanReport(
        probeName: _probe.probeName,
        notes: <String>['驱动扫描抛出异常，已忽略：$error'],
      );
      _lastError = '驱动扫描失败：$error';
      notifyListeners();
      return _report;
    }
  }

  DriverValidationResult validate(DriverBinding binding) =>
      DriverValidationResult(DriverRuleEngine.check(
        binding: binding,
        report: _report,
        catalog: _catalog,
      ));

  DriverValidationResult validateGlobal() => validate(_global);

  DriverValidationResult validateForInstance(String instanceId) =>
      validate(bindingForInstance(instanceId));

  /// Verdict of one binding. Never returns an "active" / "ready" value.
  DriverBindVerdict verdictFor(DriverBinding binding) =>
      DriverRuleEngine.verdictFor(
        binding: binding,
        report: _report,
        catalog: _catalog,
      );

  DriverBindVerdict verdictGlobal() => verdictFor(_global);

  DriverBindVerdict verdictForInstance(String instanceId) =>
      verdictFor(bindingForInstance(instanceId));

  DriverBinding _normalize(DriverBinding binding) {
    final String id = binding.driverId.trim();
    return DriverBinding(
      driverId: id,
      licenseAcknowledged: binding.licenseAcknowledged,
    );
  }
}