import 'package:flutter/material.dart';

import '../glass/glass_quality.dart';
import 'settings_persistence.dart';

/// UI-only preferences (theme + glass quality).
///
/// This is the *only* mutable state in the prototype and it deliberately holds
/// nothing but presentation choices, so the glass layer never depends on
/// launcher/business state.
///
/// ROUND3 persistence stage: every setter notifies a [SettingsPersistor]. The
/// store itself still does no file IO — `SettingsPersistence` owns the file, so
/// widget tests keep working with no persistor attached.
class UiSettings extends ChangeNotifier {
  UiSettings({required GlassQuality quality, SettingsPersistor? persistence})
      : _quality = quality,
        _persistence = persistence;

  final SettingsPersistor? _persistence;

  GlassQuality _quality;
  ThemeMode _themeMode = ThemeMode.system;
  Color _accent = const Color(0xFF3D7BFF);
  bool _qualityOverridden = false;

  GlassQuality get quality => _quality;
  ThemeMode get themeMode => _themeMode;
  Color get accent => _accent;

  /// The persistence layer attached to this object (null in widget tests).
  SettingsPersistor? get persistence => _persistence;

  /// True once the user picked a tier manually (device default no longer used).
  bool get qualityOverridden => _qualityOverridden;

  void setQuality(GlassQuality value, {bool userInitiated = true}) {
    if (_quality == value && (!userInitiated || _qualityOverridden)) {
      return;
    }
    _quality = value;
    if (userInitiated) {
      _qualityOverridden = true;
    }
    notifyListeners();
    _persistence?.requestSave();
  }

  void setThemeMode(ThemeMode value) {
    if (_themeMode == value) {
      return;
    }
    _themeMode = value;
    notifyListeners();
    _persistence?.requestSave();
  }

  void setAccent(Color value) {
    if (_accent == value) {
      return;
    }
    _accent = value;
    notifyListeners();
    _persistence?.requestSave();
  }

  /// Serialised form written into `settings.json` → `ui`.
  Map<String, Object?> toJson() => <String, Object?>{
        'themeMode': _themeMode.name,
        'accent': _accent.toARGB32(),
        'quality': _quality.name,
        'qualityOverridden': _qualityOverridden,
      };

  /// Applies a persisted `ui` section. Unknown / missing values keep the
  /// current default, and **this never triggers a save** (it is the load path
  /// and the rollback path).
  void applyJson(Map<String, Object?> json) {
    final ThemeMode mode = _themeModeByName(json['themeMode']);
    final Color accent = _colorFromArgb(json['accent']);
    final GlassQuality? quality = _qualityByName(json['quality']);
    final Object? rawOverridden = json['qualityOverridden'];
    final bool overridden =
        rawOverridden is bool ? rawOverridden : _qualityOverridden;

    bool changed = false;
    if (mode != _themeMode) {
      _themeMode = mode;
      changed = true;
    }
    if (accent != _accent) {
      _accent = accent;
      changed = true;
    }
    if (quality != null && quality != _quality) {
      _quality = quality;
      changed = true;
    }
    if (overridden != _qualityOverridden) {
      _qualityOverridden = overridden;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  static ThemeMode _themeModeByName(Object? raw) {
    for (final ThemeMode mode in ThemeMode.values) {
      if (mode.name == raw) {
        return mode;
      }
    }
    return ThemeMode.system;
  }

  static Color _colorFromArgb(Object? raw) {
    if (raw is int) {
      return Color(raw);
    }
    return const Color(0xFF3D7BFF);
  }

  static GlassQuality? _qualityByName(Object? raw) {
    for (final GlassQuality quality in GlassQuality.values) {
      if (quality.name == raw) {
        return quality;
      }
    }
    return null;
  }
}